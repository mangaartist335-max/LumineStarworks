# Builds BuildBrief for Windows (x64) on Windows with the MSVC toolchain:
# the app, its licence notices and the branded setup wizard.
# See docs/WINDOWS_BUILD_GUIDE.md.
#
#   powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1
#
# Needs: Node 20+, Rust (stable, MSVC), Visual Studio Build Tools with the
# "Desktop development with C++" workload, NSIS 3.08+ (makensis on PATH).
# Optional environment variables: BUILDBRIEF_APP_URL, BUILDBRIEF_WEBSITE_URL,
# BUILDBRIEF_UPDATE_ENDPOINT, BUILDBRIEF_CHANNEL (baked into the app), and
# SIGN_CMD: a command that Authenticode-signs the file path added after it,
# for example "powershell -ExecutionPolicy Bypass -File scripts\sign-windows.ps1".
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

$Target = "x86_64-pc-windows-msvc"
$Version = (Get-Content package.json -Raw | ConvertFrom-Json).version
$VersionNumeric = ([regex]::Match($Version, '^\d+\.\d+\.\d+')).Value + ".0"
$Out = "release-out"
New-Item -ItemType Directory -Force $Out | Out-Null

foreach ($tool in "makensis", "cargo", "node", "npx") {
  if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { throw "Missing $tool. See docs/WINDOWS_BUILD_GUIDE.md." }
}

$CargoVersion = (Select-String -Path src-tauri\Cargo.toml -Pattern '^version = "(.*)"' | Select-Object -First 1).Matches.Groups[1].Value
if ($CargoVersion -ne $Version) { throw "package.json ($Version) and Cargo.toml ($CargoVersion) versions differ." }

Write-Host "> Building BuildBrief $Version for Windows"
npx tauri build --target $Target --no-bundle
if ($LASTEXITCODE -ne 0) { throw "tauri build failed" }

$Exe = "src-tauri\target\$Target\release\BuildBrief.exe"
if (-not (Test-Path $Exe)) { throw "The build didn't produce $Exe" }
# MSVC builds link Microsoft's WebView2 loader into the exe; no DLL to ship.
$Loader = "none"

Write-Host "> Collecting third-party licence notices"
node scripts\third-party-notices.mjs $Target "$Out\THIRD_PARTY_NOTICES.txt"
if ($LASTEXITCODE -ne 0) { throw "notices failed" }

$Defines = @()
if ($env:SIGN_CMD) {
  Write-Host "> Signing BuildBrief.exe"
  cmd /c "$env:SIGN_CMD `"$Exe`""
  if ($LASTEXITCODE -ne 0) { throw "signing BuildBrief.exe failed" }
  $Suffix = ""
  $Defines += "/DSIGN_CMD=$env:SIGN_CMD"
} else {
  Write-Host "> No SIGN_CMD: this is an unsigned test build"
  $Suffix = "-unsigned"
  $Defines += "/DUNSIGNED"
}

$AppUrl = if ($env:BUILDBRIEF_APP_URL) { $env:BUILDBRIEF_APP_URL.TrimEnd("/") } else { "https://buildbrief-beta.vercel.app" }
if ($env:BUILDBRIEF_WEBSITE_URL) { $Defines += "/DWEBSITE_URL=$($env:BUILDBRIEF_WEBSITE_URL.TrimEnd('/'))" }
$Installer = "$Out\BuildBrief-Setup-$Version-x64$Suffix.exe"

Write-Host "> Building the setup wizard"
Push-Location installer
try {
  makensis /V2 /INPUTCHARSET UTF8 `
    "/DVERSION=$Version" "/DVERSION_NUMERIC=$VersionNumeric" `
    "/DAPP_EXE=..\$Exe" "/DLOADER_DLL=$Loader" `
    "/DNOTICES=..\$Out\THIRD_PARTY_NOTICES.txt" "/DOUTFILE=..\$Installer" `
    "/DHELP_URL=$AppUrl/support" @Defines buildbrief.nsi
  if ($LASTEXITCODE -ne 0) { throw "makensis failed" }
} finally { Pop-Location }

$Hash = (Get-FileHash $Installer -Algorithm SHA256).Hash.ToLower()
$Size = (Get-Item $Installer).Length
Write-Host ""
Write-Host "Built $Installer"
Write-Host "  size    $Size bytes"
Write-Host "  sha256  $Hash"
if ($Suffix) { Write-Host "  NOTE    unsigned test build: not for public download" }
