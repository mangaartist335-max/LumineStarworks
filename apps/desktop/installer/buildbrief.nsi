; ─────────────────────────────────────────────────────────────────────────────
; BuildBrief for Windows: setup wizard (NSIS 3.08 or newer)
;
; Built by scripts/build-windows.sh (Linux) or scripts/build-windows.ps1
; (Windows). Don't run makensis by hand unless you pass every define below.
;
; Required: /DVERSION=1.2.3 /DVERSION_NUMERIC=1.2.3.0 /DAPP_EXE=<path>
;           /DLOADER_DLL=<path to WebView2Loader.dll, or "none">
;           /DNOTICES=<path> /DOUTFILE=<path> /DHELP_URL=<https url>
; Optional: /DWEBSITE_URL=<https url>  /DSIGN_CMD=<command that signs "%1">
;           /DUNSIGNED (marks an unsigned test build on the Ready page)
;
; Screens: Welcome · Terms · Location · Shortcuts · Ready · Installing · Done
; Flags from the in-app updater: /P (passive: progress only), /UPDATE,
; /R (reopen BuildBrief afterwards). /S is NSIS's usual silent mode.
; ─────────────────────────────────────────────────────────────────────────────

Unicode true
ManifestDPIAware true
ManifestDPIAwareness "PerMonitorV2,System"
ManifestSupportedOS all
RequestExecutionLevel user
SetCompressor /SOLID lzma
SetCompressorDictSize 32

!define PRODUCT "BuildBrief"
!define PUBLISHER "Lumine StarWorks"
!define IDENTIFIER "com.luminestarworks.buildbrief"
!define EXE_NAME "BuildBrief.exe"
!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\${IDENTIFIER}"
!define SETTINGS_KEY "Software\Lumine StarWorks\BuildBrief"
!define RUN_KEY "Software\Microsoft\Windows\CurrentVersion\Run"
!define WEBVIEW2_GUID "{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"
; Microsoft's Evergreen Bootstrapper for the WebView2 Runtime.
!define WEBVIEW2_BOOTSTRAPPER "https://go.microsoft.com/fwlink/p/?LinkId=2124703"

!macro REQUIRE NAME
  !ifndef ${NAME}
    !error "Missing /D${NAME}. Build with scripts/build-windows.sh or scripts/build-windows.ps1."
  !endif
!macroend
!insertmacro REQUIRE VERSION
!insertmacro REQUIRE VERSION_NUMERIC
!insertmacro REQUIRE APP_EXE
!insertmacro REQUIRE LOADER_DLL
!insertmacro REQUIRE NOTICES
!insertmacro REQUIRE OUTFILE
!insertmacro REQUIRE HELP_URL
!ifdef WEBSITE_URL
  !define ABOUT_URL "${WEBSITE_URL}"
  !define FINISH_LINK_TEXT "Visit the BuildBrief website"
!else
  !define ABOUT_URL "${HELP_URL}"
  !define FINISH_LINK_TEXT "Get help with BuildBrief"
!endif

; Signs the installer and the uninstaller (Authenticode) when a signing
; command is configured. The build fails if signing fails.
!ifdef SIGN_CMD
  !finalize '${SIGN_CMD} "%1"' = 0
  !uninstfinalize '${SIGN_CMD} "%1"' = 0
!endif

Name "${PRODUCT}"
Caption "${PRODUCT} Setup"
UninstallCaption "Uninstall ${PRODUCT}"
OutFile "${OUTFILE}"
InstallDir "$LOCALAPPDATA\Programs\${PRODUCT}"
InstallDirRegKey HKCU "${SETTINGS_KEY}" "InstallDir"
BrandingText "${PRODUCT} ${VERSION}  ·  ${PUBLISHER}"
ShowInstDetails show
ShowUninstDetails show

VIProductVersion "${VERSION_NUMERIC}"
VIFileVersion "${VERSION_NUMERIC}"
VIAddVersionKey "ProductName" "${PRODUCT}"
VIAddVersionKey "CompanyName" "${PUBLISHER}"
VIAddVersionKey "FileDescription" "${PRODUCT} Setup"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "© 2026 ${PUBLISHER}"

