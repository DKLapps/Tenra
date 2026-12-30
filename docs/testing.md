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

The project needs Xcode 27 for the iOS 27 interface and still builds with Xcode 26 («iOS 27 APIs»
below). If the gstack skills are installed there, web pages are read with its
`/browse`, not with the `mcp__claude-in-chrome__*` tools directly.

- Don't auto build/install/launch/screenshot the Simulator to verify UI changes — the user verifies visually. Build only to confirm compilation, then report what to check. (White-on-white plates are invisible in screenshots — `xcrun simctl ui <dev> appearance dark` exposes them.)
- To check a layout you changed, render it with `ImageRenderer` in a throwaway test that writes a PNG to a host path (e.g. your scratchpad), run it with `-parallel-testing-enabled NO` (parallel clones discard their tmp), look at it, delete the test. To show the owner a layout before it ships (no Mac needed), add it to `TenraTests/Mockups/ScreenMockupTests.swift` and run the **Mockups** workflow on your branch (it never starts by itself; whoever changes a screen runs it once and looks at the pictures before the merge): it draws the screen in a real window (glass and navigation included), per language, light and dark ([docs/asc.md](asc.md) «Макеты экранов»).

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

## iOS 27 APIs

The deployment target is iOS 26.0, the SDK iOS 27. An iOS 27 API needs `if #available(iOS 27, *)`
**inside `#if compiler(>=6.4)`**, with the iOS 26 path in `#else`, so the project still builds with
Xcode 26. All six GitHub workflows that use Xcode (CI, TestFlight, DesignKit update, Screenshots,
Mockups, Onboarding shots) build with Xcode 27.0 on the `xcode-27` runner, so the iOS 27 paths are
compiled, tested and shipped from the cloud; the Xcode pin is raised in all six at once
([asc.md](asc.md)).

## Rules for tests

- Unit tests: `TenraTests/`
- UI tests: `TenraUITests/`
- ⚠️ **Simulator ≠ device for interactive UI.** An iOS 27.0 Simulator now exists (iPhone 18 Pro), so the OS-version gap with the user's iPhone is closed, but hit-testing / nav-bar / search-drawer behavior still differs from real touch input: a green Simulator run does NOT clear an interactive-UI bug. Verify touch/layout bugs ON DEVICE with UI tests against real data:
  `TEST_RUNNER_NO_DEMO=1 xcodebuild test -destination 'platform=iOS,name=Dkicekeeper 17' -only-testing:TenraUITests/<Suite>`
  NEVER pass `-ScreenshotDemo` on the personal device — it overwrites UserDefaults and seeds the real CoreData store (the `NO_DEMO=1` env in HistoryFilterUITests exists exactly for this). Phone must be unlocked; a "Lost pending connection to the test runner" system failure = screen locked, retry.
