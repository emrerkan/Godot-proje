# TacticalDark — Görev Sistemi (Bağımsız + Ağaç), Profil ve Supabase DB Tasarım Dokümanı

> **Durum:** Tasarım Onaylandı (Uygulama Bekliyor)  
> **Son Güncelleme:** 2026-12-10  
> **İlgili Mevcut Modüller:** `scenes/profile/PlayerProfile.gd`, `scenes/profile/PowerTrees.gd`, `scenes/profile/MatchStats.gd`, `autoload/GameManager.gd`, `scenes/ui/UpgradePage.gd`, `scenes/ui/IconSet.gd`, `docs/SANAT_KITABI.md`

---

## 1. Genel Bakış ve Amaç

TacticalDark'ın Steam sürümü için tüm oyuncu ilerlemesini (profil, XP, karakter yükseltmeleri, güç ağaçları, maç istatistikleri ve görev sistemi) tek bir merkezi veritabanı (**Supabase / PostgreSQL**) altında toplamak; görev sistemini ise **oyuna istemci güncellemesi yapmadan** hem **bağımsız görevler** hem de **dallanan/birleşen görev ağaçları (DAG)** eklenip çıkarılabilecek (**LiveOps / veri odaklı**) bir yapıda kurmaktır.

### Temel Hedefler
1. **Güncellemesiz Görev ve Ağaç Yönetimi:** Yeni bağımsız görev veya komple yeni bir görev ağacı ekleme, hedef/ödül değiştirme, tarihli etkinlik başlatma ve görev kapatma işlemleri yalnızca veritabanından yapılır; Godot istemcisinde kod/çeviri güncellemesi gerekmez.
2. **Bağımsız + Bağımlı Hibrit Yapı:** Günlük/haftalık görevler bağımsız liste olarak çalışırken, Kariyer / Operasyon / Bot Eğitim görevleri tıpkı `PowerTrees.gd` gibi dallanan ve birleşen ağaçlar halinde ilerleyebilir.
3. **Birleşik Oyuncu Profili:** Mevcut yerel dosyalar (`user://profile.cfg`, `user://stats.cfg`) Steam kimliği (`steam_id`) altında Supabase'e taşınır.
4. **Sıfır Maç İçi Ağ Yükü:** Maç sırasında HTTP isteği atılmaz; olaylar bellekte toplanır ve yalnızca maç normal bittiğinde tek bir toplu rapor olarak gönderilir.
5. **Geleceğe Hazır Ödül Altyapısı:** İlk aşamada ödüller yalnızca **XP** olur; ancak veritabanı şeması baştan süreli haklara (*X günlük 2. güç slotu, XP artırıcı, güç kuponu*) ve kozmetiklere (*unvan, rozet, kıyafet varyantı*) hazır kurulur.

---

## 2. Kilitlenen Tasarım Kararları

| Konu | Karar | Gerekçe |
|---|---|---|
| **Backend / DB** | **Supabase** (PostgreSQL + JSONB + RLS + Edge Functions + `pg_cron`) | İlişkisel + JSONB esnekliği; Supabase Studio ile ekstra kod yazmadan LiveOps görev yönetimi; 1.000 anlık / 100.000 toplam oyuncu için fazlasıyla yeterli. |
| **Görev Kategorileri** | **Günlük** (00:00 UTC, 3 görev) · **Haftalık** (Pazartesi, 4–5 görev) · **Kariyer** (kalıcı, ağaç/zincir) · **Etkinlik / Bot Eğitim** | Hem kısa vadeli geri dönüş hem uzun vadeli hedef + yeni oyuncular için bot eğitimi. |
| **Bağımsız / Bağımlı Yapı** | Tek şemada hem **bağımsız** (`tree_id = null`) hem **ağaç/DAG** (`tree_id` + `prereq_quest_ids[]` + `ui_col/ui_row`) desteklenir. | Günlük/haftalık görevler düz liste, kariyer/operasyon görevleri `PowerTrees.gd` benzeri görsel ağaç olarak sunulabilir. |
| **Bot Kuralı** | Maçta en az 1 bot varsa (`has_bots = true`) **PvP görevleri sayılmaz**; yalnızca **Bot Eğitim** görevleri işler. | Kolay botlarla PvP görevlerinin (ör. 20 MVP, 50 bıçak) suiistimal edilmesini engeller. |
| **Özel / Şifreli Odalar** | Botsuz (`has_bots = false`) şifreli odalarda PvP görevleri **normal işler**. | Arkadaşlarla kurulan odalarda ilerleme hissini kesmez; suiistimal sunucu tarafı makul sınırlarla dengelenir. |
| **Erken Çıkış (`abandoned`)** | Maç bitmeden çıkılırsa o maçtaki görev ilerlemesi **sıfırlanır / işlenmez**. | Maçı terk etmeyi caydırır; maç sonu toplu rapor mimarisiyle birebir örtüşür. |
| **Ödül Kapsamı** | İlk aşama **XP**; şema **süreli/kullanımlık haklar** ve **kozmetiklere** baştan hazır (`rewards` JSONB + `player_entitlements`). | Şema değişikliği/migration gerekmeden yeni ödül türleri açılabilir. |
| **Çoklu Dil (TR/EN)** | Görev ve ağaç başlık/açıklamaları `i18n` JSONB içinde tutulur. | Yeni görev veya ağaç eklendiğinde istemcideki `LangEN.gd` dosyasını güncelleme zorunluluğunu kaldırır. |

