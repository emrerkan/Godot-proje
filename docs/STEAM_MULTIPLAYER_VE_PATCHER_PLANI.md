# TacticalDark — Steam (AppID 480) Multiplayer & Otomatik Yama (Auto-Patcher) Uygulama Planı

> **Durum:** Planlama (Henüz koda başlanmadı)  
> **Hedef Motor:** Godot `4.7.2-stable` (Windows x86_64)  
> **Eklenti:** GodotSteam `v4.24` GDExtension (Steamworks SDK `1.65`, yerleşik `SteamMultiplayerPeer`)  
> **Yama Deposu:** `https://github.com/dizzgame/test` (Public — testçiler için GitHub hesabı gerektirmez)

---

## 1. Amaç ve Strateji

Bu çalışmanın iki temel amacı vardır:

1. **İnternet Üzerinden Sıfır Maliyetli Multiplayer (Steam AppID 480):**
   * Şu an oyun yalnızca yerel ağda (**ENet + UDP LAN Broadcast**) çalışmaktadır.
   * Uzaktaki arkadaşların port yönlendirme, IP paylaşımı veya Hamachi/Radmin VPN kurulumu olmadan oyuna bağlanabilmesi için **Steam Datagram Relay (SDR)** ve **Steam Lobby** altyapısı eklenecektir.
   * Geliştirme ve kapalı test aşamasında Valve'ın ücretsiz test kimliği olan **AppID 480 (Spacewar)** kullanılacaktır. Testçilerin yalnızca normal, ücretsiz kişisel Steam hesabının açık olması yeterlidir.
   * İleride oyun Steam'de yayınlanıp kendi AppID'si (100$) alındığında, kod tabanında yalnızca tek bir sabit (`STEAM_APP_ID`) değiştirilerek geçiş yapılacaktır.

2. **Küçük Boyutlu Otomatik Güncellemeler (GitHub Releases Auto-Patcher):**
   * Her kod/denge/harita güncellemesinde arkadaşlara tüm oyunu (`.exe` + büyük 3D assetler) baştan göndermemek için **Godot Patch `.pck`** tabanlı bir güncelleyici kurulacaktır.
   * Oyun açılırken mevcut yükleme perdesi (`LoadingScreen`) içinde GitHub Releases (`dizzgame/test`) kontrol edilecek; yeni yama varsa sadece değişen 2–5 MB'lık `.pck` dosyası indirilecek, **SHA-256** ile doğrulanıp ana oyunun üzerine yüklenecektir.

---

## 2. Temel Mimari Karar: Eski Sistem (ENet + LAN) Ne Olacak?

**Eski ENet + LAN sistemi SİLİNMEYECEKTİR.** Koşula bağlı **çift taşıma katmanı (Hibrit: `STEAM` + `LAN`)** olarak korunacaktır.

### Neden silmiyoruz?
* **Tek PC'de çoklu pencere testi:** Steam aynı hesapla tek bilgisayarda 2–4 oyun penceresini aynı lobiye sokmaya izin vermez. Geliştirme sırasında hızlı test için LAN (ENet) vazgeçilmezdir.
* **Otomatik testler ve Benchmark:** `tools/test_quests.gd` (`--headless`) ve `scenes/benchmark/Benchmark.gd` (`--sysbench`) Steam istemcisine bağımlı olmadan çalışmaya devam etmelidir.
* **Steam kapalıyken çökmeme (Graceful Fallback):** Bir oyuncu Steam'i açmayı unuttuysa veya eklenti yüklenemediyse oyun hata verip kapanmaz; otomatik olarak `LAN` moduna düşer ve kullanıcıya bilgi verir.

### Mod Seçim ve Koşul Tablosu

