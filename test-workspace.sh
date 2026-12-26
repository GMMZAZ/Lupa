#!/bin/zsh
set -eu
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=15.0
mkdir -p build/cache
for suite in Study Workspace; do
    swiftc -swift-version 5 -module-cache-path build/cache -D UI_TEST -whole-module-optimization Sources/*.swift "Tests/${suite}Tests.swift" -o "build/test-$suite"
    "./build/test-$suite"
done
