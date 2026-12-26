#!/bin/zsh
set -eu
cd "$(dirname "$0")"
mkdir -p build/cache
swiftc -module-cache-path build/cache Sources/{Search,Extraction}.swift Tests/Formats.swift -o build/formats
build/formats
