# Sesli Sohbet Planı

Durum: **TASARIM, kod yazılmadı** (2026-12-29). Claude, Codex ve Antigravity ile iki turda hazırlandı; ardından kullanıcı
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
| Kısma | Yalnız müzik −6 dB | Adım, silah ve kilit sesleri bu oyunda bilgidir |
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
  `ProjectSettings` ile açmak motorun ayar kontrolünü geçiyor, gerçek ses sürücüsünde ÖLÇÜLECEK (olmazsa `project.godot` değişir).
  Cihaz her C basışında açılırsa cümle başı kesilebilir → ilk basıştan sonra oda boyunca açık kalır, C basılı değilken okunan veri atılır.
  Gürültü ve yankı bastırma yok. Her ADPCM paketi kendi başlangıç durumunu taşır; kayıp paket sonrakini bozmaz.
- **Paket:** ~40 ms'de bir `(seq, veri)`, `unreliable`. Konuşan kimliğini host ekler, istemcinin yazdığına güvenilmez.
- **Oynatma:** konuşan başına bir `AudioStreamPlayer` (3D DEĞİL). Hız Steam'de `getVoiceOptimalSampleRate()`, LAN'da 16 kHz.
  80 ms ön dolum, 160 ms üst sınır (aşarsa eski ses atılır), kayıpta kısa sönümlü sessizlik.
- **Ayar:** `GameSettings.AUDIO_BUSES` ve `DEFAULTS`'a `Voice` / `vol_Voice` (0.8).

## 3. Host yükü (tahmin)

Alıcı başına, başlıklar dahil Steam ~32 kbps, LAN ~80 kbps varsayımıyla (ÖLÇÜLECEK):

| Durum | Steam | LAN |
|---|---:|---:|
| 1 kişi konuşuyor, 4 takım arkadaşı | 128 kbps | 320 kbps |
| Takım modu, 20 kişinin hepsi aynı anda | ~2,4 Mbps | ~6 Mbps |
| Ölüm maçı, 5 kişi aynı anda | ~3 Mbps | ~7,5 Mbps |
| Ölüm maçı, 20 kişinin hepsi aynı anda (en kötü) | ~11,5 Mbps | ~29 Mbps |

Konuşan sayısı sınırı ve host toplam kotası YOK. Host'un interneti yetmezse ne olacağı kullanıcıya soruldu, karar bekliyor (§8).

## 4. Host kuralları

1. Gönderen = `get_remote_sender_id()`; `players` içinde olmalı, `is_bot` olmamalı.
2. Alıcıları yalnız host seçer: ölüm maçı sürerken herkes, yoksa aynı `team_id`; takımsızlar (-1) kendi grubu. Ölünün paketi atılır.
   "Herkese yolla, istemci süzsün" YOK: rakip dinleyebilir.
3. Oyuncu başına paket/sn VE **bayt/sn** sınırı, normal konuşmanın üstünde: yalnız hileli istemcinin host'u boğmasını önler, konuşmayı kısıtlamaz.
4. Botlara `rpc_id` atılmaz.
5. Kişisel susturma alıcıda, çözmeden önce uygulanır. Steam'de SteamID ile, LAN'da oturum boyunca oyuncu kaydıyla tutulur.

Bilinen sınır: host bütün takımların sesini taşır. Oyunu değiştirilmiş bir host rakibi dinleyebilir; bu, oyunun host'a güvenen genel yapısıyla aynı risktir.

## 5. Arayüz

- **HUD:** sohbet kutusunun üstünde konuşanın adı + küçük telsiz ikonu, yalnız duyduğun grup için. Kendi yayınında mikrofon seviyesi.
  Karakterin üstünde ve haritada işaret yok. Emoji yok (`IconSet` ikonu).
- **Lobi:** oyuncu satırında konuşma ışığı ve susturma. **Maç içi susturma:** ESC menüsü (TAB tablosu basılı tutularak açılıyor, tıklamaya uygun değil).
- **AYARLAR → SES:** sesli sohbet açık/kapalı, konuşma sesi, LAN için mikrofon cihazı, mikrofon testi (yalnız kendine geri çalar).
- **İlk C basışı:** tek seferlik onay: ses canlı aktarılır, kaydedilmez, kimler duyar. Onaydan önce mikrofon hiç açılmaz.
- Yeni metinler `LangEN.gd`'ye de eklenir.

**Yayının hemen kesileceği durumlar:** sohbete yazma, ESC menüsü, pencerenin odağı kaybetmesi, ölüm, sahne geçişi, bağlantı kopması, çıkış.
Odadan çıkınca ve sesli sohbet kapatılınca mikrofon cihazı da bırakılır.

**Host ayrılırsa:** Steam'de oyun zaten menüye dönüyor, ses de kapanır. LAN'da tamponlar silinir, yeni host'a bağlanınca ses aynı takım grubuyla sürer.

## 6. Önce ölçülecek riskler

1. **Steam'de ses kanalı ayrı olmayabilir.** İncelenen açık kaynak `SteamMultiplayerPeer` (expressobits) RPC kanal numarasını yok sayıyor.
   Kullandığımız GodotSteam 4.24 sürümünde aynı mı, ÖLÇÜLECEK. Aynıysa yoğun ses, oyun paketlerini geciktirebilir; konuşan sınırı olmadığı için bu ölçüm daha önemli.
2. **Hareket paketleri Steam'de zaten "reliable" gidiyor olabilir.** Aynı kaynak `unreliable_ordered`'ı reliable'a çeviriyor;
   `Player._broadcast_state` bu modu kullanıyor. Doğruysa sesten bağımsız olarak bugünkü takılmaların da nedeni olabilir.
   Çözüm: `unreliable` + kendi sıra numaramız. Ses eklenmeden ÖNCE bakılmalı.
3. LAN'da GDScript ADPCM işlem süresi ve mikrofonun çalışırken açılabilmesi.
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

**Onaylandı:** §1 "Kim kimi duyar" tablosu (maç sonu dahil), LAN'da ses olması, konuşan sınırı olmaması.

**Onay bekliyor (öneri):**
1. Tuş: C, basılı tutarak; açık mikrofon yok.
2. Konuşma sırasında yalnız müziğin kısılması.
3. İlk kullanımda mikrofon onay penceresi.
4. Kişisel susturma: lobide oyuncu satırında, maçta ESC menüsünde.
5. LAN'da kendi sıkıştırmamız (ADPCM), Opus eklentisi yerine.
6. Host'un interneti yetmezse: önce ses paketi atılsın, oyun hareketi korunsun (ses kesik gelir, oyun takılmaz).

## Kaynaklar

- Steamworks: https://partner.steamgames.com/doc/features/voice · https://partner.steamgames.com/doc/api/ISteamUser
- GodotSteam: https://godotsteam.com/classes/user/ (`getVoice` → `result, written, buffer`; `decompressVoice` → `result, size, uncompressed`; eğitim sayfası `size` diyor, çalışırken doğrula)
- Eş kaynağı: https://github.com/expressobits/steam-multiplayer-peer