!include "MUI2.nsh"
!include "nsDialogs.nsh"
!include "LogicLib.nsh"
!include "FileFunc.nsh"
!include "WinVer.nsh"
!include "x64.nsh"
!include "WinMessages.nsh"

Var Passive
Var IsUpdate
Var Relaunch
Var StartMenuShortcut
Var DesktopShortcut
Var LaunchAfter
Var Aborted
Var HighContrast
Var CheckStartMenu
Var CheckDesktop
Var CheckLaunch
Var RemoveData
Var CheckRemoveData

; ── Look ────────────────────────────────────────────────────────────────────
!define MUI_ICON "..\src-tauri\icons\icon.ico"
!define MUI_UNICON "..\src-tauri\icons\icon.ico"
; Deep navy header and welcome/finish pages with white text; the page bodies
; keep Windows' own colours so text stays readable and high-contrast themes
; work.
!define MUI_BGCOLOR "101321"
!define MUI_TEXTCOLOR "FFFFFF"
!define MUI_HEADERIMAGE
!define MUI_HEADERIMAGE_RIGHT
!define MUI_HEADERIMAGE_BITMAP "assets\header.bmp"
!define MUI_HEADERIMAGE_UNBITMAP "assets\header.bmp"
!define MUI_WELCOMEFINISHPAGE_BITMAP "assets\welcome.bmp"
!define MUI_UNWELCOMEFINISHPAGE_BITMAP "assets\welcome.bmp"
!define MUI_ABORTWARNING
!define MUI_ABORTWARNING_TEXT "Stop installing BuildBrief? Nothing will be changed on your PC."
!define MUI_CUSTOMFUNCTION_GUIINIT BBGuiInit
!define MUI_CUSTOMFUNCTION_UNGUIINIT un.BBGuiInit
!define MUI_FINISHPAGE_NOREBOOTSUPPORT

; ── 1. Welcome ──────────────────────────────────────────────────────────────
!define MUI_PAGE_CUSTOMFUNCTION_PRE SkipIfPassive
!define MUI_PAGE_CUSTOMFUNCTION_SHOW WelcomeFinishShow
!define MUI_WELCOMEPAGE_TITLE "Welcome to BuildBrief"
!define MUI_WELCOMEPAGE_TEXT "Your ideas. Your creations. Your workspace.$\r$\n$\r$\nThis will install BuildBrief ${VERSION} on your computer. BuildBrief turns your ideas into clear blueprints and working apps you can play, share and download.$\r$\n$\r$\nSelect Next to continue."
!insertmacro MUI_PAGE_WELCOME

; ── 2. Terms ────────────────────────────────────────────────────────────────
!define MUI_PAGE_CUSTOMFUNCTION_PRE SkipIfPassiveOrUpdate
!define MUI_PAGE_HEADER_TEXT "Terms of Service"
!define MUI_PAGE_HEADER_SUBTEXT "Please read the BuildBrief terms before you install."
!define MUI_LICENSEPAGE_TEXT_TOP "Scroll down to read all of the terms."
!define MUI_LICENSEPAGE_TEXT_BOTTOM "To install BuildBrief, tick the box to accept the terms."
!define MUI_LICENSEPAGE_CHECKBOX
!define MUI_LICENSEPAGE_CHECKBOX_TEXT "I accept the BuildBrief Terms of Service"
!insertmacro MUI_PAGE_LICENSE "license.txt"

; ── 3. Location ─────────────────────────────────────────────────────────────
!define MUI_PAGE_CUSTOMFUNCTION_PRE SkipIfPassiveOrUpdate
!define MUI_PAGE_CUSTOMFUNCTION_LEAVE CheckInstallFolder
!define MUI_PAGE_HEADER_TEXT "Choose where to install"
!define MUI_PAGE_HEADER_SUBTEXT "Installs just for you. No administrator rights needed."
!define MUI_DIRECTORYPAGE_TEXT_TOP "BuildBrief will be installed in this folder. To use a different one, select Browse. The space needed and the space free on that drive are shown below."
!define MUI_DIRECTORYPAGE_TEXT_DESTINATION "Install folder"
!insertmacro MUI_PAGE_DIRECTORY

