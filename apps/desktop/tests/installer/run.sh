#!/usr/bin/env bash
# Installer smoke tests under Wine (Linux). They check what the setup wizard
# does to the system, not how it looks:
#   - silent install: files, shortcuts, Installed Apps entry, saved choices
#   - in-app update (/P /UPDATE): keeps the person's shortcut choices
#   - the installed BuildBrief.exe starts and explains a missing WebView2
#   - silent uninstall: removes BuildBrief, keeps settings unless asked
#
#   bash tests/installer/run.sh release-out/BuildBrief-Setup-<version>-x64[-unsigned].exe
#
# Needs wine (64-bit) and Xvfb. Real Windows testing is still required before
# a release; see docs/DESKTOP_TEST_REPORT.md.
set -euo pipefail

SETUP="$(realpath "${1:?Pass the setup .exe to test}")"
PREFIX="$(mktemp -d)/wine"
DISPLAY_NUM=":97"
APPID="com.luminestarworks.buildbrief"
FAILURES=0

# Wine is sensitive to unusual environment variables, so run it clean.
w() { env -i HOME="$HOME" PATH=/usr/bin:/bin DISPLAY="$DISPLAY_NUM" WINEPREFIX="$PREFIX" WINEDEBUG=-all LANG=C.UTF-8 "$@"; }
ok() { echo "ok - $1"; }
fail() { echo "not ok - $1"; FAILURES=$((FAILURES + 1)); }
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; }
reg_value() { w wine reg query "$1" /v "$2" 2>/dev/null | tr -d '\r' | awk -v n="$2" '$1 == n { $1=""; $2=""; sub(/^ +/, ""); print }'; }

Xvfb "$DISPLAY_NUM" -screen 0 1280x800x24 >/dev/null 2>&1 &
XVFB=$!
cleanup() { w wineserver -k >/dev/null 2>&1 || true; kill "$XVFB" 2>/dev/null || true; rm -rf "$(dirname "$PREFIX")"; }
trap cleanup EXIT
sleep 1
w wineboot --init >/dev/null 2>&1 || true

USERDIR="$PREFIX/drive_c/users/$(whoami)"
INSTALL="$USERDIR/AppData/Local/Programs/BuildBrief"
START_LNK="$USERDIR/AppData/Roaming/Microsoft/Windows/Start Menu/Programs/BuildBrief.lnk"
DESKTOP_LNK="$USERDIR/Desktop/BuildBrief.lnk"
UNINSTALL_KEY="HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\$APPID"
SETTINGS_KEY="HKCU\\Software\\Lumine StarWorks\\BuildBrief"
cp "$SETUP" "$PREFIX/drive_c/setup.exe"

echo "# Silent install"
w wine 'C:\setup.exe' /S
check "setup exits cleanly" "true"
for f in BuildBrief.exe uninstall.exe THIRD_PARTY_NOTICES.txt LICENSE.txt; do
  check "installs $f" "[ -f \"$INSTALL/$f\" ]"
done
IMPORTS="$(x86_64-w64-mingw32-objdump -p "$INSTALL/BuildBrief.exe" 2>/dev/null || true)"
if grep -qi 'DLL Name: WebView2Loader.dll' <<<"$IMPORTS"; then
  check "installs WebView2Loader.dll (needed by this build)" "[ -f \"$INSTALL/WebView2Loader.dll\" ]"
fi
check "Start menu shortcut" "[ -f \"$START_LNK\" ]"
check "desktop shortcut" "[ -f \"$DESKTOP_LNK\" ]"
check "Installed Apps name" "[ \"\$(reg_value '$UNINSTALL_KEY' DisplayName)\" = BuildBrief ]"
check "Installed Apps publisher" "[ \"\$(reg_value '$UNINSTALL_KEY' Publisher)\" = 'Lumine StarWorks' ]"
VERSION="$(reg_value "$UNINSTALL_KEY" DisplayVersion)"
check "Installed Apps version is set ($VERSION)" "[ -n \"$VERSION\" ]"
check "uninstall command registered" "reg_value '$UNINSTALL_KEY' UninstallString | grep -q 'uninstall.exe'"
check "quiet uninstall command registered" "reg_value '$UNINSTALL_KEY' QuietUninstallString | grep -q '/S'"
check "no administrator rights used (nothing written for all users)" "[ -z \"\$(reg_value 'HKLM\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\$APPID' DisplayName)\" ]"

echo "# In-app update keeps the person's choices"
w wine reg add "$SETTINGS_KEY" /v DesktopShortcut /t REG_DWORD /d 0 /f >/dev/null
rm -f "$DESKTOP_LNK"
# Stand-in for an older version, so we can see the update replace it.
echo "older build" > "$INSTALL/BuildBrief.exe"
w wine 'C:\setup.exe' /P /UPDATE
check "update replaces BuildBrief.exe" "[ \"\$(stat -c %s \"$INSTALL/BuildBrief.exe\")\" -gt 1000000 ]"
check "update keeps the Start menu shortcut" "[ -f \"$START_LNK\" ]"
check "update doesn't bring back a removed desktop shortcut" "[ ! -f \"$DESKTOP_LNK\" ]"

echo "# The app starts"
w wine "$(w winepath -w "$INSTALL/BuildBrief.exe" 2>/dev/null)" >/dev/null 2>&1 &
sleep 8
TITLE="$(DISPLAY=$DISPLAY_NUM xdotool search --name 'BuildBrief' getwindowname %@ 2>/dev/null | head -1 || true)"
# Wine has no WebView2 Runtime, so BuildBrief should explain that rather than crash.
check "BuildBrief.exe starts and shows its WebView2 message" "[ \"$TITLE\" = BuildBrief ]"
w wineserver -k >/dev/null 2>&1 || true
sleep 1

echo "# Silent uninstall"
mkdir -p "$USERDIR/AppData/Roaming/$APPID"
echo '{}' > "$USERDIR/AppData/Roaming/$APPID/settings.json"
w wine "$(w winepath -w "$INSTALL/uninstall.exe")" /S
sleep 4
check "removes the install folder" "[ ! -e \"$INSTALL\" ]"
check "removes the Start menu shortcut" "[ ! -f \"$START_LNK\" ]"
check "removes the Installed Apps entry" "[ -z \"\$(reg_value '$UNINSTALL_KEY' DisplayName)\" ]"
check "keeps the person's settings by default" "[ -f \"$USERDIR/AppData/Roaming/$APPID/settings.json\" ]"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all installer checks passed"
else
  echo "$FAILURES installer check(s) failed"
  exit 1
fi
