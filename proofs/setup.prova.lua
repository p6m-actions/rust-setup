-- Proofs for scripts/rust-setup.sh and the steps in action.yml that run it.
--
-- Each proof runs one phase of the script in a scratch directory with a fake `rustc` and `cargo`
-- first on PATH. The fakes record every command they're given, one argument per field, and
-- answer `--version` the way the real tools do.
--
-- SETUP_SCRIPT points the suite at another copy of the script (to see a proof go red against
-- another version of it).

local SCRIPT = os.getenv("SETUP_SCRIPT") or (prova.root .. "/scripts/rust-setup.sh")
local D = "docs/design/setup.md#"

-- The fake tool. Each call appends one line to $FAKE_LOG: the tool's name and its arguments
-- joined by the unit separator (\31). `--version` prints FAKE_<TOOL>_VERSION (a real tool's line
-- by default); FAKE_<TOOL>_EXIT makes every call exit with that code.
local function fake(name, version)
  local upper = name:upper()
  return table.concat({
    "#!/usr/bin/env bash",
    "( IFS=$'\\037'; printf '%s\\n' \"" .. name .. "$IFS$*\" ) >> \"$FAKE_LOG\"",
    "[ -n \"${FAKE_" .. upper .. "_EXIT:-}\" ] && { echo \"" .. name .. ": broken\" >&2; exit \"$FAKE_" .. upper .. "_EXIT\"; }",
    "if [ \"$1\" = \"--version\" ]; then echo \"${FAKE_" .. upper .. "_VERSION:-" .. version .. "}\"; fi",
    "exit 0",
  }, "\n") .. "\n"
end