; ── 4. Shortcuts and 5. Ready ───────────────────────────────────────────────
Page custom PrefsPageCreate PrefsPageLeave
Page custom ReadyPageCreate

; ── 6. Installing ───────────────────────────────────────────────────────────
!define MUI_PAGE_HEADER_TEXT "Installing BuildBrief"
!define MUI_PAGE_HEADER_SUBTEXT "This usually takes less than a minute."
!define MUI_INSTFILESPAGE_FINISHHEADER_TEXT "Installation complete"
!define MUI_INSTFILESPAGE_FINISHHEADER_SUBTEXT "BuildBrief was installed."
!define MUI_INSTFILESPAGE_ABORTHEADER_TEXT "Installation didn't finish"
!define MUI_INSTFILESPAGE_ABORTHEADER_SUBTEXT "BuildBrief wasn't fully installed. You can run setup again at any time."
!define MUI_PAGE_CUSTOMFUNCTION_LEAVE InstFilesLeave
!insertmacro MUI_PAGE_INSTFILES

; ── 7. Done ─────────────────────────────────────────────────────────────────
!define MUI_PAGE_CUSTOMFUNCTION_PRE FinishPre
!define MUI_PAGE_CUSTOMFUNCTION_SHOW FinishShow
!define MUI_FINISHPAGE_TITLE "BuildBrief is ready."
!define MUI_FINISHPAGE_TEXT "BuildBrief ${VERSION} is installed. You can open it any time from the Start menu.$\r$\n$\r$\nSign in or create a free account, then describe your first idea."
!define MUI_FINISHPAGE_RUN
!define MUI_FINISHPAGE_RUN_TEXT "Launch BuildBrief"
!define MUI_FINISHPAGE_RUN_FUNCTION LaunchApp
!define MUI_FINISHPAGE_LINK "${FINISH_LINK_TEXT}"
!define MUI_FINISHPAGE_LINK_LOCATION "${ABOUT_URL}"
!define MUI_FINISHPAGE_LINK_COLOR "A99AF8"
!insertmacro MUI_PAGE_FINISH

; ── Uninstaller pages ───────────────────────────────────────────────────────
UninstPage custom un.OptionsPageCreate un.OptionsPageLeave
!define MUI_PAGE_HEADER_TEXT "Uninstall BuildBrief"
!define MUI_PAGE_HEADER_SUBTEXT "Removing BuildBrief from this PC."
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"

; ── Helpers ─────────────────────────────────────────────────────────────────

; Windows high-contrast themes: use the theme's colours instead of ours.
!macro DETECT_HIGH_CONTRAST
  StrCpy $HighContrast 0
  System::Call '*(i 12, i 0, p 0) p .r1'
  System::Call 'user32::SystemParametersInfoW(i 0x42, i 12, p r1, i 0)'
  System::Call '*$1(i, i .r2, p)'
  System::Free $1
  IntOp $2 $2 & 1
  ${If} $2 = 1
    StrCpy $HighContrast 1
  ${EndIf}
!macroend

!macro USE_SYSTEM_COLOURS_FOR_HEADER
  ${If} $HighContrast = 1
    GetDlgItem $0 $HWNDPARENT 1034
    SetCtlColors $0 SYSCLR:WindowText SYSCLR:Window
    GetDlgItem $0 $HWNDPARENT 1037
    SetCtlColors $0 SYSCLR:WindowText SYSCLR:Window
    GetDlgItem $0 $HWNDPARENT 1038
    SetCtlColors $0 SYSCLR:WindowText SYSCLR:Window
  ${EndIf}
!macroend

