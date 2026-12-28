# TacticalDark Sürüm Yöneticisi - pencere. Başlatma: tools\SurumYoneticisi.vbs (çift tık).
# Bütün işler islem.ps1'de gizli bir süreçte yapılır; burası sadece gösterir ve onay alır.
param([string]$TestResim = "")   # verilirse: durum okununca pencereyi PNG'ye çizip kapanır
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$Repo = "dizzgame/test"
$tools = Split-Path -Parent $PSScriptRoot
$root = Split-Path -Parent $tools
$tmp = Join-Path $env:TEMP "TacticalDarkSurum_$PID"
New-Item -ItemType Directory -Force $tmp | Out-Null
$tr = [Globalization.CultureInfo]::GetCultureInfo("tr-TR")

$xaml = [IO.File]::ReadAllText((Join-Path $PSScriptRoot "arayuz.xaml"))
$win = [Windows.Markup.XamlReader]::Parse($xaml)
$ui = @{}
[regex]::Matches($xaml, 'x:Name="(\w+)"') | ForEach-Object { $n = $_.Groups[1].Value; $e = $win.FindName($n); if ($e) { $ui[$n] = $e } }

$script:is = $null       # çalışan işlem
$script:durum = $null    # son durum
$script:sonOneri = ""
$script:sonuc = ""       # yenilemeden sonra da görünen son sonuç
$ISLEM_AD = @{
	durum = "Durum okunuyor"; hazirla = "Yama hazırlanıyor"; yayinla = "GitHub'a yayınlanıyor"; sil = "Kuyruktan siliniyor"; kod_al = "Kod alınıyor"
	surum_gonder = "Sürüm numarası gönderiliyor"; surum_esitle = "Sürüm numarası eşitleniyor"; tam_kurulum = "Tam kurulum paketi hazırlanıyor (birkaç dakika)"
}
$EYLEM_AD = @{ surum_esitle = "Numarayı eşitle"; kod_al = "Kodu al"; surum_gonder = "Commit + push"; giris = "GitHub girişi" }

function Ask([string]$Text, [bool]$Warn = $false) {
	$icon = if ($Warn) { "Warning" } else { "Question" }
	return [Windows.MessageBox]::Show($win, $Text, "Sürüm Yöneticisi", "YesNo", $icon, "No") -eq "Yes"
}
function Show-Error([string]$Text) { $null = [Windows.MessageBox]::Show($win, $Text, "Sürüm Yöneticisi", "OK", "Error") }
function Format-Size([long]$B) { if ($B -ge 1MB) { return ($B / 1MB).ToString("0.0", $tr) + " MB" }; return [string][math]::Ceiling($B / 1KB) + " KB" }
function Format-Date($D) { if (-not $D) { return "" }; return ([DateTime]$D).ToLocalTime().ToString("d MMMM yyyy HH:mm", $tr) }
function Vis([bool]$B) { if ($B) { return "Visible" } else { return "Collapsed" } }
function Read-Shared([string]$F) {
	if (-not (Test-Path $F)) { return "" }
	$fs = [IO.File]::Open($F, "Open", "Read", "ReadWrite")
	try { return (New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8)).ReadToEnd() } finally { $fs.Close() }
}

function Set-Busy([bool]$B) {
	$ui.Cubuk.Visibility = Vis $B
	$has = [bool]$script:durum
	foreach ($n in "BtnYenile", "BtnGiris") { $ui[$n].IsEnabled = -not $B }
	foreach ($n in "BtnKodAl", "BtnTam", "Liste", "Uyarilar") { $ui[$n].IsEnabled = (-not $B) -and $has }
	$ui.BtnHazirla.IsEnabled = (-not $B) -and $has -and $script:durum.taban.var -and $script:durum.godot
}