local function lines(s)
  local out = {}
  for l in (s or ""):gmatch("[^\n]+") do out[#out + 1] = l end
  return out
end

local function split(s, sep)
  local out = {}
  for field in (s .. sep):gmatch("(.-)" .. sep) do out[#out + 1] = field end
  return out
end

local function joined(list) return table.concat(list, " ") end

-- A scratch directory with the fake toolchain on PATH.
local function world(t)
  local root = t:tempdir("world")
  local w = { root = root, dir = root .. "/project", bin = root .. "/bin", log = root .. "/tools.log" }
  fs.mkdir(w.dir)
  fs.mkdir(w.bin)
  fs.write(w.bin .. "/rustc", fake("rustc", "rustc 1.83.0 (90b35a623 2024-11-26)"))
  fs.write(w.bin .. "/cargo", fake("cargo", "cargo 1.83.0 (5ffbef321 2024-10-29)"))
  shell.run({ "chmod", "+x", w.bin .. "/rustc", w.bin .. "/cargo" }, { check = true })
  fs.write(w.log, "")

  -- Run one phase. env: FAKE_* overrides.
  function w.run(phase, env)
    local output = root .. "/github_output"
    fs.write(output, "")
    local e = {
      PATH = w.bin .. ":" .. (os.getenv("PATH") or "/usr/bin:/bin"),
      GITHUB_OUTPUT = output,
      FAKE_LOG = w.log,
    }
    for k, v in pairs(env or {}) do e[k] = v end
    local r = shell.run({ "bash", SCRIPT, phase }, { cwd = w.dir, env = e, merge_stderr = true, timeout = "30s" })
    local out = {}
    for _, l in ipairs(lines(fs.read(output))) do
      local k, v = l:match("^([%w_%-]+)=(.*)$")
      if k then out[k] = v end
    end
    return { code = r.code, log = r.stdout, out = out, output = fs.read(output) }
  end

  -- Every toolchain command so far, each a list: the tool, then its arguments.
  function w.calls()
    local out = {}
    for _, l in ipairs(lines(fs.read(w.log))) do out[#out + 1] = split(l, "\31") end
    return out
  end

  return w
end

local function opts(covers)
  return { requires = { "bash" }, covers = covers }
end

-- The text of the step in action.yml whose `- name:` is `name`, up to the next step.
local function step(action, name)
  local s = action:find("    - name: " .. name, 1, true)
  if not s then return "" end
  local e = action:find("\n    %- name:", s + 1) or action:find("\n# Define the branding", s + 1) or #action
  return action:sub(s, e)
end

-- ── the steps ────────────────────────────────────────────────────────────────────────────────

prova.test("action.yml installs, reads both versions, caches, then fetches", opts({ D .. "steps-wired" }), function(t)
  local action = fs.read(prova.root .. "/action.yml")
  local names = {}
  for name in action:gmatch("\n    %- name: ([^\n]+)") do names[#names + 1] = name end
  t:expect(names):equals({
    "Install Rust toolchain", "Get rustc version", "Get cargo version",
    "Cache Rust dependencies and build artifacts", "Fetch dependencies",
  })

  local install = step(action, "Install Rust toolchain")
  t:expect(install):contains("uses: dtolnay/rust-toolchain@stable")
  t:expect(install):contains("toolchain: ${{ inputs.toolchain }}")
  t:expect(install):contains("components: ${{ inputs.components }}")
  t:expect(install):contains("targets: ${{ inputs.targets }}")

  local rustc = step(action, "Get rustc version")
  t:expect(rustc):contains("id: rustc-version")
  t:expect(rustc):contains('run: bash "${GITHUB_ACTION_PATH}/scripts/rust-setup.sh" rustc-version')
  t:expect(rustc, "rustc-version runs unconditionally"):never():contains("if:")
  local cargo = step(action, "Get cargo version")
  t:expect(cargo):contains("id: cargo-version")
  t:expect(cargo):contains('run: bash "${GITHUB_ACTION_PATH}/scripts/rust-setup.sh" cargo-version')
  t:expect(cargo, "cargo-version runs unconditionally"):never():contains("if:")

  local cache = step(action, "Cache Rust dependencies and build artifacts")
  t:expect(cache):contains("id: cargo-cache")
  t:expect(cache):contains("if: inputs.cache == 'true'")
  t:expect(cache):contains("uses: Swatinem/rust-cache@v2")
  t:expect(cache):contains("workspaces: ${{ inputs.working-directory }}")
  t:expect(cache):contains("cache-on-failure: true")
  t:expect(cache):contains("key: ${{ inputs.cache-key-suffix }}")

  local fetch = step(action, "Fetch dependencies")
  t:expect(fetch):contains("if: inputs.install-dependencies == 'true'")
  t:expect(fetch):contains("working-directory: ${{ inputs.working-directory }}")
  t:expect(fetch):contains('run: bash "${GITHUB_ACTION_PATH}/scripts/rust-setup.sh" fetch')

  t:expect(action):contains("value: ${{ steps.rustc-version.outputs.version }}")
  t:expect(action):contains("value: ${{ steps.cargo-version.outputs.version }}")
  t:expect(action):contains("value: ${{ steps.cargo-cache.outputs.cache-hit }}")
  for run in action:gmatch("run: ([^\n]+)") do
    t:expect(run, "a run line interpolates an expression"):never():contains("${{")
  end
end)

-- ── the versions ─────────────────────────────────────────────────────────────────────────────

prova.test("rustc-version is the second word of rustc --version", opts({ D .. "rustc-version" }), function(t)
  local w = world(t)
  local r = w.run("rustc-version", { FAKE_RUSTC_VERSION = "rustc 1.85.0-nightly (4d215e2 2024-12-01)" })
  t:expect(r.code, r.log):equals(0)
  t:expect(r.output, "exactly one output line"):equals("version=1.85.0-nightly\n")
  t:expect(r.log):contains("Rustc version: 1.85.0-nightly")
  t:expect(joined(w.calls()[1])):equals("rustc --version")
  t:expect(#w.calls(), "toolchain calls"):equals(1)
end)

prova.test("cargo-version is the second word of cargo --version", opts({ D .. "cargo-version" }), function(t)
  local w = world(t)
  local r = w.run("cargo-version", {})
  t:expect(r.code, r.log):equals(0)
  t:expect(r.output, "exactly one output line"):equals("version=1.83.0\n")
  t:expect(r.log):contains("Cargo version: 1.83.0")
  t:expect(joined(w.calls()[1])):equals("cargo --version")
  t:expect(#w.calls(), "toolchain calls"):equals(1)
end)

for _, case in ipairs({
  { phase = "rustc-version", env = { FAKE_RUSTC_EXIT = "1" } },
  { phase = "cargo-version", env = { FAKE_CARGO_EXIT = "101" } },
}) do
  prova.test(case.phase .. ": a toolchain that doesn't answer fails the step", opts({ D .. "toolchain-must-answer" }), function(t)
    local w = world(t)
    local r = w.run(case.phase, case.env)
    t:expect(r.code, "exit code"):never():equals(0)
    t:expect(r.output, "no output is set"):equals("")
  end)
end

-- ── dependencies ─────────────────────────────────────────────────────────────────────────────

prova.test("fetch runs cargo fetch in a log group", opts({ D .. "fetch" }), function(t)
  local w = world(t)
  local r = w.run("fetch", {})
  t:expect(r.code, r.log):equals(0)
  t:expect(joined(w.calls()[1])):equals("cargo fetch")
  t:expect(#w.calls(), "toolchain calls"):equals(1)
  t:expect(r.log):equals("::group::Fetching Dependencies\n::endgroup::\n")
end)

prova.test("a failed fetch fails the step", opts({ D .. "fetch" }), function(t)
  local w = world(t)
  local r = w.run("fetch", { FAKE_CARGO_EXIT = "101" })
  t:expect(r.code, "exit code"):never():equals(0)
end)