---

## 3. Olay Tabanlı & Veri Odaklı Görev Motoru

İstemci (Godot) hangi görevlerin var olduğunu bilmez; yalnızca sabit bir **atomik olay sözlüğü** üretir. Görev kuralları ve ağaç bağlantıları tamamen veritabanında veri olarak tanımlanır.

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

### 3.3. Bağımsız ve Bağımlı (Ağaç / DAG) Görev Yapısı

Sistem tek bir veri modeliyle **iki görev biçimini** birden destekler:

1. **Bağımsız (Standalone) Görevler:**
   - `tree_id = null`, `prereq_quest_ids = []`.
   - Doğrudan aktiftir; Günlük, Haftalık veya tek seferlik Etkinlik görevleri bu biçimde çalışır.
   - UI'da **liste** olarak gösterilir.

2. **Bağımlı (Ağaç / DAG) Görevler:**
   - Bir `quest_trees` kaydına bağlıdır (`tree_id = "combat_ops"` gibi).
   - `prereq_quest_ids TEXT[]` dizisi ile tek ön koşul (zincir), birden fazla kola ayrılma (dallanma) ve iki kolun tek final görevinde birleşmesi (elmas / DAG) desteklenir.
   - `prereq_mode`:
     - `'all'` *(varsayılan — AND)*: Listedeki **tüm** ön koşullar tamamlanınca açılır.
     - `'any'` *(OR)*: Ön koşullardan **en az biri** tamamlanınca açılır (alternatif rota).
   - `unlock_trigger`: `'completed'` *(varsayılan)* — ön koşul görevi hedefe ulaştığı anda sonraki düğüm açılır (oyuncu ödülü almayı unutsa bile ilerlemesi boşa gitmez).
   - **Güncellemesiz UI Yerleşimi:** Tıpkı `PowerTrees.gd` içindeki `pos: Vector2i(col, row)` mantığı gibi, her düğüm veritabanında `ui_col` (sütun, soldan sağa 0, 1, 2, 3...) ve `ui_row` (satır, yukarıdan aşağıya 0, 1, 2...) koordinatını taşır. İstemci bu koordinatlara göre düğümleri yerleştirir ve `prereq_quest_ids` bağlantılarından otomatik çizgi çizer.
   - **Kilit Kuralı:** `locked` durumdaki bir görev olay toplamaz. Ön koşul tamamlandığında düğüm `active` durumuna geçer ve o andan sonraki olaylarla ilerler.
   - **Döngü Güvenliği:** DB'ye görev eklerken/güncellerken döngüsel bağımlılık (`A → B → A`) olmamalıdır (DAG kuralı; Supabase'de basit bir doğrulama fonksiyonu veya trigger ile engellenebilir).

#### Düğüm Durum Makinesi (UI ve Sunucu İçin 4 Net Durum)

| Durum | Anlamı | Olay Toplar mı? | UI Davranışı |
|---|---|---|---|
| `locked` | Ön koşul görev(ler)i tamamlanmamış | Hayır | Kilitli çerçeve; gereksinim bağlantısı kesik/sönük |
| `active` | Ön koşullar tamam, görev devam ediyor | Evet | İlerleme çubuğu + sayaç (`42 / 100`) |
| `completed` | Hedefe ulaşıldı, ödül alınmayı bekliyor | Hayır | Kehribar vurgu + bildirim noktası + `ÖDÜLÜ AL` aktif |
| `claimed` | Ödül alındı, görev bitti | Hayır | Yeşil/tamamlandı durumu |

