# TacticalDark — Görev Sistemi, Profil ve Supabase DB Tasarım Dokümanı

> **Durum:** Tasarım Onaylandı (Uygulama Bekliyor)  
> **Tarih:** 2026-12-04  
> **İlgili Mevcut Modüller:** `scenes/profile/PlayerProfile.gd`, `scenes/profile/PowerTrees.gd`, `scenes/profile/MatchStats.gd`, `autoload/GameManager.gd`, `scenes/ui/UpgradePage.gd`

---

## 1. Genel Bakış ve Amaç

TacticalDark'ın Steam sürümü için tüm oyuncu ilerlemesini (profil, XP, karakter yükseltmeleri, güç ağaçları, maç istatistikleri ve görev sistemi) tek bir merkezi veritabanı (**Supabase / PostgreSQL**) altında toplamak; görev sistemini ise **oyuna istemci güncellemesi yapmadan** yeni görev eklenip çıkarılabilecek (**LiveOps / veri odaklı**) bir yapıda kurmaktır.

### Temel Hedefler
1. **Güncellemesiz Görev Yönetimi:** Yeni görev ekleme, hedef/ödül değiştirme, tarihli etkinlik başlatma ve görev kapatma işlemleri yalnızca veritabanından yapılır; Godot istemcisinde kod/çeviri güncellemesi gerekmez.
2. **Birleşik Oyuncu Profili:** Mevcut yerel dosyalar (`user://profile.cfg`, `user://stats.cfg`) Steam kimliği (`steam_id`) altında Supabase'e taşınır.
3. **Sıfır Maç İçi Ağ Yükü:** Maç sırasında HTTP isteği atılmaz; olaylar bellekte toplanır ve yalnızca maç normal bittiğinde tek bir toplu rapor olarak gönderilir.
4. **Geleceğe Hazır Ödül Altyapısı:** İlk aşamada ödüller yalnızca **XP** olur; ancak veritabanı şeması baştan süreli haklara (*X günlük 2. güç slotu, XP artırıcı, güç kuponu*) ve kozmetiklere (*unvan, rozet, kıyafet varyantı*) hazır kurulur.

---

## 2. Kilitlenen Tasarım Kararları

| Konu | Karar | Gerekçe |
|---|---|---|
| **Backend / DB** | **Supabase** (PostgreSQL + JSONB + RLS + Edge Functions) | İlişkisel + JSONB esnekliği; Supabase Studio ile ekstra kod yazmadan LiveOps görev yönetimi. |
| **Görev Kategorileri** | **Günlük** (00:00 UTC, 3 görev) · **Haftalık** (Pazartesi, 4–5 görev) · **Kariyer** (kalıcı, zincirli) · **Etkinlik / Bot Eğitim** | Hem kısa vadeli geri dönüş hem uzun vadeli hedef + yeni oyuncular için bot eğitimi. |
| **Bot Kuralı** | Maçta en az 1 bot varsa (`has_bots = true`) **PvP görevleri sayılmaz**; yalnızca **Bot Eğitim** görevleri işler. | Kolay botlarla PvP görevlerinin (ör. 20 MVP, 50 bıçak) suiistimal edilmesini engeller. |
| **Özel / Şifreli Odalar** | Botsuz (`has_bots = false`) şifreli odalarda PvP görevleri **normal işler**. | Arkadaşlarla kurulan odalarda ilerleme hissini kesmez; suiistimal sunucu tarafı makul sınırlarla dengelenir. |
| **Erken Çıkış (`abandoned`)** | Maç bitmeden çıkılırsa o maçtaki görev ilerlemesi **sıfırlanır / işlenmez**. | Maçı terk etmeyi caydırır; maç sonu toplu rapor mimarisiyle birebir örtüşür. |
| **Ödül Kapsamı** | İlk aşama **XP**; şema **süreli/kullanımlık haklar** ve **kozmetiklere** baştan hazır (`rewards` JSONB + `player_entitlements`). | Şema değişikliği/migration gerekmeden yeni ödül türleri açılabilir. |
| **Çoklu Dil (TR/EN)** | Görev başlık ve açıklamaları `quest_definitions.i18n` içinde tutulur. | Yeni görev eklendiğinde istemcideki `LangEN.gd` dosyasını güncelleme zorunluluğunu kaldırır. |

