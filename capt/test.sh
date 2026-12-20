#!/bin/zsh
# Runs the unit tests.
set -e
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 5 -target "$(uname -m)-apple-macos13" $(ls Sources/*.swift | grep -v main.swift) Tests/TestMain.swift \
  -framework Cocoa -framework Carbon -framework SwiftUI -framework ServiceManagement -o build/capt-tests
./build/capt-tests
