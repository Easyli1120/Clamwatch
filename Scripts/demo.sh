#!/usr/bin/env bash
set -euo pipefail

if [[ $# -gt 1 || ( $# -eq 1 && $1 != --json ) ]]; then
    echo "用法  $0 [--json]" >&2
    exit 2
fi

CDPATH= cd -- "$(dirname "$0")/.."
workdir="$(mktemp -d "${TMPDIR:-/tmp}/zhixi-demo.XXXXXXXX")"
trap 'rm -rf -- "$workdir"' EXIT

swiftc -j 1 -module-cache-path "$workdir/cache" Core/*.swift Examples/Walkthrough.swift -o "$workdir/demo"
"$workdir/demo" "$@"
