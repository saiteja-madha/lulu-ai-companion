#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
swiftc Sources/Core.swift Sources/Diagnostics.swift Tests/main.swift -o "$TMP/test"
"$TMP/test"
swiftc -frontend -parse Sources/*.swift
