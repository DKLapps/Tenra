#!/bin/sh
#
# Uploads the app's dSYMs to PostHog error tracking, so a crash's stack shows Tenra's own
# functions and lines instead of addresses (docs/domains/analytics.md §PostHog).
# Runs as the last build phase of the Tenra target (Xcode › Build Phases › "PostHog dSYMs").
#
# - Release builds only (archives); Debug and test builds skip it.
# - Uploads with hog, PostHog's CLI, through posthog-ios's own upload-symbols.sh. Without hog
#   (a Mac that never installed it) the phase only notes it and the build goes on.
# - Never fails the build: any upload error becomes a warning, so an archive for the App Store
#   can't stop on PostHog. A crash from a build whose upload failed just shows raw addresses.
# - In the TestFlight workflow hog logs in with the job's GitHub OIDC token (no stored key),
#   once PostHog trusts the repository's workflow_dispatch runs (see docs/domains/analytics.md).

if [ "${CONFIGURATION:-}" != "Release" ]; then
    exit 0
fi

UPLOAD_SCRIPT="${BUILD_DIR%/Build/*}/SourcePackages/checkouts/posthog-ios/build-tools/upload-symbols.sh"
if [ ! -f "$UPLOAD_SCRIPT" ]; then
    echo "warning: [PostHog] upload-symbols.sh not found at $UPLOAD_SCRIPT, dSYMs not uploaded."
    exit 0
fi

# The same places upload-symbols.sh looks in, so a skip here means it would fail there.
SEARCH_PATH="${PATH}:$HOME/.local/bin:$HOME/.posthog:/opt/homebrew/bin:/usr/local/bin"
if ! PATH="$SEARCH_PATH" command -v hog >/dev/null 2>&1 && [ -z "${HOG_INSTALL_DIR:-}" ]; then
    echo "note: [PostHog] hog is not installed here, dSYMs not uploaded (the TestFlight workflow uploads them)."
    exit 0
fi

# Xcode fails the build on any "error:" line a script prints, even with exit 0: turn them
# into warnings. POSTHOG_SKIP_ON_CONFLICT: a rebuilt archive with the same dSYM UUID is fine.
POSTHOG_SKIP_ON_CONFLICT=1 /bin/bash "$UPLOAD_SCRIPT" 2>&1 | sed -e 's/^error:/warning: [PostHog]/'
echo "note: [PostHog] dSYM upload phase finished (warnings above, if any, did not stop the build)."
exit 0