---

## 3. Olay Tabanlı & Veri Odaklı Görev Motoru

İstemci (Godot) hangi görevlerin var olduğunu bilmez; yalnızca sabit bir **atomik olay sözlüğü** üretir. Görev kuralları tamamen veritabanında veri olarak tanımlanır.

### 3.1. Atomik Olay Sözlüğü

| `event_type` | Tetiklenme Kaynağı | Taşıdığı Etiketler (`meta`) |
|---|---|---|
| `kill` | `GameManager.kill_happened` | `weapon` (`gun`, `knife`, `bomb`, `trap`, `special_gun`), `character` (`Tank`, `Visioner`, `Runner`, `Sniper`, `Medic`), `map`, `mode` (`cards`, `timed`, `knife`), `is_backstab` (bool), `victim_had_card` (bool), `vs_bot` (bool), `has_bots` (bool) |
| `card_pickup` | `GameManager.card_picked_up` | `character`, `map`, `has_bots` (bool) |
| `card_extract_win` | `GameManager.handle_card_delivered` / `_end_game_rpc` | `character`, `map`, `card_count` (1–3), `was_carrier` (bool), `has_bots` (bool) |
| `match_complete` | `GameManager._apply_end_game` | `character`, `map`, `mode`, `result` (`win`, `loss`, `draw`), `has_bots` (bool), `human_count` (int), `bot_difficulty` (`easy`, `medium`, `hard`) |
| `match_mvp` | Maç sonu MVP hesabı | `character`, `map`, `mode`, `has_bots` (bool), `human_count` (int) |
| `powerup_use` | `PowerupManager` kullanım RPC'leri | `power_type` (`bomb`, `heal`, `sat`, `flash`, `smoke`, `trap`, `invis`, `special_gun`, `trap_breaker`), `character`, `has_bots` (bool) |
| `ally_heal` | `PowerupManager._medic_heal_rpc` | `character`, `has_bots` (bool) |

> **Sınır Notu:** Yukarıdaki olay ve etiketlerin tüm kombinasyonları sıfır istemci güncellemesiyle yeni görev olarak eklenebilir. Yalnızca oyunda hiç izlenmeyen yeni bir mekanik için görev istenirse (ör. *"takla sırasında vur"*), o olayın/etiketin istemciye bir kez eklenmesi gerekir.

### 3.2. Filtre Eşleştirme Kuralları
Bir olayın bir görevi ilerletmesi için `event.event_type == quest.event_type` olmalı ve `quest.filters` içindeki **tüm** anahtarlar eşleşmelidir:
- **Skaler değer** (`"weapon": "knife"`, `"has_bots": false`): Birebir eşitlik (`==`).
- **Dizi değer** (`"map": ["maze", "warehouse"]`): Küme üyeliği (`in`).
- **Sayısal alt sınır nesnesi** (`"human_count": { "gte": 4 }`): Büyük-eşit (`>=`).

### 3.3. Örnek Görev Tanımları (JSON)

**Örnek 1 — Kariyer (50 Bıçak Öldürme, PvP):**
```json
{
  "id": "career_knife_50",
  "category": "career",
  "event_type": "kill",
  "filters": { "weapon": "knife", "has_bots": false, "vs_bot": false },
  "target_value": 50,
  "rewards": [{ "type": "xp", "amount": 2000 }],
  "i18n": {
    "tr": { "title": "Sessiz Bıçak", "desc": "Gerçek oyunculara karşı 50 bıçak öldürmesi yap" },
    "en": { "title": "Silent Blade", "desc": "Get 50 knife eliminations against players" }
  },
  "prereq_quest_id": null,
  "is_active": true,
  "starts_at": null,
  "ends_at": null
}
```

