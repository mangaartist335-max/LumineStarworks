# BuildBrief for Windows

The BuildBrief desktop app by Lumine StarWorks: a Tauri 2 app with its own branded setup wizard, signed updates and a release pipeline shared with the official website.

![BuildBrief starting up](docs/images/app-startup.png)

```bash
npm install
npm run dev:app          # run the app (bundled pages hot-reload; the workspace is the live app)
npm run build:windows    # Linux: BuildBrief.exe + setup wizard in release-out/
# Windows: powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1
```

| Doc | What's in it |
| --- | --- |
| [DESKTOP_ARCHITECTURE.md](docs/DESKTOP_ARCHITECTURE.md) | How it works, and why Tauri with the hosted workspace |
| [WINDOWS_BUILD_GUIDE.md](docs/WINDOWS_BUILD_GUIDE.md) | Prerequisites and exact build and test commands |
| [INSTALLER_DESIGN.md](docs/INSTALLER_DESIGN.md) | The seven wizard screens, what setup changes, uninstalling |
| [RELEASE_PIPELINE.md](docs/RELEASE_PIPELINE.md) | From build to the website's download page |
| [CODE_SIGNING_GUIDE.md](docs/CODE_SIGNING_GUIDE.md) | Authenticode signing (Microsoft Artifact Signing or a CA certificate) |
| [UPDATE_SYSTEM.md](docs/UPDATE_SYSTEM.md) | Signed in-app updates |
| [SECURITY.md](docs/SECURITY.md) | Trust boundaries, permissions and safeguards |
| [DESKTOP_TEST_REPORT.md](docs/DESKTOP_TEST_REPORT.md) | What was tested, results, and what still needs a Windows PC |
| [PHASE_2_HANDOFF.md](docs/PHASE_2_HANDOFF.md) | Status, owner actions and next steps |