function Start-Work([string]$Name, $Params = $null, [string]$After = "") {
	if ($script:is) { return }
	$id = [guid]::NewGuid().ToString("N")
	$w = @{ ad = $Name; sonra = $After; girdi = $Params; bas = Get-Date; out = "$tmp\$id.log"; err = "$tmp\$id.err"; json = "$tmp\$id.json" }
	$a = "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\islem.ps1`" -Islem $Name -Cikti `"$($w.json)`""
	if ($Params) {
		[IO.File]::WriteAllText("$tmp\$id.in.json", ($Params | ConvertTo-Json))
		$a += " -Girdi `"$tmp\$id.in.json`""
	}
	$w.surec = Start-Process powershell.exe -ArgumentList $a -WindowStyle Hidden -PassThru -RedirectStandardOutput $w.out -RedirectStandardError $w.err
	$null = $w.surec.Handle   # PS 5.1: ExitCode için tutamaç önceden alınmalı
	$script:is = $w
	Set-Busy $true
	if ($Name -ne "durum") { $script:sonuc = "" }
	$timer.Start()
}

function Update-Log {
	$w = $script:is
	$t = ((Read-Shared $w.out) + (Read-Shared $w.err)) -replace "\x1b\[[0-9;]*m", ""   # Godot renk kodları
	if ($w.ad -ne "durum" -and $t.Length -ne $ui.Gunluk.Text.Length) { $ui.Gunluk.Text = $t; $ui.Gunluk.ScrollToEnd() }
	$sn = [int]((Get-Date) - $w.bas).TotalSeconds
	$ui.TxtIslem.Text = "$($ISLEM_AD[$w.ad])... $sn sn"
}

function Complete-Work {
	$w = $script:is
	Update-Log
	$timer.Stop()
	$script:is = $null
	$r = $null
	try { $r = [IO.File]::ReadAllText($w.json) | ConvertFrom-Json } catch {}
	if (-not $r) { $r = [pscustomobject]@{ ok = $false; hata = "İşlem beklenmedik şekilde sonlandı. " + (Read-Shared $w.err); veri = $null } }
	if ($w.ad -eq "durum") {
		if ($r.ok) { $script:durum = $r.veri; Show-Status }
		$msg = if ($r.ok) { "Son denetim: " + (Get-Date).ToString("HH:mm") } else { "Durum okunamadı: $($r.hata)" }
		$ui.TxtIslem.Text = if ($script:sonuc) { "$($script:sonuc)   ($msg)" } else { $msg }
		Set-Busy $false
		if ($w.sonra) { Publish-Version $w.sonra }
		return
	}
	$next = ""
	if ($r.ok) {
		$v = $r.veri.surum
		$script:sonuc = switch ($w.ad) {
			"hazirla" { "v$v kuyrukta, yayınlanmayı bekliyor." }
			"yayinla" { if ($r.veri.dogrulandi) { "v$v yayında, oyuncular açılışta alacak." } else { "v$v yüklendi ama güncelleme adresi henüz göstermiyor; birazdan Yenile." } }
			"sil" { "Kuyruktan silindi." }
			"kod_al" { "Kod güncel." }
			"surum_gonder" { "Sürüm numarası v$v gönderildi." }
			"surum_esitle" { "Bu bilgisayardaki numara v$v oldu." }
			"tam_kurulum" { "Tam kurulum v$v hazır: _release\TacticalDark_$v.zip" }
		}
		if ($w.ad -eq "hazirla") { $ui.KutuNot.Text = ""; $script:sonOneri = $ui.KutuSurum.Text; if ($w.sonra) { $next = $v } }
		if ($w.ad -eq "tam_kurulum") { Start-Process explorer.exe "`"$($r.veri.klasor)`"" }
	} else {
		$script:sonuc = "$($ISLEM_AD[$w.ad]): başarısız."
		Show-Error $r.hata
	}
	Start-Work "durum" $null $next
}

