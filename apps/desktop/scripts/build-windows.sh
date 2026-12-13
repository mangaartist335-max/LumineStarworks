#!/usr/bin/env bash
# Builds BuildBrief for Windows (x64) on Linux: the app, its licence notices
# and the branded setup wizard. See docs/WINDOWS_BUILD_GUIDE.md.
#
#   npm run build:windows
#
# Needs: Node 20+, Rust with the x86_64-pc-windows-gnu target, MinGW-w64,
# NSIS 3.08+ (makensis). Optional environment:
#   BUILDBRIEF_APP_URL, BUILDBRIEF_WEBSITE_URL, BUILDBRIEF_UPDATE_ENDPOINT,
#   BUILDBRIEF_CHANNEL   baked into the app (see build.rs)
#   SIGN_CMD             command that Authenticode-signs a file; the file path
#                        is added as its last argument (for example a small
#                        osslsigncode wrapper). Without it the build is an
#                        unsigned test build and is named so.
set -euo pipefail

cd "$(dirname "$0")/.."
TARGET="x86_64-pc-windows-gnu"
VERSION="$(node -p "require('./package.json').version")"
VERSION_NUMERIC="$(echo "$VERSION" | sed -E 's/^([0-9]+\.[0-9]+\.[0-9]+).*/\1/').0"
OUT="release-out"
mkdir -p "$OUT"

for tool in makensis x86_64-w64-mingw32-gcc cargo node; do
  command -v "$tool" >/dev/null || { echo "Missing $tool. See docs/WINDOWS_BUILD_GUIDE.md." >&2; exit 1; }
done

echo "› Checking the version is the same everywhere"
CARGO_VERSION="$(grep -m1 '^version' src-tauri/Cargo.toml | sed -E 's/.*"(.*)".*/\1/')"
[ "$CARGO_VERSION" = "$VERSION" ] || { echo "package.json ($VERSION) and Cargo.toml ($CARGO_VERSION) versions differ." >&2; exit 1; }

echo "› Building BuildBrief $VERSION for Windows"
npx tauri build --target "$TARGET" --no-bundle

EXE="src-tauri/target/$TARGET/release/BuildBrief.exe"
LOADER="src-tauri/target/$TARGET/release/WebView2Loader.dll"
[ -f "$EXE" ] || { echo "The build didn't produce $EXE" >&2; exit 1; }
# MinGW builds load WebView2 through Microsoft's loader DLL; MSVC builds link it in.
# (Read the imports into a variable first: `grep -q` closing a pipe early
# would make the check fail under `set -o pipefail`.)
IMPORTS="$(x86_64-w64-mingw32-objdump -p "$EXE")"
if grep -qi 'DLL Name: WebView2Loader.dll' <<<"$IMPORTS"; then
  [ -f "$LOADER" ] || { echo "BuildBrief.exe needs WebView2Loader.dll but it wasn't found." >&2; exit 1; }
else
  LOADER="none"
fi

echo "› Collecting third-party licence notices"
node scripts/third-party-notices.mjs "$TARGET" "$OUT/THIRD_PARTY_NOTICES.txt"

if [ -n "${SIGN_CMD:-}" ]; then
  echo "› Signing BuildBrief.exe"
  # shellcheck disable=SC2086
  $SIGN_CMD "$EXE"
  SUFFIX=""
  SIGN_DEFINE=("-DSIGN_CMD=$SIGN_CMD")
else
  echo "› No SIGN_CMD: this is an unsigned test build"
  SUFFIX="-unsigned"
  SIGN_DEFINE=("-DUNSIGNED")
fi

INSTALLER="$OUT/BuildBrief-Setup-$VERSION-x64$SUFFIX.exe"
HELP_URL="${BUILDBRIEF_APP_URL:-https://buildbrief-beta.vercel.app}"
HELP_URL="${HELP_URL%/}/support"
WEBSITE_DEFINE=()
if [ -n "${BUILDBRIEF_WEBSITE_URL:-}" ]; then
  WEBSITE_DEFINE=("-DWEBSITE_URL=${BUILDBRIEF_WEBSITE_URL%/}")
fi

echo "› Building the setup wizard"
(
  cd installer
  makensis -V2 -INPUTCHARSET UTF8 \
    "-DVERSION=$VERSION" \
    "-DVERSION_NUMERIC=$VERSION_NUMERIC" \
    "-DAPP_EXE=../$EXE" \
    "-DLOADER_DLL=$([ "$LOADER" = none ] && echo none || echo "../$LOADER")" \
    "-DNOTICES=../$OUT/THIRD_PARTY_NOTICES.txt" \
    "-DOUTFILE=../$INSTALLER" \
    "-DHELP_URL=$HELP_URL" \
    "${WEBSITE_DEFINE[@]}" \
    "${SIGN_DEFINE[@]}" \
    buildbrief.nsi
)

SIZE="$(stat -c %s "$INSTALLER")"
SHA="$(sha256sum "$INSTALLER" | cut -d' ' -f1)"
echo
echo "Built $INSTALLER"
echo "  size    $SIZE bytes"
echo "  sha256  $SHA"
[ -z "$SUFFIX" ] || echo "  NOTE    unsigned test build: not for public download"