Function BBGuiInit
  !insertmacro DETECT_HIGH_CONTRAST
  !insertmacro USE_SYSTEM_COLOURS_FOR_HEADER
FunctionEnd

Function un.BBGuiInit
  !insertmacro DETECT_HIGH_CONTRAST
  !insertmacro USE_SYSTEM_COLOURS_FOR_HEADER
FunctionEnd

Function WelcomeFinishShow
  ${If} $HighContrast = 1
    SetCtlColors $mui.WelcomePage SYSCLR:WindowText SYSCLR:Window
    SetCtlColors $mui.WelcomePage.Title SYSCLR:WindowText SYSCLR:Window
    SetCtlColors $mui.WelcomePage.Text SYSCLR:WindowText SYSCLR:Window
  ${EndIf}
FunctionEnd

; True when an earlier choice was saved in the registry.
!macro READ_SAVED_CHOICE NAME VAR
  ClearErrors
  ReadRegDWORD $0 HKCU "${SETTINGS_KEY}" "${NAME}"
  ${IfNot} ${Errors}
    StrCpy ${VAR} $0
  ${EndIf}
!macroend

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_OK|MB_ICONSTOP "BuildBrief needs 64-bit Windows 10 or Windows 11." /SD IDOK
    Abort
  ${EndIf}
  ${IfNot} ${AtLeastWin10}
    MessageBox MB_OK|MB_ICONSTOP "BuildBrief needs Windows 10 or Windows 11." /SD IDOK
    Abort
  ${EndIf}

  StrCpy $Passive 0
  StrCpy $IsUpdate 0
  StrCpy $Relaunch 0
  StrCpy $Aborted 0
  ${GetParameters} $R0
  ClearErrors
  ${GetOptions} $R0 "/P" $R1
  ${IfNot} ${Errors}
    StrCpy $Passive 1
  ${EndIf}
  ClearErrors
  ${GetOptions} $R0 "/UPDATE" $R1
  ${IfNot} ${Errors}
    StrCpy $IsUpdate 1
  ${EndIf}
  ClearErrors
  ${GetOptions} $R0 "/R" $R1
  ${IfNot} ${Errors}
    StrCpy $Relaunch 1
  ${EndIf}

  ; Defaults, or the person's choices from the last install.
  StrCpy $StartMenuShortcut 1
  StrCpy $DesktopShortcut 1
  StrCpy $LaunchAfter 1
  !insertmacro READ_SAVED_CHOICE "StartMenuShortcut" $StartMenuShortcut
  !insertmacro READ_SAVED_CHOICE "DesktopShortcut" $DesktopShortcut
  ${If} ${Silent}
  ${OrIf} $Passive = 1
    StrCpy $LaunchAfter 0
  ${EndIf}
FunctionEnd

Function SkipIfPassive
  ${If} $Passive = 1
    Abort
  ${EndIf}
FunctionEnd

Function SkipIfPassiveOrUpdate
  ${If} $Passive = 1
  ${OrIf} $IsUpdate = 1
    Abort
  ${EndIf}
FunctionEnd

; A per-user install can't write to protected folders such as Program Files.
Function CheckInstallFolder
  ClearErrors
  CreateDirectory "$INSTDIR"
  FileOpen $0 "$INSTDIR\.buildbrief-write-test" w
  ${If} ${Errors}
    MessageBox MB_OK|MB_ICONEXCLAMATION "BuildBrief can't be installed in that folder without administrator rights.$\r$\n$\r$\nPlease choose a folder in your own user profile, such as the one suggested." /SD IDOK
    Abort
  ${EndIf}
  FileClose $0
  Delete "$INSTDIR\.buildbrief-write-test"
FunctionEnd

