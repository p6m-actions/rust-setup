# Setup

This document specifies what `rust-setup` does with its inputs: the steps it runs, the commands
it asks of the toolchain, and how it computes its outputs. The logic is `scripts/rust-setup.sh`,
one phase per bash step of `action.yml`.

Each normative statement carries a `<!-- claim: id -->` anchor, proven by the proofs in
`proofs/setup.prova.lua`. The proofs run the script with a fake `rustc` and `cargo` on `PATH` that
record every command and answer `--version` the way the real tools do.

Two steps are delegated and not proven here: `dtolnay/rust-toolchain` installs the toolchain, and
`Swatinem/rust-cache` restores and saves the cache. These proofs pin down the inputs the action
hands them and what it asks of the installed toolchain.

## The steps

<!-- claim: steps-wired -->
`action.yml` installs the toolchain with `dtolnay/rust-toolchain`, passing `toolchain`,
`components` and `targets`. It then reads the rustc version, then the cargo version. When `cache`
is `true`, the default, it runs `Swatinem/rust-cache` on `working-directory` with
`cache-on-failure` and `cache-key-suffix` as the key. When `install-dependencies` is `true`, it
fetches the dependencies in `working-directory`. No bash step interpolates an input into its `run`
line.

## The versions

<!-- claim: rustc-version -->
The `rustc-version` output is the second word of `rustc --version`, such as `1.83.0`.

<!-- claim: cargo-version -->
The `cargo-version` output is the second word of `cargo --version`, such as `1.83.0`.

<!-- claim: toolchain-must-answer -->
When `rustc --version` or `cargo --version` fails, the step fails and sets no output.

## Dependencies

<!-- claim: fetch -->
When `install-dependencies` is `true`, the action runs `cargo fetch` in `working-directory`,
inside a `Fetching Dependencies` log group. A failed fetch fails the step.