#### Örnek Ağaç Şeması (`combat_ops` — Soldan Sağa Dallanan & Birleşen Ağaç)

```
Sütun 0              Sütun 1                  Sütun 2                    Sütun 3
                     ┌─ [a1: 15 Bıçak] ─────▶ [a2: 50 Bıçak] ──────────┐
[root: 25 Öldürme] ──┤  (col:1, row:0)        (col:2, row:0)           ├─▶ [final: 20 MVP]
(col:0, row:1)       │                                                 │   (col:3, row:1)
                     └─ [b1: 50 Öldürme] ───▶ [b2: 100 Öldürme] ───────┘   prereq: [a2, b2]
                        (col:1, row:2)        (col:2, row:2)               mode: "any" veya "all"
```

### 3.4. Örnek Görev Tanımları (JSON)

**Örnek 1 — Ağaç Düğümü (Üst Dal: 50 Bıçak Öldürme, PvP):**
```json
{
  "id": "combat_a2_knife_50",
  "tree_id": "combat_ops",
  "category": "career",
  "event_type": "kill",
  "filters": { "weapon": "knife", "has_bots": false, "vs_bot": false },
  "target_value": 50,
  "rewards": [{ "type": "xp", "amount": 2000 }],
  "i18n": {
    "tr": { "title": "Sessiz Bıçak", "desc": "Gerçek oyunculara karşı 50 bıçak öldürmesi yap" },
    "en": { "title": "Silent Blade", "desc": "Get 50 knife eliminations against players" }
  },
  "prereq_quest_ids": ["combat_a1_knife_15"],
  "prereq_mode": "all",
  "ui_col": 2,
  "ui_row": 0,
  "icon_id": "damage",
  "is_active": true,
  "starts_at": null,
  "ends_at": null
}
```

**Örnek 2 — Ağaç Finali (İki Dalın Birleştiği Ustalık Görevi):**
```json
{
  "id": "combat_final_mvp_20",
  "tree_id": "combat_ops",
  "category": "career",
  "event_type": "match_mvp",
  "filters": { "has_bots": false, "human_count": { "gte": 4 } },
  "target_value": 20,
  "rewards": [
    { "type": "xp", "amount": 5000 },
    { "type": "cosmetic", "item_id": "title_apex_operator" }
  ],
  "i18n": {
    "tr": { "title": "Saha Lideri", "desc": "En az 4 oyunculu PvP maçlarda 20 kez MVP ol" },
    "en": { "title": "Field Leader", "desc": "Earn MVP 20 times in 4+ player PvP matches" }
  },
  "prereq_quest_ids": ["combat_a2_knife_50", "combat_b2_kill_100"],
  "prereq_mode": "all",
  "ui_col": 3,
  "ui_row": 1,
  "icon_id": "weapon",
  "is_active": true,
  "starts_at": null,
  "ends_at": null
}
```

**Örnek 3 — Bağımsız Günlük Görev (Liste Görünümü, `tree_id: null`):**
```json
{
  "id": "daily_card_pickup_2",
  "tree_id": null,
  "category": "daily",
  "event_type": "card_pickup",
  "filters": { "has_bots": false },
  "target_value": 2,
  "rewards": [{ "type": "xp", "amount": 350 }],
  "i18n": {
    "tr": { "title": "Kart Avcısı", "desc": "PvP maçlarda 2 kez erişim kartı al" },
    "en": { "title": "Card Hunter", "desc": "Pick up the access card 2 times in PvP matches" }
  },
  "prereq_quest_ids": [],
  "prereq_mode": "all",
  "ui_col": null,
  "ui_row": null,
  "icon_id": "sat",
  "is_active": true,
  "starts_at": null,
  "ends_at": null
}
```

**Örnek 4 — Bot Eğitim Görevi (Ağaç veya Bağımsız Olabilir):**
```json
{
  "id": "bot_hard_win_3",
  "tree_id": "bot_bootcamp",
  "category": "bot_training",
  "event_type": "match_complete",
  "filters": { "result": "win", "has_bots": true, "bot_difficulty": "hard" },
  "target_value": 3,
  "rewards": [{ "type": "xp", "amount": 600 }],
  "i18n": {
    "tr": { "title": "Zorlu Tatbikat", "desc": "Zor botların bulunduğu 3 maçı kazan" },
    "en": { "title": "Hard Drill", "desc": "Win 3 matches with Hard bots" }
  },
  "prereq_quest_ids": ["bot_medium_win_2"],
  "prereq_mode": "all",
  "ui_col": 2,
  "ui_row": 1,
  "icon_id": "health",
  "is_active": true,
  "starts_at": null,
  "ends_at": null
}
```