function Show-Status {
	$d = $script:durum
	$ui.TxtHesap.Text = if ($d.github.yazan) { "Yayın hesabı: $($d.github.yazan)  ->  $Repo" } else { "Yayın deposu: $Repo (yayınlama yetkisi yok)" }
	$ui.TxtCanli.Text = if ($d.canli) { "v$($d.canli.surum)" } elseif ($d.github_hata) { "?" } else { "Yok" }
	$ui.TxtCanliAlt.Text = if ($d.canli) { "$(Format-Date $d.canli.tarih)`n$($d.canli.indirme) indirme, $(Format-Size $d.canli.boyut)" } elseif ($d.github_hata) { "GitHub'a ulaşılamadı" } else { "Henüz yayınlanmadı" }
	$q = @($d.kuyruk | Sort-Object { [version]$_.surum } -Descending)
	$ui.TxtKuyruk.Text = if ($q.Count) { "v$($q[0].surum)" } else { "Boş" }
	$ui.TxtKuyrukAlt.Text = if ($q.Count -gt 1) { "$($q.Count) sürüm bekliyor. En yenisini yayınlaman yeter, öncekileri de içerir." } elseif ($q.Count) { "Hazır, yayınlanmayı bekliyor" } else { "Yayınlanmayı bekleyen sürüm yok" }
	$ui.TxtYerel.Text = "v$($d.yerel.surum)"
	$ui.TxtYerelAlt.Text = "Temel paket v$($d.yerel.taban)`n" + $(if ($d.taban.var) { "Parmak izi " + $d.taban.sha256.Substring(0, 12) } else { "base dosyası yok" })
	$ui.TxtYerelAlt.ToolTip = "Yama hazırladığın bütün bilgisayarlarda bu parmak izi aynı olmalı.`n$($d.taban.sha256)"

	$ui.Uyarilar.ItemsSource = @($d.uyarilar | ForEach-Object {
		[pscustomobject]@{ metin = $_.metin; eylem = $_.eylem; dugme = $(if ($_.eylem) { $EYLEM_AD[$_.eylem] } else { "" }); gorunur = (Vis ([bool]$_.eylem)) } })

	$rows = @($q | ForEach-Object {
		$u = @($_.uyarilar) -join "`n"
		[pscustomobject]@{ surum = $_.surum; ad = "v$($_.surum)"; durum = "Kuyrukta"; renk = "#F5B841"; notlar = $_.notlar; notVar = (Vis ([bool]$_.notlar)); adres = ""
			ayrinti = "$(Format-Date $_.tarih), $(Format-Size $_.boyut)"; uyari = $u; uyariVar = (Vis ([bool]$u)); kuyrukta = "Visible"; yayinda = "Collapsed" } })
	$rows += @($d.surumler | ForEach-Object {
		$live = $d.canli -and $_.surum -eq $d.canli.surum
		$n = if ($live -and $d.canli.notlar) { $d.canli.notlar } else { $_.notlar }
		[pscustomobject]@{ surum = $_.surum; ad = "v$($_.surum)"; durum = $(if ($_.taslak) { "Taslak" } elseif ($live) { "Yayında" } else { "Eski" }); renk = $(if ($live) { "#6FCF97" } else { "#9AA3AF" })
			notlar = $n; notVar = (Vis ([bool]$n)); adres = $_.adres; ayrinti = "$(Format-Date $_.tarih), $(Format-Size $_.boyut), $($_.indirme) indirme"
			uyari = ""; uyariVar = "Collapsed"; kuyrukta = "Collapsed"; yayinda = "Visible" } })
	$ui.Liste.ItemsSource = $rows
	$ui.TxtBos.Visibility = Vis ($rows.Count -eq 0)

	# Kullanıcı numarayı elle değiştirdiyse ezme
	if (-not $ui.KutuSurum.Text -or $ui.KutuSurum.Text -eq $script:sonOneri) { $ui.KutuSurum.Text = $d.onerilen }
	$script:sonOneri = $d.onerilen

	$g = $d.git
	$ui.TxtGit.Text = if ($g.geri -or $g.ileri) { "$($g.dal): alınacak $($g.geri) commit, gönderilmemiş $($g.ileri) commit" } else { "$($g.dal): GitHub ile aynı" }
	$c = @($g.degisen)
	$ui.TxtDegisen.Text = if ($c.Count) { "$($c.Count) dosya commit'lenmedi: " + (($c | Select-Object -First 4) -join ", ") + $(if ($c.Count -gt 4) { " ..." }) } else { "Commit'lenmemiş değişiklik yok" }
	$ui.TxtDegisen.ToolTip = if ($c.Count) { $c -join "`n" } else { $null }
	$ui.TxtCommit.Text = (@($g.commitler) | Select-Object -First 6 | ForEach-Object { "$($_.tarih)  $($_.baslik)" }) -join "`n"
}

