# TacticalDark — Kapsamlı Oyun Yapısı ve Tanıtım Videosu Kurgu Rehberi

> **Stüdyo:** DizzGames  
> **Motor & Teknoloji:** Godot 4.7 (Vulkan Forward+), Jolt Physics 3D, ENet Çok Oyunculu Mimari  
> **Tür:** 4 Takımlı / Herkes Tek 3D Top-Down Taktiksel Askeri Gerilim Nişancısı  
> **Slogan:** *"Görmek için ışık lazım. Işık seni görünür yapar."*

---

## 1. Oyunun Özü ve Çekirdek Fantezisi

**TacticalDark**, zifiri karanlık operasyon bölgelerinde geçen, görüş ve gizlilik ikilemi üzerine kurulu rekabetçi bir 3D top-down taktik nişancı oyunudur.

- **Temel Gerilim (Işık = Bilgi ve Tehdit):** Haritalar bilerek zifiri karanlıktır. Oyuncu önünü yalnızca el fenerinin sıcak konisiyle ve seyrek/titreyen duvar lambalarıyla görür; ancak el fenerinin ışığı ve turuncu halesi (`Halo`) rakip takımlara konumunu anında ele verir.
- **Amaç Odaklı Rekabet:** Standart modda öldürmek tek başına maçı kazandırmaz; haritada her maç rastgele noktalarda doğan ve **yalnızca yaklaşınca görünür olan (`ProximityReveal`)** erişim kartını bulup **tahliye noktasına (`▲ ÇIKIŞ`)** ulaştırmak ve çember içinde **5 saniye hayatta kalmak** gerekir.

---

## 2. Oyun Akışı ve Sistem Mimarisi

```
Ana Menü (3D Cam Kartlar / Profil / Oda Kur)
   │
   ▼
Lobi (4 Takım: ● Mavi, ▲ Kırmızı, ■ Yeşil, ◆ Sarı · Bot Ekleme · Oda Ayarları · Oda Kodu)
   │
   ▼
Operatör Seçimi (3D Hangarda 5 Karakter V-Dizilimi · Takım İçi Tekil Sınıf Seçimi)
   │
   ▼
Isınma & Yükleme Eşitleme (CS Tarzı Herkes Hazır Olana Kadar Serbest Isınma + 10 sn Geri Sayım)
   │
   ▼
Canlı Operasyon (Keşif → Çatışma & Özel Güçler → Kart Ele Geçirme → 5 sn Tahliye Kilidi)
   │
   ▼
Maç Sonu Sunumu (Zafer / MVP Kartları + Kalem Kalem Animasyonlu XP Sayacı & Seviye Atlama)
```

### Teknik Altyapı Öne Çıkanlar
| Katman | Mimari Yapı |
|---|---|
| **Görüntüleme & Işık** | Godot 4.7 Forward+, ACES Tonemapping, SSAO, Glow, Dinamik Gölge LOD Sistemi (20 oyuncuda akıcı FPS), CS tarzı `FogVolume` hacimsel sis ve görüş engelleyen çatı/ağaç saydamlaştırma |
| **Fizik & İskelet** | 3D **Jolt Physics**, 0.42 m otomatik basamak çıkma, kapsül çarpışma; `UpperBodyLayer` + `SpineTwistModifier` + `HandRifle` ile alt gövde koşarken üst gövdenin fareye dönmesi |
| **Çok Oyunculu Ağ** | ENet (Port 7777, 20 oyuncuya kadar), UDP LAN Otomatik Oda Keşfi (Port 7778–7781), 7 Haneli **Oda Kodu** sistemi ve **Kesintisiz Host Migration** (kurucu düşse bile maç kaldığı konum/skordan devam eder) |
| **Yapay Zekâ (Botlar)** | `BotNav` ızgara yol bulma + `BotBrain` durum makinesi (`WANDER`, `GO_CARD`, `CARRY`, `ESCORT`, `HUNT`, `FIGHT`), 3 zorluk seviyesi (`Kolay`, `Orta`, `Zor`), kademeli harita bilgisi |
| **Arayüz Kimliği** | *"Sis & Cam"* v2 (BF1 esintili saydam füme cam + sodyum kehribarı `#FFBD52`), 3D Etkileşimli Menü Kartları (`MenuCards3D`) ve **Alan Wake esintili çerçevesiz oyun içi HUD** (atan anatomik kalp, tek tek eksilen mermi dizisi, siluet dayanıklılık göstergeleri) |