---

## 4. Supabase Veritabanı Şeması (9 Tablo)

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

### 4.6. `quest_trees` *(LiveOps — Görev Ağaçları Tablosu)*
Bağımlı görev gruplarının başlıklarını, sırasını ve ikonlarını istemci güncellemesi olmadan tanımlar.
- `id TEXT PRIMARY KEY` *(ör. `combat_ops`, `extraction_ops`, `bot_bootcamp`, `tank_mastery`)*
- `category TEXT NOT NULL` (`career`, `event`, `bot_training`)
- `i18n JSONB NOT NULL` (`{"tr": {"name": "ÇATIŞMA", "desc": "..."}, "en": {...}}`)
- `icon_id TEXT` *(mevcut `IconSet.gd` anahtarları)*
- `is_active BOOLEAN NOT NULL DEFAULT true`
- `starts_at TIMESTAMPTZ`
- `ends_at TIMESTAMPTZ`
- `sort_order INTEGER NOT NULL DEFAULT 100`
- `created_at TIMESTAMPTZ NOT NULL DEFAULT now()`

### 4.7. `quest_definitions` *(LiveOps — Görev Tanımları Tablosu)*
Hem bağımsız (`tree_id IS NULL`) hem ağaç (`tree_id IS NOT NULL`) görevlerini tutar.
- `id TEXT PRIMARY KEY`
- `tree_id TEXT REFERENCES quest_trees(id) ON DELETE SET NULL` *(NULL = bağımsız görev)*
- `category TEXT NOT NULL` (`daily`, `weekly`, `career`, `event`, `bot_training`)
- `event_type TEXT NOT NULL`
- `filters JSONB NOT NULL DEFAULT '{}'::jsonb`
- `target_value INTEGER NOT NULL CHECK (target_value > 0)`
- `rewards JSONB NOT NULL DEFAULT '[]'::jsonb`
- `i18n JSONB NOT NULL` (`{"tr": {"title": "...", "desc": "..."}, "en": {...}}`)
- `prereq_quest_ids TEXT[] NOT NULL DEFAULT '{}'` *(boş = kök veya bağımsız)*
- `prereq_mode TEXT NOT NULL DEFAULT 'all' CHECK (prereq_mode IN ('all', 'any'))`
- `ui_col SMALLINT` *(ağaç ızgara sütunu; bağımsızlarda NULL)*
- `ui_row SMALLINT` *(ağaç ızgara satırı; bağımsızlarda NULL)*
- `icon_id TEXT` *(mevcut `IconSet.gd` anahtarı)*
- `is_active BOOLEAN NOT NULL DEFAULT true`
- `starts_at TIMESTAMPTZ`
- `ends_at TIMESTAMPTZ`
- `sort_order INTEGER NOT NULL DEFAULT 100`
- `created_at TIMESTAMPTZ NOT NULL DEFAULT now()`

### 4.8. `player_quest_progress`
- `steam_id TEXT NOT NULL REFERENCES players(steam_id) ON DELETE CASCADE`
- `quest_id TEXT NOT NULL REFERENCES quest_definitions(id) ON DELETE CASCADE`
- `reset_key TEXT NOT NULL`
  - Kariyer / Etkinlik / Bot Eğitim: `'permanent'`
  - Günlük: `'2026-12-04'` (`YYYY-MM-DD`, UTC)
  - Haftalık: `'2026-W49'` (`ISO YYYY-Www`, UTC)
- `current_value INTEGER NOT NULL DEFAULT 0 CHECK (current_value >= 0)`
- `status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'completed', 'claimed'))`
- `completed_at TIMESTAMPTZ`
- `claimed_at TIMESTAMPTZ`
- `PRIMARY KEY (steam_id, quest_id, reset_key)`