**Örnek 2 — Kariyer (5 Kez Kartı Çıkışa Götürüp Kazan, PvP):**
```json
{
  "id": "career_extract_5",
  "category": "career",
  "event_type": "card_extract_win",
  "filters": { "was_carrier": true, "has_bots": false },
  "target_value": 5,
  "rewards": [{ "type": "xp", "amount": 1500 }],
  "i18n": {
    "tr": { "title": "Tahliye Uzmanı", "desc": "Kartı çıkışa taşıyarak 5 maç kazan" },
    "en": { "title": "Extraction Specialist", "desc": "Win 5 matches by carrying the keycard to exit" }
  },
  "prereq_quest_id": null,
  "is_active": true,
  "starts_at": null,
  "ends_at": null
}
```

**Örnek 3 — Bot Eğitim Görevi (Zor Botlara Karşı 3 Zafer):**
```json
{
  "id": "bot_hard_win_3",
  "category": "bot_training",
  "event_type": "match_complete",
  "filters": { "result": "win", "has_bots": true, "bot_difficulty": "hard" },
  "target_value": 3,
  "rewards": [{ "type": "xp", "amount": 600 }],
  "i18n": {
    "tr": { "title": "Zorlu Tatbikat", "desc": "Zor botların bulunduğu 3 maçı kazan" },
    "en": { "title": "Hard Drill", "desc": "Win 3 matches with Hard bots" }
  },
  "prereq_quest_id": null,
  "is_active": true,
  "starts_at": null,
  "ends_at": null
}
```

**Örnek 4 — İleri Faz Süreli Ödüllü Etkinlik Görevi (Şemada Şimdiden Destekli):**
```json
{
  "id": "event_weekend_mvp_5",
  "category": "event",
  "event_type": "match_mvp",
  "filters": { "has_bots": false, "human_count": { "gte": 4 } },
  "target_value": 5,
  "rewards": [
    { "type": "xp", "amount": 1000 },
    { "type": "xp_boost", "multiplier": 1.25, "duration_hours": 24 },
    { "type": "entitlement", "key": "extra_power_slot", "duration_hours": 72 }
  ],
  "i18n": {
    "tr": { "title": "Hafta Sonu Lideri", "desc": "En az 4 oyunculu maçlarda 5 kez MVP ol" },
    "en": { "title": "Weekend Leader", "desc": "Earn MVP 5 times in matches with 4+ players" }
  },
  "prereq_quest_id": null,
  "is_active": true,
  "starts_at": "2026-12-11T00:00:00Z",
  "ends_at": "2026-12-14T00:00:00Z"
}
```

---

## 4. Supabase Veritabanı Şeması (8 Tablo)

Tüm tablolar PostgreSQL üzerindedir; birincil oyuncu kimliği `steam_id TEXT` (SteamID64) alanıdır.

### 4.1. `players`
Mevcut `PlayerProfile.gd` temel bilgileri.
- `steam_id TEXT PRIMARY KEY`
- `display_name TEXT NOT NULL`
- `xp INTEGER NOT NULL DEFAULT 0 CHECK (xp >= 0)` *(harcanabilir XP)*
- `total_xp INTEGER NOT NULL DEFAULT 0 CHECK (total_xp >= 0)` *(profil seviyesi hesabı için)*
- `created_at TIMESTAMPTZ NOT NULL DEFAULT now()`
- `last_login_at TIMESTAMPTZ NOT NULL DEFAULT now()`

### 4.2. `player_character_upgrades`
Mevcut `PlayerProfile.upgrades[character][stat]`.
- `steam_id TEXT REFERENCES players(steam_id) ON DELETE CASCADE`
- `character_id TEXT NOT NULL` (`Tank`, `Visioner`, `Runner`, `Sniper`, `Medic`)
- `stat_key TEXT NOT NULL` (`health`, `speed`, `damage`, `weapon`, `stamina`)
- `level SMALLINT NOT NULL DEFAULT 0 CHECK (level BETWEEN 0 AND 5)`
- `PRIMARY KEY (steam_id, character_id, stat_key)`

### 4.3. `player_powers`
Mevcut `PowerTrees.gd` düğümleri (`PlayerProfile.powers`).
- `steam_id TEXT REFERENCES players(steam_id) ON DELETE CASCADE`
- `tree_id TEXT NOT NULL` (`bomb`, `heal`, `sat`, `flash`, `smoke`, `trap`)
- `node_id TEXT NOT NULL`
- `unlocked_at TIMESTAMPTZ NOT NULL DEFAULT now()`
- `PRIMARY KEY (steam_id, tree_id, node_id)`

