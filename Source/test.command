#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/cache
xcrun swiftc -parse-as-library -module-cache-path .build/cache Sources/Shiju/Model.swift Tools/SelfTests.swift -o .build/self-tests
.build/self-tests
