#!/usr/bin/env bash
# The logic of p6m-actions/rust-setup's bash steps, one phase per invocation:
#
#   rust-setup.sh rustc-version | cargo-version | fetch
#
# action.yml runs each phase as its own step, `fetch` in `working-directory`. The script reads no
# inputs: the toolchain, components, targets and cache settings go to the actions that install
# and cache, never through bash.
#
# Outputs go to $GITHUB_OUTPUT. The specification is docs/design/setup.md.
set -euo pipefail

output="${GITHUB_OUTPUT:-/dev/null}"
phase="${1:-}"

case "$phase" in
  rustc-version)
    VERSION=$(rustc --version | cut -d' ' -f2)
    echo "version=$VERSION" >> "$output"
    echo "Rustc version: $VERSION"
    ;;

  cargo-version)
    VERSION=$(cargo --version | cut -d' ' -f2)
    echo "version=$VERSION" >> "$output"
    echo "Cargo version: $VERSION"
    ;;

  fetch)
    echo "::group::Fetching Dependencies"
    cargo fetch
    echo "::endgroup::"
    ;;

  *)
    echo "usage: rust-setup.sh rustc-version|cargo-version|fetch" >&2
    exit 2
    ;;
esac
