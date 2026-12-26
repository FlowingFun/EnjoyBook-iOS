#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=14.0
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
python3 scripts/check-brand.py
python3 scripts/check-contrast.py
python3 scripts/check-sheets.py
swiftc -frontend -parse EnjoyBook/*.swift EnjoyBook/*/*.swift
swiftc -swift-version 6 -typecheck EnjoyBook/Core/*.swift
swiftc -swift-version 6 EnjoyBook/Core/{Models,APIClient,AppUpdateChecker}.swift Tests/main.swift -o "$temp/check"
"$temp/check" "$@"
