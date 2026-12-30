#!/bin/zsh
#
# capture_screenshots.sh — automated App Store raw-screenshot capture.
#
# Runs TenraUITests/ScreenshotCaptureTests once per storefront locale (and kk, the
# Kazakh set en-GB shows) with the ScreenshotDemo seeded dataset (see
# Tenra/Services/Utilities/ScreenshotDemo/), then exports the PNG attachments from
# each .xcresult bundle into screenshots/raw/<asc-locale>/.
#
# Usage:
#   ./scripts/capture_screenshots.sh            # all locales
#   ONLY=de-DE ./scripts/capture_screenshots.sh # single locale
#   SIM_NAME="iPhone 17 Pro" SIM_OS=26.5 ./scripts/capture_screenshots.sh
#   FRAMES=cpp ./scripts/capture_screenshots.sh # only 09-12 (custom product pages)
#   FRAMES=ten ./scripts/capture_screenshots.sh # only Ten's 07, 13, 14, 17-19
#   FRAMES=autocapture ./scripts/capture_screenshots.sh # only the auto-capture 20-21
#   FRAMES=analytics ./scripts/capture_screenshots.sh # only Analytics 03-05 and auto-capture 20-21
#   FRAMES=home ./scripts/capture_screenshots.sh # only Home, 01
#
# SIM_OS is required since Xcode 27: a bare name implies the newest OS, and
# iPhone 17 Pro only exists on 26.5. Store shots stay on the public iOS.
#
set -uo pipefail
cd "$(dirname "$0")/.."

SIM_NAME="${SIM_NAME:-iPhone 17 Pro}"
SIM_OS="${SIM_OS:-26.5}"
OUT_ROOT="screenshots/raw"
RESULTS_ROOT="build/screenshot-results"
BUNDLE_ID="dakacom.Tenra"
FRAMES="${FRAMES:-all}"
# 01-21: the default product page's and the custom product pages' frames; "cpp" takes only
# 09-12, "ten" Ten's six, "autocapture" 20-21.
case "$FRAMES" in cpp) EXPECTED=4 ;; ten) EXPECTED=6 ;; autocapture) EXPECTED=2 ;; analytics) EXPECTED=5 ;; home) EXPECTED=1 ;; *) EXPECTED=21 ;; esac

# asc-locale | AppleLanguages | AppleLocale | demo currency
# kk is no App Store locale (App Store Connect has no Kazakh): its frames are the ones en-GB
# shows (`screenshotsFrom` in appstore/metadata.json, decision D9).
LOCALES=(
  "de-DE|de|de_DE|EUR"
  "es-ES|es|es_ES|EUR"
  "es-MX|es-MX|es_MX|MXN"
  "fr-FR|fr|fr_FR|EUR"
  "fr-CA|fr-CA|fr_CA|CAD"
  "tr|tr|tr_TR|TRY"
  "pt-BR|pt-BR|pt_BR|BRL"
  "it|it|it_IT|EUR"
  "uk|uk|uk_UA|UAH"
  "ja|ja|ja_JP|JPY"
  "ko|ko|ko_KR|KRW"
  "en-US|en|en_US|USD"
  "ru|ru|ru_RU|KZT"
  "kk|kk|kk_KZ|KZT"
)

# Resolve the device by name AND runtime. Since Xcode 27 a bare `name=` destination
# implies OS:latest, so a model that exists only on an older runtime ("iPhone 17 Pro"
# lives on 26.5) is "not found"; simctl by name is ambiguous across runtimes too.
SIM_UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
name, runtime_suffix = sys.argv[1], "iOS-" + sys.argv[2].replace(".", "-")
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if runtime.endswith(runtime_suffix):
        for device in devices:
            if device["name"] == name:
                print(device["udid"])
                sys.exit()
' "$SIM_NAME" "$SIM_OS")
if [[ -z "$SIM_UDID" ]]; then
  echo "✗ No available simulator '$SIM_NAME' on iOS $SIM_OS (see: xcrun simctl list devices available)"
  exit 1
fi

echo "▶ Booting simulator: $SIM_NAME, iOS $SIM_OS ($SIM_UDID)"
xcrun simctl boot "$SIM_UDID" 2>/dev/null || true
xcrun simctl bootstatus "$SIM_UDID" -b

# Clean marketing status bar (9:41, full battery/signal).
xcrun simctl status_bar "$SIM_UDID" override \
  --time "9:41" --batteryState charged --batteryLevel 100 \
  --cellularBars 4 --wifiBars 3 2>/dev/null || true

# Mic permission for the Voice screen (no-op until the app is installed once;
# the UI test's interruption monitor covers the speech-recognition alert).
xcrun simctl privacy "$SIM_UDID" grant microphone "$BUNDLE_ID" 2>/dev/null || true