| Çalışma Koşulu | Aktif Mod | Davranış |
| :--- | :--- | :--- |
| Normal açılış + Steam açık + GodotSteam yüklü | **`STEAM` (Varsayılan)** | İnternet üzerinden Steam Lobby + SDR Relay aktif. Kullanıcı menüden isterse `LAN` moduna geçebilir. |
| Steam istemcisi kapalı veya `godotsteam` DLL yok | **`LAN` (Otomatik Fallback)** | Parse/runtime hatası olmaz. Menüde `STEAM` seçeneği pasif görünür ve *"Steam açık değil"* uyarısı verir. |
| CLI bayrağı: `--lan`, `--no-steam`, `--sysbench`, `--headless` | **`LAN` (Zorunlu)** | Steam hiç başlatılmaz (`steamInitEx` çağrılmaz). Otomatik test ve çoklu pencere için. |
| Godot Editör içi (`OS.has_feature("editor")`) | **Ağ seçilebilir, Patcher KAPALI** | Geliştirme hızını etkilememek için açılışta GitHub yama kontrolü atlanır. |

---

## 3. Teknik Uyumluluk Doğrulaması (Ön İnceleme Sonuçları)

Plan öncesi mevcut kod tabanı ve GodotSteam kaynak kodları kontrol edilmiştir:

* **Godot & GDExtension Uyumluluğu:** Bilgisayardaki `Godot_v4.7.2-stable_win64` sürümü, GodotSteam `v4.24` GDExtension (`godotsteam-4.24-gdextension-plugin-4.4.zip` — Godot 4.4+ uyumlu) ile doğrudan çalışır. Özel Godot editörü veya özel export template kurmaya gerek yoktur.
* **Tek Eklenti Yeterli:** GodotSteam `v4.24` GDExtension kaynak kodunda (`register_types.cpp`, `godotsteam_multiplayer_peer.h`) `SteamMultiplayerPeer` sınıfı doğrudan gömülüdür (`create_host`, `create_client`, `host_with_lobby`, `connect_to_lobby`, `set_server_relay`, `get_steam_id_for_peer_id`). Ayrı bir multiplayer eklentisi gerekmez.
* **Kod Tabanı Temizliği:** Tüm projede `ENetMultiplayerPeer` yalnızca `autoload/NetworkManager.gd` içinde **4 satırda** (satır 137, 193, 275, 549) geçmektedir. `Player.gd`, `PowerupManager.gd`, `GameManager.gd`, `Minimap.gd` gibi tüm oyun içi dosyalar Godot'nun genel `multiplayer` API'sini kullandığı için **oyun içi RPC'lerde değişiklik gerekmez**.
* **Bot ID Güvenliği:** `NetworkManager.is_bot()` zaten ham peer ID'sine değil `is_bot` bayrağına baktığı için `SteamMultiplayerPeer` peer ID'leriyle çakışmaz.
* **Kontrollü Başlatma:** GodotSteam'in `auto_init` proje ayarı `false` bırakılacak; başlatma ve `Steam.run_callbacks()` döngüsü tamamen bizim `SteamManager.gd` autoload'ımızdan yönetilecektir.

---

## 4. Dosya Bazlı Değişiklik Planı

### Bölüm A — Steam Multiplayer (AppID 480)

#### 1. `[YENİ]` `addons/godotsteam/` ve `steam_appid.txt`
* **Ne yapılacak:** GodotSteam `v4.24` GDExtension (`addons/godotsteam/`) projeye eklenecek. Proje köküne ve export çıktısına içeriği yalnızca `480` olan `steam_appid.txt` koyulacak.
* **Neden:** `Steam` singleton'ı ve `SteamMultiplayerPeer` sınıfını standart Godot 4.7.2 içine kazandırmak için.

#### 2. `[DEĞİŞTİRİLECEK]` `project.godot`
* **Ne yapılacak:**
  * Autoload sırası güncellenecek:
    `GameManager` → `TeamManager` → **`SteamManager`** → `RoomManager` → `NetworkManager` → `TestTuning`
  * GodotSteam proje ayarında `auto_init = false` tutulacak.
* **Neden:** `RoomManager` ve `NetworkManager` açıldığında `SteamManager` hazır olmalı; ayrıca `--lan`/`--headless` durumlarında Steam otomatik başlamamalı.