### 4.9. `player_entitlements` *(İleri Faz — Süreli & Kalıcı Haklar)*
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
2. **Başlangıç Senkronu:** İstemci tek bir RPC (`rpc_get_player_bundle`) ile profilini, yükseltmelerini, güçlerini, istatistiklerini, aktif `quest_trees` + `quest_definitions` listesini, kendi `player_quest_progress` kayıtlarını ve aktif haklarını çeker.
3. **Maç İçi:** Hiç HTTP isteği atılmaz. `MatchEventCollector` olayları bellekte (`MatchEventBuffer`) toplar.
4. **Maç Sonu:** Yalnızca maç normal bittiğinde (`_end_game_rpc`) istemci `rpc_report_match(match_payload)` çağırır. Sunucu tek transaction içinde:
   - `match_id` tekrarını kontrol eder (`UNIQUE` constraint).
   - Mantık sınırlarını doğrular (maç süresi, süreye oranlı makul kill/kart üst sınırı).
   - `match_history` ve `player_stats_by_char` tablolarını günceller.
   - `match_xp` + varsa aktif `xp_boost` çarpanını `players` tablosuna işler.
   - Ön koşulları sağlanmış (`active`) görevleri filtrelerle eşleştirip `player_quest_progress` satırlarını artırır; hedefe ulaşanları `completed` yapar.
   - Güncel XP ve o maçta ilerleyen/tamamlanan/yeni açılan görev listesini istemciye döner.
5. **Ödül Alma (`Claim`):** Oyuncu `GÖREVLER` ekranında `ÖDÜLÜ AL` butonuna bastığında `rpc_claim_quest(quest_id, reset_key)` çalışır; sunucu durumu `completed → claimed` yapar, `rewards` dizisini atomik olarak işler (XP ekler veya `player_entitlements` kaydı açar).

### 5.2. Güvenlik (RLS & Anti-Abuse)
- **RLS Kuralı:** Tüm oyuncu tablolarında `SELECT` yalnızca `steam_id = auth.jwt()->>'steam_id'` koşuluyla açık (`quest_trees` ve `quest_definitions` herkese `is_active = true` için `SELECT` açık). İstemciden doğrudan `INSERT / UPDATE / DELETE` **tamamen kapalıdır**.
- **Sunucu Fonksiyonları (`SECURITY DEFINER`):** `rpc_report_match`, `rpc_claim_quest`, `rpc_buy_upgrade`, `rpc_buy_power` tüm fiyat, ön koşul, bakiye ve ödül kontrollerini sunucu tarafında yapar.
- **P2P → Dedicated Server Geçişi:** Kısa vadede P2P host yapısında `rpc_report_match` istemci JWT'si + sunucu mantık kontrolleriyle (rate limit, `match_id` tekilliği, kill/dakika tavanı) korunur. İleride Steam Dedicated Server'a geçildiğinde `rpc_report_match` yalnızca sunucu gizli anahtarıyla (service role) çağrılacak şekilde tek noktadan kilitlenir.

### 5.3. LiveOps Akışı (Güncellemesiz Görev / Ağaç Ekleme)
1. **Yeni bağımsız görev:** Supabase Dashboard → `quest_definitions` tablosuna `tree_id = null` satır ekle.
2. **Yeni görev ağacı:** `quest_trees` tablosuna ağaç başlığını ekle → `quest_definitions` tablosuna düğümleri `tree_id`, `prereq_quest_ids`, `ui_col`, `ui_row` ile ekle.
3. **Kapatma:** `is_active = false` yap (veya `ends_at` tarihini doldur).
4. İstemci bir sonraki açılışta veya ana menüye dönüşte `rpc_get_player_bundle` ile güncel yapıyı çeker; yeni görev veya ağaç hem Türkçe hem İngilizce olarak otomatik çizilir.

---

## 6. Kapasite, Maliyet ve Bakım Analizi (1.000 Anlık / 100.000 Toplam Oyuncu)

Hedef ölçek (maksimum **1.000 anlık oyuncu**, **100.000 toplam oyuncu**) Supabase için küçük-orta bir yüktür ve rahatlıkla yeterlidir.

### 6.1. Yük Hesabı
- **İstek/sn (1.000 anlık oyuncu):** Varsayılan 10 dk maçta her oyuncu maç sonunda 1 rapor yollar → 1.000 / 10 dk ≈ **100 rapor/dk ≈ 2 istek/sn**. Giriş, ödül alma ve yükseltme satın alma dahil en yoğun anda **5–15 istek/sn** (küçük bir Postgres örneğinin %1 kapasitesinin altında).
- **Bağlantı sayısı:** Godot, Supabase'e HTTP/PostgREST üzerinden bağlanır; doğrudan Postgres bağlantısı açmadığı için 1.000 oyuncu = 1.000 DB bağlantısı olmaz.
- **Veri trafiği:** Giriş paketi ~10–20 KB, maç raporu ~2–5 KB → aylık birkaç GB (Pro plan sınırının çok altında).