; ── 4. Shortcuts ────────────────────────────────────────────────────────────
Function PrefsPageCreate
  Call SkipIfPassiveOrUpdate
  !insertmacro MUI_HEADER_TEXT "Choose your shortcuts" "Pick how you'd like to open BuildBrief."
  nsDialogs::Create 1018
  Pop $0
  ${If} $0 == error
    Abort
  ${EndIf}
  ${NSD_CreateLabel} 0 0 100% 20u "BuildBrief can add shortcuts so it's always easy to find."
  Pop $0
  ${NSD_CreateCheckbox} 0 28u 100% 12u "Add BuildBrief to the &Start menu"
  Pop $CheckStartMenu
  ${NSD_SetState} $CheckStartMenu $StartMenuShortcut
  ${NSD_CreateCheckbox} 0 46u 100% 12u "Create a &desktop shortcut"
  Pop $CheckDesktop
  ${NSD_SetState} $CheckDesktop $DesktopShortcut
  ${NSD_CreateCheckbox} 0 64u 100% 12u "&Launch BuildBrief when setup finishes"
  Pop $CheckLaunch
  ${NSD_SetState} $CheckLaunch $LaunchAfter
  ${NSD_CreateLabel} 0 92u 100% 24u "You can turn on “Open BuildBrief when you sign in to Windows” later in BuildBrief's Settings."
  Pop $0
  nsDialogs::Show
FunctionEnd

Function PrefsPageLeave
  ${NSD_GetState} $CheckStartMenu $StartMenuShortcut
  ${NSD_GetState} $CheckDesktop $DesktopShortcut
  ${NSD_GetState} $CheckLaunch $LaunchAfter
FunctionEnd

; ── 5. Ready ────────────────────────────────────────────────────────────────
Function ReadyPageCreate
  Call SkipIfPassiveOrUpdate
  !insertmacro MUI_HEADER_TEXT "Ready to install" "Check your choices, then select Install."
  nsDialogs::Create 1018
  Pop $0
  ${If} $0 == error
    Abort
  ${EndIf}

  ${If} $StartMenuShortcut = 1
  ${AndIf} $DesktopShortcut = 1
    StrCpy $R1 "Start menu and desktop"
  ${ElseIf} $StartMenuShortcut = 1
    StrCpy $R1 "Start menu"
  ${ElseIf} $DesktopShortcut = 1
    StrCpy $R1 "Desktop"
  ${Else}
    StrCpy $R1 "None"
  ${EndIf}
  ${If} $LaunchAfter = 1
    StrCpy $R2 "Yes"
  ${Else}
    StrCpy $R2 "No"
  ${EndIf}

  ; Real sizes: what this installer will write, and what the drive has free.
  SectionGetSize 0 $R3
  IntOp $R3 $R3 / 1024
  ${If} $R3 < 1
    StrCpy $R3 1
  ${EndIf}
  ${GetRoot} "$INSTDIR" $R4
  ${DriveSpace} "$R4\" "/D=F /S=M" $R5
  ${If} $R5 >= 1024
    IntOp $R6 $R5 / 1024
    IntOp $R7 $R5 % 1024
    IntOp $R7 $R7 * 10
    IntOp $R7 $R7 / 1024
    StrCpy $R5 "$R6.$R7 GB"
  ${Else}
    StrCpy $R5 "$R5 MB"
  ${EndIf}

  ${NSD_CreateLabel} 0 0 30% 12u "Version"
  Pop $0
  ${NSD_CreateLabel} 32% 0 68% 12u "BuildBrief ${VERSION}"
  Pop $0
  ${NSD_CreateLabel} 0 16u 30% 12u "Install folder"
  Pop $0
  ${NSD_CreateLabel} 32% 16u 68% 20u "$INSTDIR"
  Pop $0
  ${NSD_CreateLabel} 0 40u 30% 12u "Installs for"
  Pop $0
  ${NSD_CreateLabel} 32% 40u 68% 12u "Just you (no administrator rights needed)"
  Pop $0
  ${NSD_CreateLabel} 0 56u 30% 12u "Shortcuts"
  Pop $0
  ${NSD_CreateLabel} 32% 56u 68% 12u "$R1"
  Pop $0
  ${NSD_CreateLabel} 0 72u 30% 12u "Open when done"
  Pop $0
  ${NSD_CreateLabel} 32% 72u 68% 12u "$R2"
  Pop $0
  ${NSD_CreateLabel} 0 88u 30% 12u "Space needed"
  Pop $0
  ${NSD_CreateLabel} 32% 88u 68% 12u "About $R3 MB  ($R5 free on $R4)"
  Pop $0
  ${NSD_CreateLabel} 0 108u 100% 20u "BuildBrief also needs the Microsoft Edge WebView2 Runtime. Windows 11 already has it; if it's missing, setup installs it from Microsoft."
  Pop $0