mkdir -p "$OUT_ROOT" "$RESULTS_ROOT"
failures=()

for entry in "${LOCALES[@]}"; do
  IFS='|' read -r asc_locale app_lang apple_locale currency <<< "$entry"
  if [[ -n "${ONLY:-}" && "$ONLY" != "$asc_locale" ]]; then continue; fi

  echo ""
  echo "━━━ $asc_locale  (lang=$app_lang locale=$apple_locale currency=$currency) ━━━"
  result_bundle="$RESULTS_ROOT/$asc_locale.xcresult"
  rm -rf "$result_bundle"

  TEST_RUNNER_SCREENSHOT_LANGUAGE="$app_lang" \
  TEST_RUNNER_SCREENSHOT_LOCALE="$apple_locale" \
  TEST_RUNNER_SCREENSHOT_DEMO_CURRENCY="$currency" \
  TEST_RUNNER_SCREENSHOT_FRAMES="$FRAMES" \
  xcodebuild test \
    -scheme Tenra \
    -destination "platform=iOS Simulator,id=$SIM_UDID" \
    -only-testing:TenraUITests/ScreenshotCaptureTests \
    -parallel-testing-enabled NO \
    -resultBundlePath "$result_bundle" \
    2>&1 | grep -aE "Test case .* (passed|failed)|\*\* TEST (SUCCEEDED|FAILED)|error:" | head -20

  # Export attachments (PNG screenshots) from the result bundle.
  dest="$OUT_ROOT/$asc_locale"
  # A cpp, ten, autocapture or home run adds its frames next to the existing ones.
  if [[ "$FRAMES" == "all" ]]; then rm -rf "$dest"; fi
  mkdir -p "$dest"
  export_dir="$(mktemp -d)"
  if xcrun xcresulttool export attachments --path "$result_bundle" --output-path "$export_dir" >/dev/null 2>&1; then
    python3 - "$export_dir" "$dest" <<'PY'
import json, shutil, sys, os, re
export_dir, dest = sys.argv[1], sys.argv[2]
manifest_path = os.path.join(export_dir, "manifest.json")
count = 0
if os.path.exists(manifest_path):
    with open(manifest_path) as f:
        manifest = json.load(f)
    entries = manifest if isinstance(manifest, list) else manifest.get("testPlans", manifest)
    def walk(node):
        global count
        if isinstance(node, dict):
            atts = node.get("attachments")
            if isinstance(atts, list):
                for att in atts:
                    exported = att.get("exportedFileName") or att.get("exportedFileID")
                    human = att.get("suggestedHumanReadableName") or exported
                    if not exported:
                        continue
                    src = os.path.join(export_dir, exported)
                    if not os.path.exists(src):
                        continue
                    base = re.sub(r"[^A-Za-z0-9._-]", "_", os.path.splitext(human)[0])
                    # Only our named marketing captures ("01-home"…"21-merchant", and
                    # "90-debug-…" when a step finds nothing): skip auto-attachments
                    # (failure recordings, synthesized events).
                    m = re.match(r"^([0-9]{2}-[a-z0-9-]+)", base)
                    if not m:
                        continue
                    shutil.copy(src, os.path.join(dest, m.group(1) + ".png"))
                    count += 1
            for v in node.values():
                walk(v)
        elif isinstance(node, list):
            for v in node:
                walk(v)
    walk(entries)
else:
    for name in os.listdir(export_dir):
        if name.lower().endswith(".png"):
            shutil.copy(os.path.join(export_dir, name), os.path.join(dest, name))
            count += 1
print(f"  exported {count} screenshots -> {dest}")
PY
  else
    echo "  ⚠️ attachment export failed for $asc_locale"
    failures+=("$asc_locale")
  fi
  rm -rf "$export_dir"

  if [[ "$FRAMES" == "cpp" ]]; then
    shots=$(ls "$dest" 2>/dev/null | grep -cE '^(09|1[0-2])-' | tr -d ' ')
  elif [[ "$FRAMES" == "autocapture" ]]; then
    shots=$(ls "$dest" 2>/dev/null | grep -cE '^2[01]-' | tr -d ' ')
  else
    shots=$(ls "$dest" 2>/dev/null | wc -l | tr -d ' ')
  fi
  if [[ "$shots" -lt "$EXPECTED" ]]; then
    echo "  ⚠️ $asc_locale: only $shots screenshots (expected $EXPECTED)"
    failures+=("$asc_locale")
  else
    echo "  ✅ $asc_locale: $shots screenshots"
  fi
done

echo ""
if (( ${#failures[@]} > 0 )); then
  echo "⚠️ Locales with problems: ${failures[*]}"
  exit 1
fi
echo "✅ All locales captured into $OUT_ROOT/"
