# Authenticode-signs one file with a trusted timestamp, then verifies it.
# Used as SIGN_CMD by scripts\build-windows.ps1 (it signs BuildBrief.exe, the
# setup wizard and its uninstaller). See docs/CODE_SIGNING_GUIDE.md.
#
#   powershell -ExecutionPolicy Bypass -File scripts\sign-windows.ps1 <file>
#
# Option A: Microsoft Artifact Signing (cloud signing service)
#   ARTIFACT_SIGNING_ENDPOINT   e.g. https://eus.codesigning.azure.net
#   ARTIFACT_SIGNING_ACCOUNT    your signing account name
#   ARTIFACT_SIGNING_PROFILE    your certificate profile name
#   ARTIFACT_SIGNING_DLIB       path to Azure.CodeSigning.Dlib.dll
#   plus Azure sign-in for the service, e.g. AZURE_TENANT_ID, AZURE_CLIENT_ID
#   and AZURE_CLIENT_SECRET (kept as CI secrets, never in the repository)
#
# Option B: a code-signing certificate from a public certificate authority,
# installed in the Windows certificate store (often on a hardware token)
#   SIGN_CERT_THUMBPRINT        the certificate's SHA-1 thumbprint
#   SIGN_TIMESTAMP_URL          your CA's RFC 3161 timestamp server
#
# Never use a self-signed certificate for public downloads.
param([Parameter(Mandatory = $true)][string]$File)
$ErrorActionPreference = "Stop"

function Find-SignTool {
  if ($env:SIGNTOOL) { return $env:SIGNTOOL }
  $found = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\x64\signtool.exe" -ErrorAction SilentlyContinue |
    Sort-Object FullName -Descending | Select-Object -First 1
  if (-not $found) { throw "signtool.exe not found. Install the Windows SDK or set SIGNTOOL." }
  return $found.FullName
}

$SignTool = Find-SignTool
$File = (Resolve-Path $File).Path

if ($env:ARTIFACT_SIGNING_ENDPOINT) {
  foreach ($name in "ARTIFACT_SIGNING_ACCOUNT", "ARTIFACT_SIGNING_PROFILE", "ARTIFACT_SIGNING_DLIB") {
    if (-not (Get-Item "env:$name" -ErrorAction SilentlyContinue)) { throw "$name is not set." }
  }
  $metadata = Join-Path ([IO.Path]::GetTempPath()) "buildbrief-signing-metadata.json"
  @{
    Endpoint = $env:ARTIFACT_SIGNING_ENDPOINT
    CodeSigningAccountName = $env:ARTIFACT_SIGNING_ACCOUNT
    CertificateProfileName = $env:ARTIFACT_SIGNING_PROFILE
  } | ConvertTo-Json | Set-Content -Encoding UTF8 $metadata
  & $SignTool sign /v /fd SHA256 /tr "http://timestamp.acs.microsoft.com" /td SHA256 `
    /dlib $env:ARTIFACT_SIGNING_DLIB /dmdf $metadata $File
} elseif ($env:SIGN_CERT_THUMBPRINT) {
  if (-not $env:SIGN_TIMESTAMP_URL) { throw "SIGN_TIMESTAMP_URL is not set." }
  & $SignTool sign /v /fd SHA256 /sha1 $env:SIGN_CERT_THUMBPRINT /tr $env:SIGN_TIMESTAMP_URL /td SHA256 $File
} else {
  throw "No signing method configured. See docs/CODE_SIGNING_GUIDE.md."
}
if ($LASTEXITCODE -ne 0) { throw "Signing $File failed." }

& $SignTool verify /pa /v $File | Out-Null
if ($LASTEXITCODE -ne 0) { throw "$File didn't pass signature verification after signing." }
Write-Host "Signed and verified $File"