!ifdef UNSIGNED
  ${NSD_CreateLabel} 0 132u 100% 12u "This is an unsigned test build of BuildBrief."
  Pop $0
!endif

  GetDlgItem $0 $HWNDPARENT 1
  SendMessage $0 ${WM_SETTEXT} 0 "STR:&Install"
  nsDialogs::Show
FunctionEnd

; ── Installing ──────────────────────────────────────────────────────────────

; Waits for a running BuildBrief to close (the updater closes it just before
; starting setup), then asks the person if it's still open.
!macro CLOSE_RUNNING_APP UN
Function ${UN}CloseRunningApp
  StrCpy $R0 0
  ${DoWhile} ${FileExists} "$INSTDIR\${EXE_NAME}"
    ClearErrors
    Delete "$INSTDIR\${EXE_NAME}"
    ${IfNot} ${Errors}
      ${ExitDo}
    ${EndIf}
    IntOp $R0 $R0 + 1
    ${If} $R0 < 20
      Sleep 500
    ${Else}
      MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "BuildBrief is still open.$\r$\n$\r$\nPlease close it, then select Retry." /SD IDCANCEL IDRETRY +2
      Abort "BuildBrief is still open, so it wasn't changed."
      StrCpy $R0 0
    ${EndIf}
  ${Loop}
FunctionEnd
!macroend
!insertmacro CLOSE_RUNNING_APP ""
!insertmacro CLOSE_RUNNING_APP "un."

; Microsoft's documented check for an installed WebView2 Runtime.
Function WebView2Installed
  StrCpy $0 ""
  SetRegView 64
  ReadRegStr $0 HKLM "SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\${WEBVIEW2_GUID}" "pv"
  SetRegView 32
  ${If} $0 == ""
  ${OrIf} $0 == "0.0.0.0"
    ReadRegStr $0 HKLM "SOFTWARE\Microsoft\EdgeUpdate\Clients\${WEBVIEW2_GUID}" "pv"
  ${EndIf}
  ${If} $0 == ""
  ${OrIf} $0 == "0.0.0.0"
    ReadRegStr $0 HKCU "Software\Microsoft\EdgeUpdate\Clients\${WEBVIEW2_GUID}" "pv"
  ${EndIf}
  ${If} $0 == "0.0.0.0"
    StrCpy $0 ""
  ${EndIf}
FunctionEnd

Function EnsureWebView2
  Call WebView2Installed
  ${If} $0 != ""
    DetailPrint "Microsoft Edge WebView2 Runtime $0 is installed."
    Return
  ${EndIf}

  DetailPrint "Downloading the Microsoft Edge WebView2 Runtime installer from Microsoft…"
  StrCpy $1 "$PLUGINSDIR\MicrosoftEdgeWebview2Setup.exe"
  ; Download over HTTPS, then only run it if it carries Microsoft's valid signature.
  nsExec::ExecToLog `powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$$ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; try { Invoke-WebRequest -UseBasicParsing -Uri '${WEBVIEW2_BOOTSTRAPPER}' -OutFile '$1' } catch { exit 1 }; $$s=Get-AuthenticodeSignature -FilePath '$1'; if ($$s.Status -ne 'Valid' -or $$s.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { Remove-Item -Force '$1'; exit 2 }; exit 0"`
  Pop $0
  ${If} $0 != 0
    DetailPrint "Couldn't download the WebView2 Runtime installer (code $0)."
    ; Updates (/P) never stop to ask; the app explains it when it opens.
    StrCmp $Passive 1 +2
    MessageBox MB_OK|MB_ICONINFORMATION "BuildBrief is installed, but it also needs the Microsoft Edge WebView2 Runtime and setup couldn't download it.$\r$\n$\r$\nWhen you're online, open BuildBrief and it will show you where to get it from Microsoft." /SD IDOK
    Return
  ${EndIf}

  DetailPrint "Installing the Microsoft Edge WebView2 Runtime…"
  ExecWait '"$1" /silent /install' $0
  Delete "$1"
  Call WebView2Installed
  ${If} $0 != ""
    DetailPrint "Microsoft Edge WebView2 Runtime $0 is installed."
  ${Else}
    DetailPrint "The WebView2 Runtime didn't install. BuildBrief will explain how to get it when it opens."
    StrCmp $Passive 1 +2
    MessageBox MB_OK|MB_ICONINFORMATION "BuildBrief is installed, but the Microsoft Edge WebView2 Runtime it needs didn't install.$\r$\n$\r$\nWhen you open BuildBrief, it will show you where to get it from Microsoft." /SD IDOK
  ${EndIf}
