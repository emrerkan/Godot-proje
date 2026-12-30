# Sesli Sohbet Planı

Durum: **LAN + Steam sesi, ses/yazı susturma, TAB tablosu KODLANDI (2026-12-30; iki gerçek bilgisayarla denenmedi — Steam yolu yalnız sahte nesneyle test edildi; arayüz kullanıcı onayı bekliyor). Mikrofon testi düğmesi ve yük testi (aşama 4) yapılmadı.** Kod: `scenes/audio/VoiceChat.gd`, `VoiceCodec.gd`; test `tools/test_voice.gd`. Claude, Codex ve Antigravity ile iki turda hazırlandı; ardından kullanıcı
LAN, ölüm maçı ve lobi kurallarını belirledi. LAN yolu (ADPCM) bu karardan sonra eklendi, diğer iki danışman onu görmedi.
"ÖLÇÜLECEK" yazan maddeler henüz varsayımdır.

## 1. Kararlar

### Kim kimi duyar (kullanıcı kararı)

| Durum | Duyulan |
|---|---|
| Lobi, takım seçen | Kendi takımı |
| Lobi, takım seçmeyen | Takım seçmeyen diğerleri |
| Karakter seçimi, ısınma, maç | Yalnız kendi takımı |
| Ölüm maçı | Herkes herkesi |
| Ölü oyuncu (her modda) | Dinler, konuşamaz (doğana kadar, 3 sn) |
| Maç sonu | Maçtaki kural sürer |

Lobide takım değişince ses grubu anında değişir. Ses her yerde **konumsuzdur**: yakınlık sesi karanlıkta ve görünmezlikte konumu ele verir.
Ölünün konuşması kapalı, çünkü kamera öldüreni izliyor; konuşsa yerini anında söylerdi.

### Diğer kararlar

| Konu | Karar | Neden |
|---|---|---|
| Steam odaları | **Steam Voice** (mevcut GodotSteam eklentisi) | Yeni DLL yok, yamayla dağıtılır, sıkıştırma hazır |
| LAN odaları | Godot mikrofon girişi + kodla yazılmış **IMA ADPCM** (16 kHz mono, 64 kbps) | Yine DLL ve tam kurulum yok; daha çok veri ama yerel ağda sorun değil |
| Tuş | **C, basılı tut** | Boş tuş. Sol Alt elendi: Alt+Space (zıplama) pencerede Windows menüsünü açar |
| Açık mikrofon | İlk sürümde yok | Klavye/ortam gürültüsü, gizlilik, gereksiz trafik |
| Eşzamanlı konuşan | **SINIR YOK** (kullanıcı kararı, 2026-12-30) | Grupta herkes aynı anda konuşabilir |
| Kısma | **YOK** (kullanıcı kararı): konuşma hiçbir sesi otomatik kısmaz | İsteyen AYARLAR → SES'ten kendisi kısar |
| Hat dolarsa | Önce ses paketi atılır, oyun hareketi korunur | Ses kesik gelir ama oyun takılmaz |
| Kayıt | Hiç tutulmaz (disk, log, sohbet geçmişi, migration) | KVKK |

İki yolda yalnız yakalama ve sıkıştırma farklıdır; ağ, kurallar, tampon, oynatma ve arayüz ortaktır. LAN sesi internet üzerinden
(Tailscale) yetersiz kalırsa ADPCM adımı Opus eklentisiyle değiştirilir; o zaman bir defalık tam kurulum gerekir.

## 2. Akış

```
C basılı → Steam: getVoice | LAN: get_input_frames → 16 kHz mono → ADPCM → host'a RPC
host: kimlik + ses grubu + kötüye kullanım sınırı → yalnız yetkili alıcılara RPC
alıcı: susturulmuş mu → tampon → çöz (Steam | ADPCM) → AudioStreamGenerator → "Voice" kanalı
```

