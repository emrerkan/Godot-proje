# TacticalDark - YAMA uretir (arkadaslar oyunu acinca GitHub'dan kendiliginden indirir)
# Kullanim:  .\tools\build_patch.ps1 -Version 0.1.1 -Notes "Silah dengesi"
#            .\tools\build_patch.ps1 -Version 0.1.1 -Publish      (gh CLI ile dizzgame/test'e release olarak yukler)
# Yapar:     data/version.json (version = Version, base ayni) -> godot --export-patch (base .pck'ye gore SADECE degisen dosyalar)
#            -> _patch_out\<v>\patch_<v>.pck + version.json (manifest: sha256, boyut, adres)
# -Publish yoksa: GitHub > dizzgame/test > Releases > "Draft a new release", tag v<Version>, iki dosyayi surukle, Publish.
# Yamalar hep base'e gore birikimli -> oyuncu ara surumleri atlasa da tek dosya indirir.
param(
	[Parameter(Mandatory = $true)][string]$Version,
	[string]$Notes = "",
	[string]$Repo = "dizzgame/test",
	[string]$Godot = $(if ($env:GODOT) { $env:GODOT } else { "C:\Users\mustafa\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe" }),
	[string]$Preset = "Windows Desktop",
	[string]$UrlBase = "",
	[switch]$Publish
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "patch_common.ps1")

if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "Surum X.Y.Z bicimde olmali (orn 0.1.1)" }
if (-not (Test-Path $Godot)) { throw "Godot bulunamadi: $Godot" }

$cur = Read-VersionFile $root
$base = $cur.base
$basePck = Join-Path $root "_release\base_$base.pck"
if (-not (Test-Path $basePck)) { throw "Base pck yok: $basePck  (once tools\build_base.ps1 -Version $base)" }
if ((Compare-Version $Version $cur.version) -le 0) { throw "Yeni surum ($Version) mevcut surumden ($($cur.version)) buyuk olmali" }

$out = Join-Path $root "_patch_out\$Version"
New-Item -ItemType Directory -Force $out | Out-Null
Ensure-GdIgnore (Join-Path $root "_patch_out")
$pckName = "patch_$Version.pck"
$pck = Join-Path $out $pckName

Write-VersionFile $root $Version $base
try {
	Write-Host "Yama export (base v$base) -> $pck"
	& $Godot --headless --path $root --export-patch $Preset $pck --patches $basePck | Out-Host
	if (-not (Test-Path $pck)) { throw "Yama olusmadi: $pck" }
} catch {
	Write-VersionFile $root $cur.version $cur.base
	throw
}

if ([string]::IsNullOrEmpty($UrlBase)) { $UrlBase = "https://github.com/$Repo/releases/download/v$Version" }
$file = Get-Item $pck
$manifest = [ordered]@{
	version      = $Version
	base_version = $base
	patch_url    = "$UrlBase/$pckName"
	sha256       = (Get-FileHash $pck -Algorithm SHA256).Hash.ToLower()
	size_bytes   = $file.Length
	notes        = $Notes
}
$manifestPath = Join-Path $out "version.json"
Write-Utf8 $manifestPath ($manifest | ConvertTo-Json)
Write-Host ""
Write-Host "Yama v$Version : $([math]::Round($file.Length / 1KB)) KB"
Write-Host "  $pck"
Write-Host "  $manifestPath"

if ($Publish) {
	if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { throw "gh CLI yok - dosyalari Releases ekranina elle yukle" }
	& gh release create "v$Version" $pck $manifestPath --repo $Repo --title "v$Version" --notes $(if ($Notes) { $Notes } else { "Yama v$Version" })
	if ($LASTEXITCODE -ne 0) { throw "gh release create basarisiz" }
	Write-Host "Yayinlandi: https://github.com/$Repo/releases/tag/v$Version"
} else {
	Write-Host "Yayinlamak icin: GitHub > $Repo > Releases > Draft a new release > tag v$Version > iki dosyayi yukle > Publish"
}
Write-Host "data/version.json degisti - commit etmeyi unutma."
