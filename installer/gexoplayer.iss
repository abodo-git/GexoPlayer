; Inno Setup script. Built in CI: iscc /DAppVersion=x.y.z installer\gexoplayer.iss
#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
AppId={{6B1F5E0A-3C0D-4C55-9C54-1A2B3C4D5E6F}
AppName=GexoPlayer
AppVersion={#AppVersion}
AppPublisher=Gexo Tech
DefaultDirName={autopf}\GexoPlayer
DefaultGroupName=GexoPlayer
UninstallDisplayIcon={app}\gexoplayer.exe
OutputDir=..\dist
OutputBaseFilename=GexoPlayer-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked
Name: "assoc"; Description: "Offer GexoPlayer in Open with for audio files (mp3, flac, m4a, ogg, wav, opus)"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{group}\GexoPlayer"; Filename: "{app}\gexoplayer.exe"
Name: "{autodesktop}\GexoPlayer"; Filename: "{app}\gexoplayer.exe"; Tasks: desktopicon

[Registry]
Root: HKA; Subkey: "Software\Classes\GexoPlayer.Audio"; ValueType: string; ValueData: "Audio file"; Tasks: assoc; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\GexoPlayer.Audio\shell\open\command"; ValueType: string; ValueData: """{app}\gexoplayer.exe"" ""%1"""; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.mp3\OpenWithProgids"; ValueType: string; ValueName: "GexoPlayer.Audio"; ValueData: ""; Tasks: assoc; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Classes\.flac\OpenWithProgids"; ValueType: string; ValueName: "GexoPlayer.Audio"; ValueData: ""; Tasks: assoc; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Classes\.m4a\OpenWithProgids"; ValueType: string; ValueName: "GexoPlayer.Audio"; ValueData: ""; Tasks: assoc; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Classes\.ogg\OpenWithProgids"; ValueType: string; ValueName: "GexoPlayer.Audio"; ValueData: ""; Tasks: assoc; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Classes\.wav\OpenWithProgids"; ValueType: string; ValueName: "GexoPlayer.Audio"; ValueData: ""; Tasks: assoc; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Classes\.opus\OpenWithProgids"; ValueType: string; ValueName: "GexoPlayer.Audio"; ValueData: ""; Tasks: assoc; Flags: uninsdeletevalue

[Run]
Filename: "{app}\gexoplayer.exe"; Description: "Launch GexoPlayer"; Flags: nowait postinstall skipifsilent
