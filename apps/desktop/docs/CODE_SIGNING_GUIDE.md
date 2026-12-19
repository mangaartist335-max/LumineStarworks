# Code signing (Windows Authenticode)

Signing proves to Windows that BuildBrief comes from Lumine StarWorks and hasn't been changed. Without it, Windows shows "Unknown publisher" and SmartScreen warnings.

- **Status:** everything is ready to sign, but **no signing credentials exist yet**. All Phase 2 builds are unsigned test builds (`…-unsigned.exe`), and the website refuses to publish them.
- **Two separate kinds of signing:**
  - **Authenticode** (this guide) is for Windows: the app, the setup wizard and the uninstaller.
  - **Update signing** ([UPDATE_SYSTEM.md](UPDATE_SYSTEM.md)) is BuildBrief's own key, checked by the app before installing an update.

  Both are needed. One can't stand in for the other.

## 1. Choose a signing method

| Option | What it is | Notes |
| --- | --- | --- |
| **Microsoft Artifact Signing** (recommended) | Microsoft's cloud signing service (previously "Trusted Signing"). Keys stay in Microsoft's hardware; you pay monthly. | It needs identity validation of the publisher. Availability for individual developers depends on country, so check the current eligibility in the Azure portal. |
| OV code-signing certificate from a public CA | A certificate (for example from DigiCert, Sectigo or SSL.com), delivered on a hardware token or through the CA's cloud HSM | `scripts/sign-windows.ps1` supports a certificate in the Windows store by thumbprint |

Whichever you choose, the publisher name on the certificate must be **your verified legal identity**. For BuildBrief that's whichever legal name is behind "Lumine StarWorks". If it differs, update `bundle.publisher` in `tauri.conf.json` and `PUBLISHER` in `installer/buildbrief.nsi` so Windows shows the same name everywhere.

**Never** use a self-signed certificate for public downloads. Never commit certificates, private keys, passwords or tokens, and never put them in the website or the app.

## 2. Set it up (Artifact Signing)

1. In the Azure portal, create an **Artifact Signing account**, then complete **identity validation** for the publisher.
2. Create a **certificate profile** (Public Trust).
3. Create an app registration (service principal), and give it the **Artifact Signing Certificate Profile Signer** role on the account.
4. In GitHub (Settings → Secrets and variables → Actions), add:
   - secrets: `AZURE_TENANT_ID`, `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`;
   - variables: `ARTIFACT_SIGNING_ENDPOINT` (your region's endpoint, for example `https://eus.codesigning.azure.net`), `ARTIFACT_SIGNING_ACCOUNT`, `ARTIFACT_SIGNING_PROFILE`.
5. Run the **Desktop (Windows)** workflow.

The workflow then:
1. Installs Microsoft's signing client from NuGet.
2. Runs `scripts/sign-windows.ps1` on `BuildBrief.exe`.
3. Has NSIS run the same script on the uninstaller (`!uninstfinalize`) and the setup wizard (`!finalize`).
4. Checks every file with `signtool verify /pa`.

Signing uses SHA-256 and an RFC 3161 timestamp (`http://timestamp.acs.microsoft.com`), so signatures stay valid after the certificate expires.

## 3. Set it up (a CA certificate on a Windows PC)

1. Install the certificate or token driver, then find the certificate's SHA-1 thumbprint (`certmgr.msc` → Personal).
2. Run:

```powershell
$env:SIGN_CERT_THUMBPRINT = "<thumbprint>"
$env:SIGN_TIMESTAMP_URL = "<your CA's RFC 3161 timestamp URL>"
$env:SIGN_CMD = "powershell -NoProfile -ExecutionPolicy Bypass -File $PWD\scripts\sign-windows.ps1"
powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1
```

## 4. Check a signed build

- **In File Explorer:** right-click the setup file → Properties → Digital Signatures. It shows your publisher and a timestamp.
- **From the command line:** `signtool verify /pa /v BuildBrief-Setup-<v>-x64.exe`, or on Linux `osslsigncode verify -in <file>`.
- `scripts/release.mjs` refuses to mark a release `codeSigned` unless that check passes.

## SmartScreen

- SmartScreen reputation builds up over time, even for properly signed apps. Early downloads of a new publisher may still show a warning.
- Don't try to get around SmartScreen or Defender. Signing every release with the same identity, and keeping download URLs stable, is what builds reputation.
