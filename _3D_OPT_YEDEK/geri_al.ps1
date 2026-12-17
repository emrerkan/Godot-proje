param(
    [ValidateSet("all", "1", "2", "3_4", "5", "6")]
    [string]$Madde = "all"
)

$Root = Split-Path -Parent $PSScriptRoot
$Bk = $PSScriptRoot

function Restore-Folder($sub) {
    $src = Join-Path $Bk $sub
    if (-not (Test-Path $src)) {
        Write-Warning "Yedek bulunamadi: $src"
        return
    }
    $files = Get-ChildItem $src -Recurse -File
    foreach ($f in $files) {
        $rel = $f.FullName.Substring($src.Length + 1)
        $dst = Join-Path $Root $rel
        $dstDir = Split-Path -Parent $dst
        if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
        Copy-Item $f.FullName $dst -Force
    }
    Write-Host "Geri yuklendi: $sub ($($files.Count) dosya)" -ForegroundColor Green
}

if ($Madde -eq "all" -or $Madde -eq "1") { Restore-Folder "madde1_silahlar" }
if ($Madde -eq "all" -or $Madde -eq "2") { Restore-Folder "madde2_karakter_vram" }
if ($Madde -eq "all" -or $Madde -eq "3_4") {
    Restore-Folder "madde3_4_haritalar"
    Restore-Folder "harita_kopya_dokular"
}
if ($Madde -eq "all" -or $Madde -eq "5") { Restore-Folder "madde5_trimesh" }
if ($Madde -eq "all" -or $Madde -eq "6") { Restore-Folder "madde6_mermi" }

Write-Host "Geri alma tamamlandi. Godot Editoru actiginizda degisen varliklar otomatik yeniden ice aktarilacaktir." -ForegroundColor Cyan
