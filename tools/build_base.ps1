# TacticalDark - TAM KURULUM paketi (arkadaslara WeTransfer ile bir kez gonderilir)
# Kullanim:  .\tools\build_base.ps1 -Version 0.1.0
# Yapar:     data/version.json (version = base = Version) -> Godot export -> _release\<v>\TacticalDark\
#            base .pck'yi _release\base_<v>.pck olarak SAKLAR (yamalar buna gore uretilir - SILME)
#            _release\TacticalDark_<v>.zip
# Ne zaman yeni tam kurulum gerekir: motor surumu, GDExtension/DLL, project.godot (autoload, girdi, ayar) veya export ayari degisince.
# Diger her degisiklik icin: tools\build_patch.ps1
# Plan: docs/STEAM_MULTIPLAYER_VE_PATCHER_PLANI.md
param(
	[Parameter(Mandatory = $true)][string]$Version,
	[string]$Godot = $(if ($env:GODOT) { $env:GODOT } else { "C:\Users\mustafa\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe" }),
	[string]$Preset = "Windows Desktop",
	[switch]$DebugBuild,
	[switch]$NoZip
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "patch_common.ps1")

if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "Surum X.Y.Z bicimde olmali (orn 0.1.0)" }
if (-not (Test-Path $Godot)) { throw "Godot bulunamadi: $Godot  (-Godot ile ya da GODOT ortam degiskeniyle ver)" }

$release = Join-Path $root "_release"
$outDir = Join-Path $release "$Version\TacticalDark"
$basePck = Join-Path $release "base_$Version.pck"
if (Test-Path $basePck) { throw "$basePck zaten var. Ayni surumle ikinci tam kurulum yapma - yeni bir surum numarasi ver." }

New-Item -ItemType Directory -Force $release | Out-Null
Ensure-GdIgnore $release
$old = Read-VersionFile $root
Write-VersionFile $root $Version $Version
try {
	New-Item -ItemType Directory -Force $outDir | Out-Null
	$mode = if ($DebugBuild) { "--export-debug" } else { "--export-release" }
	Write-Host "Export ($mode) -> $outDir"
	& $Godot --headless --path $root $mode $Preset (Join-Path $outDir "TacticalDark.exe") | Out-Host
	$pck = Join-Path $outDir "TacticalDark.pck"
	if (-not (Test-Path $pck)) { throw "Export basarisiz: $pck olusmadi (embed_pck=false olmali)" }
} catch {
	Write-VersionFile $root $old.version $old.base
	throw
}
Copy-Item $pck $basePck
foreach ($extra in @("steam_appid.txt", "tools\release\BENI_OKU.txt")) {
	$src = Join-Path $root $extra
	if (Test-Path $src) { Copy-Item $src $outDir }
}
if (-not $NoZip) {
	$zip = Join-Path $release "TacticalDark_$Version.zip"
	if (Test-Path $zip) { Remove-Item $zip }
	# Compress-Archive (PS 5.1) 2 GB ustu dosyada bozuluyor -> Windows'un tar'i
	& (Join-Path $env:SystemRoot "System32\tar.exe") -a -c -f $zip -C (Join-Path $release $Version) TacticalDark
	if ($LASTEXITCODE -ne 0) { throw "zip olusturulamadi" }
	Write-Host "Zip: $zip ($([math]::Round((Get-Item $zip).Length / 1MB)) MB) -> WeTransfer"
}
Write-Host ""
Write-Host "TAMAM. Tam kurulum v$Version hazir. Base pck saklandi: $basePck"
Write-Host "data/version.json degisti - commit etmeyi unutma."