### 4.4. `player_stats_by_char`
Mevcut `MatchStats._by_char` (maç geçmişinden ayrı toplamlar — eski maçlar temizlense de düşmez).
- `steam_id TEXT REFERENCES players(steam_id) ON DELETE CASCADE`
- `character_id TEXT NOT NULL`
- `matches INTEGER NOT NULL DEFAULT 0`
- `wins INTEGER NOT NULL DEFAULT 0`
- `kills INTEGER NOT NULL DEFAULT 0`
- `deaths INTEGER NOT NULL DEFAULT 0`
- `mvp_count INTEGER NOT NULL DEFAULT 0`
- `cards_extracted INTEGER NOT NULL DEFAULT 0`
- `PRIMARY KEY (steam_id, character_id)`

### 4.5. `match_history`
Mevcut `MatchStats._recent` + idempotency (çift kayıt engeli).
- `id BIGSERIAL PRIMARY KEY`
- `match_id UUID NOT NULL` *(maç başında host tarafından üretilir)*
- `steam_id TEXT NOT NULL REFERENCES players(steam_id) ON DELETE CASCADE`
- `character_id TEXT NOT NULL`
- `map_id TEXT NOT NULL`
- `mode TEXT NOT NULL`
- `result TEXT NOT NULL` (`win`, `loss`, `draw`, `abandoned`)
- `kills INTEGER NOT NULL DEFAULT 0`
- `deaths INTEGER NOT NULL DEFAULT 0`
- `is_mvp BOOLEAN NOT NULL DEFAULT false`
- `has_bots BOOLEAN NOT NULL DEFAULT false`
- `duration_sec INTEGER NOT NULL DEFAULT 0`
- `played_at TIMESTAMPTZ NOT NULL DEFAULT now()`
- `UNIQUE (match_id, steam_id)` *(aynı maç raporu ikinci kez işlenemez)*

### 4.6. `quest_definitions` *(LiveOps Tablosu)*
- `id TEXT PRIMARY KEY`
- `category TEXT NOT NULL` (`daily`, `weekly`, `career`, `event`, `bot_training`)
- `event_type TEXT NOT NULL`
- `filters JSONB NOT NULL DEFAULT '{}'::jsonb`
- `target_value INTEGER NOT NULL CHECK (target_value > 0)`
- `rewards JSONB NOT NULL DEFAULT '[]'::jsonb`
- `i18n JSONB NOT NULL` (`{"tr": {"title": "...", "desc": "..."}, "en": {...}}`)
- `prereq_quest_id TEXT REFERENCES quest_definitions(id)` *(zincir görevler için)*
- `is_active BOOLEAN NOT NULL DEFAULT true`
- `starts_at TIMESTAMPTZ`
- `ends_at TIMESTAMPTZ`
- `sort_order INTEGER NOT NULL DEFAULT 100`
- `created_at TIMESTAMPTZ NOT NULL DEFAULT now()`

### 4.7. `player_quest_progress`
- `steam_id TEXT NOT NULL REFERENCES players(steam_id) ON DELETE CASCADE`
- `quest_id TEXT NOT NULL REFERENCES quest_definitions(id) ON DELETE CASCADE`
- `reset_key TEXT NOT NULL`
  - Kariyer / Etkinlik / Bot Eğitim: `'permanent'`
  - Günlük: `'2026-12-04'` (`YYYY-MM-DD`, UTC)
  - Haftalık: `'2026-W49'` (`ISO YYYY-Www`, UTC)
- `current_value INTEGER NOT NULL DEFAULT 0 CHECK (current_value >= 0)`
- `status TEXT NOT NULL DEFAULT 'active'` (`active`, `completed`, `claimed`)
- `completed_at TIMESTAMPTZ`
- `claimed_at TIMESTAMPTZ`
- `PRIMARY KEY (steam_id, quest_id, reset_key)`