FunctionEnd

Section "BuildBrief" SecMain
  SectionIn RO
  InitPluginsDir
  SetOutPath "$INSTDIR"

  DetailPrint "Checking that BuildBrief isn't running…"
  Call CloseRunningApp

  DetailPrint "Installing BuildBrief ${VERSION}…"
  File "/oname=${EXE_NAME}" "${APP_EXE}"
  !if "${LOADER_DLL}" != "none"
    File "/oname=WebView2Loader.dll" "${LOADER_DLL}"
  !endif
  File "/oname=THIRD_PARTY_NOTICES.txt" "${NOTICES}"
  File "/oname=LICENSE.txt" "license.txt"

  Call EnsureWebView2

  DetailPrint "Creating shortcuts…"
  ${If} $StartMenuShortcut = 1
    CreateShortcut "$SMPROGRAMS\${PRODUCT}.lnk" "$INSTDIR\${EXE_NAME}" "" "$INSTDIR\${EXE_NAME}" 0 SW_SHOWNORMAL "" "Turn your idea into a working app"
  ${Else}
    Delete "$SMPROGRAMS\${PRODUCT}.lnk"
  ${EndIf}
  ${If} $DesktopShortcut = 1
    CreateShortcut "$DESKTOP\${PRODUCT}.lnk" "$INSTDIR\${EXE_NAME}" "" "$INSTDIR\${EXE_NAME}" 0 SW_SHOWNORMAL "" "Turn your idea into a working app"
  ${Else}
    Delete "$DESKTOP\${PRODUCT}.lnk"
  ${EndIf}

  DetailPrint "Registering BuildBrief with Windows…"
  WriteUninstaller "$INSTDIR\uninstall.exe"
  WriteRegStr HKCU "${SETTINGS_KEY}" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "${SETTINGS_KEY}" "Version" "${VERSION}"
  WriteRegDWORD HKCU "${SETTINGS_KEY}" "StartMenuShortcut" $StartMenuShortcut
  WriteRegDWORD HKCU "${SETTINGS_KEY}" "DesktopShortcut" $DesktopShortcut

  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayName" "${PRODUCT}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "Publisher" "${PUBLISHER}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayIcon" "$\"$INSTDIR\${EXE_NAME}$\",0"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "UninstallString" "$\"$INSTDIR\uninstall.exe$\""
  WriteRegStr HKCU "${UNINSTALL_KEY}" "QuietUninstallString" "$\"$INSTDIR\uninstall.exe$\" /S"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "HelpLink" "${HELP_URL}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "URLInfoAbout" "${ABOUT_URL}"
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoRepair" 1
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  IntFmt $0 "0x%08X" $0
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "EstimatedSize" $0

  ${If} $Passive = 1
  ${OrIf} ${Silent}
    SetAutoClose true
    ${If} $Relaunch = 1
      DetailPrint "Opening BuildBrief…"
      Exec '"$INSTDIR\${EXE_NAME}"'
    ${EndIf}
  ${EndIf}
  DetailPrint "BuildBrief ${VERSION} is installed."
