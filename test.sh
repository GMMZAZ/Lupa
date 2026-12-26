#!/bin/zsh
set -eu
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=15.0
mkdir -p build/cache
swiftc -swift-version 5 -module-cache-path build/cache -O Sources/Search.swift Sources/Scanner.swift Tests/SearchTests.swift -o build/tests
./build/tests
swiftc -swift-version 5 -module-cache-path build/cache Sources/{Index,Extraction,Search,Commands,Scanner}.swift Tests/ContentTests.swift -o build/content-tests
./build/content-tests