### 6.2. Depolama Tahmini (100.000 Oyuncu)

| Tablo Grubu | Tahmini Satır | Tahmini Boyut |
|---|---|---|
| `players` + `player_character_upgrades` + `player_powers` + `player_stats_by_char` | ~4–5 milyon | ~0.5 GB |
| `match_history` (oyuncu başı son 100 maç tutulursa) | maks. 10 milyon | ~2 GB |
| `player_quest_progress` (temizlik olmazsa her yıl büyür) | temizlikle sabit | ~0.5 GB |
| **Toplam** | | **~3 GB** *(Pro plan 8 GB içi)* |

### 6.3. Zorunlu Operasyonel Kurallar
1. **Pro Plan Şartı:** Ücretsiz plan 1 hafta hareketsizlikte duraklatılır ve otomatik yedek almaz; Steam canlı ortamında **Pro Plan** (tahmini \$25–85/ay, güncel fiyat `supabase.com/pricing`'den doğrulanmalı) kullanılmalıdır.
2. **Zamanlanmış Temizlik (`pg_cron`):**
   - `player_quest_progress`: 30 günden eski `daily` ve `weekly` kayıtları haftalık temizlenir (`permanent` kariyer kayıtlarına dokunulmaz).
   - `match_history`: Oyuncu başına en yeni 100 maç dışındaki eski satırlar temizlenir (`player_stats_by_char` toplamları ayrı tutulduğu için toplam istatistikler düşmez).
3. **Bölge Seçimi:** Türkiye/Avrupa oyuncu kitlesi için **Frankfurt (`eu-central-1`)**.
4. **Supabase'in Kapsamı Dışında Kalanlar:**
   - Maç içi gerçek zamanlı trafik ENet P2P olarak kalır (Supabase'e gitmez).
   - İnternet üzerinden oda keşfi/eşleştirme için **Steam Lobbies + Steam Networking (Relay)** kullanılır.
5. **Büyüme & Taşınabilirlik:** 10.000 anlık oyuncuya çıkılsa bile mimari değişmez, panelden sunucu boyutu büyütülür; standart PostgreSQL olduğu için gerekirse başka bir sunucuya taşınabilir.

---

## 7. Kenar Durumları (Edge Cases)

| Durum | Tanımlı Davranış |
|---|---|
| **Erken çıkış (`abandoned`)** | `return_to_menu` çağrıldığında `MatchEventBuffer` temizlenir; görev raporu gönderilmez. Maç `MatchStats` tarafında `abandoned` sayılır ama o maçın görev ilerlemesi sıfırlanır. |
| **Host migration** | `MatchEventBuffer` ve maçın ortak `match_id`'si `GameManager.get_migration_state()` snapshot'ına dahil edilir; yeni hosta geçince kayıtlar kaybolmaz. |
| **Karışık oda (insan + bot)** | Odada maç boyunca herhangi bir bot yer aldıysa `has_bots = true` işaretlenir. PvP görevleri (`filters.has_bots = false`) hiç tetiklenmez; yalnızca Bot Eğitim görevleri ilerler. |
| **Çevrimdışı / Supabase erişim hatası** | Son çekilen profil ve görev/ağaç listesi salt-okunur yerel önbellekten gösterilir. Satın alma ve `ÖDÜLÜ AL` işlemleri sunucu erişimi olmadan kilitlenir; maç sonu raporu başarısız olursa kısa yeniden deneme (retry) kuyruğuna alınır. |
| **Ağ zaman aşımı / çift tıklama** | `match_id` (`UNIQUE (match_id, steam_id)`) ve `rpc_claim_quest` (`status = 'completed'` şartı) idempotenttir; aynı maç veya aynı ödül asla iki kez işlenmez. |
| **Görev süresi doldu / LiveOps ile kapatıldı** | Yeni olaylar o görevi artık ilerletmez. Ancak oyuncu görevi süresi dolmadan `completed` yaptıysa, ödülü alabilmesi için `claimed` olmamış tamamlanmış görevler listede görünmeye devam eder (veya 7 günlük alma penceresi tanınır). |
| **Ağaçta ön koşul yeni açıldığında** | Ön koşul görevi bir maçta `completed` olduğunda sonraki düğüm `active` durumuna geçer; bir sonraki maçtan itibaren olay toplamaya başlar (tek maçta taşma/çift sayım karmaşası olmaz). |
| **Ağaçtan ortadaki bir görev LiveOps ile kapatılırsa** | `is_active = false` yapılan ara düğümün altındaki görevler kilitli kalmaması için LiveOps kuralı: ara düğüm silinmez/kapatılmaz, ya tüm ağaç kapatılır ya da alt düğümün `prereq_quest_ids` alanı güncellenir. |
| **Gelecek faz: Eşit / Yükseltmesiz Mod** | Oynanış etkileyen `player_entitlements` (ör. `extra_power_slot`) yükseltmesiz oda kuralında otomatik devre dışı kalır; kozmetik ve `xp_boost` etkilenmez. |

---

## 8. Godot İstemci Mimarisi & UI Tasarım Brifi

> **Başka Sohbette UI Tasarımı İçin Not:** Bu bölüm, görev ekranı (UI/UX) tasarımını yapacak sohbete doğrudan bağlam olarak verilebilir.

### 8.1. İstemci Modülleri (Autoload Eklemeden `preload` / Statik Desen)
1. **`scenes/profile/MatchEventCollector.gd`:** Maç başında sıfırlanır (`match_id`, `has_bots`, `human_count`, `bot_difficulty`, `map`, `mode`), `GameManager` ve `PowerupManager` sinyallerinden yerel olayları toplar; yalnızca normal maç sonunda paket üretir.
2. **`scenes/profile/QuestManager.gd`:** `quest_trees`, `quest_definitions` ve `player_quest_progress` verilerini tutar; düğüm durumunu (`locked` / `active` / `completed` / `claimed`) hesaplar; aktif dile (`Lang`) göre `i18n` metnini döner.
3. **`scenes/network/BackendClient.gd`** *(Aşama 2)*: Supabase REST / RPC / Edge Function istemcisi.

### 8.2. UI Tasarım Brifi (TacticalDark Görsel Kuralları & Görev Ekranı İhtiyaçları)

**Mevcut Görsel Sistem (`docs/SANAT_KITABI.md` — Sis & Cam v2 + `UpgradePage.gd`):**
- **Referans çözünürlük:** `1920×1080` (tüm ekran bu yüksekliğe sığmalı, taşma olmamalı; profil modalı sabit yükseklikli).
- **Stil:** Koyu saydam cam paneller (`SURFACE*`), ince beyaz kenarlık + beyaz köşe braketleri (`add_brackets`), sade palet.
- **Vurgu rengi kuralı:** Kehribar (`ACCENT`) **yalnızca** birincil eylem (`ÖDÜLÜ AL` — `PrimaryButton`, içi saydam cam + kehribar çerçeve + `ButtonGlow`), XP ve bildirim noktaları için kullanılır.
- **İkonlar:** Emoji **YASAK**; `scenes/ui/IconSet.gd` kodla çizilen vektör ikonlar kullanılır.
- **Ağaç durumu renkleri (`UpgradePage.gd` / `PowerTrees.gd` referansı):** Mevcut güç ağacında düğüm çerçeveleri ve bağlantı çizgileri durum renkli (`STATE_COLORS`: açık yeşil / sırası gelen sarı / kilitli kırmızı), düğüm içi saydamdır. Görev ağacı bu görsel dille tutarlı olmalı; ancak görevde 4 durum vardır: `locked` (kilitli), `active` (devam ediyor + ilerleme), `completed` (ödül bekliyor — kehribar nabız/vurgu), `claimed` (tamamlandı — yeşil).
- **Sayı gösterimi istisnası:** Karakter/güç yükseltmelerinde oyuncuya mutlak stat sayısı gösterilmez (yüzde kullanılır), **ancak görevlerde** hedef ilerlemesi net sayı olarak gösterilmelidir (`42 / 100`, `3 / 5`).

**UI'da Karşılanması Gereken 4 Ekran/Bileşen:**
1. **PROFİL Modalı (`UpgradePage.gd`) — 4. Sekme: `GÖREVLER`**
   - Mevcut sekmeler: `KARAKTER GELİŞİMİ | GÜÇ GELİŞİMİ | İSTATİSTİK | GÖREVLER`
   - Alt kategoriler (iki farklı görünüm türünü temizce ayırmalı):
     - **Liste Görünümü (Bağımsız Görevler):** `GÜNLÜK` (yenilenme geri sayımı ile), `HAFTALIK` (yenilenme geri sayımı ile), tekil `ETKİNLİK`.
     - **Ağaç Görünümü (Bağımlı Görevler):** `KARİYER` ve `BOT EĞİTİMİ` (soldan sağa `ui_col / ui_row` ızgarası, ağaç seçici üst/sol şerit, düğümler arası bağlantı çizgileri, sağda seçili görevin sabit detay paneli: başlık, açıklama, filtre etiketi [ör. *Sadece PvP* / *Bot Eğitimi*], ilerleme çubuğu `42/100`, ödül rozeti `+1500 XP`, `ÖDÜLÜ AL` butonu).
   - Kilitli düğüme tıklandığında hangi ön koşul görevlerin gerektiği anlaşılabilmeli (ör. detay panelinde ön koşul adı veya görsel bağlantı vurgusu).
2. **Ana Menü Bildirim Göstergesi:**
   - En az 1 `completed` (ödülü alınmamış) görev varsa sağ üstteki `PROFİL` butonunda (ve modal içindeki `GÖREVLER` sekmesinde) küçük kehribar bildirim noktası / sayaç.
3. **Maç Sonu Ekranı — Görev İlerleme Şeridi:**
   - Mevcut Zafer / MVP / XP ekranında yalnızca o maçta ilerleyen, tamamlanan veya yeni açılan görevleri gösteren kompakt bant (en fazla 3–4 satır).
4. **Gelecek Faz Ödül Gösterimi:**
   - Ödül çipleri şimdilik `+1500 XP` gösterir; tasarım ileride birden fazla ödül rozetini yan yana (ör. `+1000 XP` + `24 SAAT %25 XP` + `3 GÜN +1 SLOT` veya `UNVAN`) bozulmadan taşıyabilecek esneklikte olmalıdır.

---

## 9. Aşamalı Uygulama Yol Haritası ve Kabul Kriterleri

### Aşama 1 — Yerel Olay & Görev Motoru + UI (Backend Beklemeden)
- `MatchEventCollector.gd` + `QuestManager.gd` + örnek bağımsız + ağaç görev seti (`res://data/quests_default.json`) + yerel kayıt (`user://quests.cfg`).
- `PROFİL → GÖREVLER` sekmesi (liste + ağaç görünümü) + maç sonu görev ilerleme şeridi.
- **Kabul Kriterleri:**
  - [ ] Botlu maçta PvP görevleri ilerlemiyor; Bot Eğitim görevleri ilerliyor.
  - [ ] Botsuz (şifreli dahil) maçta bıçak/kart/MVP olayları ilgili görevleri doğru artırıyor.
  - [ ] Ağaçta `locked` görevler olay toplamıyor; ön koşul `completed` olunca sonraki düğüm açılıyor (`all` ve `any` modları doğru çalışıyor).
  - [ ] Maç bitmeden çıkıldığında (`abandoned`) o maçtaki görev ilerlemesi sıfırlanıyor.
  - [ ] Tamamlanan görevde `ÖDÜLÜ AL` yalnızca bir kez XP veriyor ve durum `claimed` oluyor.
  - [ ] Dil TR ↔ EN değiştirildiğinde ağaç ve görev metinleri anlık değişiyor.

### Aşama 2 — Supabase DB + Steam Auth + RPC + `pg_cron`
- 9 tablonun SQL migration'ı, RLS politikaları, `auth-steam` Edge Function, 4 RPC fonksiyonu ve `pg_cron` temizlik işleri.
- `BackendClient.gd` entegrasyonu; `PlayerProfile`, `MatchStats`, `QuestManager` sunucuya bağlanır.
- **Kabul Kriterleri:**
  - [ ] İstemci doğrudan `players` veya `player_quest_progress` tablolarına `UPDATE` atmaya çalıştığında RLS tarafından reddediliyor.
  - [ ] Aynı `match_id` iki kez gönderildiğinde ikinci istek yok sayılıyor.
  - [ ] Supabase Dashboard'dan yeni bir görev veya yeni bir görev ağacı eklendiğinde istemci güncellenmeden bir sonraki açılışta oyunda görünüyor, çiziliyor ve tamamlanabiliyor.
  - [ ] `pg_cron` 30 günden eski günlük/haftalık ilerlemeleri temizlerken `permanent` kariyer görevlerine dokunmuyor.

### Aşama 3 — LiveOps Genişleme & Steam Başarımları
- Kariyer görevleri için Steam Achievements (`Steam.setAchievement`) eşleştirmesi.
- İlk süreli/kozmetik ödül türlerinin (`xp_boost`, `cosmetic`, opsiyonel `extra_power_slot`) `player_entitlements` üzerinden etkinleştirilmesi.