---

## 3. Oyun Modları ve Özelleştirilebilir Oda Kuralları

| Kural / Mod | Seçenekler | Oynanış Etkisi |
|---|---|---|
| **Takım Düzeni** | **Takımlı** (`2v2v2v2` – `5v5v5v5`) / **Ölüm Maçı** (`Herkes Tek`) | 4 takımlı taktik savaş ya da herkesin tek başına yarıştığı 20 kişilik kaos |
| **Kazanma Koşulu** | **Kartlı** (`1–3 Kart`) / **Süreli** (`3–30 dk`) | Çoklu kartta takımın tüm kartları aynı anda taşıyıp çemberde 5 sn (DM'de 3.5 sn) tutması gerekir; sürelide en yüksek skor kazanır |
| **Silah Kuralı** | **Normal** / **Sadece Bıçak** | Bıçak modunda tüfekler kalkar, hareket hızı `%15` artar, yakın temas suikast maçına dönüşür |
| **Özel Güçler** | **Açık** / **Kapalı** | Harita köşelerinde beliren ve maç başı verilen taktik güçleri tamamen açıp kapatabilme |

---

## 4. Beş Benzersiz Operatör Sınıfı

Her takımda bir operatör sınıfı **yalnızca bir kez** seçilebilir; tüm sınıflar özel 3D gövde ve silah modellerine sahiptir:

| Operatör | Rol | Can | Hız | Özel Silah & Mekanik | Başlangıç Gücü |
|---|---|---|---|---|---|
| **TANK** | Ön Hat / Kart Taşıyıcı | `150` | `5.5` | Ağır Otomatik Tüfek (30 mermi, orta menzil, yüksek baskı ateşi) | El Bombası |
| **VISIONER** | Keşif / Öncü | `100` | `8.0` | Dengeli Karabina (28 mermi, hızlı şarjör, yüksek isabet) | Uydu Taraması |
| **RUNNER** | Hızlı Sızma | `75` | `10.0` | Çok Hızlı SMG (40 mermi, 1.2 sn şarjör, yakın mesafe eritme) | Sis Bombası |
| **SNIPER** | Uzun Menzil | `80` | `7.0` | Sürgülü Keskin Nişancı Tüfeği (**18 m içinde tek atışta infaz**, **1 duvar delme**, 400 m menzil) | Flaş Bombası |
| **MEDIC** | Destek / Sigorta | `110` | `7.5` | Yarı Otomatik Marksman Tüfeği (45 hasar, isabetli; **nişan aldığı yaralı takım arkadaşını iyileştirir**) | Sağlık Kiti |

---

## 5. Hareket, Gizlilik ve Yakın Dövüş Mekanikleri

1. **Kontrollü Yürüyüş & Koşu (`Shift`):** Yürüyüş sessizdir; koşu `4 sn` dayanıklılık harcar ve ayak sesleriyle karanlıkta yerini belli eder.
2. **Mermi Geçirmez Taktik Çömelme (`Ctrl`):** En fazla `3 sn` sürer; çömelmiş operatörün **üzerinden normal tüfek mermileri hasarsız geçer** (refleks savunması; bomba, bıçak ve özel silah çömelmeyi deler).
3. **Akrobatik Takla (`Ctrl + Space`):** Nişan yönüne göre **İleri Takla (`FrontFlip`, 5 m)** veya **Geri Takla (`BackFlip`, 2.6 m)** atarak ateş hattından çıkma.
4. **Zıplama (`Space`):** Metro ray çukuru, liman rıhtımı, sandık ve siperlere tırmanma (`~1.15 m`).
5. **Taktik Fener Kapatma (`F`):** En fazla `2 sn` boyunca el fenerini ve halesini tamamen söndürerek zifiri karanlıkta görünmeden pusu kurma veya köşe dönme (`10 sn` batarya dolumu).
6. **Bıçaklama (`V` / Sağ Tık):** Her an hamle yaparak önden `55 hasar`, rakibin **arkasından tek vuruşta suikast** (`Backstab` + ekstra XP).

---

## 6. Dokuz Taktik Özel Güç (`Q` Slotu)

Haritanın kuytu köşelerinde kısa süreli doğan güçler:
1. **El Bombası (`BOMBA`):** Siper arkası ve çömelmiş rakipleri çıkaran alan patlaması + kamera sarsıntısı.
2. **Sağlık Kiti (`SAĞLIK`):** Anında can yenileme (Medic takım arkadaşına atabilir).
3. **Uydu Taraması (`UYDU`):** `8 sn` boyunca minimapte tüm oyuncuları ve kart taşıyıcısını açığa çıkarır.
4. **Flaş Bombası (`FLAŞ`):** Bakış açısı ve mesafeye göre ekranı bembeyaz yapan körlük + kulak çınlaması (`tinnitus`).
5. **Hacimsel Sis Bombası (`SİS`):** `15 sn` süren, fener ışığını kıran ve radardan gizleyen gerçekçi 3D duman kütlesi.
6. **Ayı Kapanı (`TUZAK`):** Karanlık geçitlere bırakılır; basan düşmanı hareketsiz kilitler ve kanatır.
7. **Görünmezlik (`GÖRÜNMEZLİK`):** `6 sn` boyunca rakiplerden ve uydudan tamamen gizler (müttefikler mor titreşim görür; ateş/bıçak anında bozar).
8. **Özel Silah (`ÖZEL SİLAH`):** `Q` ile kırmızı lazer nişangahı açılır; **tek mermi, 999 hasar, sınırsız menzil, duvarları ve çömelmeyi deler**.
9. **Tuzak Çözücü (`TUZAK ÇÖZÜCÜ`):** Ayı kapanına yakalanınca takım arkadaşını beklemeden `3 sn`'de kendi kendini kurtarır.

---

## 7. Kalıcı Profil, Yükseltme Ağaçları ve 11 Operasyon Bölgesi

- **Kalıcı XP & Seviye:** Öldürme, kart taşıma, müttefik iyileştirme, tuzaktan kurtarma ve zafer/MVP ödülleriyle kazanılır.
- **Karakter Gelişimi:** 5 operatörün her biri için ayrı `Can`, `Hız`, `Hasar`, `Silah` ve `Dayanıklılık` barları (5×5 seviye).
- **Hesap Geneli Güç Ağaçları:** `Bomba`, `Sağlık`, `Uydu`, `Flaş`, `Sis` ve `Tuzak` için tüm karakterlerde geçerli dallanan yetenek ağaçları (`Kısa Fitil`, `Geniş Patlama`, `Radar Örtüsü`, `Acil Müdahale` vb.).
- **İstatistik & Analiz:** Karakter bazlı K/D, kazanma oranı ve otomatik performans içgörüleri.
- **11 v3 Harita:**
  1. `Labirent v3` (5v5v5v5 — Klasik beton koridorlar & sodyum lambaları)
  2. `Elçilik Kompleksi v3` (4v4v4v4 — Bina içi ve avlu çatışmaları)
  3. `Yeraltı Kuantum Labirenti v3` (5v5v5v5 — Sekizgen yüksek teknoloji tesisi)
  4. `Çöl Kargo Uçağı Enkazı v3` (5v5v5v5 — Parçalanmış gövde & kum tepeleri)
  5. `Çöl İleri Karakolu v3.1` (5v5v5v5 — Hangarlar ve açık nişancı hatları)
  6. `Gece Orman Radar Üssü v3` (4v4v4v4 — Ağaç altı gizlilik & radar kubbesi)
  7. `Orman Kereste Kampı v3.1` (5v5v5v5 — Geniş gece ormanı & tomruk siperleri)
  8. `Karantina Hastanesi v3` (3v3v3v3 — Dar koğuşlar & yakın temas gerilim)
  9. `Yeraltı Metro İstasyonu v3` (4v4v4v4 — Ray çukurları, peronlar & titreyen floresanlar)
  10. `Lojistik Depo Labirenti v3` (4v4v4v4 — Yüksek raf koridorları & merkez yükleme alanı)
  11. `Gece Konteyner Limanı v3` (5v5v5v5 — Konteyner labirenti & su kenarı rıhtımlar)

---

## 8. Kapsamlı Tanıtım Videosu (Trailer) Kurgu Rehberi & Storyboard

Önerilen ideal fragman süresi **55 – 75 saniye** (1920×1080 @ 60 FPS). Üretilen tüm ekran görüntüleri `Tanitim_Medya/Ekran_Goruntuleri/` altında, 60 FPS sesli videolar ise `Tanitim_Medya/Video_Kayitlari/` altındadır.

| Zaman | Bölüm / Ritim | Kullanılacak Video & Görseller | Ekranda Belirecek Başlık (Text Card) | Ses & Kurgu Notu |
|---|---|---|---|---|
| **00:00 – 00:07** | **1. Atmosferik Açılış (Hook)** | `Klip_01_AnaMenu_3D_Kartlar_ve_Fener.mp4` + `01_AnaMenu_3D_Taktik_Kartlar.png` | *"ZİFİRİ KARANLIKTA YALNIZCA EL FENERİN VAR."* | Derin bas uğultu + fener açma klik sesi (`fener-acma-kapama.mp3`) ile 3D kartların parlaması |
| **00:07 – 00:14** | **2. Gerilim ve Pusu** | `Klip_03_Labirent_Karanlik_Fener_ve_Pusu.mp4` + `08_Labirent_Karanlik_Fener_Kesfi.png` | *"GÖRMEK İÇİN IŞIK LAZIM. IŞIK SENİ GÖRÜNÜR YAPAR."* | Operatör `[F]` ile feneri kapatınca müzik bir an susar; fener tekrar yandığında ilk tüfek ateşiyle ana ritim patlar |
| **00:14 – 00:21** | **3. 5 Operatör & Özel Tim** | `Klip_02_3D_Operator_Tim_Secimi.mp4` + `07_5_Operator_Yakin_Plan_Vitrin.png` + `04_Karakter_Secimi_3D_Tim_Dizilimi.png` | *"5 BENZERSİZ OPERATÖR · 4 TAKIM · 20 OYUNCU"* | Her müzik vuruşunda spot ışığı sıradaki operatöre (`Tank → Visioner → Runner → Sniper → Medic`) kilitlenir |
| **00:21 – 00:29** | **4. Taktik Hareket & Fizik** | `Klip_04_Metro_Hacimsel_Sis_Bomba_ve_Takla.mp4` + `09_Depo...png` + `10_Metro...png` | *"SİSİN İÇİNDE SIZ · TAKLA AT · MERMİLERDEN SIYRIL"* | Hacimsel sis bulutu, el bombası şok dalgası, ileri takla ve çömelerek mermilerden kaçış anları hızlı kesmelerle verilir |
| **00:29 – 00:37** | **5. Ölümcül Özel Güçler** | `Klip_05_Kuantum_Gorunmezlik_Bicak_ve_Lazer.mp4` + `11_Kuantum_Gorunmezlik_ve_Ozel_Lazer_Silah.png` | *"9 TAKTİK GÜÇ: GÖRÜNMEZLİK · SUİKast · DUVAR DELEN LAZER"* | Görünmezlikten çıkıp arkadan bıçaklama vuruşu + karanlığı yaran kırmızı lazerin tek atışlık infaz sesi |
| **00:37 – 00:45** | **6. 11 Operasyon Bölgesi (Sinematik B-Roll)** | `Klip_06_Harita_Turu_Sinematik_Montaj_HUDsuz.mp4` + `14_Col...png`, `15_Orman...png`, `16_Hastane...png` | *"ÇÖLDEN LİMANA 11 FARKLI GECE OPERASYONU"* | HUD'suz temiz sinematik kamera kaymaları; büyük tipografi geçişleri için ideal arka plan |
| **00:45 – 00:53** | **7. Hedef: Kart & 5 Saniye Tahliye** | `Klip_07_Depo_Kart_Alma_ve_Tahliye_Savunmasi.mp4` + `12_Elcilik_Kart_Alma_ve_3D_Kart_Gostergesi.png` + `13_Depo_Tahliye_Noktasi_Kapi_Kilidi.png` | *"KARTI ELE GEÇİR · ÇEMBERDE 5 SANİYE HAYATTA KAL"* | Hızlanan kapı kilidi bip sesleri (`unlock_ticks`) fragmanın gerilimini zirveye taşır |
| **00:53 – 01:02** | **8. 20 Kişilik Doruk Noktası, İlerleme & Final** | `Klip_08_Liman_20Kisi_OlumMaci_ve_Zafer.mp4` + `05_Profil...png`, `06_Profil...png`, `18_Mac_Sonu...png` | **"TACTICAL DARK — ÇOK YAKINDA / İSTEK LİSTESİNE EKLE"** | 20 kişilik çatışma kaosu → `ZAFER` ekranı kıvılcım patlaması ve logo kapanışı |

> **Hazır Önizleme:** Tüm bu 8 klibin oyun içi sesler ve arka plan müziğiyle birleştirilmiş örnek akışı `Tanitim_Medya/Video_Kayitlari/00_Ornek_Derlenmis_Tanitim_Fragmani.mp4` dosyasında hazır olarak da sunulmuştur.
