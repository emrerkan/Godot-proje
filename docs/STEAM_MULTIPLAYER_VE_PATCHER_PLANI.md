# TacticalDark — Steam (AppID 480) Multiplayer & Otomatik Yama (Auto-Patcher) Uygulama Planı

> **Durum (2026-12-21):** Aşama 1 (yama + sürüm kontrolü) ve Aşama 2-3 (Steam oda kurma/listeleme/kodla katılma/davet + menü/lobi arayüzü) kodlandı.
> Steam bağlantısı Steam yüklü iki bilgisayarla HENÜZ TEST EDİLMEDİ. Kalan: Aşama 4 (Steam host migration).
> **Hedef Motor:** Godot `4.7.2-stable` (Windows x86_64)
> **Eklenti:** GodotSteam GDExtension `v4.24` (`godotsteam-4.24-gdextension-plugin-4.4.zip`, Codeberg `v4.24-gde`, Steamworks SDK `1.65`)
> **Yama Deposu:** `https://github.com/dizzgame/test` (Public — testçiler için GitHub hesabı gerekmez; şu an boş)
> **İlk kurulum dağıtımı:** WeTransfer (klasör zip'i). GitHub'a exe/ana pck KONMAZ (2 GiB dosya sınırı, ana paket ~2,4 GB).

---

## 1. Amaç

1. **İnternetten ücretsiz multiplayer (Steam AppID 480):** Uzaktaki arkadaşlar port açmadan, IP paylaşmadan, VPN kurmadan
   aynı odaya/lobiye girer. Steam Lobby + Steam Datagram Relay (SDR). Test için Valve'ın ortak test kimliği **480 (Spacewar)**;
   kendi AppID alınınca (100 $) tek sabit (`STEAM_APP_ID`) değişir.
2. **Exe'yi yeniden göndermeden güncelleme (GitHub Releases yaması):** İlk kurulum bir kez WeTransfer'den verilir. Sonraki her
   güncellemede geliştirici küçük bir yama `.pck`'si üretip GitHub Releases'e yükler; oyun açılışta indirir, SHA-256 ile doğrular,
   kendini bir kez yeniden başlatıp yeni sürümle açılır.

---

## 2. Temel Kararlar

### 2.1 Eski sistem (ENet + LAN) SİLİNMEZ — hibrit `STEAM` + `LAN`
* Steam aynı hesapla tek PC'de çok pencereye izin vermez → tek PC çok pencere testi LAN ile sürer.
* `tools/test_*.gd` (`--headless`) ve `--sysbench` Steam'e bağımlı olmadan çalışır.
* Steam yüklü değil / kapalı / eklenti yüklenemedi → oyun çökmez, **LAN'a düşer**; menüde Steam pasif + "Steam açık değil".
* **Steam odası ile LAN odası birbirine bağlanamaz.** Aynı maçtaki herkes aynı modda olmalı.

| Koşul | Mod | Davranış |
| :--- | :--- | :--- |
| Steam açık + GodotSteam yüklü | **`STEAM` (varsayılan)** | Steam Lobby + SDR. Menüden LAN'a geçilebilir. |
| Steam kapalı/yüklü değil, DLL yok | **`LAN` (otomatik)** | Hata yok; Steam seçeneği pasif + uyarı. |
| `--lan`, `--no-steam`, `--sysbench`, `--headless` | **`LAN` (zorunlu)** | `steamInitEx` hiç çağrılmaz. |
| Editör (`OS.has_feature("editor")`) | Ağ seçilebilir, **yama KAPALI** | Açılışta GitHub kontrolü yapılmaz. |

### 2.2 Yama EN BAŞTA yüklenir (ilk autoload `PatchBoot`)
`GameManager` autoload'u `Player.tscn`, `Map.tscn`, `CharacterSelect.tscn`, `Card/Door.tscn`, `PlayerProfile.gd`, `LoadingScreen.gd`
vb.'ni `preload` ediyor; `NetworkManager` da profil/güç betiklerini. Bunlar `Main.gd`'den ÖNCE belleğe girer.
**Ölçüldü (Godot 4.7.2, izole mini proje, `--export-patch`):**

| Yamanın yüklendiği yer | autoload | autoload'un preload ettiği sahne | sonradan `load` edilen |
| :--- | :--- | :--- | :--- |
| `Main.gd` (eski plan) | ESKİ | **ESKİ** | yeni |
| İlk autoload'un `_init()`'i | yeni | yeni | yeni |

Sonuç: `PatchBoot.gd` autoload listesinin **ilk** sırasında, hiç `preload`/sınıf bağımlılığı olmadan `_init()`'te yerel yamayı yükler.
Yeni indirilen yama aynı oturumda değil, oyun **kendini yeniden başlatınca** devreye girer (`OS.set_restart_on_exit`).
Böylece autoload betikleri dahil TÜM oyun içeriği yama ile güncellenir. **Tam kurulum (yeni base) yalnızca** motor sürümü,
GDExtension/DLL, `project.godot` (yeni autoload, girdi haritası, proje ayarı) veya export ayarı değişince gerekir.

### 2.3 Sürüm kontrolü
* Sürüm `res://data/version.json` içinde: `{"version": "0.1.0", "base": "0.1.0"}`. `version` her yamada artar; `base` = ilk
  kurulum paketinin sürümü (yamalar o pakete göre üretilir). Yama bu dosyanın yeni halini de taşır → `PatchBoot.version` güncel olur.
* `NetworkManager.register_player(..., client_version)`: host ile istemcinin `version`'ı farklıysa (veya istemci sürüm göndermiyorsa)
  `_reject_player("Oyun sürümün odanın sürümüyle uyuşmuyor…")`. Host migration'da yeniden bağlananlar da aynı kontrolden geçer.
* Yama yayınlandığında oyunu açık olan, kapatıp açana kadar eski sürümde kalır — sürüm kontrolü tam bunu yakalar.

### 2.4 AppID 480'e özgü notlar
* **Oda izolasyonu:** Her lobiye oyuncunun görmediği `game_tag = "TacticalDark_v1"` metadata'sı yazılır, listeleme
  `addRequestLobbyListStringFilter("game_tag", "TacticalDark_v1", EQUAL)` ile yapılır → başka oyunların 480 odaları görünmez.
  Bu gizlilik değildir; odayı koruyan oda şifresidir. Oda adına ek gerekmez.
* **Dünya geneli arama:** Steam lobi listesi varsayılan olarak yalnız yakın bölgeleri döndürür → her `requestLobbyList` öncesi
  `addRequestLobbyListDistanceFilter(WORLDWIDE)`. (Bağlantının kendisi relay ile zaten dünya genelinde çalışır.)
* **Davet:** Oyun AÇIKKEN gelen davet (`join_requested`) güvenilir. Oyun kapalıyken davetten açma 480'de Spacewar'ı başlatmaya
  çalışır → testte önce iki taraf da oyunu açar. `+connect_lobby` CLI desteği yine eklenir ama ona güvenilmez.
* Steam'de oyuncular "Spacewar oynuyor" görünür. 480 ortak olduğu için arada lobi sorunu yaşanabilir; yayın için kendi AppID.
* Bazı hesaplarda başlatma Spacewar kütüphanede olmadan reddedilebilir → çözüm `steam://install/480` (ücretsiz, bir kez).

---

## 3. Teknik Uyumluluk (doğrulandı)
* GodotSteam GDExtension 4.24 paketi indirilip incelendi: Windows DLL'inde `SteamMultiplayerPeer`, `create_host`, `create_client`,
  `host_with_lobby`, `connect_to_lobby`, `set_server_relay`, `get_steam_id_for_peer_id`, `addRequestLobbyListDistanceFilter` var;
  `.gdextension` `compatibility_minimum = "4.4"`. Özel editör/şablon gerekmez.
* `ENetMultiplayerPeer` yalnız `autoload/NetworkManager.gd`'de (create_server, join_server, `_relax_timeout`, `register_player`
  adres kaydı). Oyun içi RPC'ler genel `multiplayer` API'sini kullanır → değişmez.
