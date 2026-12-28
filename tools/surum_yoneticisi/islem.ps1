# Sürüm Yöneticisi - ARKA PLAN işlemleri. SurumYoneticisi.ps1 gizli süreçte çalıştırır; elle de kullanılabilir:
#   powershell -ExecutionPolicy Bypass -File tools\surum_yoneticisi\islem.ps1 -Islem durum -Cikti durum.json
# Günlük stdout'a, sonuç -Cikti dosyasına JSON olarak yazılır ({ ok, hata, ... }).
# Yamayı ÜRETEN kod burada değil: tools\build_patch.ps1 / tools\build_base.ps1 çağrılır.
param(
	[Parameter(Mandatory = $true)][ValidateSet("durum", "hazirla", "yayinla", "sil", "kod_al", "surum_gonder", "surum_esitle", "tam_kurulum")][string]$Islem,
	[string]$Girdi = "",   # JSON dosyası: { version, notes } (tırnaklı/Türkçe notlar komut satırında bozulmasın)
	[string]$Cikti = ""
)
$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch {}
$OutputEncoding = New-Object System.Text.UTF8Encoding($false)
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = "SilentlyContinue"

$tools = Split-Path -Parent $PSScriptRoot
$root = Split-Path -Parent $tools
. (Join-Path $tools "patch_common.ps1")
$Repo = "dizzgame/test"
$patchOut = Join-Path $root "_patch_out"
$godot = if ($env:GODOT) { $env:GODOT } else { "C:\Users\mustafa\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe" }
$p = if ($Girdi) { Get-Content -Raw -Encoding UTF8 $Girdi | ConvertFrom-Json } else { $null }

# ───────────── yardımcılar ─────────────
# PS 5.1'de EAP=Stop iken native stderr yönlendirmesi istisna atıyor -> burada Continue
function Invoke-Quiet([string]$Exe, [string[]]$A) {
	$ErrorActionPreference = "Continue"
	$o = & $Exe @A 2>$null
	return [pscustomobject]@{ kod = $LASTEXITCODE; satirlar = @($o | ForEach-Object { "$_" }) }
}
function Invoke-Git([string[]]$A) {
	if (-not (Test-Tool "git")) { return [pscustomobject]@{ kod = 127; satirlar = @() } }
	return Invoke-Quiet "git" (@("-C", $root, "-c", "core.quotepath=off") + $A)
}
# Commit'lenmemiş dosyalar (.godot önbelleği her export'ta değişir, sayılmaz)
function Get-Dirty { return @((Invoke-Git @("status", "--porcelain")).satirlar | ForEach-Object { $_.Substring(3).Trim('"') } | Where-Object { $_ -notlike ".godot/*" }) }
function Test-Tool([string]$Name) { return [bool](Get-Command $Name -ErrorAction SilentlyContinue) }

function Get-Text([string]$Url) {
	$r = Invoke-WebRequest -UseBasicParsing -Uri $Url -TimeoutSec 20 -Headers @{ "User-Agent" = "surum-yoneticisi"; "Cache-Control" = "no-cache" }
	if ($r.Content -is [byte[]]) { return [Text.Encoding]::UTF8.GetString($r.Content) }
	return $r.Content
}
function Get-Prop($O, [string]$Name, $Default = "") {
	if ($null -ne $O -and $O.PSObject.Properties[$Name] -and $null -ne $O.$Name) { return $O.$Name }
	return $Default
}

function Get-Releases {
	$path = "repos/$Repo/releases?per_page=50"
	if (Test-Tool "gh") {
		$r = Invoke-Quiet "gh" @("api", $path)
		if ($r.kod -eq 0) { return @((($r.satirlar -join "`n") | ConvertFrom-Json) | ForEach-Object { $_ }) }
	}
	return @(((Get-Text "https://api.github.com/$path") | ConvertFrom-Json) | ForEach-Object { $_ })
}

# Oyunun gördüğü sürüm: PatchUpdater ile AYNI adres
function Get-Live {
	try { return (Get-Text "https://github.com/$Repo/releases/latest/download/version.json") | ConvertFrom-Json }
	catch {
		$resp = $_.Exception.Response
		if ($resp -and [int]$resp.StatusCode -eq 404) { return $null }  # henüz release yok
		throw
	}
}