### 4.8. `player_entitlements` *(İleri Faz — Süreli & Kalıcı Haklar)*
- `id BIGSERIAL PRIMARY KEY`
- `steam_id TEXT NOT NULL REFERENCES players(steam_id) ON DELETE CASCADE`
- `entitlement_key TEXT NOT NULL` *(ör. `extra_power_slot`, `xp_boost_25`, `free_power_node`, `title_silent_blade`)*
- `charges_left INTEGER` *(NULL = süre/kalıcı bazlı; sayı = X maç/kullanım bazlı)*
- `expires_at TIMESTAMPTZ` *(NULL = kalıcı; tarih = X saatlik/günlük süreli)*
- `source_quest_id TEXT REFERENCES quest_definitions(id)`
- `created_at TIMESTAMPTZ NOT NULL DEFAULT now()`
- İndeks: `(steam_id, entitlement_key)`

---

## 5. Kimlik Doğrulama, Güvenlik ve Veri Akışı

### 5.1. Uçtan Uca Akış
1. **Oyun Açılışı:** Godot (GodotSteam) `GetAuthTicketForWebApi` ile bilet alır → Supabase Edge Function `auth-steam` çağrılır → Edge Function Steam Web API (`ISteamUserAuth/AuthenticateUserTicket`) ile bileti doğrular → `players` satırını oluşturur/günceller → `steam_id` claim'li **Supabase JWT** döner.
2. **Başlangıç Senkronu:** İstemci tek bir RPC (`rpc_get_player_bundle`) ile profilini, yükseltmelerini, güçlerini, istatistiklerini, aktif görev tanımlarını, mevcut ilerlemelerini ve aktif haklarını çeker.
3. **Maç İçi:** Hiç HTTP isteği atılmaz. `MatchEventCollector` olayları bellekte (`MatchEventBuffer`) toplar.
4. **Maç Sonu:** Yalnızca maç normal bittiğinde (`_end_game_rpc`) istemci `rpc_report_match(match_payload)` çağırır. Sunucu tek transaction içinde:
   - `match_id` tekrarını kontrol eder (`UNIQUE` constraint).
   - Mantık sınırlarını doğrular (maç süresi, süreye oranlı makul kill/kart üst sınırı).
   - `match_history` ve `player_stats_by_char` tablolarını günceller.
   - `match_xp` + varsa aktif `xp_boost` çarpanını `players` tablosuna işler.
   - Gönderilen olayları aktif `quest_definitions` filtreleriyle eşleştirip `player_quest_progress` satırlarını artırır; hedefe ulaşanları `completed` yapar.
   - Güncel XP ve o maçta ilerleyen/tamamlanan görev listesini istemciye döner.
5. **Ödül Alma (`Claim`):** Oyuncu `GÖREVLER` ekranında `ÖDÜLÜ AL` butonuna bastığında `rpc_claim_quest(quest_id, reset_key)` çalışır; sunucu durumu `completed → claimed` yapar, `rewards` dizisini atomik olarak işler (XP ekler veya `player_entitlements` kaydı açar).

### 5.2. Güvenlik (RLS & Anti-Abuse)
- **RLS Kuralı:** Tüm tablolarda `SELECT` yalnızca `steam_id = auth.jwt()->>'steam_id'` koşuluyla açık (`quest_definitions` herkese `is_active = true` için `SELECT` açık). İstemciden doğrudan `INSERT / UPDATE / DELETE` **tamamen kapalıdır**.
- **Sunucu Fonksiyonları (`SECURITY DEFINER`):** `rpc_report_match`, `rpc_claim_quest`, `rpc_buy_upgrade`, `rpc_buy_power` tüm fiyat, ön koşul, bakiye ve ödül kontrollerini sunucu tarafında yapar.
- **P2P → Dedicated Server Geçişi:** Kısa vadede P2P host yapısında `rpc_report_match` istemci JWT'si + sunucu mantık kontrolleriyle (rate limit, `match_id` tekilliği, kill/dakika tavanı) korunur. İleride Steam Dedicated Server'a geçildiğinde `rpc_report_match` yalnızca sunucu gizli anahtarıyla (service role) çağrılacak şekilde tek noktadan kilitlenir.