* `is_bot()` `players` bayrağına bakar → Steam peer id'leriyle çakışmaz.
* GodotSteam `auto_init` = false; başlatma ve `run_callbacks()` `SteamManager.gd`'den.

---

## 4. Dosya Bazlı Plan

### Bölüm A — Yama sistemi + sürüm kontrolü (Aşama 1 — KODLANDI)

| Dosya | Ne |
| :--- | :--- |
| `[YENİ] autoload/PatchBoot.gd` | İlk autoload. `_init()`: `res://data/version.json`'dan `base`'i okur; `user://patches/active.cfg`'deki yama aynı `base` için ise ve dosya duruyorsa `load_resource_pack(…, true)`; sonra `version`'ı yeniden okur. Yükleme başarısızsa kaydı siler (bozuk yama oyunu kilitlemez). Atlama: editör, `--no-patch`. API: `version`, `base_version`, `patch_loaded`. |
| `[YENİ] data/version.json` | `{"version", "base"}` — elle değil `tools/*.ps1` ile değiştirilir. |
| `[YENİ] scenes/updater/PatchUpdater.gd` | `Main.gd` açılışında (yükleme perdesi açıkken): atla (editör, `--headless`, `--sysbench`, `--no-patch`) → manifest (`releases/latest/download/version.json`, 4 sn zaman aşımı, internet yoksa sessizce devam) → `base` farklıysa "Yeni tam sürüm gerekli" uyarısı (menüde), indirme YOK → yeni sürüm varsa `user://patches/download.tmp`'ye indir (perde çubuğu + boyut), boyut + SHA-256 doğrula → `patch_<sürüm>.pck`, `active.cfg`, eski yamaları sil → yeniden başlat. Test için `--patch-url=<manifest>`. |
| `[DEĞİŞTİ] scenes/main/Main.gd` | Menü yüklemesinden önce `await PatchUpdater.run(...)`. |
| `[DEĞİŞTİ] project.godot` | Autoload sırası: **`PatchBoot`** → `GameManager` → `TeamManager` → `RoomManager` → `NetworkManager` → `TestTuning`. |
| `[DEĞİŞTİ] autoload/NetworkManager.gd` | `register_player` sonuna `client_version`, uyuşmazlıkta ret. |
| `[DEĞİŞTİ] export_presets.cfg` | `binary_format/embed_pck=false` (exe + ayrı `.pck`; yama base `.pck`'ye göre üretilir), `include_filter` ile `data/version.json`. |
| `[YENİ] tools/build_base.ps1` | Tam kurulum: sürümü `version`=`base` yazar, `_release/<sürüm>/TacticalDark/` klasörüne export eder (+ ileride `steam_appid.txt`), base `.pck`'yi `_release/base_<sürüm>.pck` olarak SAKLAR (yamalar buna göre üretilir — silinmemeli), zip'ler → WeTransfer. |
| `[YENİ] tools/build_patch.ps1` | `-Version 0.1.1`: `version.json`'ı günceller, `--export-patch … --patches base.pck` ile `patch_<v>.pck`, SHA-256 + boyutla `version.json` manifesti → `_patch_out/<v>/`. `-Publish` verilirse `gh release create` ile `dizzgame/test`'e yükler; yoksa iki dosya Releases ekranına sürüklenir. |
| `[DEĞİŞTİ] scenes/settings/LangEN.gd` | Yeni metinlerin İngilizcesi. |

**`version.json` (manifest) biçimi:**
```json
{
  "version": "0.1.1",
  "base_version": "0.1.0",
  "patch_url": "https://github.com/dizzgame/test/releases/download/v0.1.1/patch_0.1.1.pck",
  "sha256": "<sha256>",
  "size_bytes": 2941200,
  "notes": "Silah dengesi"
}
```
Yamalar hep base `.pck`'ye göre (birikimli) üretilir → oyuncuda tek aktif yama olur, ara sürüm atlayan da tek dosya indirir.
Kod/denge değişikliğinde yama küçüktür; yeni model/doku/harita eklenince büyür. Depo public: yüklenen yamayı herkes indirebilir.

### Bölüm B — Steam (Aşama 2-4)

| Dosya | Ne |
| :--- | :--- |
| `[YENİ] addons/godotsteam/` + `steam_appid.txt` (`480`) | Eklenti; DLL'ler export'ta exe yanına, `steam_appid.txt` `build_base.ps1` ile klasöre. |
| `[YENİ] autoload/SteamManager.gd` | `STEAM_APP_ID = 480`, `GAME_LOBBY_TAG = "TacticalDark_v1"`; `Engine.has_singleton("Steam")` ile dinamik erişim; `steamInitEx`, `_process` → `run_callbacks()`; `create_lobby / request_lobby_list (tag + WORLDWIDE filtresi) / join_lobby / leave_lobby / set_lobby_metadata`; `open_invite_dialog()`; `join_requested(lobby_id)`. Autoload sırası: PatchBoot → GameManager → TeamManager → **SteamManager** → RoomManager → NetworkManager. |
| `[DEĞİŞTİ] autoload/RoomManager.gd` | `enum Transport {LAN, STEAM}`; LAN keşfi aynen; Steam odaları aynı `discovered_rooms` alanlarıyla (+`transport`, `lobby_id`, `host_steam_id`, `version`). Steam oda kodu 6 hane, lobi metadata'sında → "KOD İLE KATIL" `room_code` filtresiyle arar. `sync_lobby_metadata()`. |
| `[DEĞİŞTİ] autoload/NetworkManager.gd` | `create_server`/`join_server` transport'a göre ENet ↔ `SteamMultiplayerPeer` (`set_server_relay(true)`, `create_host(0)` / `create_client(host_steam_id, 0)`); `join_steam_lobby(...)`; `disconnect_all` → `leave_lobby()`. **Zaman aşımı:** `_relax_timeout` yalnız ENet'e özgü — Steam'de yükleme donmalarında bağlantı kopmaması için karşılığı ayarlanıp test edilmeli. |
| `[DEĞİŞTİ] scenes/ui/MainMenu.gd` | ODALAR/ODA KUR üstünde `STEAM (İNTERNET) | LAN (YEREL)` seçici; KATIL odanın transport'una göre; `join_requested` → katılım (şifreliyse şifre modalı). |
| `[DEĞİŞTİ] scenes/ui/Lobby.gd` | Steam modunda "ARKADAŞ DAVET ET". |
| `[DEĞİŞTİ] scenes/settings/LangEN.gd` | Çeviriler. |

**Steam host migration (en riskli, en son):** Bugünkü migration IP + en küçük peer id ile çalışıyor. Steam'de yeni host =
`Steam.getLobbyOwner(lobby_id)`; herkes aynı kişide anlaşmalı, yeni sahip `create_host(0)` + `restore_from_migration`, diğerleri
`create_client(new_owner, 0)`. Bu aşama bitene kadar Steam odasında host ayrılırsa maç biter, herkes menüye döner.

---

## 5. Testçi (arkadaş) Kurulumu
Gönderilen zip'teki klasör:
```
TacticalDark/
├─ TacticalDark.exe
├─ TacticalDark.pck
├─ libgodotsteam.windows.template_release.x86_64.dll   (Steam aşamasından sonra)
├─ steam_api64.dll                                     (Steam aşamasından sonra)
├─ steam_appid.txt   → "480"                           (Steam aşamasından sonra)
└─ BENI_OKU.txt
```
1. Klasörü yazma izni olan bir yere çıkar (Masaüstü, `C:\Oyunlar`).
2. Steam'i aç, hesaba gir (arka planda açık kalması yeter). **"Bilgisayardan oyun ekle" GEREKMEZ.**
3. `TacticalDark.exe`'yi çalıştır. SmartScreen uyarısı → "Ek bilgi → Yine de çalıştır" (imzasız exe).
4. Davetle katılacaksan oyunu önce aç, sonra daveti kabul et.
5. Güncellemeler kendiliğinden: oyun açılışta yamayı indirir, bir kez yeniden başlar.

---

## 6. Kenar Durumları

| Sorun | Önlem |
| :--- | :--- |
| Steam açık değil | LAN'a düşer, Steam pasif + mesaj. |
| 480'de başka oyunların odaları | Gizli `game_tag` filtresi. |
| Uzak bölgedeki arkadaşın odası görünmüyor | WORLDWIDE mesafe filtresi. |
| İndirme yarıda kesildi | `.tmp` + boyut + SHA-256; bozuk dosya asla yüklenmez, eski sürümle devam. |
| GitHub'a erişilemiyor / internet yok / henüz release yok | 4 sn sonra sessizce atlanır. |
| Yüklenen yama bozuk | `PatchBoot` yükleyemezse kaydı siler, oyun base sürümle açılır. |
| Yeni tam kurulum (base değişti) yapıldı | Eski `base`'e ait yerel yama YÜKLENMEZ; manifest farklı `base` isterse "Yeni tam sürüm gerekli". |
| Farklı sürümdeki oyuncu odaya girmeye çalışıyor | `register_player` sürüm kontrolü → net mesajla ret. |
| Yamalı sürüm açılışta çöküyor | Testçi `TacticalDark.exe --no-patch` ile base sürümü açabilir; geliştirici düzeltilmiş yamayı yayınlar. |
| Editör / `--headless` testleri | Yama ve Steam otomatik kapalı. |

---

## 7. Uygulama Sırası
1. **Aşama 1 — Yama + sürüm kontrolü** (KODLANDI): PatchBoot, PatchUpdater, version.json, register_player kontrolü, export ayarı, build script'leri. İlk WeTransfer paketi bundan sonra hazırlanır.
2. **Aşama 2 — Steam temel** (KODLANDI): GodotSteam (yalnız win64 dosyaları `addons/godotsteam/`), `SteamManager`, NetworkManager/RoomManager hibrit katman, oda kurma/listeleme/kodla katılma, davet. Steam odalarında host ayrılırsa herkes menüye döner.
3. **Aşama 3 — Arayüz** (KODLANDI): MainMenu STEAM/LAN seçici, Lobby davet düğmesi, çeviriler.
4. **Aşama 4 — Steam host migration** + Steam zaman aşımı ayarı.
5. **Aşama 5 — Test matrisi.**

## 8. Test Matrisi

| # | Senaryo | Beklenen |
| :--- | :--- | :--- |
| 1 | Tek PC çok pencere (`--lan`) | ENet/LAN ile oda, maç; Steam tetiklenmez. |
| 2 | Steam kapalıyken açılış | Çökme yok, LAN, Steam pasif + uyarı. |
| 3 | 2 PC / 2 Steam hesabı | Yalnız TacticalDark odaları; listeden, koddan ve davetle bağlanılır. |
| 4 | Steam host migration | Host çıkınca kalanlar yeni lobi sahibine bağlanır. |
| 5 | Yama | Release atılınca açılışta küçük `.pck` iner, SHA-256 doğrulanır, yeniden başlar, sürüm artar; internetsiz 4 sn içinde açılır. |
| 6 | Sürüm uyuşmazlığı | Farklı sürüm odaya giremez, mesaj görür. |
| 7 | Regresyon | `tools/test_quests.gd` ve `tools/test_bots.gd` geçer. |