# gh'de kayıtlı hesaplardan yayın deposuna yazabileni bulur (etkin hesap değişmez)
function Get-Writer {
	$res = [ordered]@{ hesaplar = @(); yazan = "" }
	if (-not (Test-Tool "gh")) { return $res }
	$r = Invoke-Quiet "gh" @("auth", "status", "--json", "hosts")
	$names = @()
	try { $names = @((($r.satirlar -join "`n") | ConvertFrom-Json).hosts.'github.com' | Where-Object { $_.state -eq "success" } | ForEach-Object { $_.login }) } catch {}
	$res.hesaplar = $names
	$old = $env:GH_TOKEN
	foreach ($n in $names) {
		$t = Invoke-Quiet "gh" @("auth", "token", "--hostname", "github.com", "--user", $n)
		if ($t.kod -ne 0) { continue }
		$env:GH_TOKEN = $t.satirlar[0]
		$q = Invoke-Quiet "gh" @("api", "repos/$Repo", "--jq", ".permissions.push")
		$env:GH_TOKEN = $old
		if ($q.kod -eq 0 -and ($q.satirlar -join "") -eq "true") { $res.yazan = $n; break }
	}
	return $res
}

# Taban .pck parmak izi (1 GB -> boyut+tarih aynıysa önbellekten)
function Get-BaseInfo([string]$Base) {
	$f = Join-Path $root "_release\base_$Base.pck"
	if (-not (Test-Path $f)) { return [ordered]@{ var = $false; surum = $Base; sha256 = ""; yol = $f } }
	$i = Get-Item $f
	$key = "$($i.Length)_$($i.LastWriteTimeUtc.Ticks)"
	$cacheFile = "$f.parmakizi.json"
	if (Test-Path $cacheFile) {
		$c = Get-Content -Raw $cacheFile | ConvertFrom-Json
		if ($c.anahtar -eq $key) { return [ordered]@{ var = $true; surum = $Base; sha256 = $c.sha256; yol = $f } }
	}
	Write-Host "Taban paketin parmak izi hesaplanıyor..."
	$h = (Get-FileHash $f -Algorithm SHA256).Hash.ToLower()
	Write-Utf8 $cacheFile (@{ anahtar = $key; sha256 = $h } | ConvertTo-Json)
	return [ordered]@{ var = $true; surum = $Base; sha256 = $h; yol = $f }
}

# Godot .pck içindekiler (biçim 3/4: dizin dosyanın sonunda) -> yol -> md5
function Read-PckIndex([string]$File) {
	$fs = [IO.File]::Open($File, "Open", "Read", "ReadWrite")
	$br = New-Object IO.BinaryReader($fs)
	try {
		if ($br.ReadUInt32() -ne 0x43504447) { throw "pck değil: $File" }
		$fmt = $br.ReadUInt32()
		if ($fmt -lt 3) { throw "desteklenmeyen pck biçimi $fmt" }
		$fs.Position = 32
		$fs.Position = $br.ReadInt64()
		$n = $br.ReadUInt32()
		$map = @{}
		for ($i = 0; $i -lt $n; $i++) {
			$len = $br.ReadUInt32()
			$name = [Text.Encoding]::UTF8.GetString($br.ReadBytes($len)).TrimEnd([char]0)
			$null = $br.ReadBytes(16)
			$map[$name] = [BitConverter]::ToString($br.ReadBytes(16))
			$null = $br.ReadUInt32()
		}
		return $map
	} finally { $br.Close() }
}

# Yayındaki yamada olup yeni yamada OLMAYAN dosyalar = geri alınacak değişiklikler.
# (Yamalar tabana göre birikimli: bir kez değişen dosya sonraki her yamada da bulunmalı.)
function Get-LostFiles([string]$NewPck, $Live) {
	$name = "patch_$($Live.version).pck"
	$file = Join-Path $patchOut "$($Live.version)\$name"
	if (-not (Test-Path $file) -or (Get-FileHash $file -Algorithm SHA256).Hash.ToLower() -ne $Live.sha256) {
		$dir = Join-Path $patchOut "_canli"
		New-Item -ItemType Directory -Force $dir | Out-Null
		$file = Join-Path $dir $name
		if (-not (Test-Path $file) -or (Get-FileHash $file -Algorithm SHA256).Hash.ToLower() -ne $Live.sha256) {
			Write-Host "Karşılaştırma için yayındaki yama indiriliyor (v$($Live.version))..."
			Invoke-WebRequest -UseBasicParsing -Uri $Live.patch_url -OutFile $file -TimeoutSec 600
		}
	}
	$a = Read-PckIndex $file; $b = Read-PckIndex $NewPck
	return @($a.Keys | Where-Object { -not $b.ContainsKey($_) } | Sort-Object)
}