### 5.3. LiveOps Akışı (Güncellemesiz Görev Ekleme)
1. Supabase Dashboard → `quest_definitions` tablosuna yeni satır ekle (veya mevcut satırın `is_active` değerini `false` yap).
2. İstemci bir sonraki açılışta veya ana menüye dönüşte `rpc_get_player_bundle` ile güncel listeyi çeker; yeni görev hem Türkçe hem İngilizce olarak anında görünür ve takip edilir.

---

## 6. Kenar Durumları (Edge Cases)

| Durum | Tanımlı Davranış |
|---|---|
| **Erken çıkış (`abandoned`)** | `return_to_menu` çağrıldığında `MatchEventBuffer` temizlenir; görev raporu gönderilmez. Maç `MatchStats` tarafında yine `abandoned` sayılır ama görev ilerlemesi sıfırlanır. |
| **Host migration** | `MatchEventBuffer` ve maçın ortak `match_id`'si `GameManager.get_migration_state()` snapshot'ına dahil edilir; yeni hosta geçince kayıtlar kaybolmaz. |
| **Karışık oda (insan + bot)** | Odada maç boyunca herhangi bir bot yer aldıysa `has_bots = true` işaretlenir. PvP görevleri (`filters.has_bots = false`) hiç tetiklenmez; yalnızca Bot Eğitim görevleri ilerler. |
| **Çevrimdışı / Supabase erişim hatası** | Son çekilen profil ve görev listesi salt-okunur yerel önbellekten gösterilir. Satın alma ve `ÖDÜLÜ AL` işlemleri sunucu erişimi olmadan kilitlenir; maç sonu raporu başarısız olursa kısa yeniden deneme (retry) kuyruğuna alınır. |
| **Ağ zaman aşımı / çift tıklama** | `match_id` (`UNIQUE (match_id, steam_id)`) ve `rpc_claim_quest` (`status = 'completed'` şartı) idempotenttir; aynı maç veya aynı ödül asla iki kez işlenmez. |
| **Görev süresi doldu / LiveOps ile kapatıldı** | Yeni olaylar o görevi artık ilerletmez. Ancak oyuncu görevi süresi dolmadan `completed` yaptıysa, ödülü alabilmesi için `claimed` olmamış tamamlanmış görevler listede görünmeye devam eder (veya 7 günlük alma penceresi tanınır). |
| **Zincir görevler (`prereq_quest_id`)** | Ön koşul görevi `claimed` (veya `completed`) olmadan bir sonraki halka aktif olmaz ve olay toplamaz. |
| **Gelecek faz: Eşit / Yükseltmesiz Mod** | Oynanış etkileyen `player_entitlements` (ör. `extra_power_slot`) yükseltmesiz oda kuralında otomatik devre dışı kalır; kozmetik ve `xp_boost` etkilenmez. |

---

## 7. Godot İstemci Mimarisi & UI/UX Entegrasyonu

Proje kurallarına tam uyum: editör açıkken `project.godot` düzenlenmez → **yeni autoload eklenmez**, yeni sınıflar `class_name` + statik API / `preload` desenini izler (`PlayerProfile.gd` ve `MatchStats.gd` ile aynı).

### 7.1. İstemci Modülleri
1. **`scenes/profile/MatchEventCollector.gd`**
   - Maç başlarken (`_match_go_rpc`) sıfırlanır, ortak `match_id` ve oda bağlamını (`has_bots`, `human_count`, `bot_difficulty`, `map`, `mode`) kaydeder.
   - `GameManager` ve `PowerupManager` sinyallerinden yerel oyuncunun olaylarını `MatchEventBuffer` dizisinde biriktirir.
   - Maç bitince (`_end_game_rpc`) paketi üretir; erken çıkışta temizlenir.
2. **`scenes/profile/QuestManager.gd`**
   - Görev tanımlarını ve ilerlemeyi tutar; filtre eşleştirici fonksiyonunu barındırır (Aşama 1'de yerel değerlendirme, Aşama 2'de Supabase önbellek + RPC sarmalayıcısı).
   - Aktif dile (`Lang`) göre `i18n["tr"]` / `i18n["en"]` metnini döner.
3. **`scenes/network/BackendClient.gd`** *(Aşama 2)*
   - `HTTPRequest` tabanlı Supabase REST / RPC / Edge Function istemcisi; JWT yenileme ve tek kapı hata yönetimi.
