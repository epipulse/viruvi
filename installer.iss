; Windows installer, built by GitHub Actions
#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
[Setup]
AppId={{7C0E3D52-5B0B-4C7E-9C5B-6B1B9C5E1A47}
AppName=Viruvi
AppVersion={#AppVersion}
AppPublisher=Epinava
AppPublisherURL=https://epinava.org
DefaultDirName={autopf}\Viruvi
DefaultGroupName=Viruvi
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=dist
OutputBaseFilename=Viruvi-Windows-Setup
SetupIconFile=windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\viruvi.exe
Compression=lzma2
SolidCompression=yes
[Files]
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[Icons]
Name: "{group}\Viruvi"; Filename: "{app}\viruvi.exe"
Name: "{autodesktop}\Viruvi"; Filename: "{app}\viruvi.exe"; Tasks: desktop
[Tasks]
Name: desktop; Description: "Create a desktop shortcut"
[Run]
Filename: "{app}\viruvi.exe"; Description: "Open Viruvi"; Flags: nowait postinstall skipifsilent