function Get-MaxVersion([string[]]$L) {
	$m = "0.0.0"
	foreach ($v in $L) { if ($v -and (Compare-Version $v $m) -gt 0) { $m = $v } }
	return $m
}
function Step-Version([string]$V) { $x = $V.Split("."); return "$($x[0]).$($x[1]).$([int]$x[2] + 1)" }

function Get-LocalPatches {
	if (-not (Test-Path $patchOut)) { return @() }
	return @(Get-ChildItem $patchOut -Directory | Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } | ForEach-Object {
		$mf = Join-Path $_.FullName "version.json"
		$pck = Join-Path $_.FullName "patch_$($_.Name).pck"
		if ((Test-Path $mf) -and (Test-Path $pck)) {
			$m = Get-Content -Raw -Encoding UTF8 $mf | ConvertFrom-Json
			$kf = Join-Path $_.FullName "kontrol.json"
			$k = if (Test-Path $kf) { Get-Content -Raw -Encoding UTF8 $kf | ConvertFrom-Json } else { $null }
			[ordered]@{
				surum = $_.Name; taban = $m.base_version; boyut = [long]$m.size_bytes; notlar = "$($m.notes)"
				tarih = (Get-Item $pck).LastWriteTimeUtc.ToString("o"); klasor = $_.FullName
				uyarilar = @(Get-Prop $k "uyarilar" @())
			}
		}
	})
}

function Assert-Version([string]$V) { if ($V -notmatch '^\d+\.\d+\.\d+$') { throw "Sürüm X.Y.Z biçiminde olmalı (örn. 0.1.2)" } }

function Get-CodeWarnings($Live, $BaseInfo) {
	$w = @()
	$c = Get-Prop $Live "commit"
	if ($c) {
		if ((Invoke-Git @("cat-file", "-e", "$c^{commit}")).kod -ne 0 -or (Invoke-Git @("merge-base", "--is-ancestor", $c, "HEAD")).kod -ne 0) {
			$w += "Yayındaki v$($Live.version) sürümünün kodu bu bilgisayarda yok. Önce diğer bilgisayarda commit + push yap, sonra burada KODU AL."
		}
		if ((Get-Prop $Live "commitlenmemis" 0) -gt 0) {
			$w += "Yayındaki v$($Live.version) hazırlanırken $($Live.commitlenmemis) dosya commit'lenmemişti; o değişiklikler Git'te olmayabilir."
		}
	}
	$bs = Get-Prop $Live "base_sha256"
	if ($bs -and $BaseInfo.sha256 -and $Live.base_version -eq $BaseInfo.surum -and $bs -ne $BaseInfo.sha256) {
		$w += "Bu bilgisayardaki base_$($BaseInfo.surum).pck, yayındaki yamanın tabanından FARKLI. Arkadaşlarına gönderdiğin paketin base dosyasını _release klasörüne kopyala."
	}
	return $w
}