**Yeni dosya** `scenes/audio/VoiceChat.gd`: `NetworkManager._ready` içinde "VoiceChat" adıyla çocuk düğüm olarak eklenir.
Ad SABİT (RPC yolu), sahne geçişinde yaşar. Steam çağrıları `SteamManager` içinde dinamik sarmalayıcı olarak kalır.

- **Yakalama (Steam):** kayıt açıkken her karede `getAvailableVoice` / `getVoice`. C bırakılınca `stopVoiceRecording`, ama `getVoice`
  "kayıt yok" sonucu verene kadar okumaya DEVAM edilir; yoksa cümlenin sonu kesilir. Mikrofon cihazı Steam'in ayarından seçilir.
- **Yakalama (LAN):** `AudioServer.set_input_device_active` + `get_input_frames`. `audio/driver/enable_input` projede kapalı; çalışırken
  `ProjectSettings` ile açmak motorun ayar kontrolünü geçiyor, gerçek sürücüde (WASAPI) ÖLÇÜLDÜ, çalışıyor: `project.godot` DEĞİŞMEZ.
  Ölçüm (2026-12-30, tek bilgisayar, 5 sn gerçek konuşma, 48 kHz): açma çağrısı ana iş parçacığını **282 ms DONDURUYOR**, ilk ses ~320 ms'de; sonra en uzun veri arası 14 ms.
  ADPCM 64,8 kbps (başlıksız), kodla+çöz 0,23 ms/paket, SNR 34,6 dB. Bu yüzden mikrofon maç içinde ilk C'de AÇILMAMALI → kullanıcı kararı: ODAYA GİRERKEN açılır.
  Oda boyunca açık kalır, C basılı değilken okunan veri atılır.
  Gürültü ve yankı bastırma yok. Her ADPCM paketi kendi başlangıç durumunu taşır; kayıp paket sonrakini bozmaz.
- **Paket:** ~40 ms'de bir `(seq, veri)`, `unreliable`. Konuşan kimliğini host ekler, istemcinin yazdığına güvenilmez.
- **Oynatma:** konuşan başına bir `AudioStreamPlayer` (3D DEĞİL). Hız Steam'de `getVoiceOptimalSampleRate()`, LAN'da 16 kHz.
  80 ms ön dolum, 200 ms üst sınır (aşarsa yeni paket atılır), kayıpta kısa sönümlü sessizlik.
- **Ayar:** `GameSettings.AUDIO_BUSES` ve `DEFAULTS`'a `Voice` / `vol_Voice` (0.8).

## 3. Host yükü (tahmin)

Alıcı başına, başlıklar dahil Steam ~32 kbps, LAN ~80 kbps varsayımıyla (ÖLÇÜLECEK):

| Durum | Steam | LAN |
|---|---:|---:|
| 1 kişi konuşuyor, 4 takım arkadaşı | 128 kbps | 320 kbps |
| Takım modu, 20 kişinin hepsi aynı anda | ~2,4 Mbps | ~6 Mbps |
| Ölüm maçı, 5 kişi aynı anda | ~3 Mbps | ~7,5 Mbps |
| Ölüm maçı, 20 kişinin hepsi aynı anda (en kötü) | ~11,5 Mbps | ~29 Mbps |

Konuşan sayısı sınırı YOK. Yalnız host'un hattı gerçekten dolduğunda ses paketi atılır, oyun paketi bekletilmez. Hattın dolduğunun nasıl
anlaşılacağı (gönderim kuyruğu, ping artışı) aşama 0'da belirlenir.

## 4. Host kuralları

1. Gönderen = `get_remote_sender_id()`; `players` içinde olmalı, `is_bot` olmamalı.
2. Alıcıları yalnız host seçer: ölüm maçı sürerken herkes, yoksa aynı `team_id`; takımsızlar (-1) kendi grubu. Ölünün paketi atılır.
   "Herkese yolla, istemci süzsün" YOK: rakip dinleyebilir.
