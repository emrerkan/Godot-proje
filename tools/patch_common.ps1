# build_base.ps1 / build_patch.ps1 ortak yardimcilari (dot-source edilir)

function Write-Utf8([string]$Path, [string]$Text) {
	# BOM'suz UTF-8 (Godot JSON.parse_string BOM'u sevmez; PS 5.1 Set-Content BOM ekler)
	[System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

function Read-VersionFile([string]$Root) {
	$p = Join-Path $Root "data\version.json"
	return (Get-Content -Raw -Encoding UTF8 $p | ConvertFrom-Json)
}

function Write-VersionFile([string]$Root, [string]$Version, [string]$Base) {
	$p = Join-Path $Root "data\version.json"
	Write-Utf8 $p ("{`n`t`"version`": `"$Version`",`n`t`"base`": `"$Base`"`n}`n")
}

function Compare-Version([string]$A, [string]$B) {
	$pa = $A.Split("."); $pb = $B.Split(".")
	for ($i = 0; $i -lt [math]::Max($pa.Count, $pb.Count); $i++) {
		$x = if ($i -lt $pa.Count) { [int]$pa[$i] } else { 0 }
		$y = if ($i -lt $pb.Count) { [int]$pb[$i] } else { 0 }
		if ($x -ne $y) { if ($x -gt $y) { return 1 } else { return -1 } }
	}
	return 0
}

# Godot bu klasorleri taramasin (2+ GB paket, pck'ler)
function Ensure-GdIgnore([string]$Dir) {
	$g = Join-Path $Dir ".gdignore"
	if (-not (Test-Path $g)) { Write-Utf8 $g "" }
}