# ───────────── işlemler ─────────────
function Get-Status {
	$local = Read-VersionFile $root
	$s = [ordered]@{
		yerel = [ordered]@{ surum = $local.version; taban = $local.base }
		canli = $null; surumler = @(); kuyruk = @(); taban = $null; git = $null; github = $null
		godot = (Test-Path $godot); onerilen = ""; github_hata = ""; uyarilar = @()
	}
	$live = $null; $rels = @()
	Write-Host "GitHub sürümleri okunuyor..."
	try {
		$live = Get-Live
		$rels = @(Get-Releases)
	} catch { $s.github_hata = "GitHub'a ulaşılamadı: $($_.Exception.Message)" }
	$liveV = "$(Get-Prop $live 'version')"
	$s.surumler = @($rels | ForEach-Object {
		$pck = @($_.assets | Where-Object { $_.name -like "*.pck" })[0]
		[ordered]@{
			surum = "$($_.tag_name)".TrimStart("v"); notlar = "$($_.body)"; tarih = "$($_.published_at)"; adres = $_.html_url
			taslak = [bool]$_.draft; boyut = [long](Get-Prop $pck "size" 0); indirme = [int](Get-Prop $pck "download_count" 0)
		}
	})
	if ($live) {
		$r = @($s.surumler | Where-Object { $_.surum -eq $liveV })[0]
		$s.canli = [ordered]@{
			surum = $liveV; taban = $live.base_version; notlar = "$($live.notes)"; boyut = [long]$live.size_bytes
			tarih = $(if ($r) { $r.tarih } else { "" }); indirme = $(if ($r) { $r.indirme } else { 0 })
		}
	}
	$published = @($s.surumler | Where-Object { -not $_.taslak } | ForEach-Object { $_.surum })
	$s.kuyruk = @(Get-LocalPatches | Where-Object { $published -notcontains $_.surum -and (-not $liveV -or (Compare-Version $_.surum $liveV) -gt 0) })
	$s.taban = Get-BaseInfo $local.base

	Write-Host "Git durumu okunuyor..."
	$hasGit = Test-Tool "git"
	$g = [ordered]@{ dal = ""; ileri = 0; geri = 0; degisen = @(); commitler = @(); surum_commitsiz = $false; fetch_ok = $false; var = $hasGit }
	if ($hasGit) {
		$fetch = Invoke-Git @("fetch", "--quiet")
		$g.fetch_ok = ($fetch.kod -eq 0)
		$g.dal = (Invoke-Git @("branch", "--show-current")).satirlar -join ""
		$ab = Invoke-Git @("rev-list", "--left-right", "--count", "HEAD...@{upstream}")
		if ($ab.kod -eq 0) { $x = ($ab.satirlar -join "") -split "\s+"; $g.ileri = [int]$x[0]; $g.geri = [int]$x[1] }
		$g.degisen = @(Get-Dirty)
		$g.surum_commitsiz = ($g.degisen -contains "data/version.json")
		$g.commitler = @((Invoke-Git @("log", "-8", "--format=%h|%ad|%s", "--date=format:%d.%m %H:%M")).satirlar | ForEach-Object {
			$x = $_.Split("|", 3); [ordered]@{ kimlik = $x[0]; tarih = $x[1]; baslik = $x[2] } })
	} else {
		$g.dal = "(git kurulu değil)"
	}
	$s.git = $g
	Write-Host "GitHub hesabı denetleniyor..."
	$s.github = Get-Writer

	$qv = @($s.kuyruk | ForEach-Object { $_.surum })
	$s.onerilen = Step-Version (Get-MaxVersion (@($local.version, $liveV) + $published + $qv))

	$w = @()
	if ($s.github_hata) { $w += [ordered]@{ metin = $s.github_hata; eylem = "" } }
	$expected = Get-MaxVersion (@($liveV, $local.base) + $qv)
	if (-not $s.github_hata -and $local.version -ne $expected) {
		$t = if ((Compare-Version $local.version $expected) -lt 0) {
			"Bu bilgisayar v$($local.version) diyor ama v$expected var (başka bilgisayardan yayınlanmış). Yeni sürüm hazırlamadan önce o bilgisayardaki kodun buraya geldiğinden emin ol."
		} else { "data/version.json v$($local.version) diyor ama bu sürüm ne yayında ne kuyrukta." }
		$w += [ordered]@{ metin = $t; eylem = "surum_esitle" }
	}
	if ($live) { foreach ($t in @(Get-CodeWarnings $live $s.taban)) { $w += [ordered]@{ metin = $t; eylem = "" } } }
	if ($g.geri -gt 0) { $w += [ordered]@{ metin = "GitHub'da bu bilgisayarda olmayan $($g.geri) commit var."; eylem = "kod_al" } }
	if (-not $g.var) { $w += [ordered]@{ metin = "Git kurulu değil — kod/commit durumu ve 'Kodu al' çalışmaz."; eylem = "" } }
	elseif (-not $g.fetch_ok) { $w += [ordered]@{ metin = "Kod deposu denetlenemedi (git fetch başarısız); commit bilgisi eski olabilir."; eylem = "" } }
	if ($g.surum_commitsiz) { $w += [ordered]@{ metin = "Sürüm numarası değişti ama commit'lenmedi; diğer bilgisayar yeni sürümü bilmez."; eylem = "surum_gonder" } }
	if (-not $s.taban.var) { $w += [ordered]@{ metin = "base_$($local.base).pck bu bilgisayarda yok, yama hazırlanamaz. Diğer bilgisayarın _release klasöründen kopyala."; eylem = "" } }
	if (-not $s.godot) { $w += [ordered]@{ metin = "Godot bulunamadı: $godot (GODOT ortam değişkeniyle yolunu ver)."; eylem = "" } }
	if (-not (Test-Tool "gh")) { $w += [ordered]@{ metin = "GitHub CLI (gh) kurulu değil, buradan yayınlanamaz."; eylem = "" } }
	elseif (-not $s.github.yazan -and -not $s.github_hata) {
		$w += [ordered]@{ metin = "Bu bilgisayardaki GitHub hesabının ($(@($s.github.hesaplar) -join ', ')) $Repo deposuna yazma izni yok, yayınlanamaz."; eylem = "giris" }
	}
	$s.uyarilar = $w
	return $s
}