function Publish-Version([string]$V) {
	$d = $script:durum
	$q = @($d.kuyruk | Where-Object { $_.surum -eq $V })[0]
	if (-not $q) { return }
	if (-not $d.github.yazan) { Show-Error "Bu bilgisayardaki GitHub hesabının $Repo deposuna yazma izni yok. Sağ üstten GitHub girişi yap. v$V kuyrukta bekliyor."; return }
	$u = @($q.uyarilar)
	$t = "v$V yayınlansın mı?`n`nNot: $(if ($q.notlar) { $q.notlar } else { '(yok)' })`nBoyut: $(Format-Size $q.boyut)`n`nBütün oyuncular oyunu açınca bu sürümü alır. Yayınlanan sürüm geri çekilemez, ancak daha yenisiyle düzeltilir."
	if ($u.Count) { $t += "`n`nDİKKAT:`n- " + ($u -join "`n- ") }
	if (Ask $t ([bool]$u.Count)) { Start-Work "yayinla" @{ version = $V } }
}

function Open-Login {
	$old = @($script:durum.github.hesaplar)[0]
	if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { Start-Process "https://cli.github.com"; return }
	if (-not (Ask "Açılacak pencerede $Repo deposuna yazabilen GitHub hesabıyla giriş yap. Tarayıcıda başka hesap açıksa önce ondan çık.`n`nDevam edilsin mi?")) { return }
	# Yeni giriş gh'nin etkin hesabını değiştirir -> proje deposu eski hesapla çalışmaya devam etsin
	$back = if ($old -match '^[A-Za-z0-9-]+$') { " && gh auth switch --hostname github.com --user $old" } else { "" }
	Start-Process cmd.exe "/k title GitHub girisi && gh auth login --hostname github.com --git-protocol https --web$back && echo. && echo Tamam. Bu pencereyi kapatip uygulamada Yenile'ye bas."
}

function Invoke-Action([string]$A) {
	switch ($A) {
		"giris" { Open-Login }
		"kod_al" { Start-Work "kod_al" }
		"surum_esitle" { Start-Work "surum_esitle" }
		"surum_gonder" {
			$n = $script:durum.git.ileri
			$t = "Yalnızca data/version.json commit'lenip push edilecek."
			if ($n) { $t += "`nDaha önce göndermediğin $n commit de birlikte gider." }
			$other = @($script:durum.git.degisen | Where-Object { $_ -ne "data/version.json" }).Count
			if ($other) { $t += "`n`nCommit'lenmemiş diğer $other dosya GİTMEZ, onları ayrıca commit'le." }
			if (Ask "$t`n`nDevam edilsin mi?") { Start-Work "surum_gonder" }
		}
	}
}

function Get-VersionBox {
	$v = $ui.KutuSurum.Text.Trim()
	if ($v -notmatch '^\d+\.\d+\.\d+$') { Show-Error "Sürüm numarası 0.1.2 gibi üç sayıdan oluşmalı."; return "" }
	return $v
}

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(300)
$timer.Add_Tick({
	try { if ($script:is.surec.HasExited) { Complete-Work } else { Update-Log } }
	catch { $timer.Stop(); $script:is = $null; Set-Busy $false; $ui.TxtIslem.Text = "Hata: $($_.Exception.Message)" }
})