3. Oyuncu başına paket/sn VE **bayt/sn** sınırı, normal konuşmanın üstünde: yalnız hileli istemcinin host'u boğmasını önler, konuşmayı kısıtlamaz.
4. Botlara `rpc_id` atılmaz.
5. Kişisel susturma sesi VE yazılı sohbeti kapsar (kullanıcı kararı). Ayrıntısı ayrı tasarlanacak (§8).

Bilinen sınır: host bütün takımların sesini taşır. Oyunu değiştirilmiş bir host rakibi dinleyebilir; bu, oyunun host'a güvenen genel yapısıyla aynı risktir.

## 5. Arayüz

- **HUD:** sohbet kutusunun üstünde konuşanın adı + küçük telsiz ikonu, yalnız duyduğun grup için. Kendi yayınında mikrofon seviyesi.
  Karakterin üstünde ve haritada işaret yok. Emoji yok (`IconSet` ikonu).
- **Lobi:** oyuncu satırında konuşma ışığı. **Susturma arayüzü ayrı tasarlanacak** (not: TAB tablosu basılı tutularak açılıyor, tıklamaya uygun değil).
- **AYARLAR → SES:** sesli sohbet açık/kapalı, konuşma sesi, LAN için mikrofon cihazı, mikrofon testi (yalnız kendine geri çalar).
- **Mikrofon izni:** oyun ilk açıldığında ana menüde bir kez sorulur: ses canlı aktarılır, kaydedilmez, kimler duyar. İzin verilmeden mikrofon
  hiç açılmaz; reddeden yine duyar, kararını AYARLAR → SES'ten değiştirebilir.
- Yeni metinler `LangEN.gd`'ye de eklenir.

**Yayının hemen kesileceği durumlar:** sohbete yazma, ESC menüsü, pencerenin odağı kaybetmesi, ölüm, sahne geçişi, bağlantı kopması, çıkış.
Odadan çıkınca ve sesli sohbet kapatılınca mikrofon cihazı da bırakılır.

**Host ayrılırsa:** Steam'de oyun zaten menüye dönüyor, ses de kapanır. LAN'da tamponlar silinir, yeni host'a bağlanınca ses aynı takım grubuyla sürer.

## 6. Önce ölçülecek riskler

   **CEVAP (2026-12-30, GodotSteam v4.24-gde kaynağı okundu):** (1) kanallar ayrı lane olarak gidiyor, varsayılan 4'te yalnız 0-2 geçerli → ses kanal 2, `unreliable` korunuyor. (2) DOĞRU: `unreliable_ordered` reliable gidiyor; hareket paketi düzeltmesi AÇIK. Gecikme etkisi gerçek hatta ölçülmedi.

1. **Steam'de ses kanalı ayrı olmayabilir.** İncelenen açık kaynak `SteamMultiplayerPeer` (expressobits) RPC kanal numarasını yok sayıyor.
   Kullandığımız GodotSteam 4.24 sürümünde aynı mı, ÖLÇÜLECEK. Aynıysa yoğun ses, oyun paketlerini geciktirebilir; konuşan sınırı olmadığı için bu ölçüm daha önemli.
2. **Hareket paketleri Steam'de zaten "reliable" gidiyor olabilir.** Aynı kaynak `unreliable_ordered`'ı reliable'a çeviriyor;
   `Player._broadcast_state` bu modu kullanıyor. Doğruysa sesten bağımsız olarak bugünkü takılmaların da nedeni olabilir.
   Çözüm: `unreliable` + kendi sıra numaramız. Ses eklenmeden ÖNCE bakılmalı.
3. LAN'da mikrofonun çalışırken açılabilmesi. (ADPCM süresi ÖLÇÜLDÜ, 2026-12-30, geliştirme bilgisayarı: 40 ms'lik paket 324 bayt, kodlama ~0,3 ms,
   çözme ~0,24 ms → 5 kişi konuşurken 60 FPS'te kare başına ~0,5 ms, 19 kişi konuşurken ~1,9 ms. Kayıp paket sonrakini bozmuyor. Kalite yalnız yapay sinyalle ölçüldü.)