function Invoke-Build {
	$v = "$($p.version)"; Assert-Version $v
	$live = Get-Live
	if ($live -and (Compare-Version $v $live.version) -le 0) { throw "v$v yayındaki sürümden (v$($live.version)) büyük olmalı" }
	$dir = Join-Path $patchOut $v
	if (Test-Path (Join-Path $dir "version.json")) { throw "v$v zaten hazırlanmış. Kuyruktan sil ya da başka numara ver." }
	$pck = Join-Path $dir "patch_$v.pck"
	if (Test-Path $pck) { Remove-Item $pck }   # yarım kalmış üretim başarılı sanılmasın
	& (Join-Path $tools "build_patch.ps1") -Version $v -Notes "$($p.notes)" -Repo $Repo -Godot $godot
	$mf = Join-Path $dir "version.json"
	$m = Get-Content -Raw -Encoding UTF8 $mf | ConvertFrom-Json
	$idx = Read-PckIndex $pck
	if (-not $idx.ContainsKey("data/version.json")) { throw "Yama bozuk: içinde data/version.json yok ($pck)" }
	$bi = Get-BaseInfo $m.base_version
	# Ek alanlar: diğer bilgisayar taban/kod uyuşmazlığını görebilsin (oyun bu alanları yok sayar)
	$dirty = @(Get-Dirty | Where-Object { $_ -ne "data/version.json" })
	$m | Add-Member base_sha256 $bi.sha256
	$m | Add-Member commit ((Invoke-Git @("rev-parse", "HEAD")).satirlar -join "")
	$m | Add-Member commitlenmemis $dirty.Count
	Write-Utf8 $mf ($m | ConvertTo-Json)

	$w = @()
	if ($live) {
		$w += @(Get-CodeWarnings $live $bi)
		if ($live.base_version -eq $m.base_version) {
			try {
				$lost = @(Get-LostFiles $pck $live)
				if ($lost.Count) { $w += "v$($live.version) yamasındaki $($lost.Count) dosya bu yamada yok, o değişiklikler GERİ ALINIR: " + (($lost | Select-Object -First 8) -join ", ") + $(if ($lost.Count -gt 8) { " ..." }) }
			} catch { $w += "Yayındaki yamayla karşılaştırılamadı: $($_.Exception.Message)" }
		}
	}
	if ($dirty.Count) { $w += "$($dirty.Count) dosya commit'lenmeden hazırlandı." }
	Write-Utf8 (Join-Path $dir "kontrol.json") (@{ uyarilar = @($w) } | ConvertTo-Json)
	Write-Host "Yamadaki dosya sayısı: $($idx.Count)"
	foreach ($t in $w) { Write-Host "UYARI: $t" }
	return [ordered]@{ surum = $v }
}

