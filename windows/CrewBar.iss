; CrewBar for Windows: per-user install, no admin. Built by windows/build.ps1 (Inno Setup 6.4+ / 7).
#define Version GetEnv("CREWBAR_VERSION")

[Setup]
AppId={{6E2C1A4B-8C7E-4F1D-9C3A-CB0A5E1D2B71}
AppName=CrewBar
AppVersion={#Version}
AppPublisher=Akash Mondal
AppPublisherURL=https://github.com/spardn-oss/crewbar
DefaultDirName={localappdata}\Programs\CrewBar
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=dist
OutputBaseFilename=CrewBar-Setup-{#Version}
LicenseFile=..\LICENSE
WizardStyle=modern
WizardImageFile=handshake-wizard.png
WizardSmallImageFile=sonu-small.png
UninstallDisplayIcon={app}\CrewBar.exe
UninstallDisplayName=CrewBar
CloseApplications=yes
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Messages]
WelcomeLabel1=Set up your crew
WelcomeLabel2=Sonu keeps you company on your screen. Clawd shows what Claude Code is doing.%n%nCrewBar floats just above the taskbar and lives in the tray. It installs for you only; your Claude Code settings are backed up before the hooks are added.
FinishedHeadingLabel=CrewBar is installed
FinishedLabel=Look for Sonu in the tray, next to the clock. Start claude in a terminal and the crew comes to life.

[Tasks]
Name: autostart; Description: "Start CrewBar when Windows starts"
Name: hooks; Description: "Connect Claude Code (adds hooks, backs up your settings first)"

[Files]
Source: "publish\CrewBar.exe"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\CrewBar"; Filename: "{app}\CrewBar.exe"
Name: "{userprograms}\CrewBar Settings"; Filename: "{app}\CrewBar.exe"; Parameters: "--settings"

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "CrewBar"; ValueData: """{app}\CrewBar.exe"""; Tasks: autostart; Flags: uninsdeletevalue

[Run]
Filename: "{app}\CrewBar.exe"; Parameters: "--install-hooks"; Tasks: hooks; Flags: runhidden waituntilterminated
Filename: "{app}\CrewBar.exe"; Description: "Open CrewBar now"; Flags: postinstall nowait skipifsilent

[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/IM CrewBar.exe /F"; Flags: runhidden; RunOnceId: "StopCrewBar"
Filename: "{app}\CrewBar.exe"; Parameters: "--uninstall-hooks"; Flags: runhidden waituntilterminated; RunOnceId: "RemoveHooks"