4. Steam Voice'un gerçek bayt/sn değeri, bir paket kaybolunca sonrakinin düzgün çözülüp çözülmediği, AppID 480 ile çalışması.

## 7. Aşamalar

| Aşama | İş | Bitti sayılması için |
|---|---|---|
| 0 Ölçüm | Tek PC'de iki yolla kaydet-çöz-çal; iki PC + iki Steam hesabıyla sahte ses paketi | §6 cevaplandı, ping artışı < 10 ms |
| 1 Çekirdek | `VoiceChat.gd`, C tuşu, LAN ve Steam yolu, takım yönlendirme, `Voice` kanalı | İki PC'de LAN'da ve Steam'de anlaşılır konuşma, gecikme < 250 ms |
| 2 Kurallar | Ölü, ölüm maçı, lobi grupları (takımlı/takımsız), kötüye kullanım sınırı, susturma, onay | Grup dışına giden ses paketi 0 |
| 3 Arayüz | HUD, lobi, ESC, ayarlar, çeviri | Ekran görüntüsüyle kullanıcı onayı |
| 4 Yük | 20 kişinin hepsi konuşurken sahte trafik, %5 paket kaybı, LAN'da host değişimi | Hareketin takılmadığı en yüksek konuşan sayısı belli |

Otomatik test `tools/test_voice.gd`: mikrofonsuz, sahte baytlarla yönlendirme, bot, ölü, ölüm maçı, takımsız grup, takım değişimi,
ADPCM gidiş-dönüş ve kötüye kullanım sınırı. LAN yolu aynı bilgisayarda iki süreçle denenir; Steam ses testi iki bilgisayar ister.

## 8. Kullanıcı onayı

**Onaylandı:** §1 "Kim kimi duyar" tablosu (maç sonu dahil), LAN'da ses olması, konuşan sınırı olmaması,
C'ye basılı tutarak konuşma, otomatik kısma olmaması, iznin oyuna başlarken sorulması, susturmanın ses + yazıyı kapsaması.
**Seçimi Claude'a bırakıldı:** LAN'da ADPCM (tam kurulum istemez, hızı ölçüldü), hat dolunca oyunun önceliği.

**Susturma tasarımı** (`UI-Design/susturma_lobi_ve_tab_tablosu.html`; önceki üç seçenek `ses_ve_yazi_susturma_tasarimlari.html`):
- Kullanıcının yönü: lobide oyuncu satırının üstüne gelince düğmeler; maçta TAB'a basınca fare serbest, düğmeler skor tablosunda.
- **Tasarım onaylandı** (2026-12-30). Kullanıcı kararı: ölüm maçında tablo 20 oyuncunun HEPSİNİ tek listede gösterir (eski "yalnız ilk 5 + sen"
  kuralı kalkar); satır 44 → 32 px, kutu 1076 × ~780.
- Tasarımla birlikte: TAB açıkken yürüme sürer, ateş/bıçak kapanır (`PowerWheel` ile aynı); ses ve yazı ayrı düğme; takımlı modda rakipte yalnız yazı; botta düğme yok; susturulan görmez; Steam'de kalıcı,
  LAN'da oda boyunca; susturulanın eski mesajları da gizlenir.
- Kod notu: `Scoreboard.refresh()` her veri değişiminde satırları baştan kuruyor ve `_ignore_mouse` fareyi kapatıyor. Düğmeler gelince
  satırlar yerinde güncellenmeli, yoksa ping her saniye yenilenince tıklama kaçar. Öldürme sırası değişince hücre yer değiştirmesin (TAB açıkken sıra sabit).

## Kaynaklar

- Steamworks: https://partner.steamgames.com/doc/features/voice · https://partner.steamgames.com/doc/api/ISteamUser
- GodotSteam: https://godotsteam.com/classes/user/ (`getVoice` → `result, written, buffer`; `decompressVoice` → `result, size, uncompressed`; eğitim sayfası `size` diyor, çalışırken doğrula)
- Eş kaynağı: https://github.com/expressobits/steam-multiplayer-peer
