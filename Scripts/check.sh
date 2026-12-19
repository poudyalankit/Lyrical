#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun swiftc -module-cache-path .build/SwiftCache Lyrical/Models/*.swift Lyrical/Lyrics/*.swift Tests/LyricalChecks.swift -o .build/LyricalChecks
.build/LyricalChecks
xcrun swiftc -module-cache-path .build/SwiftCache Lyrical/Models/*.swift Lyrical/Lyrics/*.swift Lyrical/Export/MediaExport.swift Lyrical/Export/ExportCoordinator.swift Tests/ExportChecks.swift -o .build/ExportChecks
.build/ExportChecks
xcodebuild -quiet -project Lyrical.xcodeproj -scheme Lyrical \
  -destination generic/platform=iOS -derivedDataPath .build/LyricalDevice \
  CODE_SIGNING_ALLOWED=NO build