SectionEnd

Function InstFilesLeave
  IfAbort 0 +2
    StrCpy $Aborted 1
FunctionEnd

; Only reached after a real, complete installation.
Function FinishPre
  ${If} $Passive = 1
  ${OrIf} $Aborted = 1
    Abort
  ${EndIf}
FunctionEnd

Function FinishShow
  Call WelcomeFinishShow
  ${NSD_SetState} $mui.FinishPage.Run $LaunchAfter
  ${If} $HighContrast = 1
    SetCtlColors $mui.FinishPage.Run SYSCLR:WindowText SYSCLR:Window
  ${Else}
    ; Themed checkboxes ignore custom text colours, so draw this one
    ; classically to keep its label readable on the dark page.
    System::Call 'uxtheme::SetWindowTheme(p $mui.FinishPage.Run, w " ", w " ")'
    SetCtlColors $mui.FinishPage.Run FFFFFF 101321
  ${EndIf}
FunctionEnd

Function LaunchApp
  Exec '"$INSTDIR\${EXE_NAME}"'
FunctionEnd

; ── Uninstaller ─────────────────────────────────────────────────────────────
Function un.onInit
  StrCpy $RemoveData 0
FunctionEnd

Function un.OptionsPageCreate
  !insertmacro MUI_HEADER_TEXT "Uninstall BuildBrief" "Your projects stay safe in your BuildBrief account."
  nsDialogs::Create 1018
  Pop $0
  ${If} $0 == error
    Abort
  ${EndIf}
  ${NSD_CreateLabel} 0 0 100% 44u "This removes BuildBrief from this PC.$\r$\n$\r$\nYour projects and account are kept online in your BuildBrief account, and files you exported stay in your exports folder."
  Pop $0
  ${NSD_CreateCheckbox} 0 54u 100% 12u "Also remove my BuildBrief &settings and sign-in from this PC"
  Pop $CheckRemoveData
  ${NSD_SetState} $CheckRemoveData 0
  ${NSD_CreateLabel} 12u 70u 95% 20u "You'd need to sign in again if you reinstall. Leave this unticked if you're reinstalling or updating."
  Pop $0
  GetDlgItem $0 $HWNDPARENT 1
  SendMessage $0 ${WM_SETTEXT} 0 "STR:&Uninstall"
  nsDialogs::Show
FunctionEnd

Function un.OptionsPageLeave
  ${NSD_GetState} $CheckRemoveData $RemoveData
FunctionEnd

Section "Uninstall"
  DetailPrint "Checking that BuildBrief isn't running…"
  Call un.CloseRunningApp

  ; Only BuildBrief's own files: never the whole folder, in case it holds
  ; anything else.
  Delete "$INSTDIR\${EXE_NAME}"
  Delete "$INSTDIR\WebView2Loader.dll"
  Delete "$INSTDIR\THIRD_PARTY_NOTICES.txt"
  Delete "$INSTDIR\LICENSE.txt"
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"

  Delete "$SMPROGRAMS\${PRODUCT}.lnk"
  Delete "$DESKTOP\${PRODUCT}.lnk"

  DeleteRegKey HKCU "${UNINSTALL_KEY}"
  DeleteRegKey HKCU "${SETTINGS_KEY}"
  DeleteRegKey /ifempty HKCU "Software\Lumine StarWorks"
  ; "Open BuildBrief when you sign in to Windows"
  DeleteRegValue HKCU "${RUN_KEY}" "${PRODUCT}"
  DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run" "${PRODUCT}"

  ${If} $RemoveData = 1
    DetailPrint "Removing BuildBrief settings and sign-in data…"
    RMDir /r "$APPDATA\${IDENTIFIER}"
    RMDir /r "$LOCALAPPDATA\${IDENTIFIER}"
  ${EndIf}
  DetailPrint "BuildBrief has been removed."
SectionEnd
