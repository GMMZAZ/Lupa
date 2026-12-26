#!/bin/zsh
set -eu
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=15.0
mkdir -p build/cache
swiftc -swift-version 5 -module-cache-path build/cache -D UI_TEST -O Sources/*.swift Tests/Phase2Tests.swift -o build/test-phase2
./build/test-phase2