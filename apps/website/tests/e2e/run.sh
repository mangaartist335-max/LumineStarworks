#!/usr/bin/env bash
# Builds the website, starts it and runs the end-to-end checks. Then builds a
# second copy with a test Windows release configured and checks the real
# download flow. Needs Playwright's Chromium (preinstalled in Claude Code cloud
# sessions; elsewhere: npx playwright install chromium).
set -euo pipefail
cd "$(dirname "$0")/../.."

cleanup() { kill $(jobs -p) 2>/dev/null || true; }
trap cleanup EXIT

NEXT="node node_modules/next/dist/bin/next"

port_free() {
  if curl -s -o /dev/null "http://localhost:$1/"; then
    echo "port $1 is already in use; stop that server first" >&2
    exit 1
  fi
}

wait_for() {
  for _ in $(seq 1 60); do curl -s -o /dev/null "$1" && return 0; sleep 1; done
  echo "server at $1 did not start" >&2
  return 1
}

# 1. The site as it ships today (no installer configured).
port_free 3300
port_free 3301
env -u WINDOWS_INSTALLER_URL $NEXT build > /dev/null
$NEXT start -p 3300 > /dev/null 2>&1 &
wait_for http://localhost:3300/
SITE_URL=http://localhost:3300 node --experimental-strip-types --no-warnings tests/e2e/site.e2e.mjs

# 2. The same site with a (test) Windows release record published, in the
#    format apps/desktop/scripts/release.mjs writes.
TEST_INSTALLER_CONTENT="BuildBrief test installer $(date +%s)"
export TEST_INSTALLER_CONTENT
SHA=$(printf '%s' "$TEST_INSTALLER_CONTENT" | sha256sum | cut -d' ' -f1)
SIZE=$(printf '%s' "$TEST_INSTALLER_CONTENT" | wc -c | tr -d ' ')
RECORD_DIR="$(mktemp -d)"
write_record() {
  cat > "$RECORD_DIR/$1" <<JSON
{
  "schemaVersion": 1, "product": "BuildBrief", "version": "1.2.0", "channel": "stable",
  "platform": "windows", "architecture": "x64", "installerType": "exe",
  "fileName": "BuildBrief-Setup-1.2.0-x64$2.exe",
  "downloadUrl": "https://downloads.buildbrief.test/releases/windows/x64/1.2.0/BuildBrief-Setup-1.2.0-x64$2.exe",
  "fileSizeBytes": $SIZE, "sha256": "$SHA", "releaseDate": "2027-01-15",
  "codeSigned": $3, "available": true, "minimumOs": "Windows 10 or 11 (64-bit)",
  "releaseNotesUrl": "/changelog", "notes": "Test release.",
  "updaterSignature": "dW50cnVzdGVkIGNvbW1lbnQ6IHRlc3Qgc2lnbmF0dXJlIGZvciB0aGUgd2Vic2l0ZSB0ZXN0cw=="
}
JSON
}
write_record release.json "" true
write_record unsigned.json "-unsigned" false
NEXT_DIST_DIR=.next-release-test WINDOWS_RELEASE_MANIFEST="$RECORD_DIR/release.json" \
  $NEXT build > /dev/null
NEXT_DIST_DIR=.next-release-test $NEXT start -p 3301 > /dev/null 2>&1 &
wait_for http://localhost:3301/
SITE_URL=http://localhost:3301 node tests/e2e/download.e2e.mjs

# 3. A half-configured release must fail the build (never ship a broken button).
if NEXT_DIST_DIR=.next-broken-test WINDOWS_INSTALLER_URL=https://downloads.buildbrief.test/BuildBrief-Setup.exe $NEXT build > /dev/null 2>&1; then
  echo "not ok - a release missing its checksum should fail the build" >&2
  exit 1
fi
echo "ok - a half-configured release fails the build instead of going live"

# 4. An unsigned test build marked available must also fail the build.
if NEXT_DIST_DIR=.next-broken-test WINDOWS_RELEASE_MANIFEST="$RECORD_DIR/unsigned.json" $NEXT build > /dev/null 2>&1; then
  echo "not ok - an unsigned installer marked available should fail the build" >&2
  exit 1
fi
echo "ok - an unsigned test build can't be published as a public download"
rm -rf .next-release-test .next-broken-test "$RECORD_DIR"
echo
echo "all website end-to-end checks passed"