function Invoke-Publish {
	$v = "$($p.version)"; Assert-Version $v
	$dir = Join-Path $patchOut $v
	$pck = Join-Path $dir "patch_$v.pck"; $mf = Join-Path $dir "version.json"
	if (-not (Test-Path $pck) -or -not (Test-Path $mf)) { throw "v$v kuyrukta yok" }
	$m = Get-Content -Raw -Encoding UTF8 $mf | ConvertFrom-Json
	Write-Host "Dosya doğrulanıyor..."
	if ($m.version -ne $v -or (Get-Item $pck).Length -ne $m.size_bytes -or (Get-FileHash $pck -Algorithm SHA256).Hash.ToLower() -ne $m.sha256) { throw "Yama dosyası manifestle uyuşmuyor. Kuyruktan silip yeniden hazırla." }
	$live = Get-Live
	if ($live -and (Compare-Version $v $live.version) -le 0) { throw "GitHub'da zaten v$($live.version) var, v$v yayınlanamaz." }
	$wr = Get-Writer
	if (-not $wr.yazan) { throw "$Repo deposuna yazma izni olan GitHub hesabı yok. GITHUB GİRİŞİ ile doğru hesabı ekle." }
	$notes = Join-Path $dir "notlar.txt"
	Write-Utf8 $notes $(if ($m.notes) { "$($m.notes)" } else { "Yama v$v" })
	Write-Host "GitHub'a yükleniyor ($($wr.yazan) hesabıyla)..."
	$env:GH_TOKEN = (Invoke-Quiet "gh" @("auth", "token", "--hostname", "github.com", "--user", $wr.yazan)).satirlar[0]
	& gh release create "v$v" $pck $mf --repo $Repo --title "v$v" --notes-file $notes --latest | Out-Host
	if ($LASTEXITCODE -ne 0) { throw "GitHub yüklemesi başarısız (gh çıkış kodu $LASTEXITCODE). Sürüm kuyrukta duruyor." }
	Write-Host "Oyunun gördüğü adres denetleniyor..."
	$ok = $false
	for ($i = 0; $i -lt 10 -and -not $ok; $i++) {
		try { $l = Get-Live; $ok = ($l -and $l.version -eq $v -and $l.sha256 -eq $m.sha256) } catch {}
		if (-not $ok) { Start-Sleep 3 }
	}
	Write-Host $(if ($ok) { "Doğrulandı: oyuncular v$v sürümünü alacak." } else { "UYARI: Yüklendi ama güncelleme adresi henüz v$v göstermiyor. Birkaç dakika sonra Yenile." })
	return [ordered]@{ surum = $v; dogrulandi = $ok }
}

function Set-ExpectedVersion {
	$cur = Read-VersionFile $root
	$live = Get-Live
	$max = Get-MaxVersion (@("$(Get-Prop $live 'version')", $cur.base) + @(Get-LocalPatches | ForEach-Object { $_.surum }))
	Write-VersionFile $root $max $cur.base
	Write-Host "data/version.json -> v$max"
	return [ordered]@{ surum = $max }
}

function Remove-Queued {
	$v = "$($p.version)"; Assert-Version $v
	$dir = Join-Path $patchOut $v
	if (-not (Test-Path $dir)) { throw "v$v kuyrukta yok" }
	$null = Get-Live   # çevrimdışıysa sürüm numarası geri alınamaz -> silmeden önce hata ver
	Add-Type -AssemblyName Microsoft.VisualBasic
	[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($dir, "OnlyErrorDialogs", "SendToRecycleBin")
	Write-Host "v$v Geri Dönüşüm Kutusu'na taşındı."
	return Set-ExpectedVersion
}

function Invoke-GitShown([string[]]$A) {
	if (-not (Test-Tool "git")) { throw "Git kurulu değil." }
	$ErrorActionPreference = "Continue"
	& git -C $root @A | Out-Host
	if ($LASTEXITCODE -ne 0) { throw "git $($A[0]) başarısız, ayrıntı günlükte." }
}

function Send-Version {
	$v = (Read-VersionFile $root).version
	Invoke-GitShown @("commit", "-m", "Sürüm v$v", "--", "data/version.json")
	Invoke-GitShown @("push")
	return [ordered]@{ surum = $v }
}

function Invoke-FullBuild {
	$v = "$($p.version)"; Assert-Version $v
	$live = Get-Live
	$max = Get-MaxVersion @("$(Get-Prop $live 'version')", (Read-VersionFile $root).version)
	if ((Compare-Version $v $max) -le 0) { throw "Tam kurulum sürümü v$max sürümünden büyük olmalı" }
	& (Join-Path $tools "build_base.ps1") -Version $v -Godot $godot
	return [ordered]@{ surum = $v; klasor = (Join-Path $root "_release") }
}

$code = 0
try {
	$r = switch ($Islem) {
		"durum" { Get-Status }
		"hazirla" { Invoke-Build }
		"yayinla" { Invoke-Publish }
		"sil" { Remove-Queued }
		"kod_al" { Invoke-GitShown @("pull", "--ff-only"); [ordered]@{} }
		"surum_gonder" { Send-Version }
		"surum_esitle" { Set-ExpectedVersion }
		"tam_kurulum" { Invoke-FullBuild }
	}
	$res = [ordered]@{ ok = $true; hata = ""; veri = $r }
} catch {
	Write-Host "HATA: $($_.Exception.Message)"
	$res = [ordered]@{ ok = $false; hata = $_.Exception.Message; veri = $null }
	$code = 1
}
if ($Cikti) { Write-Utf8 $Cikti ($res | ConvertTo-Json -Depth 8) }
exit $code