$ui.BtnYenile.Add_Click({ $script:sonuc = ""; Start-Work "durum" })
$ui.BtnGithub.Add_Click({ Start-Process "https://github.com/$Repo/releases" })
$ui.BtnGiris.Add_Click({ Open-Login })
$ui.BtnKodAl.Add_Click({ Invoke-Action "kod_al" })
$ui.BtnGunluk.Add_Click({
	$show = $ui.Gunluk.Visibility -ne "Visible"
	$ui.Gunluk.Visibility = Vis $show
	$ui.BtnGunluk.Content = if ($show) { "Günlüğü gizle" } else { "Günlüğü göster" }
})
$ui.BtnKisayol.Add_Click({
	$l = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath("Desktop")) "TacticalDark Surum Yoneticisi.lnk"))
	$l.TargetPath = "$env:SystemRoot\System32\wscript.exe"
	$l.Arguments = "`"$tools\SurumYoneticisi.vbs`""
	$l.WorkingDirectory = $root
	$ico = Join-Path $env:SystemRoot "System32\imageres.dll"
	$l.IconLocation = "$ico,1"
	$l.Save()
	$ui.TxtIslem.Text = "Kısayol masaüstüne eklendi."
})
$ui.BtnHazirla.Add_Click({
	$v = Get-VersionBox; if (-not $v) { return }
	if (-not $ui.KutuNot.Text.Trim() -and -not (Ask "Değişiklik notu boş. Yine de hazırlansın mı?")) { return }
	$d = $script:durum
	$stale = $d.canli -and ([version]$d.yerel.surum -lt [version]$d.canli.surum)
	if ($stale -and -not (Ask "Yayındaki v$($d.canli.surum) başka bir bilgisayardan çıktı. O sürümün kodu burada yoksa yeni yama onun değişikliklerini geri alır.`n`nYine de hazırlansın mı? (Hazırlamak yayınlamaz.)" $true)) { return }
	Start-Work "hazirla" @{ version = $v; notes = $ui.KutuNot.Text.Trim() } $(if ($ui.SecHemen.IsChecked) { "sor" } else { "" })
})
$ui.BtnTam.Add_Click({
	$v = Get-VersionBox; if (-not $v) { return }
	if (Ask "v$v için TAM KURULUM paketi hazırlansın mı?`n`nBu yalnızca motor, eklenti (DLL) veya project.godot değişince gerekir. Zip'i arkadaşlarına yeniden göndermen gerekir; sonraki yamalar eski paketi kuranlara inmez." $true) { Start-Work "tam_kurulum" @{ version = $v } }
})
$ui.Uyarilar.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{ param($s, $e) Invoke-Action "$($e.OriginalSource.Tag)" })
$ui.Liste.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
	param($s, $e)
	$row = $e.OriginalSource.DataContext
	switch ("$($e.OriginalSource.Tag)") {
		"yayinla" { Publish-Version $row.surum }
		"ac" { if ($row.adres -like "https://github.com/*") { Start-Process $row.adres } }
		"sil" { if (Ask "v$($row.surum) kuyruktan silinsin mi? Dosyaları Geri Dönüşüm Kutusu'na taşınır.") { Start-Work "sil" @{ version = $row.surum } } }
	}
})
$win.Add_Closing({
	param($s, $e)
	if ($script:is -and $script:is.ad -ne "durum") {
		$e.Cancel = $true
		$null = [Windows.MessageBox]::Show($win, "$($ISLEM_AD[$script:is.ad]). Bitmesini bekle, yarıda kalmasın.", "Sürüm Yöneticisi")
	}
})
$win.Add_Closed({ $timer.Stop(); try { Remove-Item -Recurse -Force $tmp -ErrorAction Stop } catch {} })
$win.Add_ContentRendered({ if (-not $script:is -and -not $script:durum) { Start-Work "durum" } })

if ($TestResim) {
	$shot = New-Object Windows.Threading.DispatcherTimer
	$shot.Interval = [TimeSpan]::FromSeconds(1)
	$shot.Add_Tick({
		if ($script:is -or -not $script:durum) { return }
		$shot.Stop()
		$c = $win.Content
		$bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap([int]($c.ActualWidth + 40), [int]($c.ActualHeight + 40), 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
		$bmp.Render($win)
		$enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
		$enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
		$fs = [IO.File]::Create($TestResim); $enc.Save($fs); $fs.Close()
		$win.Close()
	})
	$shot.Start()
}
$null = $win.ShowDialog()