#### 3. `[YENİ]` `autoload/SteamManager.gd`
* **Ne yapılacak:**
  * `const STEAM_APP_ID := 480` ve `const GAME_LOBBY_TAG := "TacticalDark_v1"` tanımlanacak.
  * `Engine.has_singleton("Steam")` ile dinamik erişim sağlanacak (eklenti yoksa veya `--lan`/`--headless`/`--sysbench` varsa `is_available = false` kalır, parse hatası üretmez).
  * `Steam.steamInitEx(STEAM_APP_ID)` ile başlatılacak ve `_process()` içinde `Steam.run_callbacks()` çağrılacak.
  * **Lobi API'si:** `create_lobby(max_players, metadata)`, `request_lobby_list()`, `join_lobby(lobby_id)`, `leave_lobby()`, `set_lobby_metadata(dict)`.
  * **AppID 480 İzolasyonu:** AppID 480 herkese açık ortak havuz olduğu için her lobiye `game_tag = "TacticalDark_v1"` yazılacak ve lobi ararken `addRequestLobbyListStringFilter("game_tag", "TacticalDark_v1", ...)` uygulanacak. Böylece başka geliştiricilerin test odaları listede hiç görünmeyecek.
  * **Davet & Katılım:**
    * `open_invite_dialog()` → `Steam.activateGameOverlayInviteDialog(current_lobby_id)`.
    * `join_requested(lobby_id)` sinyali → Steam arkadaş listesinden *"Oyuna Katıl"* tıklandığında (oyun açıkken `join_requested` callback'i, kapalıyken `+connect_lobby <id>` CLI argümanı ile) otomatik olarak odaya bağlanmayı tetikleyecek.
* **Neden:** Tüm Steam SDK çağrılarını tek bir izole dosyada toplamak; ileride başka platformlara veya gerçek AppID'ye geçişi tek noktadan yönetmek.

#### 4. `[DEĞİŞTİRİLECEK]` `autoload/RoomManager.gd`
* **Ne yapılacak:**
  * Mevcut UDP LAN keşfi (port 7778–7781 broadcast/listen) **aynen korunacak**.
  * `enum Transport { LAN, STEAM }` ve `var transport: Transport` eklenecek (açılışta `SteamManager.is_available` ise `STEAM`, değilse `LAN`).
  * `set_transport(mode)` fonksiyonu eklenecek; mod değiştiğinde önceki dinleyici durdurulup yeni mod başlatılacak.
  * `discovered_rooms` sözlüğü mevcut alanları (`room_name`, `room_code`, `has_password`, `player_count`, `map_name`, `team_size`, `max_players`, `state`) koruyacak; ek olarak `transport` (`"lan"`/`"steam"`), `lobby_id` (`int`), `host_steam_id` (`int`) alanları eklenecek.
  * **Oda Kodu:**
    * `LAN` modunda mevcut 7 haneli IPv4 base-32 kodu aynen kalacak.
    * `STEAM` modunda 6 haneli kısa bir oda kodu üretilip Steam Lobby metadata'sına yazılacak; *"KOD İLE KATIL"* bu kodu Steam'de `room_code` filtresiyle arayıp lobiye doğrudan bağlanacak.
  * Host oda ayarlarını veya oyuncu sayısını değiştirdiğinde `RoomManager.sync_lobby_metadata()` ile Steam Lobby verisi de güncellenecek.
* **Neden:** `MainMenu.gd` içindeki mevcut oda listesi ve tüm filtreler (harita, format, süre, kart, güç, şifre) tek satır bozulmadan hem LAN hem Steam odalarını gösterebilsin.

#### 5. `[DEĞİŞTİRİLECEK]` `autoload/NetworkManager.gd`
* **Ne yapılacak:**
  * `const APP_VERSION := "0.1.0"` (sürüm uyuşmazlığı kontrolü için).
  * `create_server(...)`:
    * `RoomManager.transport == LAN` → mevcut `ENetMultiplayerPeer.create_server(PORT, MAX_PLAYERS)` çalışır.
    * `RoomManager.transport == STEAM` → `SteamManager.create_lobby(...)` + `SteamMultiplayerPeer` (`set_server_relay(true)` + `create_host(0)` veya `host_with_lobby(lobby_id)`).
  * `join_server(...)` + yeni `join_steam_lobby(lobby_id, player_name, password)`:
    * `LAN` → mevcut `ENetMultiplayerPeer.create_client(address, PORT)` çalışır.
    * `STEAM` → `SteamManager.join_lobby(lobby_id)` → host'un `steam_id`'si alınır → `SteamMultiplayerPeer` (`set_server_relay(true)` + `create_client(host_steam_id, 0)`).
  * **Host Migration (Steam Modu):**
    * `LAN` modunda mevcut `peer_addresses` + `_reconnect_loop` aynen korunacak.
    * `STEAM` modunda host ayrıldığında Steam Lobby sahipliği otomatik olarak lobideki sonraki oyuncuya geçer (`Steam.getLobbyOwner(lobby_id)`). `_on_server_disconnected()` içinde:
      * Yeni lobi sahibi kendisiyse `SteamMultiplayerPeer.create_host(0)` açar ve mevcut `_pending_migration_state` + `GameManager.restore_from_migration()` ile maçı devralır.
      * Diğer oyuncular `getLobbyOwner(lobby_id)` güncellenince yeni sahibin `steam_id`'sine `create_client(new_owner, 0)` ile bağlanır.
  * **Sürüm Uyuşmazlığı Koruması:** `register_player` RPC'sine varsayılan değerli `client_version: String = ""` eklenecek. Host ve istemci sürümü farklıysa `_reject_player` ile *"Oyun sürümün eski! Lütfen oyunu yeniden başlatıp güncellemeyi indir."* mesajı dönecek.
  * `disconnect_all()`: Steam modundaysa `SteamManager.leave_lobby()` çağrılacak.
* **Neden:** Mevcut tüm RPC'leri, şifre korumasını, bot sistemini ve host migration'ı bozmadan internetten bağlantı sağlamak.

#### 6. `[DEĞİŞTİRİLECEK]` `scenes/ui/MainMenu.gd`
* **Ne yapılacak:**
  * ODALAR ve ODA KUR panellerinin üstüne `UITheme` ("Sis & Cam") stiline uygun kompakt **`STEAM (İNTERNET)` | `LAN (YEREL)`** seçici eklenecek.
  * Steam kapalıysa `STEAM` butonu pasif olacak ve yanında kısa bilgi metni gösterilecek.
  * Oda listesindeki *"KATIL"* ve *"KOD İLE KATIL"* butonları, odanın `transport` tipine göre `join_server` (LAN) veya `join_steam_lobby` (STEAM) çağıracak.
  * `SteamManager.join_requested` sinyali dinlenip arkadaş davetinden gelen isteklerde doğrudan odaya katılım başlatılacak (şifreliyse mevcut şifre modalı açılacak).
* **Neden:** Oyuncunun tek tıkla internetten veya yerel ağdan oda kurup katılabilmesi için.

#### 7. `[DEĞİŞTİRİLECEK]` `scenes/ui/Lobby.gd`
* **Ne yapılacak:**
  * Üst başlıkta oda kodunun yanına, yalnızca `STEAM` modunda görünen **"ARKADAŞ DAVET ET"** butonu eklenecek (`SteamManager.open_invite_dialog()`). `LAN` modunda bu buton gizli kalacak.
* **Neden:** Arkadaşların oda kodu yazmadan doğrudan Steam üzerinden davet edilebilmesi için.

#### 8. `[DEĞİŞTİRİLECEK]` `scenes/settings/LangEN.gd`
* **Ne yapılacak:** Eklenen tüm yeni Türkçe UI metinlerinin (Steam/LAN seçici, davet butonu, güncelleme ekranı yazıları, sürüm uyuşmazlığı uyarısı) İngilizce karşılıkları eklenecek.
* **Neden:** Projedeki `TR ↔ EN` dil standardını bozmamak için.

---

### Bölüm B — GitHub Releases Otomatik Yama (Auto-Patcher)

#### 9. `[YENİ]` `scenes/updater/PatchUpdater.gd`
* **Ne yapılacak:**
  * Sabit manifest adresi: `https://github.com/dizzgame/test/releases/latest/download/version.json`
  * Çalışma sırası:
    1. **Atlama kontrolü:** `OS.has_feature("editor")`, `--no-patch`, `--sysbench` veya `--headless` varsa anında çık (0 ms gecikme).
    2. **Yerel yama yükleme:** `user://patches/` klasöründe mevcut geçerli bir `.pck` varsa `ProjectSettings.load_resource_pack(path, true)` ile yükle.
    3. **Manifest sorgusu:** `HTTPRequest` ile 4 saniye zaman aşımlı olarak `version.json` çek. İnternet yoksa, GitHub yanıt vermezse veya henüz release yoksa → **oyunu kilitlemeden** mevcut sürümle devam et.
    4. **Temel sürüm kontrolü (`min_base_version`):** Eğer motor/DLL/Autoload değişikliği nedeniyle tam kurulum gerekiyorsa kullanıcıya *"Yeni temel sürüm gerekli"* bildirimi + indirme linki göster.
    5. **Yama indirme & doğrulama:**
       * Yeni sürüm varsa `LoadingScreen` ilerleme çubuğunu güncelle (*"Güncelleme indiriliyor (vX.Y.Z — 2.8 MB)..."*).
       * Önce `user://patches/download.tmp` dosyasına indir.
       * `FileAccess.get_sha256()` ile `version.json` içindeki `sha256` değerini doğrula. Hatalıysa `.tmp` silinir, eski çalışan sürüm korunur.
       * Doğrulama geçerse `user://patches/patch_<version>.pck` olarak kaydet, eski yamaları temizle, `ProjectSettings.load_resource_pack(path, true)` ile uygula ve aktif sürümü güncelle.

* **`version.json` formatı:**
  ```json
  {
    "version": "0.1.1",
    "min_base_version": "0.1.0",
    "patch_url": "https://github.com/dizzgame/test/releases/download/v0.1.1/patch_0.1.1.pck",
    "sha256": "<dosyanin-sha256-ozeti>",
    "size_bytes": 2941200,
    "notes": "Silah dengesi ve harita iyilestirmeleri"
  }
  ```

> **Önemli Godot Teknik Sınırı (Autoload Script'leri):**  
> `ProjectSettings.load_resource_pack()` çağrıldığında `MainMenu`, `Lobby`, `Player`, `Weapon`, `HUD`, `Map`, `BotBrain`, `PowerupManager`, `data/*.json`, ses ve 3D modellerin **tamamı** yeni yamadan yüklenir.  
> Ancak `project.godot` içindeki Autoload script'leri (`GameManager.gd`, `NetworkManager.gd` vb.) `Main.gd`'den önce belleğe alındığı için `.pck` yaması bunların o anki çalışan kopyasını değiştirmez. Bu nedenle normal oyun/harita/UI/denge güncellemeleri 2–5 MB `.pck` ile anında dağıtılırken, yalnızca Autoload veya `.dll`/motor güncellendiğinde `min_base_version` artırılacaktır.

#### 10. `[DEĞİŞTİRİLECEK]` `scenes/main/Main.gd`
* **Ne yapılacak:** `_load_menu()` başlamadan hemen önce (mevcut `LOADING.open(...)` aktifken) `await PatchUpdater.check_and_apply(get_tree(), LOADING)` çağrılacak.
* **Neden:** Ekstra bir pencere veya launcher yapmadan, oyunun kendi şık `LoadingScreen` ekranı içinde kesintisiz güncelleme deneyimi sunmak.

#### 11. `[DEĞİŞTİRİLECEK]` `export_presets.cfg`
* **Ne yapılacak:** `binary_format/embed_pck=false` yapılması planlanıyor (`.exe` ve ana `.pck` ayrı dosyalar olur).
* **Neden:** Hem yama yönetimi hem de ileride gerekirse delta-patch araçlarıyla uyumluluk için.

#### 12. `[YENİ]` `tools/build_patch.ps1`
* **Ne yapılacak:** Geliştiricinin tek komutla yama üretmesi için PowerShell scripti yazılacak:
  * Sürüm numarasını parametre olarak alır (`.\tools\build_patch.ps1 -Version 0.1.1`).
  * Sadece değişen/belirlenen kaynakları içeren `patch_0.1.1.pck` dosyasını Godot CLI ile üretir.
  * SHA-256 özetini ve dosya boyutunu hesaplayıp `version.json` dosyasını otomatik oluşturur.
  * Çıktıyı `_patch_out/` klasörüne koyar — GitHub `dizzgame/test` → Releases ekranına sürükle-bırak ile (veya `gh release create` ile) anında yayınlanabilir.

---

## 5. Kenar Durumları (Edge-Cases) ve Güvenlik Önlemleri

| Olası Sorun | Alınacak Önlem |
| :--- | :--- |
| Arkadaş Steam'i açmadan oyunu başlattı | Oyun çökmez, `LAN` moduna düşer; `STEAM` butonu pasif + açıklayıcı mesaj gösterir. |
| AppID 480'de başka oyunların test odaları | `game_tag = "TacticalDark_v1"` filtresi ile yalnızca bizim oyunun odaları listelenir. |
| İndirme yarıda kesildi / internet koptu | Dosya önce `.tmp`'ye iner ve SHA-256 kontrol edilir; bozuk dosya asla yüklenmez, oyun eski çalışan sürümle açılır. |
| GitHub'a erişilemiyor / internet yok | 4 saniye zaman aşımı sonrası patcher sessizce atlanır, oyun yerel sürümle normal açılır. |
| Eski yamadaki oyuncu yeni host'a bağlanmaya çalışıyor | `register_player` içinde sürüm karşılaştırması yapılır, uyumsuz istemci net mesajla reddedilir. |
| Maç ortasında Steam host'u oyundan çıktı | Steam Lobby sahipliği sonraki oyuncuya geçer, kalanlar yeni sahibin `steam_id`'sine otomatik bağlanıp maça devam eder. |
| Editörde F5 veya `--headless` testleri | `OS.has_feature("editor")` ve CLI bayraklarıyla patcher + Steam otomatik devre dışı kalır. |

---

## 6. Uygulama Sırası

1. **Aşama 1:** GodotSteam `v4.24` GDExtension kurulumu + `steam_appid.txt` + `autoload/SteamManager.gd` + `project.godot` autoload düzeni.
2. **Aşama 2:** `autoload/RoomManager.gd` + `autoload/NetworkManager.gd` hibrit `STEAM / LAN` katmanı, Steam Host Migration ve sürüm kontrolü.
3. **Aşama 3:** `scenes/ui/MainMenu.gd` + `scenes/ui/Lobby.gd` + `scenes/settings/LangEN.gd` arayüz ve çeviri bağlantıları.
4. **Aşama 4:** `scenes/updater/PatchUpdater.gd` + `scenes/main/Main.gd` açılış entegrasyonu + `export_presets.cfg` + `tools/build_patch.ps1`.
5. **Aşama 5:** Tam doğrulama ve test matrisi.

---

## 7. Doğrulama ve Test Matrisi

| # | Test Senaryosu | Beklenen Sonuç |
| :--- | :--- | :--- |
| 1 | Tek PC çoklu pencere (`--lan`) | İki pencere mevcut ENet/LAN ile oda kurar, listeler, maça girer; Steam tetiklenmez. |
| 2 | Steam kapalıyken normal açılış | Çökme olmaz, otomatik LAN moduna geçer, `STEAM` pasif + uyarı görünür. |
| 3 | Steam açık (AppID 480) 2 farklı PC/hesap | Oda kurulur, sadece `TacticalDark_v1` lobisi görünür; arkadaş hem listeden hem Steam davetinden port açmadan bağlanır. |
| 4 | Steam Host Migration | Lobi veya maç sırasında host çıkınca Steam Lobby sahibi değişir, kalanlar yeni host'a otomatik bağlanır. |
| 5 | Otomatik Yama (`dizzgame/test`) | Test release'i atıldığında oyun açılışta sadece ufak `.pck`'yı indirir, SHA-256 doğrular, değişikliği uygular. İnternetsiz ortamda 4 sn içinde yerel sürümle açılır. |
| 6 | Regresyon Testi | `Godot.exe --headless --path . --script tools/test_quests.gd` tüm kontrollerden hatasız geçer. |
