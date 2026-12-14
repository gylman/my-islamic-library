#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/modules
swiftc -D TESTING -swift-version 5 -module-cache-path .build/modules Sources/*.swift Tests/Tests.swift -o .build/LibraryTests
.build/LibraryTests "$@"
