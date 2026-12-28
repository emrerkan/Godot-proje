' TacticalDark Surum Yoneticisi - cift tikla (konsol penceresi acmadan baslatir)
d = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File """ & d & "\surum_yoneticisi\SurumYoneticisi.ps1""", 0, False