- Failed UI tests attach screenshots + a full AX hierarchy dump — the primary diagnostic for layout/hit-test bugs: `xcrun xcresulttool export attachments --path <bundle.xcresult> --output-path <dir>` (manifest.json maps files to names). Brighten dark screenshots (PIL `ImageEnhance.Brightness`) to expose plates invisible on black.
- Run UI test suites with `-parallel-testing-enabled NO` — simulator clones double-print every test case line and can flake the runner launch.
- Test ViewModels with mock repositories
- Test CoreData operations with in-memory stores
- ⚠️ Currency conversion tests must call `CurrencyRateStore.shared.clearAll()` in suite `init()`, AND any suite that mutates `CurrencyRateStore.shared` must be `@MainActor` so its synchronous tests serialize on the main actor (else they race other suites' rate writes → intermittent failures). See [domains/currency.md](domains/currency.md)
- ⚠️ A test suite that constructs MainActor-isolated types (most `Services/`/`Stores` — project default `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`; e.g. `TransactionQueryService`, `TransactionCacheManager`, `TransactionStore`) must be annotated `@MainActor`, else `call to main actor-isolated initializer in a synchronous nonisolated context`.
- ⚠️ `CategoryStyleCache.shared` is a process-global singleton (like `CurrencyRateStore`) — assertions on resolved category icon/colour flake across parallel suites; test the cache-key/invalidation layer instead of the resolved style, or invalidate it in the suite.
- ⚠️ swift-testing `-only-testing:TenraTests/Suite/method()` runs **0 tests** but still prints `** TEST SUCCEEDED **` — method-level filtering doesn't work; filter at the **suite** level. `Suite` must be the **type name** (e.g. `ExpressionEvaluatorTests`), NOT the `@Suite("display name")` — the display name also silently runs 0 tests.
- ⚠️ The xcodebuild log may hold only `** TEST SUCCEEDED **`: no swift-testing summary line, and a run of 0 tests also "succeeds". Read counts from the result bundle: `xcrun xcresulttool get test-results summary --path <last *.xcresult in the log>` (`totalTestCount`/`passedTests`/`failedTests`); failing cases via `get test-results tests`. Don't grep `expect` (it matches `#expect` warnings).
- ⚠️ **Suites touching process-global state must carry `.sharedProcessState`** ([TenraTests/SharedProcessStateTrait.swift](../TenraTests/SharedProcessStateTrait.swift)). `.serialized` only orders tests *within* one suite, so two suites that both build in-memory `NSPersistentContainer(name: "Tenra")` or both mutate `CurrencyRateStore.shared` corrupted each other and made the full run fail ~half the time, blaming a different random set of tests each run. The trait serializes annotated suites against each other process-wide.
- ⚠️ **Test waits count polls, never wall-clock time** (`for _ in 0..<1000 { …; try? await Task.sleep(for: .milliseconds(10)) }`, no `ContinuousClock` deadlines, no short semaphore timeouts). The CI host freezes simulator clones for minutes (every test in the clone then reports 300-800 s): a time deadline expires during the freeze and the test fails on a race it never ran.
- ⚠️ A full-suite run can still occasionally print `** TEST FAILED **` with ZERO failing `Test case` lines, or a burst of `failed … (0.000 seconds)` across unrelated suites — both are harness-level flakes, not tests. Re-run once; if the re-run fails the same way, `grep -aE "error:|The following build commands failed"` the log before blaming the harness.
- ⚠️ Tests that build a `TransactionStore` must **retain** it — `AccountsViewModel.transactionStore` is `weak`, so `accounts` (= `transactionStore?.accounts`) goes empty once the store deallocates.
- ⚠️ `xcodebuild test -only-testing:...` does NOT skip compilation — one broken test file fails the whole target, and the test target is the ONLY place test files compile: adding a parameter to a production `init` (e.g. a new ViewModel dependency) breaks them while `xcodebuild build` stays green. When a test file's API has drifted, bring the tests up to date in the same change (rewritten that way: `TenraTests/Onboarding/OnboardingViewModelTests.swift`); a test is never wrapped in `#if false`, skipped or disabled to make a run green.
- ⚠️ Swift filenames must be unique within a target. Xcode rejects two `.swift` files with the same name even in different directories of the same target. When replacing a legacy test file with a fresh-API rewrite, rename the new one (precedent: `CategoryBudgetServiceStoreBackedTests.swift` replaces the legacy `CategoryBudgetServiceTests.swift`).
- ⚠️ `try #require(f(try #require(x)))` doesn't compile ("recursive expansion of macro"): unwrap the inner value into a `let` first.
- ⚠️ `#expect(optionalDouble == 1000 + 300)` always fails: against a `Double?` the macro types an integer-literal *expression* as `Int` and compares the two through `AnyHashable` (prints `1300.0 == 1300`). Write `Double(1000 + 300)`; a single literal (`== 1300`) is fine.
- Extract crash details from `.xcresult`: `xcrun xcresulttool get test-results tests --path <bundle.xcresult> --filter-by-test-id 'TenraTests/<Suite>/<test>'`
- Re-test onboarding: `OnboardingState.reset()` clears the `hasCompletedOnboarding` UserDefaults key (a fresh Simulator install also resets it). Flow: `OnboardingFlowView` → welcome (`Начать`; «Восстановить из копии» when iCloud holds a backup) → currency/account (the name prefilled «Карта»)/categories, whose «Начать» saves everything, then, for a free user when RevenueCat has offerings, the trial paywall; when it closes (at once without it), Home, where Ten's first-entry card offers three categories to start from (`FirstEntryCard`; to see it and "Save" again also delete `home.firstEntryCard.hidden` and `addForm.savesWithButton`) (the evening reminder is offered on Home after the first record). The ✕ on any step saves the same (the typed account or a card with no money in the chosen currency, the picked categories or all), so Home is ready for the first expense.
