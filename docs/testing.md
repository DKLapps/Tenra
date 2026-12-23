# Building and testing

What can be checked where, how to build on a Mac, and the rules for tests. The table of checks for a
cloud session is in [CLAUDE.md](../CLAUDE.md) «Cloud session»; TestFlight builds, screenshots and
mockups are in [asc.md](asc.md).

## In the cloud

- The container has Python, Node and Go, and no Swift toolchain. `scripts/designkit_lint.sh` downloads
  DesignKit's lint of the pinned version once and runs it over `Tenra/`; everything else in the table
  runs without a network. The tests of the Worker need its npm packages (`npm ci` in
  `server/assistant`), so CI runs them on every push that touches it.
- **Key parity of the strings**, silent when every locale has every key:

  ```bash
  for t in Tenra TenraWidgets; do for d in $t/*.lproj; do
    diff <(grep -oE '^"[^"]+"' $t/en.lproj/Localizable.strings | sort) <(grep -oE '^"[^"]+"' $d/Localizable.strings | sort) >/dev/null || echo "keys differ: $d"
  done; done
  ```
- **What CI does** (`ci.yml`): Design lint on Linux; build and TenraTests on the shared `xcode-27`
  runner, only when the push touches `Tenra/`, `TenraTests/`, `TenraUITests/`, `TenraWidgets/`, the
  project or the lint's files. UI tests (`TenraUITests/`) do not run in CI. The runner is shared by all
  the apps: push when the change is ready, not to try things.
- **To see a screen**: the Mockups and Onboarding shots workflows, by hand, once per change
  ([asc.md](asc.md) «Макеты экранов»).

## On a Mac

The project needs Xcode 27. If the gstack skills are installed there, web pages are read with its
`/browse`, not with the `mcp__claude-in-chrome__*` tools directly.

```bash
# Open project (built with Xcode 27 / SDK 27; deployment target stays iOS 26.0)
open Tenra.xcodeproj

# Build via CLI
xcodebuild build \
  -scheme Tenra \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0'

# Run unit tests
xcodebuild test \
  -scheme Tenra \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' \
  -only-testing:TenraTests

# ⚠️ Since Xcode 27, a bare `name=iPhone 17 Pro` FAILS ("Unable to find a device matching
# the provided destination specifier"): the implied OS:latest is now 27.0, and that model
# only exists on 26.5. Always pass OS= together with an older model name, or use a
# 27.0 model (iPhone 18 Pro). `-destination 'generic/platform=iOS Simulator'` compiles
# without booting anything and sidesteps the whole issue.

# Available destinations (Xcode 27): iPhone 17 Pro / 17 / Air / 17e (iOS 26.5),
#   iPhone 18 Pro / 18 Pro Max / 17e (iOS 27.0) — an iOS 27 Simulator now exists,
#   so iOS 27-gated code (toolbar overflow) is testable there.
# Physical device: name:Dkicekeeper 17

# ⚠️ If the user is testing on the physical device, build/run to it (-destination 'id=...' or
# 'platform=iOS,name=Dkicekeeper 17'). A Simulator build never reaches a connected device —
# the user will report "the fix didn't work" while running a stale binary.

# Quickly isolate build errors (skip swiftc log noise)
xcodebuild build -scheme Tenra \
  -destination 'generic/platform=iOS Simulator' 2>&1 | grep -E "error:" | head -30

# If xcodebuild reports "accessing build database ... database is locked", another
# xcodebuild instance is still finishing — wait ~5s and retry, no other action needed.

# zsh (project shell) does NOT word-split unquoted vars: `for f in $FILES` gets ONE
# giant "filename". Iterate file lists via `grep -rl ... | while IFS= read -r f`.

# Profiling on real device (xctrace, requires unlocked iPhone)
# Open Xcode → Window → Devices and Simulators to prime the connection.
# Disable iPhone auto-lock during recording. Performance perf needs a real
# device, not the simulator. If xctrace fails 2-3 times after retrying,
# abandon the trace and audit the code grounded in this file's patterns.
xcrun xctrace record --template SwiftUI \
  --output ~/Desktop/session.trace \
  --device "Dkicekeeper 17" --attach Tenra

# Verify an iOS 26 SDK API name (WWDC/docs names can be wrong — e.g. it's .minimize, NOT .minimizable)
grep -n "searchToolbarBehavior" \
  "$(xcrun --sdk iphoneos --show-sdk-path)/System/Library/Frameworks/SwiftUI.framework/Modules/SwiftUI.swiftmodule/arm64e-apple-ios.swiftinterface"

# Is an SF Symbol available on iOS 26? (Image(systemName:) renders blank otherwise; year_to_release maps years to iOS versions)
python3 -c "import plistlib;d=plistlib.load(open('/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/name_availability.plist','rb'));print(d['symbols'].get('car.fill'), d['year_to_release'].get('2025'))"

# Run the statement import pipeline on a real PDF on macOS (no simulator): main.swift + a `struct CSVFile` stub
xcrun swiftc -enable-bare-slash-regex -default-isolation MainActor -o /tmp/run main.swift stub.swift Tenra/Services/Import/{PDFTextLayerExtractor,StatementTableAssembler,DocumentSnapshot,ColumnRoleResolver,StatementInterpreter,DateTokenParser,DateOrderDetector,MoneyTokenParser,StatementOperationKind}.swift
```