4. **Mevcut Sınıflarda Tek Nokta Geçişi**
   - `PlayerProfile.gd`, `MatchStats.gd` ve `PowerTrees.gd` dış arayüzleri değişmeden depolama katmanında `BackendClient` ile konuşacak şekilde bağlanır.

### 7.2. UI/UX Planı (`SANAT_KITABI.md` — Sis & Cam, 1920×1080)
- **PROFİL Modalı (`UpgradePage.gd`):** Mevcut `KARAKTER GELİŞİMİ | GÜÇ GELİŞİMİ | İSTATİSTİK` sekmelerinin yanına 4. sekme olarak **`GÖREVLER`** eklenir.
  - Üst şerit: Kategori filtre sekmeleri (`GÜNLÜK` · `HAFTALIK` · `KARİYER` · `ETKİNLİK / BOT`).
  - Görev satırı: Başlık, açıklama, tek ilerleme çubuğu + sayaç (`42 / 100`), ödül çipi (`+1500 XP`) ve tamamlandıysa kehribar **`ÖDÜLÜ AL`** (`PrimaryButton`).
  - Ana menüdeki `PROFİL` butonunda alınmamış ödül varsa küçük kehribar bildirim göstergesi.
- **Maç Sonu Ekranı:** Mevcut Zafer / MVP / XP ekranında o maçta ilerleyen veya tamamlanan görevleri gösteren kompakt *"GÖREV İLERLEMESİ"* şeridi.

---

## 8. Aşamalı Uygulama Yol Haritası ve Kabul Kriterleri

### Aşama 1 — Yerel Olay & Görev Motoru + UI (Backend Beklemeden)
- `MatchEventCollector.gd` + `QuestManager.gd` + varsayılan örnek görev seti (`res://data/quests_default.json`) + yerel kayıt (`user://quests.cfg`).
- `PROFİL → GÖREVLER` sekmesi + maç sonu görev ilerleme şeridi.
- **Kabul Kriterleri:**
  - [ ] Botlu maçta PvP görevleri ilerlemiyor; Bot Eğitim görevleri ilerliyor.
  - [ ] Botsuz (şifreli dahil) maçta bıçak/kart/MVP olayları ilgili görevleri doğru artırıyor.
  - [ ] Maç bitmeden çıkıldığında (`abandoned`) o maçtaki görev ilerlemesi sıfırlanıyor.
  - [ ] Tamamlanan görevde `ÖDÜLÜ AL` yalnızca bir kez XP veriyor ve durum `claimed` oluyor.
  - [ ] Dil TR ↔ EN değiştirildiğinde görev metinleri anlık değişiyor.

### Aşama 2 — Supabase DB + Steam Auth + RPC Entegrasyonu
- 8 tablonun SQL migration'ı, RLS politikaları, `auth-steam` Edge Function ve 4 RPC fonksiyonu (`rpc_get_player_bundle`, `rpc_report_match`, `rpc_claim_quest`, `rpc_buy_upgrade` / `rpc_buy_power`).
- `BackendClient.gd` entegrasyonu; `PlayerProfile`, `MatchStats`, `QuestManager` sunucuya bağlanır.
- **Kabul Kriterleri:**
  - [ ] İstemci doğrudan `players` veya `player_quest_progress` tablolarına `UPDATE` atmaya çalıştığında RLS tarafından reddediliyor.
  - [ ] Aynı `match_id` iki kez gönderildiğinde ikinci istek yok sayılıyor (çift XP / çift görev ilerlemesi yok).
  - [ ] Supabase Dashboard'dan yeni görev eklendiğinde istemci güncellenmeden bir sonraki açılışta oyunda görünüyor ve tamamlanabiliyor.
  - [ ] Bir görev `is_active = false` yapıldığında yeni maçlarda artık ilerlemiyor.

### Aşama 3 — LiveOps Genişleme & Steam Başarımları
- Kariyer görevleri için Steam Achievements (`Steam.setAchievement`) eşleştirmesi.
- İlk süreli/kozmetik ödül türlerinin (`xp_boost`, `cosmetic`, opsiyonel `extra_power_slot`) `player_entitlements` üzerinden etkinleştirilmesi.
