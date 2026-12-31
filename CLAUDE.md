# TacticalDark — Kod Haritası

3D top-down taktik nişancı, Godot 4.6 / GDScript 2.0, Forward+ renderer. 4 takım (5v5v5v5),
ENet multiplayer (port 7777). Karanlık harita + el feneri. Kart alıp kapıya teslim eden takım kazanır.

Bu dosya **fonksiyon/sinyal/RPC bağlantı haritasıdır** — "X nerede tetikleniyor", "Y'yi kim çağırıyor"
sorularına nokta atışı cevap vermek için. **Yeni oturumda önce [docs/PROJE_GECMISI.md](docs/PROJE_GECMISI.md)'yi oku**:
kullanıcı tercihleri (Türkçe cevap), karar gerekçeleri, özellik geçmişi, açık işler, test yöntemi ve tuzaklar orada.
Teknik doküman: `DOKUMANTASYON.md`, oyun tasarımı: `OYUN_TASARIM_DOKUMANI.md`.

## Profil / XP — `scenes/profile/PlayerProfile.gd` (class_name, statik, kullananlar `preload` eder)
Kalıcı profil `user://profile.cfg`: `xp` (harcanabilir), `total_xp`, `upgrades[karakter][stat]` (5 stat × MAX_LEVEL 5).
`next_cost(char)` = 150×1.18^(karakterin yükseltme sayısı), `buy(char, stat)`, `multipliers(levels)` → Player.initialize
(can/hız) + `_equip_default_weapon` (hasar/şarjör/atış) + stamina drenajı. Akış: `NetworkManager.request_select_character`
seviyeleri yollar → host `players[peer]["upgrades"]` (sanitize) → herkes aynı stat. Migration: `_saved_upgrades` + `register_player(..., saved_upgrades)`.
XP: `GameManager.gain_xp(amount, reason)` YEREL (her peer kendine; botlu maçta `scaled_xp` → `BOT_XP_MULT` kolay %25 / orta %40 / zor %60, görev ödülleri hariç): `_announce_kill_rpc` (kill/taşıyıcı bonusu),
`_apply_card_pickup_rpc`, `_process` (hayatta kalma/kart taşıma tick'leri), `_end_game_rpc` (maç+zafer, `match_xp`),
PowerupManager `_set_item_rpc(..., picked_up)` ve `_medic_heal_rpc`. `xp_gained` → HUD `_xp_feed`. UI: MainMenu sol alttaki operatör
kartında profil seviyesi + XP. **PROFİL ekranı (2026-12-20, "ana menü çizgisi" — kullanıcı HTML'den seçti: `UI-Design/profil_tasarim_secilen.html`, SİLME):**
`UpgradePage.gd` (Control, TAM EKRAN MainMenu bölümü; modal/üst çubuk yok): solda eğik altın kenarlı menü kartı (GENEL BAKIŞ / KARAKTER / GÜÇ / GÖREVLER / İSTATİSTİK + ANA MENÜ)
+ operatör kartı, ortada `ProfileStage3D.gd` (SharpViewport; seçili operatör ya da güç modeli, yakın tepeden kamera), sağda sekmenin kartı. Çizim parçaları `ProfileKit.gd` (Plate/Bar/Recent/NodeButton/Links).
Yerleşim 1920×1080 MUTLAK koordinat, `_fit` orantılı küçültür (UI ölçeği etkisiz). API: `open()` (Genel Bakış + en çok oynanan operatör), `close()`, `refresh()` (seçim korunur), `open_quests_tab(jump)`,
`stage`, `player_name`, sinyal `exit_requested`. MainMenu `_show_profile_stage(on)`: sahne ilk açılışta tembel kurulur; profil açıkken menü arka planı + zemin logosu çizimi DURUR, kapanınca profil sahnesi durur.
Girdi `_handle_input` (Godot odağı YOK): Q/E sekme, A/D operatör/güç/grup, oklar, Enter eylem, F tümünü al; gamepad LB/RB, LT/RT, yön, A, X. Metinler elle `tr()`, dil değişince `_build` yeniden kurar.
**Kurallar (kullanıcı):** yönlendirme düğmesi YOK ("Sıradaki", "Maça gir"); Genel Bakış'ta harcanabilir/bekleyen ödül/toplam XP YAZILMAZ; stat başına TEK bar + yüzde (`stat_percent`), güç detayı
`PowerTrees.change_text`; oyuncuya MUTLAK stat sayısı gösterilmez, emoji yok; kehribar yalnız XP/ödül/birincil eylem + kart kenarı, seçim beyaz. Düğüm çerçeveleri durum renkli `ProfileKit.STATE_COLORS`
(açık yeşil / sırası gelen sarı / ödül hazır kehribar / kilitli kırmızı); KİLİTLİ düğüme tıklamak detay AÇMAZ (`_refuse_node`: ret sesi + sallanma, ön koşul parlar).
Sağ altta TEK eylem `_set_action(go/soft/done/note)`: YÜKSELT/AÇ/ÖDÜLÜ AL = PrimaryButton (ButtonGlow); "XP YETERSİZ" = soft, meta `glow_off`. Seçimde düğmeler yeniden KURULMAZ, yerinde güncellenir (yoksa hover sesi tekrar çalar).
İkonlar `scenes/ui/IconSet.gd` (statik, `IconSet.make(id, size, color)`; kodla çizilen vektör: health/speed/damage/weapon/stamina/bomb/heal/sat/flash/smoke/trap/lock/check;
stil: docs/SANAT_KITABI.md "İkon dili v1", UX spec: docs/ux/upgrade-page.md). CharacterSelect: stat çubuğu + yalnız yükseltme yüzdesi (mutlak sayı YOK) + "SV n". Kurallar/fikir havuzu: docs/PROJE_GECMISI.md §5.
**Güç ağaçları (HESAP GENELİ)** — `scenes/profile/PowerTrees.gd` (statik, preload): `TREES` (bomb/heal/sat/flash/smoke/trap; düğüm
id/req/pos/`set`), `BASE` değerler, `mods(owned)` = BASE + düğüm `set`'leri (tanım sırasıyla — sonraki öncekini ezer), `mods_for(peer)`
(NetworkManager.players[peer]["powers"]), fiyat ağaç başına `300×1.4^n`. Kayıt `PlayerProfile.powers` (cfg `[powers] owned`), `buy_power`.
Ağ: `register_player(..., powers)` + `_apply_character_selection(..., powers)` + host `players[1]` → host `sanitize` → herkes.
Uygulama: PowerupManager `_m(peer)` (kullanan/atan) — sağlık `_use_heal` (kritik çarpan, `_heal_over_time`, grup), fırlatma menzili,
`_bomb_rpc` atanın fitil/uçuş/yarıçap/sis değerleri (her peer aynı hesap, RPC'ye alan eklenmedi), `_on_bomb_exploded.bind(thrower, team)`
flaş körlük çarpanları, `_radar_smokes` + `hidden_from_satellite` (Minimap uydu çizimi), Trap.setup koyanın `trap_*` değerleri,
HUD kurtarma `trap_rescue_time`. UpgradePage GÜÇ sekmesi: ağaç tuvali `_build_canvas` (görev zincirleriyle ortak) + altta seçili düğüm.
**İstatistik (YEREL, doğrulanmamış)** — `scenes/profile/MatchStats.gd` (statik, preload; depolama TAMAMEN burada → backend'e geçişte sadece bu dosya değişir):
`user://stats.cfg`; karakter başına `{matches, wins, kills, deaths}` toplamları, maç listesinden AYRI (son `RECENT_MAX` 100 maç + en iyi maç; eski kayıt atılınca toplamlar düşmez).
Sonuç `win/loss/draw/abandoned` (draw ve abandoned maç sayılır, galibiyet değil). İSABET tutulmaz (kullanıcı: vurmak = öldürmek). `insights()` = `{text, args}` çeviri anahtarları
(karakter başına en az 5 maç, eğilim için 25 maç). Kayıt: `GameManager._apply_end_game` (win/loss/draw) + `return_to_menu` (maç sürerken ayrılma → abandoned); `match_live` false (ısınma) ise kaydetmez.
Test: `_set_save_path_for_tests(yol)`. UI: UpgradePage İSTATİSTİK sekmesi (`_build_stats`; eski `StatsPage.gd` artık KULLANILMIYOR, dosya duruyor).

## Dinamik Görev Sistemi (Aşama 1 — Yerel)

- **Veri & Motor:** `data/quests_default.json` (LiveOps uyumlu ağaçlar + bağımsız görevler: `daily`, `weekly`, `event`, `career`, `bot_training`) → `scenes/profile/QuestManager.gd` (`preload` edilen statik sınıf, autoload YOK; kayıt `user://quests.cfg`).
  - **ÖNEMLİ:** Dışarıdan her zaman `QuestManager.load_quests()` çağır (`reload()` çağrısı GDScript'te `Script.reload(false)` ile çakışır!).
  - **Sinyaller (`QuestManager.events()`):** `quests_changed()`, `claim_finished(quest_id, reset_key, ok, rewards, error_code)`.
  - **Sözleşmeler:** `apply_match_events(events)` yalnız maç başında `active` olan görevleri ilerletir (`locked` aynı maçta ilerlemez, ön koşul dolunca `newly_unlocked` olur); `prereq_mode` `"all"` / `"any"`; UTC sıfırlama + süresi dolan tamamlanmış görevlerde 7 günlük ödül alma penceresi (`EXPIRED_CLAIM_WINDOW_SEC`); `request_claim()` idempotent (çift XP yok); `get_claim_all_eligible()` / `request_claim_all()` süreli boost (`has_timed_reward`) içerenleri dışarıda bırakır. Testlerde `_set_save_path_for_tests(path)` kullanılır.
- **Maç İçi Toplayıcı:** `scenes/profile/MatchEventCollector.gd` (`preload`, statik): `begin_match(ctx)` → `record_event(type, meta)` (sıfır maç içi ağ/disk yükü) → normal maç sonunda `flush_to_quests()` (`GameManager._finalize_match_quests`), erken çıkışta `abandon()` tamponu siler; `mark_has_bots()` ile bot görüldüğünde `has_bots = true` kilitlenir; host migration için `get_migration_snapshot()` / `restore_migration_snapshot()`. Kancalar: `GameManager.gd` (`kill`, `card_pickup`, `card_extract_win`, `match_mvp`, `match_complete`) ve `PowerupManager.gd` (`powerup_use`, `ally_heal`).
- **Arayüz:** `UpgradePage.gd` GÖREVLER sekmesi (`_build_quests`: SÜRELİ iki sütun + ağaç grupları; 2026-12'den beri). Eski `scenes/ui/QuestPage.gd` + `scenes/ui/QuestTreeCanvas.gd` ekranda KULLANILMIYOR, sadece `tools/test_quests.gd` örnekliyor (soldan sağa elmas DAG tuvali + `VE`/`VEYA` kapı etiketleri + yakınlaştırma/sığdırma; düğümde `"ÖDÜL ALINDI"` kullanılır, `CharacterSelect.gd` `"ALINDI"` çakışmaz), `scenes/ui/QuestRewardBadges.gd` (kural/ödül çipleri + kehribar bildirim rozeti), `scenes/ui/IconSet.gd` (`trophy`, `card`, `clock`, `bot`, `pvp`, `gift`, `star`, `boost`, `diamond` eklendi → `docs/SANAT_KITABI.md` §8.2).
- **Giriş Noktaları & Maç Sonu:** `MainMenu.gd` / `MenuCards3D.gd` (`PROFİL` kehribar rozeti + kısayol şeridi `_open_quests_directly()`), `MatchEndOverlay.gd` (XP & Görev İlerlemesi yan yana kartları + `newly_unlocked` / `TAMAMLANDI` satır animasyonları).
- **Otomatik Test:** `Godot.exe --headless --path . --script tools/test_quests.gd` (66 kontrol: bot/PvP izolasyonu, PvP olayları, DAG `locked`/`all`/`any`, `abandoned`, idempotent claim + `TÜMÜNÜ AL` boost koruması, canlı `TR↔EN` çeviri, UI örnekleme ve sinyal sızıntısı).

---

## Ayarlar — `scenes/settings/GameSettings.gd` (class_name, statik, `preload`) + `scenes/ui/SettingsWindow.gd`
`user://options.cfg` (oyuncu adı ayrı: user://settings.cfg). `DEFAULTS` / `PRESETS` (Düşük-Orta-Yüksek-Ultra). `apply_once` UITheme.apply'dan
(ölçeklemeden sonra) → `apply_all`: pencere modu/çözünürlük (**sadece kayıtlı dosya varsa**, debug'da ortalama yok — editörün çok
pencereli testi bozulmasın; açılışta pencere proje varsayılanından (1152×648) farklı boyuttaysa = `--resolution` verilmiş → ilk uygulamada atlanır, `_window_size_from_cli`;
motor argümanları `OS.get_cmdline_args()`'a DÜŞMEZ — editör Çalıştırma Örnekleri argümanları), vsync, `Engine.max_fps`, root `scaling_3d_scale` (3D ölçek), FXAA/MSAA, gölge atlası (0 = kapalı),
`content_scale_factor` (UI gerçek 0.6-1.0, oyuncuya %80-%120 görünür: `UI_SCALE_LABEL_OFFSET`; varsayılan %100 = 0.8), ses kanalları Master/Music/SFX/UI (yoksa oluşturur), FpsCounter.
**Sanal nişangah:** Crosshair görünürken fare CAPTURED, `cursor_pos += relative × mouse_sensitivity`; `aim_screen_position(vp)`
→ Player._get_aim_target + Crosshair çizimi. Gizlenince fare serbest + `warp_mouse(cursor_pos)`. CameraController.add_trauma × `camera_shake`.
MenuBackground3D `menu_background` false → asker yok. SettingsWindow: TASLAK + UYGULA/KAPAT/VARSAYILAN, sekmeler GRAFİK/KONTROLLER/NİŞANGAH/SES/OYUN;
MainMenu sol alt "⚙ AYARLAR" (kapanınca arka plan ayarı değiştiyse yeniden kurar), HUD ESC menüsü "AYARLAR".

**Nişangah özelleştirme (2026-12-24; ilk örnek `UI-Design/nisangah_ayarlari.html`, sonra sadeleştirildi):** `GameSettings` `ch_*` anahtarları (renk, opaklık, çizgi/üst çizgi/uzunluk/kalınlık/boşluk, nokta, halka, kontur, `ch_spread`, `ch_kick`).
Çizimin TEK kaynağı `scenes/ui/CrosshairDraw.gd` (statik, preload: `config()` sınırlar, `draw(…, zoom)` ölçüleri GERÇEK ekran pikseline oturtur — yumuşatmalı `draw_line` bulanıktı, `draw_hit()`, `SHAPES`, `COLORS`, `RANGES`) ← `Crosshair.gd` (oyun; `GameSettings.revision` değişince tazelenir) + `CrosshairPreview.gd` (önizleme: 2 kat büyütülmüş, nişangah ortada SABİT, fare/silah/durum yok — kullanıcı,
resim `assets/ui/crosshair_preview.jpg`) + şekil düğmeleri. Renk = 12 hazır kutu (`COLORS`, satırı doldurur; serbest seçici/renk kodu YOK — kullanıcı). Kurallar: en az bir parça açık + opaklık ≥ %30; oyuncu rengi kırmızımsıysa mermi uyarısı beyaz (`warn_color`); saçılma göstergesi kapatılabilir (mermi yine saçılır);
bıçak modunda yalnız RENK uygulanır, özel silah hep kırmızı. VARSAYILAN: NİŞANGAH sekmesinde yalnız `ch_*`, diğer sekmelerde `ch_*` hariç hepsi. Yalnız yerel, ağ yok.

## Sistem testi (benchmark) — `scenes/benchmark/Benchmark.gd` (preload, class_name YOK)
`TacticalDark.exe --sysbench` (Godot'nun kendi `--benchmark` bayrağıyla çakışmasın diye bu ad; arkadaşlar için `tools/sistem_testi.bat` exe'nin yanına).
`Main._ready` → `requested()` ise menü yerine root'a eklenir (`_ran` → menüye dönüşte tekrar başlamaz). Host kurar (LAN yayını `stop_hosting`), haritanın en büyük formatını botla doldurur,
süreli mod 30 dk → maç başlayınca kamera `CameraController.spectate(bot)` ile 9 sn'de bir başka bota geçer, izlenen bot 5 sn'de bir sis/bomba/flaş (`PowerupManager._throw_bomb`).
Her profil (Düşük/Orta/Yüksek/Ultra): `GameSettings.set_all` BELLEKTE (kaydedilmez) + vsync kapalı/FPS sınırsız → 4 sn ısınma → ölçüm. Ölçüm: kare süreleri (ort, %1 düşük, p99, takılma >50 ms),
GPU/çizim CPU (`viewport_measure_render_time`), betik süreleri `Probe` ile (Benchmark öncelik -1e6, sonda +1e6 → aradaki fark; fizik adımı ms + adım/kare), draw call, VRAM/RAM.
**Bantlar:** `node_added` ile BotBrain / bot Player / Bullet düğümleri ayrı fizik önceliğine alınır (`BANDS`), önlerine/arkalarına sonda → AI / bot gövdesi / mermi ms/adım ayrı.
Takılma kaydı: >50 ms karede adım sayısı, en uzun adım, AI süresi, son senaryo olayı → raporda "EN UZUN KARELER".
Seçenekler `--sysbench-map= / -presets=low,high / -seconds= / -bots=N / -nobrain` (BotBrain'leri durdurur: yapay zekâ maliyetini ayırır) `/ -quit`.
Çıktı `user://benchmark.csv` (EKLENİR, makineler birleştirilebilir) + `benchmark_<tarih>.txt`; bitince ayarlar dosyadan geri yüklenir, menüde sonuç paneli.
**Bulgular (2026-11-14, i5-1240P + Iris Xe, debug):** desert_v3 20 oyuncu fizik adımı ~15 ms = AI 0.87 + **bot gövdesi 13.3** (`_try_step_up` test_move 7.6 + `move_and_slide` 5.6) + mermi 0.14.
Sebep Çöl v3 ÇARPIŞMA GEOMETRİSİ (138k üçgen trimesh: Terrain_Sand 42.7k, 12 gövde duvarı 7-8k) + Godot Physics; Liman/Labirent'te bot gövdesi ~2.4 ms.
Jolt ile desert_v3 bot gövdesi 2.4 ms, 13 → 58.6 FPS → **2026-11-14 proje Jolt Physics'e geçti** (kullanıcı editörde; `test_bots` ABK geçti). "BotBrain kapalı" testi yanıltıcıydı (duran bot = sorgu yok).

## Ses — `scenes/audio/Sfx.gd` (statik, `preload`) + `SfxListener.gd`
**Gerçek kayıtlar** `res://audio/sfx/` (HEPSİ CC0 — kaynak/lisans `audio/sfx/CREDITS.md`: Free Firearm Sound Library silahlar,
OGA nefes/patlama/bang, Kenney adım/arayüz/metal). `FILES` = ad → varyant listesi (`stream` her çalışta rastgele biri). Kullanıcı ilk
sentez sürümü için "hiç olmamış" dedi → silah/adım/patlama/nefes/menü KAYIT olmalı; sadece `SYNTH` (tinnitus, sis tıslaması, kilit bipleri,
maç sonu akoru) kodla. Silah/nefes dosyaları işlenmiş (96→48 kHz, mono, ilk geçişe hizalı kesim) — işleme aracı repo dışında (scratchpad).
`setup(tree)` (UITheme.apply) WorkerThreadPool'da hepsini yükler + `node_added` ile HER BaseButton'a hover (`ui_hover` -24 dB) / tık (`ui_click` -8 dB).
Kullanıcı: eski Kenney hover sesi "baloncuk" gibiydi → `ui_hover` = `shot_smg_*` (OYUNDAKİ ATEŞ sesi). MainMenu panel/PROFİL açılışında ayrı ses YOK
(sadece fener tıkı). UpgradePage satın alma (stat + güç düğümü) → `upgrade_buy` = `shot_rifle_*` -8 dB. Çalma: `play_ui` (konumsuz polifonik, kanal UI/SFX), `make_voice`+`play_voice`
(oyuncuya bağlı polifonik 3D), `play_at` (tek seferlik 3D, en fazla 32). Dinleyici: `SfxListener` yerel oyuncunun kafasında, KAMERA yönünde.
Bağlantılar: Player `_on_weapon_fired` (`shot_for(karakter)`: Tank AK rifle, Visioner AR-15 carbine, Runner smg, Medic SKS marksman,
Sniper Mosin; `SHOT_VOLUME_DB`), RELOAD → `_play_reload_sounds` (mag_out → %55 mag_in → %85 bolt, tween), STAB, `_update_footsteps`
(adım boyu `STEP_STRIDE`, `STEP_VOLUME_DB` koşu -10/yürü -16/çömel -24; `step` = kullanıcının yurume-ses.mp3'ünden 4 adım,
`step_soft` = Owlish yumuşak adımlar; iniş = tok adım; uzak oyuncularda da), zıplama başı `jump` (kullanıcının ziplama-ses.mp3'ü,
üstüne nefes YOK), **efor sesi** `_play_breath(ad, …)` (çömelmeye geçiş `crouch` = kullanıcının AI kaydı crouch_1.wav, takla başı `flip` = flip_1/2.mp3; `BREATH_MIN_GAP`;
eski Owlish `breath_*` dosyaları FILES'ta duruyor ama kullanılmıyor; kullanıcı sırada bıçak/bomba/kazandı/kaybetti/şarjör kayıtları getirecek),
menü tıkı `ui_click` = kullanıcının fener-acma-kapama.mp3'ü. Kullanıcı kendi ses dosyalarını audio/sfx'e bırakır → FILES'a bağla. Bomb.gd `throw` + patlama (kullanıcının kayıtları: yerel oyuncu `NEAR_SOUND_DIST` 10 m içindeyse `explosion_near` = bomba-1.wav, değilse `explosion_far` = bomba-2.wav) + flashbang/smoke, HUD flaş → `tinnitus`, kart
alındı (kendi takım `card_pickup` / rakip `card_alert`), kilit bipleri `_update_unlock_ticks` (KONUMSUZ — kapının yerini ele vermez;
takım tiz/rakip kalın, hızlanır), `unlock_reset`, maç sonu `match_win/lose`.

## Vuruş/hareket efektleri — `scenes/fx/` (statik, `preload`; headless'ta no-op; `prewarm(rig)` → `ImportedMap._prewarm_render`)
`BloodFx.spawn(tree,pos,dir,strength,owner)` / `recent(owner,ms)` / `splat(tree,pos,size)` ← `Bullet._on_body_entered` (her peer, match_live), `Player._sync_health` (bıçak/bomba; `BLOOD_DEDUP_MS`),
`_apply_death` (kan gölü). `DeathFlash.burst(tree,pos)` ← `Player._apply_death` (her peer, her ölüm; gölgesiz kırmızı OmniLight, `MAX_LIGHTS` 4 / `ENERGY_PEAK` 6 / `RANGE` 5.5 m, ~0.18 sn; prewarm ImportedMap'te). **İsabet onayı:** host `take_damage` → `_send_hit_confirm` → `_hit_confirm_rpc` (any_peer, sender 1 doğrulanır; bota yok) → yerel oyuncu `hit_confirmed(killed)` →
HUD `_on_hit_confirmed` → `Crosshair.show_hit` + `hit_marker`/`kill_confirm` sesi. `Player._shot_fx` (`_on_weapon_fired`): `MuzzleFlash.flash(visual_muzzle, karakter)` + `ShellCasing.eject(Eject marker, karakter, gecikme)`
(HandRifle `WEAPON_MODELS.eject_fwd` → "Eject" Marker3D). **Toz** `DustEmitter.gd` (Node3D, Player.initialize çocuk olarak ekler; 4 GPUParticles3D top_level, ortak
ParticleProcessMaterial + `spatial_fx_dust.gdshader` gürültü duman shader'ı, boyut/tohum `instance uniform`) → `Player._dust_burst(kind,dir,str)`: zıplama başı (`_update_animation`), iniş
(`_update_footsteps`), STAB aksiyonu (lunge), `_flip_rpc`/`_end_flip`; yerel kamera
`_local_cam_call` → CameraController `punch`/`dip`. Görünmez oyuncu (`_vis_hidden`) rakibe alev/toz/kan ile ele verilmez (mermi isabetinin kanı hariç).

**Harita ayrıntıları ve olayları** `scenes/world/MapMoments.gd` (ImportedMap çocuğu "MapMoments" — RPC için ad SABİT; class_name yok): harita id'sine göre `_build_*` (ambulansta `_light_bar`, forkliftte kafesli `_caged_beacon` — çatıya OTURUR, yansıtıcı huzmeyle döner, parçalar `_merged`; vinç huzmesi, radar çanağı, kamp ateşi…).
`build_solids(model)` yükseklik taramasından ÖNCE ve headless dahil HER peer'da (Kuantum iç halkada 8 kısa duvar `Wall_InnerRing_*`, çarpışmalı); `build(model, wall_lamps)` lambalardan sonra, headless'ta no-op. 30 Hz, kameradan `ACTIVE_DIST` 62 m ötesi kapalı, ışıklar gölgesiz.
Olay (kısa karartma, reaktör, tren, konveyör, sis düdüğü…): zamanı HOST seçer (`EVENT_FIRST`/`EVENT_GAP`) → `_event_rpc` → her peer kendi çizer (`EVENT_TIME`); karartma `WallLamps.zone_power` (Callable, lamba düzeyi çarpanı). Huzmeler `_shaft_level` ile sis bombasında söner.
Aynı kotta binen model zeminleri `ImportedMap.FLOOR_DROP` ile indirilir (`separate_floors`, çarpışmadan önce; Metro ray yatağı, Hastane). Sis/buhar `_glow_plume`, ıslak zemin `spatial_map_puddle.gdshader`; düdük `Sfx` SYNTH "foghorn". Dash tozu: `DustEmitter.start_trail/stop_trail` + `dash_start`/`dash_end` ← `Player._dash_rpc` / `_end_dash` (gizli/ölüyken durur).

**Vurulabilir objeler** `scenes/world/Breakables.gd` (2026-12-28; ImportedMap çocuğu "Breakables" — RPC için ad SABİT; MAPS `"breakables": true`, `forest_v3_1` DIŞINDA hepsi — orada varil/kutu modeli yok; iki çöl haritasında yalnız varil var): adında `BARREL_KEYWORDS` (Barrel, Camp_Jerrycan) / `BOX_KEYWORDS` (PowerBox) geçen mesh'ler, kimlik = mesh adı, gövdede `breakable` meta'sı.
`Bullet._report_breakable` (yalnız atanın client'ı / bot için host) → host `_host_hit` (can host'ta, puan host'taki silah hasarından: tüfek 1, ≥40 → 2, ≥100/özel → 3). **Varil** 3 puan → `_burst_rpc` + host `blast()` (60 hasar, 3.5 m, %35 kenar, duvar korur, atan ve takımı hasar almaz — bomba kuralı; öldürme patlatana, yöntem bomba),
yakındaki obje `CHAIN_DELAY` sonra; maç boyunca geri gelmez → `GameManager.broken_props` (migration'da taşınır). **Elektrik kutusu** 1 puan → `_outage_rpc`: 18 m içindeki (daha uzaksa en yakın lambayı kapsayan, `_fit_radii`) duvar lambaları 25 sn söner (`WallLamps.box_power` ← `power_at`), sonra onarılır. Bomba da tetikler (`PowerupManager._detonate_later` → `blast`), ısınmada etkisiz, ses SYNTH `power_cut`.
Nişan: nişangah objenin üstündeyse `Player._update_weapon_aim` → `weapon.aim_exact` (eğim geçişi yok; yoksa mermi bel hizasındaki varilin üstünden geçiyordu). Bot ızgarası güncellenmez (bot boş yerin çevresinden dolaşır). Kullanıcı kararı: duvar yıkılmaz, devrilen/itilen obje yok. **Ahşap kasa** (DENEME, MAPS `"crates": true` yalnız `warehouse_v3`; malzemesi `CRATE_MATERIAL` olan mesh'ler): 3 puan → `_smash_rpc`, hasarsız, geri gelmez (`broken_props`), görsel `scenes/fx/CrateFx.gd` (kasa dokusundan tahtalar), ses SYNTH `crate_break`; varil/bomba da kırar. Test: `tools/test_breakables_net.gd` (aim [harita] + host/c1/c2 + `audit [haritalar]` = tüm haritaların obje denetimi; yeni haritada çalıştır).
Saçılan parçalar `scenes/fx/DebrisBurst.gd` ← `ExplosionFx.spawn(…, source)`: varil kendi mesh'inden bölünür (`shatter`, önbellekli), parçalar elle hesaplı yörüngeyle döner/seker/yerde kalır (~6 sn; RigidBody yok), bomba da küçük kırıntı saçar; kıvılcım = sivri `streak_mesh` (eski kutu çubuklar kullanıcıya yapay geldi).

**Görsel/his paketi (2026-12-22; rapor `docs/denetim/GORSEL_TASARIM_RAPORU.html`):** karakter ışığı gövdenin DIŞINDA (`Player._setup_char_light`, `CHAR_LIGHT_OFFSET`, sadece mesh'lerde layer 20; uzak oyuncu yalnız feneri açıkken/ölüyken aydınlanır, görünmez asla) + ayak altı Decal (`_setup_foot_shadow`).
Geri tepme `HandRifle` (karakter tablosu + kol IK; mermi `BulletMuzzle`'dan doğar, tepme mermiyi KAYDIRMAZ; duvar önünde tüfek iner: `_update_wall`/`_measure_wall`, gövde→namlu ışını 30 Hz, `WALL_*` sabitleri, yalnız görsel + her peer kendi hesaplar, `wall_body` null ise (menü/önizleme) kapalı), karaktere özel şarjör `RELOAD_CLIP_KEYS` + Sniper sürgü, TOSS 0.6 sn. Vuruş yönü: `take_damage(..., hit_from)` → `_sync_health(…, hit_dir)` / `_apply_death(hit_dir)` (omurga itmesi, yönlü düşüş).
Sis = `SmokeCloud` + `fog_smoke_cloud.gdshader` (4.4 m). **Additive malzemeler sis rengini ikinci kez ekleyip silueti ele verir → yeni additive shader'a `fog_disabled`, StandardMaterial'a `disable_fog = true` koy**; WallLamps huzmesi `SmokeCloud.hides_from_camera` ile söner.
Patlama `ExplosionFx` + `CameraController.add_blast_trauma`; yüzeye göre isabet `ImpactFx`; az mermi `TacticalHudWidgets.AmmoWarning`; ölüm bandı görünürken HUD `_status_group` söner.

## Dil (TR/EN) — `scenes/settings/Lang.gd` + `LangEN.gd` (statik, `preload`)
Kaynak dil TÜRKÇE; `LangEN.STRINGS` = {"<Türkçe metin birebir>": "English"} (~340 anahtar). `Lang.apply(setting)` (GameSettings.apply_all)
Translation'ları KODLA kurar (CSV import editör ister) + Türkçe birebir tablo (yoksa Godot eksik anahtarı yedek dil "en"e düşürürdü).
Ayar `"language"`: "" = sistem dili (`OS.get_locale_language()=="tr"` → tr, değilse en), "tr", "en" — SettingsWindow OYUN sekmesi "Dil".
Label/Button/OptionButton/Label3D metinleri OTOMATİK çevrilir; içine sayı/isim giren metin `tr("… %s …") % x` (anahtar = biçim dizgisi).
Kullanıcı içeriği gösteren etiketlerde (oyuncu/oda adı, sohbet) `auto_translate_mode = DISABLED`. Sistem sohbeti: NetworkManager
`_chat_system(text, args)` anahtar + args yollar, ChatBox gösterirken `tr(text) % args`. **Yeni UI metni → LangEN'e de ekle.**

## Yükleme perdesi — `scenes/ui/LoadingScreen.gd` (statik API, `preload`; root'a ertelenmiş eklenen CanvasLayer, layer 120)
`open(tree, başlık, alt)` / `set_progress(tree, 0..1)` (<0 belirsiz şerit) / `close(tree, settle_frames)` (en az 0.6 sn, söner),
görünüm: arka planda tarayan el feneri konisi ızgara + tozu açığa çıkarır (`canvas_ui_loading_beam.gdshader`) +
MenuOverlay (ince duman `OVERLAY_FOG` 0.08), ortada TACTICAL/DARK logosu, "YÜKLENİYOR..." (nokta animasyonu, `tr()` ile) + yüzde +
kehribar çizgi, altta braketli cam panelde `TIPS` her `TIP_INTERVAL` 5.5 sn'de söner-değişir. Kullananlar: `Main.gd` (MainMenu.tscn iş parçacığında yüklenir), `GameManager._start_game_rpc`
(perde 2 kare çizilir, sonra CharacterSelect), `_begin_actual_game_rpc` / `restore_from_migration` (sahne HEMEN değişir — spawn RPC
sırası bozulmasın; perde map_ready + yerel spawn + 6 kare sonra kapanır). ImportedMap GLB'yi `load_threaded_request` ile yükler,
yükseklik taramasını `SCAN_ROWS_PER_FRAME` satırda bir fizik karesine böler → çubuk akar (GLB %55, tarama %45).

## Autoload sırası (project.godot) — bozulursa parse hatası
`PatchBoot` → `GameManager` → `TeamManager` → `SteamManager` → `RoomManager` → `NetworkManager` → `TestTuning` (RoomManager, NetworkManager'dan ÖNCE)

## Steam (AppID 480) — `autoload/SteamManager.gd` (plan: docs/STEAM_MULTIPLAYER_VE_PATCHER_PLANI.md)
GodotSteam GDExtension 4.24 (`addons/godotsteam/`, yalnız win64) + `steam_appid.txt`. Steam'e SADECE dinamik erişim (`Engine.get_singleton`, `ClassDB.instantiate("SteamMultiplayerPeer")`) → eklentisiz derlenir.
Steam yok/kapalı, `--lan`, `--no-steam`, `--sysbench`, headless (test için `--steam-force`) → `is_available` false, LAN. Lobi: gizli `td_tag`=`TacticalDark_v1` + `td_code` (6 hane) + `td_info` (oda JSON), liste DÜNYA GENELİ.
`RoomManager.transport` LAN/STEAM (`set_transport`, settings.cfg `[net] transport`); Steam odaları `discovered_rooms`'a `ip = "steam:<lobi>"` ile girer, kodla katılma `steamcode:<kod>` →
`NetworkManager.join_server` önekleri görünce `_join_steam` (lobiye gir → sahibine `create_client`, 15 sn zaman aşımı). Host: `create_server` Steam'de `make_host_peer` + `RoomManager.create_room` lobi kurar, `_sync_steam_meta` 2 sn.
Steam'de host ayrılırsa migration YOK → menü. Davet: `invite_received` / `pending_invite` (+connect_lobby) → MainMenu `_on_steam_invite`; Lobby "ARKADAŞ DAVET ET" (`open_invite_dialog`, overlay kapalıysa kodu kopyalar).

## Yama sistemi + sürüm — plan/ayrıntı: docs/STEAM_MULTIPLAYER_VE_PATCHER_PLANI.md
`autoload/PatchBoot.gd` **İLK autoload, preload/class_name YOK** (GameManager Player/Map'i preload ettiği için yama başka yerde yüklenirse onlar eski kalır — ölçüldü):
`_init()` `user://patches/active.cfg` yaması aynı `base` içinse `load_resource_pack`; `PatchBoot.version` / `base_version` (`res://data/version.json`). Editörde ve `--no-patch` ile yüklemez.
`scenes/updater/PatchUpdater.gd` (statik) ← `Main._load_menu`: GitHub `dizzgame/test` `releases/latest/download/version.json` (4 sn) → indir → boyut+SHA-256 → `OS.set_restart_on_exit` + quit;
editör/headless/`--sysbench`/`--no-patch`'te atlanır (test: `--patch-url=`, `--patch-no-restart`). Sürüm kontrolü: `NetworkManager.register_player(..., client_version)` ≠ `PatchBoot.version` → ret.
Üretim: `tools/build_base.ps1 -Version X` (tam paket, base pck `_release/base_X.pck` SAKLANIR) / `tools/build_patch.ps1 -Version Y [-Publish]`; `data/version.json` elle değiştirilmez. `export_presets.cfg` `embed_pck=false`.
**Sürüm Yöneticisi (masaüstü uygulaması):** `tools/SurumYoneticisi.vbs` (çift tık) → `tools/surum_yoneticisi/` `SurumYoneticisi.ps1` + `arayuz.xaml` (WPF pencere) → gizli süreçte `islem.ps1 -Islem durum/hazirla/yayinla/sil/kod_al/surum_gonder/surum_esitle/tam_kurulum`
(yama üretimini build_patch/build_base'e bırakır). Kuyruk = `_patch_out/<v>` içinde olup GitHub'da olmayan sürümler. Manifeste `base_sha256`/`commit`/`commitlenmemis` ekler (oyun yok sayar) → iki bilgisayar arasında taban/kod farkı uyarısı; canlı yamada olup yenisinde olmayan dosyalar "GERİ ALINIR" uyarısı verir. Bu .ps1'ler UTF-8 BOM'lu kalmalı (PS 5.1 Türkçe).

`scenes/ui/UITheme.gd` (**class_name, statik — autoload DEĞİL**): `UITheme.apply(get_tree())` (Main.gd + MainMenu._ready)
kodla Theme kurup `root.theme`'e atar (sahne geçişlerinde korunur, tüm sahneler etkilenir). **Ekran ölçekleme de burada**
(`_apply_scaling`): root `content_scale_mode=CANVAS_ITEMS`, `aspect=EXPAND`, taban `BASE_RESOLUTION` **1920×1080** (kullanıcı kuralı: ölçek referansı HEP 1920×1080; 2026-11 öncesi 1152×648 idi, tüm UI ×5/3 dönüştürüldü) — UI tüm
çözünürlüklerde orantılı (project.godot'da stretch ayarı YOK, kodla yapılıyor). Yeni UI 1920×1080 piksel değerleriyle tasarlanır (1080p'de ölçek ×1.0 = keskin; 1 px çizgiler 1 kalır)
(ekran 1080 yüksekliğe SIĞMALI — `get_combined_minimum_size()` ile ölç).
**UI içinde 3D gösterirken `SubViewportContainer` KULLANMA** → `scenes/ui/SharpViewport.gd` (TextureRect; SubViewport'u
gerçek ekran pikselinde çizer, yoksa ölçeklemede bulanık). MenuBackground3D bundan türer, CharacterSelect önizlemeleri kullanır. Palet sabitleri
(`ACCENT` el feneri sarısı, `SURFACE*`, `TEXT_DIM`...), `style()`/`label()` helper'ları, fontlar (`font_bold/title/caps`).
Tip varyasyonları: Button → `PrimaryButton`/`GhostButton`/`TabButton`, Label → `TitleLabel`/`CapsLabel`/`DimLabel`.
**PrimaryButton (kullanıcı isteği, TÜM oyun):** içi sade cam, SADECE çerçeve kehribar, yazı beyaz (eski dolu kehribar plaka YOK) + `scenes/ui/ButtonGlow.gd`
(UITheme.apply `node_added` → `_hook_primary` ertelenmiş kontrolle HER PrimaryButton'a otomatik ekler): içinde `canvas_ui_menu_beam` fener lekesi —
boşta nabız gibi parıldar ama TOZ DURUR (shader `dust_clock` dışarıdan), hover/odakta tam yanar + toz uçuşur; disabled / meta `glow_off` /
varyasyon artık Primary değilse gizli (Lobby HAZIRIM varyasyonu değişir → orada `attach` elle de çağrılır).
**Görsel kimlik v2 "Sis & Cam" (BF1 etkisi) → [docs/SANAT_KITABI.md](docs/SANAT_KITABI.md)** (yeni UI bu kurallara uymalı):
saydam koyu cam paneller (`SURFACE*` α 0.58-0.7), ince beyaz `BORDER`, beyaz köşe braketi `FRAME` (`add_brackets` varsayılanı;
draw sinyaline bağlanır, çocuk node yok), beyaz `TEXT`, sekmeler beyaz alt çizgi, cam düğmeler (hover beyazlaşır);
`ACCENT` kehribar SADECE birincil buton/XP/oda kodu/logo; küçük pah (`RADIUS` 4, `corner_detail=1`), `font_mono` sayılar,
`team_tag(id)` takım sembolü (●▲■◆). Menü katmanı `MenuOverlay.gdshader` = süzülen duman (fbm) + vinyet + tarama + gren;
MenuBackground3D: PERFORMANS ayarlı (`RENDER_SCALE` 0.6 bilinear, MSAA yok, hacimsel sis `FOG_DENSITY`=0, sadece fare feneri gölgeli) —
menü iGPU'da pahalıydı. NetworkManager `_notification`: odakta olmayan pencere `UNFOCUSED_MAX_FPS` 30. Font değişikliği bekliyor (kullanıcı: sonra).

## Botlar — `scenes/bots/BotBrain.gd` + `BotNav.gd` (class_name YOK, GameManager `load` eder)
Host Lobby'de takımın ilk boş yuvasında "+ BOT" (`LobbyTeamCard` → `NetworkManager.add_bot(team)`, ✕ → `remove_bot`). Bot = ağda sahte oyuncu, SADECE host simüle eder.
Bot id = `NetworkManager.BOT_ID_BASE` (2e9) + n — negatif değil (`<0` kodda "yok" sentineli); ENet peer id'si de 2e9'u aşabilir → kontrol HER ZAMAN `is_bot(id)`
(players kaydındaki `is_bot` bayrağı), ham id karşılaştırması YOK. **Bot id'sine `rpc_id` ATILMAZ** (players döngülerinde atla: `_chat_deliver_to`), bot düğümünün yetkisi 1.
`players[bot] = {name "BOT n", is_ready true, is_bot true, upgrades/powers {}}`; `assign_bot_characters` insanlar seçince takımda boş karakterden rastgele.
GameManager: `check_all_characters_selected` botları beklemez; `_expected_loaders` bot içermez; host `_spawn_bots` (map_ready + yerel oyuncudan sonra; `_setup_bot_nav` ←
harita `get_nav_grid()` {wall,width,height,origin,cell}; Map.gd = Maze_minimap.png, ImportedMap = `_wall` + void + 0.75 m üstü basamak kapalı) → Player "Player_<id>" + BotBrain çocuğu;
`_match_go_rpc` botları da ışınlar. Player: `is_bot`, `_input_driven` = is_local VEYA (bot VE host) — `is_local` anlamı DEĞİŞMEDİ (kamera/HUD/ses);
`set_bot_input(move, aim_pos, fire, reload, run, crouch := false, jump := false, stab := false)`. Bullet: bot mermisinin hasarını host bildirir. Card.gd: host'ta bot gövdesi → `handle_card_pickup`. ImportedMap düşen botu kurtarır.
BotBrain durumları WANDER/GO_CARD/CARRY/ESCORT/HUNT/FIGHT; ısınmada ateş etmez; güç/bomba/takla YOK. **Zorluk** = oda kuralı `bot_difficulty` easy/medium/hard (varsayılan hard;
`NetworkManager.get/set_bot_difficulty`, Lobby ODA AYARLARI "BOTLAR" KOLAY/ORTA/ZOR, özet satırında ZOR değilse). BotBrain başındaki sabitler = ZOR (tepki `REACTION_TIME` 0.9 sn, görüş 18 m/130°,
mesafeyle büyüyen nişan hatası, ilk görüşte ×1.9); `DIFFICULTY` çarpanları (tepki/nişan hatası/dönüş/görüş/koni/duyma/seri arası/tek atış arası/bıçak sıklığı/ilk görüş) setup'ta `_apply_difficulty` → `_d_*` değişkenleri
(ORTA ≈ tepki ×1.4, hata ×1.45, görüş 15 m; KOLAY ≈ tepki ×1.9, hata ×2, görüş 12 m). Kart/kapı bilgi kuralları her seviyede aynı. **Kademeli bilgi (kullanıcı: "yerlerini biliyormuş gibi")**: kartı sadece `CARD_SEE_RANGE` 7 m + duvar ışını ile fark eder,
kapıyı `DOOR_SEE_RANGE` 12 m ışınla; maç saati ölü botlarda da akar; `HINT_TIME` ~4 dk sonra botların %65'i kart/kapı YAKLAŞIK bölgesine (9-16 m) gider, `CARD_REVEAL_TIME` ~6,5 dk sonra hepsi kesin konumu bilir;
bilgisi yoksa taşıyıcı dolaşarak kapı arar (`_carry_goal`); kapı bilgisi takımda paylaşılmaz. **Bıçak:** `Player._handle_stab_input` bot için de çalışır (`set_bot_input` stab isteği tek seferlik); host `_request_stab` bot için gönderen = 1
(bot id'si `peer_id` ile eşleşmezdi → vuruşlar reddediliyordu). SADECE BIÇAK modunda bot rakibe koşar (4.5 m+ ise arkasına dolanır, `KNIFE_STAB_DIST` 1.65 m'de bıçaklar); normal modda 1.65 m içinde seyrek bıçak.
**Çömelme/zıplama** seyrek (bekleme 4-9 sn, çömelmişken ateş yok, Player dayanıklılık/bekleme kuralları aynen geçerli; takılınca `_unstick` zıplar). Migration'da botlar SİLİNİR
(snapshot'tan çıkar). UI: HUD skor tablosu + CharacterSelect "BOT · otomatik". Test: `tools/test_bots.gd` (`-- A|B|K|AB|KAB`; A botlu maç, B botsuz regresyon, K bıçak modunda bot vuruşu).

---

## autoload/NetworkManager.gd — ağ/lobi/oyuncu kaydı, host migration

**State:** `players: Dictionary` (peer_id → `{name, team_id, is_ready, character}`), `_local_id_cache`,
`_is_migrating`, `_saved_team_id`, `_migration_players`, `_pending_migration_state`.

| Fonksiyon | Çağıran | Ne yapar |
|---|---|---|
| `create_server(name, room, pw)` | MainMenu, migration (yeni host) | ENet server kurar, **`players.clear()`** sonra `players[1]=...`, `RoomManager.create_room()` |
| `join_server(ip, name, pw)` | MainMenu, migration (reconnect) | ENet client kurar, `_on_connected_to_server` ile `register_player` RPC tetikler |
| `disconnect_all()` | `GameManager.return_to_menu()` | peer kapat + tüm state sıfırla + RoomManager durdur |
| `_on_server_disconnected()` | ENet sinyali (host çöktü/ayrıldı) | **host migration başlangıcı** — bkz aşağı |
| `register_player.rpc_id(1,...)` (any_peer) | client → host | host: şifre kontrolü, `players[peer_id]` ekler, `receive_player_list` + `_accept_player` geri yollar |
| `_accept_player(migration_state,...)` (authority) | host → client | `IN_GAME` ise `GameManager.restore_from_migration()`, değilse `joined_server` sinyali |
| `request_change_team(team_id)` / `_change_team` | Lobby panel click | takım değiştir, broadcast |
| `set_ready(bool)` / `_set_ready_rpc` | Lobby "Hazır" butonu | ready flag, broadcast |
| `_are_teams_balanced()` / `has_unassigned_players()` | Lobby start butonu, `GameManager.start_game` | en az 2 takımda eşit sayı; takım seçmemiş oyuncu varken maç BAŞLAMAZ |
| `request_select_character(name)` / `_apply_character_selection` | CharacterSelect | takım-içi benzersizlik kontrolü, `GameManager.check_all_characters_selected()` çağırır |
| `send_chat(text, channel)` → `_chat_request` (any_peer) | ChatBox | host: gönderen = `get_remote_sender_id()` (0→1), flood koruması `CHAT_MIN_INTERVAL_MS`, `CHAT_MAX_LEN` kırpma, `"team"` ise sadece aynı takıma `_chat_receive`; takımsızın `"team"` mesajı kimseye gitmez (ChatBox uyarır, yazıyı kutuda bırakır) |
| `_chat_system(text)` (host) | `register_player` ("katıldı"), `_on_peer_disconnected` ("ayrıldı") | `channel="system"` herkese |
| `_chat_receive(msg)` (authority) | host → peer'lar | `chat_history`'ye ekler (max 60, sahne geçişinde korunur, `disconnect_all` temizler), `chat_received` sinyali |
| `set_team_size(n)` / `set_map(id)` / `set_room_password(pw)` (host) | Lobby ODA AYARLARI | `room_settings` {map, team_size 2-5, has_password} → `_push_settings` → `_sync_room_settings` (call_local) → `room_settings_changed`. Takım küçülünce `_enforce_team_size` fazlaları takımsız yapar. Şifre değişince `_sync_password` (üyeler bilsin → migration) |
| **Oda kuralları** `set_powers(b)` / `set_win_mode("cards"/"timed")` / `set_card_count(1-3)` / `set_match_minutes(3-30)` / `set_weapon_mode("normal"/"knife")` (host, maç dışı) | Lobby | `room_settings`'e `powers, win_mode, card_count, match_minutes, weapon_mode` (varsayılan true/cards/1/10/normal). Getter'lar anahtar yoksa varsayılan: `powers_enabled()` (**knife ise HER ZAMAN false**), `get_win_mode/card_count/match_minutes/weapon_mode`; `get_room_status()` hepsini yayına ekler; `create_server(..., p_settings)` aynı anahtarları kabul eder. **Aşama 1: sadece `powers` oyunda işler** — kapalıyken PowerupManager güç DOĞURMAZ, `grant_starting_items` boş, Q yok, test güç tuşları (1-6,8,9,0,-,=) yok (7 çalışır), host `_request_pickup/use/special_set/test_*` reddeder. Diğer kuralların oyuna etkisi sonraki aşamalarda. |
| `get_team_size()` / `get_max_players()` (=4×size) / `get_map_info()` / `get_format_text()` / `get_room_status()` / `is_game_running()` | Lobby, MainMenu, GameManager, RoomManager | `MAPS` listesi (şimdilik sadece Labirent), format "3v3v3v3" |

**Host-tarafı kurallar:** `register_player` — oyun sürüyorsa (`is_game_running`) yeni katılım REDDEDİLİR ("Oyun devam ediyor"),
oda doluysa ("Oda dolu"); istisna: migration penceresi (`_migration_window_until`, 20 s) içinde geri dönenler. `_change_team` takım
boyutu sınırını uygular. Yeni katılana `_sync_room_settings.rpc_id` + herkese `_sync_peer_addresses` (client IP'leri).

### Host migration akışı (`_on_server_disconnected`) — host oyundan çıksa/çökse de oyun devam eder
1. Snapshot: `_saved_team_id`, `_saved_character`, `_migration_players`, `_migration_settings` (oda ayarları),
   `_migration_addresses` (client IP'leri), `GameManager.get_migration_state()` (kart/kapı, skor, **oyuncu konumları ve
   kill/ölüm istatistikleri isimle** — peer id'ler yeniden bağlanınca değişir).
2. Kalan peer_id'ler sıralanır (host=1 hariç); **en küçük ID yeni host** olur.
3. Yeni host: 0.3s bekle → `create_server()` (players.clear() önemli, bkz known_bugs #28) → karakter + oda ayarları geri,
   `_migration_window_until` açılır → `host_migrated` → oyun `IN_GAME` ise `GameManager.restore_from_migration()`, değilse Lobby.tscn.
   `restore_from_migration` tek-takım kontrolünü pencere bitince yapar (hemen yapınca oyun anında bitiyordu).
4. Diğerleri: 1.5s bekle → **yeni host'un bilinen IP'sine doğrudan** `join_server()`; IP yoksa/başarısızsa
   `RoomManager.start_listening()` → `_reconnect_loop()` (aynı `room_name`, LAN yayını). `_on_connection_failed` migration'da 3 kez yeniden dener.
   `register_player(..., saved_team_id, saved_character)` → host `adopt_migrated_stats`.
5. Kimse kalmadıysa → direkt Main.tscn.
Test: 3 headless süreçle (host + 2 client, localhost) doğrulandı — yeni host + yeniden bağlanan oyunda kalır, karakter/konum korunur.

**Sinyaller:** `server_created`, `joined_server`, `connection_failed`, `player_connected/disconnected`,
`player_list_updated`, `kicked(reason)`, `host_migrated`, `chat_received(msg)`, `pings_updated`.
**Ping (TAB skor tablosu):** host `_process` sn'de bir `_ping_request` → client `_ping_reply` → `pings` (yumuşatılmış ms) → `_sync_pings`; `get_ping(peer)` (-1 = host/bot/yok). ENet + Steam ortak. Scoreboard `_ping_text` ("Host", bot boş, >`PING_BAD` 150 kırmızı).

---

## autoload/GameManager.gd — oyun durumu, spawn, kart/kapı, ölüm

**State enum:** `MENU, LOBBY, CHARACTER_SELECT, IN_GAME, ENDED`.
`active_players: Dictionary` (peer_id → Player node), `player_stats` (peer_id → {kills,deaths}),
`cards: Dictionary` (card_id → Card node; Card `carrier_peer` -1 = yerde, "cards" grubu), `door_instance`.
**ÇOKLU KART (2026-11-06):** oda ayarı `card_count` 1-3. Kazanma = TEK çıkış, bir takım N kartın HEPSİNİ aynı anda taşır (biriktirme YOK),
o takımın tüm taşıyıcıları canlı + `DOOR_UNLOCK_RADIUS` içinde VE biri terminalde (E) çalışırken `_update_door_unlock` sayar → `handle_card_delivered(team_id)`.
Bir oyuncu çok kart taşır (`Player.cards_held`, `has_card` getter). Sorgular: `get_card_total/get_cards_held/get_team_cards/get_card_carriers/
is_card_carrier/get_unlocking_team`; `cards_changed` sinyali; `door_unlock_changed(ratio, TEAM_id)`. Ölüm/ayrılma `_drop_cards_of` →
halka (r 0.9 m, komşu ≥0.8 m, duvara ışınla içeri, zemin ışını) → `_apply_card_drop_rpc(ids, positions, team)`. Spawn `_pick_card_positions`
(kartlar arası `CARD_MIN_SPACING` 15 m, yetmezse kademeli). Migration `card_positions` (taşınanlar yere). `card_picked_up/card_dropped` kart başına.
Reddedilen alternatifler: docs/PROJE_GECMISI.md.

| Fonksiyon | Tetikleyen | Akış |
|---|---|---|
| `start_game()` | Lobby "Oyunu Başlat" (host) | `TeamManager.reset()` → `_start_game_rpc` → CharacterSelect sahnesi |
| `check_all_characters_selected()` | `NetworkManager._apply_character_selection` | herkes seçtiyse `_begin_actual_game_rpc` |
| **Seçim süresi** `_process_char_select` | `_process` (CHARACTER_SELECT) | Host sayar: `CHAR_SELECT_TIME` 40 sn (host ekranı açılınca), sn'de bir `_char_time_rpc`. Dolunca `_force_select_rpc` → client verilen boş karakteri KENDİSİ seçer (`CharacterSelect.force_pick`, yükseltmeleri gelsin); `CHAR_FORCE_GRACE` 3 sn cevapsızsa host yükseltmesiz atar. `char_select_locked` = geçiş ilan edildi. Seçim sırasında host çıkarsa herkes lobiye (`abort_char_select_to_lobby`). `_reset_previous_match` skor/kırık obje/migration kalıntısını HER peer'da harita yüklenmeden temizler. Test: `tools/test_char_select_net.gd` |
| `_begin_actual_game_rpc()` | kendi | `_get_map_scene()` (oda ayarındaki harita, `NetworkManager.MAPS`) yükle → `_spawn_local_player()` (migration'da `_pending_positions`'tan konum) → `_local_loaded` → perde KALKAR (ısınma) → host'a `_peer_loaded` |
| **Yükleme bekleme + ISINMA (CS tarzı)** | host `_on_peer_loaded` / `_process` | `match_live` false = ISINMA: yüklenen oyuncu serbest dolaşır/ateş eder ama `Player.take_damage` hasar İŞLEMEZ; Q/test tuşları, güç doğuşu, XP tick'leri, kart/kapı YOK. Host `_expected_loaders` (maç başı players) hepsi yüklenince (veya `_load_timeout` sonrası) → `_start_countdown`: `MATCH_COUNTDOWN` 10 s
geri sayım (ısınma sürer; `_load_status_rpc`'nin 4. alanı `countdown` → `warmup_status(…, countdown)` → HUD çipi "TÜM OYUNCULAR HAZIR · MAÇ n SN"
+ ekran ortasında büyük sayı `_countdown_box`, son 3 sn kehribar) → `_go_all` → `_match_go_rpc` (call_local: herkes kendi oyuncusunu `_apply_respawn.rpc(spawn)` ile ışınlar — can/mermi/dayanıklılık dolu, `grant_starting_items`, host `_spawn_card_and_door`, `game_started` → HUD "MAÇ BAŞLADI" bandı). `_load_status_rpc` n/N + kalan süre → `warmup_status` sinyali → HUD hedef çipi "ISINMA · n/N OYUNCU HAZIR · EN FAZLA m:ss". `LOAD_WAIT_MAX` 120 s (host kendisi yüklenince sayar) → `_load_timeout`: yüklenemeyene `_kicked_from_match` RPC (client `menu_notice` + `return_to_menu`, MainMenu `_set_status` gösterir) + sistem sohbeti, maç kalanlarla başlar. Host `disconnect_peer` YAPMAZ (kibar → paket spamı, force → SceneMultiplayer habersiz); donmuş client'ı ENet zaman aşımı düşürür. Yüklemesi bitmeden host bağlantısı kopan client migration'a GİRMEZ → menü (`NetworkManager._on_server_disconnected`). Yüklerken ayrılan beklenmez (`on_player_disconnected` → `_check_all_loaded`). Migration'da bekleme yok (`restore_from_migration` match_live=true). Test: 2 süreç, client `OS.delay_msec` ile dondurulur |
| `_spawn_local_player()` | `_begin_actual_game_rpc`, `restore_from_migration` | Player instantiate, `initialize()`, `_notify_player_spawned.rpc()` broadcast, client ise `_request_active_players.rpc_id(1)` |
| `handle_card_pickup(peer_id)` | `Card.gd._on_body_entered` (host) veya `request_card_pickup` RPC | `_apply_card_pickup_rpc` broadcast → `card_picked_up` sinyali |
| `handle_card_drop(pos)` | ölüm sırasında taşıyıcı öldüyse, veya host | `_apply_card_drop_rpc` broadcast → `card_dropped` sinyali |
| `handle_card_delivered(team_id, winner_peer)` | `_update_door_unlock` (host, terminal bitince) | `state=ENDED`, `_end_game_rpc.rpc(team_id)` |
| `handle_player_death(dead, killer)` | `Player._die()` (host) | kill sayısı artır, `_announce_kill_rpc` broadcast, kart taşıyıcıysa düşür, `_schedule_respawn()` |
| `_schedule_respawn(peer_id)` | kendi | 3s bekle, `is_instance_valid()` kontrolü, `TeamManager.get_spawn_position()`, `player.respawn()` |
| `on_player_disconnected(peer_id)` | `NetworkManager._on_peer_disconnected` (host+client) | kart düşür, node temizle, `_check_last_team_standing()` |
| `_check_last_team_standing()` | `on_player_disconnected`, migration sonrası | tek takım kaldıysa `_end_game_rpc` |
| `get_migration_state()` / `restore_from_migration()` | host migration | kart/kapı pozisyonu + skor snapshot → yeni sahnede geri yükleme |
| `forfeit_match_xp()` | HUD ayrıl, pencere kapatma | kendi isteğiyle ayrılanın o maçtaki XP'si geri alınır (kullanıcı); bağlantı kopmasında çağrılmaz |
| `return_to_menu()` | HUD "Ana Menüye Dön" / pause menü | state temizle, `NetworkManager.disconnect_all()`, Main.tscn |

**Süreli (KARTSIZ) mod** (`NetworkManager.get_win_mode()=="timed"`, `is_timed_match()`): `_match_go_rpc` kart/kapı DOĞURMAZ, `match_time_left`
= dakika×60 (tüm peer'lar kendi azaltır, host `TIMER_SYNC_INTERVAL` 5 s `_match_timer_rpc` ile düzeltir) → host `_on_time_up`: oyuncusu olan takımlar
arasında en yüksek `TeamManager.scores`, eşitse **-1 = BERABERLİK** (ani ölüm yok — kullanıcı) → `_end_game_rpc(team, "time")`; `end_reason` HUD alt yazısı.
Migration `time_left` taşır. UI: Lobby/ODA KUR "OYUN MODU" KARTLI/KARTSIZ + SÜRE 3-30 dk, HUD `TimedScoreBar` (≤60 sn kehribar + "SON 1 DAKİKA", ≤10 sn kırmızı nabız).
**Sinyaller:** `game_started`, `game_ended(team_id)` (-1 = beraberlik), `local_player_spawned(player)`,
`card_picked_up(peer,pos,team)`, `card_dropped(pos,team)`, `kill_happened(killer,victim,method)`.

**Önemli:** Hasar/kill/kart/respawn mantığının TÜMÜ host guard'lı (`if not NetworkManager.is_host(): return`).
Client'lar sadece `request_*` RPC'leriyle host'a istek yollar.

---

## autoload/TeamManager.gd — takım renk/isim/skor/spawn

- `TEAM_COLORS[4]`, `TEAM_NAMES[4]` (Mavi/Kırmızı/Yeşil/Sarı) — sabit index 0-3.
- `scores: Dictionary`, `add_kill(team_id)` → `_sync_score_rpc.rpc()` → `score_updated` sinyali.
- `spawn_points: Dictionary` — `Map.gd._register_spawn_points()` tarafından doldurulur (editörde yapılan haritadan).
- `get_spawn_position(team_id)`: rastgele nokta + ±2.5 XZ ofset (üst üste doğmayı engeller).
- `team_won(team_id)` sinyali → `GameManager._on_team_won()` dinler (MAX_SCORE artık kazanma koşulu DEĞİL, sadece referans — gerçek kazanma kart/kapı).

---

## autoload/RoomManager.gd — LAN keşif + oda kodu

- UDP broadcast, 2s aralık. Host `_send_broadcast()` yayını `DISCOVERY_PORTS` (7778-7781) HEPSİNE yollar; client `_try_bind()`
  ilk boş portu alır (Windows'ta bir portu tek süreç dinler → aynı PC'de çok pencere), alamazsa `_process` 1 sn'de bir tekrar dener.
  `refresh()` = liste temizle + dinlemeyi baştan kur (MainMenu "Yenile" → `_on_refresh_pressed`, 2 sn "Taranıyor…").
  `is_listening()` false ise menüde "DİNLEME PORTU MEŞGUL" yazar. `_receive_broadcasts()`.
  Yayın: room_name/code, has_password, player_count + `NetworkManager.get_room_status()` (team_size, max_players, map_name,
  state "lobby"/"game") → MainMenu oda satırında BEKLEMEDE/OYUNDA + format + harita çipleri, oyundaki odaya KATIL kapalı.
- Oda kodu: host IPv4 → base-32 7 hane (`_ip_to_code`/`_code_to_ip`), alfabe `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` (0/1/I/O yok).
- `get_ip_for_code(code)`: önce keşfedilen listede ara, yoksa decode et, yoksa direkt IP kabul et (localhost testi).
- `create_room()`/`stop_hosting()`/`start_listening()`/`stop_listening()` — NetworkManager tarafından çağrılır.

---

## scenes/player/Player.gd — hareket/nişan/hasar/ölüm (CharacterBody3D)

**Dönüş mimarisi (ÖNEMLİ):** `look_at()` **Player ROOT'ta** uygulanır (`rotation.y` = nişan/fare), WeaponHolder+Flashlight
root'la birlikte nişana döner. **CharacterMesh** ise root'a göre `_leg_yaw` kadar ek döner (`_update_leg_facing`):
hareket ederken bacaklar hareket yönüne, `SpineTwistModifier` (Skeleton3D child, `SkeletonModifier3D`, spine_01..03)
üst gövdeyi `-_leg_yaw` ile nişana geri çevirir (max `MAX_SPINE_TWIST` ~110°); dururken bacaklar nişana döner.
**Geri gidiş** (`_backpedal`): hareketle nişan arası `BACK_ENTER` ~105°'yi geçince bacaklar öne bakar, `BACK_ANIMS` (`RunBack`/`WalkBack`/`CrouchBack`, tempo `BACK_ANIM_REF_SPEED`) oynar; `BACK_LEAVE` ~80° altına inince ya da durunca biter. `_mesh_base_basis` = tscn'deki 180° transform.
Player.gd modifier'ı `preload` ile yükler (global class cache'e bağımlı değil). Ölüm/respawn `_reset_leg_facing()`.
`_broadcast_state(pos, aim_y, mode)` ve `_interpolate_remote()` root `rotation.y` + hareket modu taşır/lerp eder.

**Hareket modları** (`MoveMode`, `_update_move_mode`): **varsayılan WALK** (×0.455, `Walk`) / RUN (Shift + hareket, ×0.83, `Run`)
/ CROUCH (Ctrl, ×0.35, `CrouchWalk`; dururken `CrouchIdle` — CharacterModel `_get_crouch_idle` CrouchWalk'ın
t=0 karesinden üretir). Dayanıklılık (sadece local, HUD okur):
`sprint_stamina` (`SPRINT_MAX_TIME=4s`, dolum 5s) ve `crouch_stamina` (`CROUCH_MAX_TIME=3s`, dolum 4s); bırakınca
`STAMINA_REGEN_DELAY` sonra dolar; tükenirse `*_locked` → `SPRINT_UNLOCK=0.4` / `CROUCH_UNLOCK=0.5`'e dolana kadar kullanılamaz
(çömelmesi biten otomatik kalkar). Respawn'da `_reset_stamina()`.
**Zıplama** (Space, herkes): `JUMP_VELOCITY` 7.4 + havada `AIR_GRAVITY` 24 (~1.14 m tepe, ~0.6 s; 9.8 "ağır çekim" gibiydi), koşu dayanıklılığından `JUMP_STAMINA` 0.2, inişte
`JUMP_COOLDOWN`; havada çömelme yok; `_airborne` iken `_try_step_up` de çalışır (kenara tutunma). Uzaklara `_broadcast_state` mod
değerinin `AIR_FLAG` (8) biti → `JumpRun` (kullanıcının `anims/Jump.fbx` Mixamo klibi, `build_anim_library` MIXAMO_CLIPS 3. eleman
`in_place` = kök hareketi atılır) `JUMP_ANIM_SPEED` 1.0 ile bir kez oynar. Otomatik basamak sadece `STEP_HEIGHT` 0.42 —
daha yüksek kenarlar (Metro çukuru 0.85, Liman rıhtımı 0.94) SADECE zıplayarak (kullanıcı isteği; eski `pit_climb` kaldırıldı). HUD etiketi "KOŞU · ZIPLA".
**Takla** (Ctrl basılı + hareket + Space basışı, yerde): nişana göre ileri gidiyorsa `FrontFlip`, geri gidiyorsa `BackFlip`
(kullanıcının `anims/Front Flip.fbx` / `Backflip.fbx`, MIXAMO_CLIPS 4. eleman `keep_height` → yatay kök atılır, kalça yüksekliği
klipte kalır — çarpışma gövdesi YERDE, `_airborne` set edilmez). `_start_local_flip` → `_flip_rpc` (call_local, tür + gövde dünya yönü
`_flip_face_yaw`; BackFlip ilerlemenin tersine bakar) → `_update_flip_timer` her peer'da `_flip_t` (klip zamanı, `FLIP_ANIM_SPEED` 1.25),
`FLIP_END`'de `_end_flip` (üst gövde katmanı geri, `FLIP_COOLDOWN`). Local ilerleme `_flip_speed`: `FLIP_MOVE` penceresinde
`FLIP_DISTANCE` (5 / 2.6 m) sabit hızla, yön kilitli. Takla sırasında ateş yok, `move_mode` WALK (çömelme bağışıklığı yok),
`_update_leg_facing` gövdeyi dünya yönünde tutar + spine twist 0. Çömelme dayanıklılığından `FLIP_STAMINA` 0.3 (koşu↔zıplama gibi);
HUD etiketi "ÇÖMEL · TAKLA". `Input.is_physical_key_pressed` — project.godot'ya eklenmedi.
**Bıçaklama** (V veya sağ tık, her karakter, her an — şarjörde/tuzakta/çömelirken de, takla hariç):
ARKADAN tek vuruş (`DAMAGE_BACKSTAB` 3, hedefin nişan yönüne göre `BACKSTAB_COS`), önden `STAB_FRONT_DAMAGE` 55 (`DAMAGE_MELEE` 2).
Basınca `STAB_LUNGE_DIST` 1 m ileri hamle (tuzakta yok). Öldürme yöntemi `take_damage` source → `_die` → `handle_player_death(…, method)`
→ `_announce_kill_rpc` → `kill_happened(killer, victim, method)` (3 parametre!): HUD kill feed "🔪" (arkadan da aynı), ölüm ekranı
"Seni (arkadan) bıçaklayan", XP `XP_KNIFE_BONUS` 100 / `XP_BACKSTAB_BONUS` 200 (`KILL_KNIFE`/`KILL_BACKSTAB`; `XP_KILL` 100 üstüne → toplam 200/300; SADECE BIÇAK modunda `*_KNIFE_MODE` 40/80).
`_handle_stab_input` (local, `_handle_local_input`'tan ÖNCE — tuzakta o erken döner) → `_broadcast_action(Action.STAB)`
(her peer: `Stab` klibi üst gövdede `STAB_DURATION` 0.9 s, `HandRifle.show_knife` tüfeği gizleyip sağ ele prosedürel bıçak koyar,
`_stab_timer` ateşi kilitler + `_aim_corr`'u 0'a çeker — bıçak göğüsten düz saplar). `STAB_HIT_START`–`STAB_HIT_END` (0.12–0.30 sn) penceresinde her fizik karesi, ilk bulunan (kullanıcı: "vuruyorum sayılmıyor"; duvar ışını tüm oyuncu gövdelerini yok sayar) `_find_stab_target`
(yerel: nişan ±60° koni, `STAB_RANGE` 1.9 m, duvar ışını) → host `_request_stab` (sender = bu oyuncu, takım, menzil+tolerans, duvar)
→ arka/ön kararı → `take_damage` (çömelme korumaz). `STAB_COOLDOWN` 1 s.
**Tuzakta** (2026-12-30): `set_trapped(true, kapanın yeri)` (her peer) → takla/dash biter, mod WALK (çömelerek yakalanan mermiye bağışık kalmaz); sahibi `_update_trapped` ile kapanın ortasına kayar (`TRAP_SNAP_SPEED`, duvar çarpışması geçerli) ve konumu yayınlar.
Poz `TrapHurt` (`anims/Injured Hurting Idle.fbx`'in 1.4-3.6 sn bölümü — kullanıcı "sadece acı bölümü"nü seçti: `UI-Design/tuzak_animasyonu_onizleme.html`), `_set_trap_pose`: üst katman kapalı + tüfek saklı; bıçak/bomba/şarjör sürerken geri gelir, HIT sarsılması tuzakta yok.
**Tuzak çözme** (`UI-Design/tuzak_cozme_onizleme.html`): host kuralı DEĞİŞMEDİ; `_trap_rescue_sync_rpc` → `Player.set_rescue_trap`. Kendini çözen `TerminalWork` oynar. Arkadaşını çözen `RESCUE_IDLE_TIME` 0.25 sn hareketsizse kapana döner, 1 m yanına kayar, diz çöker (`_handle_rescue_input`, sahibi karar verir → durum paketinde `RESCUE_FLAG` 32); yürüme/ateş/bıçak/zıplama/çömelme/şarjör/bomba aynı karede bozar. Diz çökmek mermiden korumaz. Botlar da yapar. Test: `tools/test_trap_net.gd` (host+client).
**Sadece bıçak modu** (`is_knife_mode()` = `NetworkManager.get_weapon_mode()=="knife"`; oda ayarı SİLAH: NORMAL/SADECE BIÇAK; özel güç bıçakta da seçilebilir ama `_pick_type` ÖZEL SİLAH'ı doğurmaz — tüfek yok;
arkadan bıçaklama ekranda da sadece "BIÇAK"/"BIÇAKLA ÖLDÜRME" yazar, XP bonusu ayrı kalır):
`speed` × `KNIFE_SPEED_MULT` 1.15, bekleme `KNIFE_STAB_COOLDOWN` 0.6 s, SOL TIK = bıçak (basılı tutunca tekrar), tüfek ateşi/şarjör yok
(`current_weapon` yine kurulur), `HandRifle.knife_only` → tüfek hep gizli, bıçak hep sağ elde, `aim_error` 0; üst gövde tabanı `Idle`
(AimIdle değil — ayrı bıçak duruş klibi YOK, ileride Mixamo bıçak idle eklenebilir). HUD mermi yerine "BIÇAK", Crosshair nokta+halka.
**Menü kilidi:** ESC menüsü / ayarlar / maç sonu açıkken `Player.menu_locked` (statik; HUD `_update_input_lock` yazar) → hareket, ateş, bıçak, güç (Q), E, F kapalı; kapanırken basılı fare tuşu bırakılana kadar ateş etmez (`_menu_fire_latch`).
Çömelme kuralının TEK yeri `Player.dodges_bullet(crouch_shot)` (Bullet ×2 + host `take_damage`); çıkış çemberindeki kart taşıyıcısını çömelmek korumaz. İsabet/ölüm sesi: `_sync_health` / `_apply_death` → `Sfx.play_impact` (`flesh_hit`, ölümde pes).
**Çömelme bağışıklığı** (kullanıcı 2026-12-28: İKİSİ DE çömelmişse vurulur; ayaktaki çömeleni vuramaz, çömelen ayaktakini vurur): atış anındaki duruş `_spawn_bullet(…, crouch_shot)` → `Bullet.crouch_shot`, host `fired_crouched_recently()` ile doğrular. `is_crouching()` → `Bullet._on_body_entered` mermiyi yok etmeden geçirir; host
`take_damage(amount, shooter, source)` `source==DAMAGE_BULLET` ise çömelmiş hedefe işlemez (host, `_broadcast_state` modunu kullanır).
Bomba `DAMAGE_EXPLOSION` (1) gönderir → çömelme korumaz.

**CharacterMesh 180° çevrili:** model yüzü +Z'ye bakıyor (Godot -Z-ileri kuralının tersi);
`Player.tscn`'de düzeltme transformu var. CharacterSelect.gd önizlemesi de buna göre ayarlı.
**Görsel ölçek** `Player.CHARACTER_VISUAL_SCALE` 1.3 (kullanıcı: tepeden küçük kalıyordu) — `initialize` CharacterMesh'i büyütür (`_mesh_base_basis` ölçeği taşır),
çarpışma/hız AYNI; `Weapon.visual_scale` mermi çıkış yüksekliğini ölçeksiz hizaya indirir (vuruş kutusu 1.8 m). Takım arkadaşı adı `_setup_ally_name_label` (KODDA: font 44, y 2.85 — tscn değeri ezilir), CardIndicator 3.3, HUD `CARRIER/TRAP_BAR_HEAD` 2.8. Menü/karakter seçimi ölçeksiz.

**CharacterMesh = `CharacterModel.tscn`** (2026-12-31, lisans temizliği; Player, CharacterSelect, MenuBackground3D, ProfileStage3D): kendi iskeletimiz `asset model/karakterler/iskelet.scn` (Skeleton3D 52 kemik + AnimationPlayer) + `CharacterModel.gd`.
İskelet `tools/build_skeleton.gd` çıktısı: eklem ölçüleri 5 karakterimizin Mixamo rig ortalaması, Y = kemik boyunca, Z = öne, T-poz, parmaklar hafif kıvrık. Kemik adları `pelvis/spine_01/hand_r…`; oyun kodu kemik EKSENİNE bağlı değil (yalnız konum + bağıl dönüş), öyle kalsın.
**`apply_outfit(character)`** — `Player.initialize()` ve `CharacterSelect._build_preview_world()` çağırır (çağrılmazsa `DEFAULT_CHARACTER`): `CUSTOM_MODELS` gövdesi (`_rig.scn`) iskelete takılır, `bone_rests` meta'sı `set_bone_rest` + `reset_bone_poses`
(rest dönüşleri ortak, sadece kemik konumları karaktere göre). Runner/Sniper modellerinde parmaklar yapışık → Mixamo 41 kemik veriyor; `build_custom_character.gd` `tools/split_fingers.gd` ile eksik parmakları ekler (kaynak `*_mixamo_65.fbx`).
Orijinal Tripo GLB'leri `<K>/kaynak/` (.gdignore — Godot meshopt'u açamıyor, import hatası veriyordu). `CUSTOM_MODELS` → `asset model/karakterler/<K>/<k>_rig.scn` (+ `_color.jpg`/`_orm.jpg` R=AO G=rough B=metal/`_normal.png` OpenGL).
Üretim: Tripo GLB (EXT_meshopt — Godot açamaz) → çözülüp Godot LOD'uyla ~50k/40k üçgene indirildi → OBJ zip (`mixamo_upload/`, .gdignore) → Mixamo rig FBX →
`tools/build_custom_character.gd` (`-- iskelet.scn mixamo.fbx out_rig.scn`, res:// yolları; bağlanma duruşu kemik başına swing ile bind'e yazılır, el ayası roll'u da hizalanır, ölçek = pelvis yüksekliği). İskelet değişirse sıra: build_skeleton → 5 gövde → build_anim_library.
**Animasyonlar** `anims/character_anims.res` (`tools/build_anim_library.gd` `CLIPS` tablosu; HEPSİ Mixamo, `retarget_lib.gd` ile aktarılır, `ground` = ayaklar yere oturtulur, `lower` = kalça alçaltılır, ayaklar yerinde, `stride` = adım boyu çarpanı): `Idle` (Breathing Idle), `Walk`/`Run`/`CrouchWalk`/`Death` (`*_Mixamo.fbx`),
`AimIdle` (rifle aiming idle), `FireStand` (NotWalkFire), `FireWalk` (WalkFiring Rifle), `Reload`, `Toss`, `HitReact`, `Dying`, `JumpRun`, `FrontFlip`, `BackFlip`, `Stab`, `DashSlide`, `TerminalWork`, `TrapHurt`. Geri klipleri `anims/Yeni_Mixamo/` (`WalkBack`, `RunBack`, `CrouchBack`). Kullanılmayan: strafe/turn (bacak-yönü sistemi gereksiz kılıyor), `Walk Crouching Forward.fbx` (yedek).
Klip değişirse ayarlanacaklar: `Player.MOVE_ANIM_REF_SPEED`, `BACK_ANIM_REF_SPEED`, `DEATH_BACK_START`/`DEATH_REACH`, menü/profil `WALK_ANIM_REF`. Eski Survivalist dosyaları projeden SİLİNDİ (yedek: proje klasörünün yanında `Survivalist_yedek`); `anims/Basic+Demo+Animations` duruyor ama KULLANILMIYOR.

**Üst gövde katmanı** (Skeleton3D çocukları, sıra önemli: `UpperBodyLayer` → `SpineTwistModifier` → `HandRifle`):
- `UpperBodyLayer.gd` (SkeletonModifier3D): AnimationPlayer bacakları oynatır; spine_01 ve altına (omurga kısmi ağırlık)
  `set_base(AimIdle)` + aksiyon (`play_once` / `hold`) — `Animation.rotation_track_interpolate` ile doğrudan örnekler.
  Ölüyken `set_enabled_smooth(false)` (tam gövde `Dying`, `DYING_SPEED=1.6`).
- **Silah modelleri (2026-11-14, kullanıcının Tripo modelleri):** `HandRifle.build_weapon_mesh(karakter)` / `build_knife_model()` (Player.initialize + MenuBackground3D) —
  `WEAPON_MODELS` tablosu: Medic `silahlar/medic_silah.glb` (M4 tipi), Runner `mp5.glb`, Sniper `sniper_tufek.glb` (AWP tipi), Tank `tank_tufek.glb` (PKM, bipodlu),
  Visioner `karakterler/Visioner/m4a1.fbx` (FBX pürüzlülük/metal dokularını bağlamıyor → `rough_tex/metal_tex` kodda), bıçak `silahlar/bicak.glb` (`KNIFE_MODEL`).
  Modeller 1 m'ye normalize + kendi içinde eğik/dönük (MP5 ~20°, sniper ~33° + ~19° yan, bıçak ~40°) → girdi başına MODEL uzayında `fwd` (namlu yönü, köşe verisinden
  ölçüldü), `grip` (kabza = orijin), `tip` (→ "Muzzle" marker = mermi çıkışı), `tb` (uç–dip boyu), `length` (oyundaki boy m) → tüfek uzayı = ölçek × looking_at(fwd)⁻¹ × (p − grip);
  dosya yoksa prosedürel kutu tüfeğe/bıçağa düşer. Tripo GLB'leri `EXT_meshopt_compression`+`KHR_mesh_quantization` (Godot açamaz) → `tools/decode_meshopt.py`
  (saf Python: köşe v0, üçgen v0/v1, EXPONENTIAL/OCTAHEDRAL filtre; `tools/validate_glb.py` doğrular) → `asset model/silahlar/`; orijinaller `silahlar/kaynak/` (.gdignore).
  Dokular 4K geliyor → `.import` `size_limit=1024`. Üçgenler 5k-121k, içe aktarma LOD'ları otomatik (39 m kamerada birkaç bin). MP5 0.80 / Medic 0.92 m: tüfek animasyonunda sol el önde boşta kalıyordu.
- `HandRifle.gd`: tüfek (yukarıdaki model veya prosedürel; Weapon sahnesinde görsel yok) her kare sağ el → sol ele hizalanır;
  sol el ayrılınca son tutuşu sağ ele göre korur. Sadece görsel (mermi Weapon/Muzzle'dan).
  **Nişan düzeltmesi:** `aim_node`=Player root; her kare namlunun nişandan yatay sapmasını `aim_error` olarak ölçer →
  `Player._update_leg_facing` `_aim_corr`'u integre eder (`AIM_CORR_GAIN`, ±`MAX_AIM_CORR`), SpineTwist'e eklenir.
  Mixamo AimIdle tüfeği gövdenin ~59° soluna tutuyordu → düzeltme ~-59°'ye oturur, tüfek nişana paralel (sağ omuz, ~0.3 m sağda).
  Reload/Toss sırasında (`_upper.is_busy()`) düzeltme donar.
- Tetikleyiciler: `Weapon.fired` (her peer, `_spawn_bullet` call_local) → `_on_weapon_fired` (hareketliyse FireWalk, değilse FireStand,
  `hold`); local şarjör başlayınca `_broadcast_action(RELOAD)` → `_action_rpc` (call_local); `_sync_health` düşüşü → HIT (her peer);
  `PowerupManager._bomb_rpc(..., thrower)` → TOSS. `play_action(Action)` sadece görsel.

| Fonksiyon | Ne zaman | Not |
|---|---|---|
| `initialize(peer_id, team_id, character)` | spawn anında | stat/hız ayarla, `_find_anim_player`, `_play_idle`, `_add_render_layer` (BodyLight izolasyonu), `_disable_shadow_casting`, `is_local` ise `_apply_self_rim` |
| `_handle_local_input(delta)` | `_physics_process`, sadece local | WASD, `look_at` (root), ateş, reload, 20Hz `_broadcast_state.rpc()` |
| `_interpolate_remote(delta)` | `_physics_process`, uzak oyuncular | pos+rotation lerp |
| `_update_animation(delta)` | `_physics_process` (local + uzak, ölüyken çağrılmaz) | hız = konum farkı/delta (uzaklarda velocity yok) → `_update_leg_facing` + `Idle` / `MOVE_ANIMS[move_mode]` (`speed_scale` = hız/`MOVE_ANIM_REF_SPEED[mode]`), blend `ANIM_BLEND` |
| `_get_aim_target()` | `_handle_local_input` | mouse → kamera ray → Y=0.9 zemin düzlemi kesişimi |
| `take_damage(amount, shooter_id)` (any_peer RPC) | `Bullet._on_body_entered` | **sadece host işler** (`if not is_host(): return`), `_sync_health.rpc()`, 0 ise `_die()` |
| `_die(killer_id)` | `take_damage` | `_apply_death.rpc()` + `GameManager.handle_player_death()` |
| `_apply_death()` (call_local RPC) | `_die` | `Death` animasyonu oynar, mesh `_hide_corpse_later` ile anim bitince gizlenir (`_death_token` respawn'da iptal eder); flashlight/body_light/silah gizle, collision disable (deferred), card_indicator gizle |
| `respawn(pos)` → `_apply_respawn()` (call_local RPC) | `GameManager._schedule_respawn` | can/visibility/collision resetle, `reset_physics_interpolation()`, `_card_pickup_blocked=0.5` |
| `pick_up_card()` / `drop_card()` | `GameManager._apply_card_pickup_rpc` / `_apply_card_drop_rpc` | `card_indicator` sadece aynı takıma görünür |
| `_setup_ally_name_label()` / `_is_local_ally()` | `initialize`, `_apply_respawn` (göster), `_apply_death` (gizle) | `NameLabel` (y 2.3): SADECE yerel oyuncunun takım arkadaşlarında "● Ad" takım renginde, tam kameraya dönük (`BILLBOARD_ENABLED`), `no_depth_test` (duvar arkası), çeviri kapalı; kendisi/rakip görmez |

**Aydınlatma/görünürlük helper'ları (recursive, node ağacında gezer):**
- `_add_render_layer(node, bit)` — `BODY_LIGHT_LAYER_BIT=20`: BodyLight sadece CharacterMesh+silaha değsin, zemine ışık taşmasın.
- `_disable_shadow_casting(node)` — Flashlight kendi gövdesinden/silahtan dev gölge atmasın (`cast_shadow=OFF`).
- `_apply_self_rim(node)` — SADECE `is_local`: `SelfVisibility.gdshader` ile `material_overlay` ekler, karanlıkta kendi karakterini görünür kılar. Gerçek ışık değil, diğer client'lar görmez.

**Friendly fire kapalı:** Bu dosyada değil, bkz `Bullet.gd`.

**CHARACTER_STATS / WEAPON_CONFIGS** (const dict, karakter adıyla key'li): Tank/Visioner/Runner/Sniper/Medic
— can, hız, hasar, ateş hızı, mermi sayısı, saçılma, menzil, semi/full-auto.

---

## scenes/weapons/Weapon.gd + Bullet.gd — ateş/mermi

- `Weapon.try_shoot(shooter_peer, shooter_team)`: ammo/fire_rate/reload kontrolü → `_aim_forward(spawn)`: yatay yön NAMLUDAN nişangaha
  (`Player.get_aim_target_at(spawn.y)` = nişangah ışınının namlu yüksekliğindeki düzlemle kesişimi; bot → `_bot_aim`) — eskiden gövde yönüne
  paraleldi, namlu ~0.3 m sağda olduğu için mermi nişangahı ıskalıyordu (kullanıcı); nişan < `AIM_CONVERGE_MIN` 0.6 m / namlunun arkasındaysa gövde yönü
  + saçılma açısı → `_spawn_bullet.rpc()` (call_local).
- **Dikey nişan** (kullanıcı: farklı yükseklikteki rakip vurulamıyordu — mermiler tamamen yataydı): Player atıştan önce `weapon.aim_point = _get_shot_aim_point()`
  (nişangahtan fizik ışını: rakip gövdesi → onun göğsü `SHOT_AIM_CHEST` 1.15, zemin/üst yüzey (normal.y>0.6) → o noktanın 1.15 m üstü, duvar/boşluk ve DUVAR TEPESİ (`_is_wall_top`: oyuncuya doğru zeminde >1.2 m dik düşüş; rampa/merdiven sayılmaz) → INF;
  bot: `_bot_aim` + 1.15) → `Weapon._pitched` namludan o noktaya eğim (≤`MAX_PITCH_DEG` 65), yükseklik farkı `PITCH_BLEND_START` 0.36 m altındaysa YATAY, `PITCH_BLEND_END` 0.80 m'de tam eğim, arası yumuşak (`_pitch_weight`)
  (düzde mermi hedefin ardında yere gömülmesin). Yön RPC'de zaten 3B → ağ protokolü değişmedi. Özel silah da aynı.
- `Bullet.initialize(dir, speed, dmg, shooter_peer, shooter_team, max_dist)`: verilen 3B yönde (düzde yatay) hareket. Görsel `Model` =
  `asset model/mermiler/Mermi_OyunIci_Tracer_Scale.glb` (uç -Z, ×14 ölçek ~0.6 m, turuncu emissive iz; ışık yok) →
  `initialize` `Basis.looking_at(dir)` ile yöne çevirir + `_disable_shadows`. Klasördeki `.blend` `importer="skip"` (Blender yolu yok → import takılıyordu).
- `Bullet._on_body_entered(body)`:
  1. `body.peer_id == shooter_peer_id` → `return` (kendi mermisi, spawn anı self-hit önlenir, queue_free YOK).
  2. `body.team_id == shooter_team_id` → **friendly fire yok**, `queue_free()` (hasarsız yok olur).
  3. Diğer: SADECE atan oyuncunun client'ı hasar bildirir (`NetworkManager.get_local_id()==shooter_peer_id`) —
     host ise direkt `take_damage()`, değilse `take_damage.rpc_id(1,...)`. Çift hasar böyle önlenir.
- `Weapon.configure(config)`: karakter silah ayarlarını uygular, `ammo_changed` sinyali emit eder.
- **Duvar:** `Bullet._physics_process` eski→yeni konum ışın taraması (ince duvarı atlama/tunneling yoktu önce): ilk duvarda durur,
  oyuncuda `_on_body_entered`; atan/çömelmiş hariç tutulur; `_done` çift hasarı önler. `pierce_walls` (sadece Sniper, WEAPON_CONFIGS) duvardan geçer.
  **Doğuş noktası = eldeki tüfeğin namlusu:** `HandRifle.build_rifle_mesh` "Muzzle" Marker3D → Player `_equip_default_weapon`
  `weapon.visual_muzzle`; görünür ve gövdeye yatay < 1.4 m ise kullanılır, değilse `$Muzzle` (gövde ortası, 0.9 m). Namlu ~1.55 m yükseklikte.
  `Weapon._safe_spawn_position`: duvarın dibinde namlu duvarın arkasına taşabiliyor → gövde→namlu ışını duvara çarparsa mermi gövdeden doğar.

---

## scenes/world/ — harita, kart, kapı

- `Map.gd`: spawn noktalarını okur (`SpawnPoints/Team{0..3}/Marker3D` çocukları) → `TeamManager.register_spawn_points()`,
  ve `_build_maze_collision()`: `Maze/MazeMesh` mesh'inden `create_trimesh_shape()` ile duvar çarpışması (layer 1 →
  oyuncu + mermi takılır). Haritanın geri kalanı **editörde kullanıcı tarafından** düzenlenir.
- **Labirent:** `asset model/Maze_walls.obj` = `Maze.obj`'nin sadece `maze` objesi (zemin Plane01 atıldı), ortalanmış,
  XZ ×0.5, Y → 3 m, düz normaller (`tools/maze_convert.py` ile üretildi; nokta seçimi + minimap PNG `tools/maze_points.py`
  — orijinali değiştirme, script'le yeniden üret).
  Ayak izi x ±62, z ±46; koridor ~4 m, duvar ~2 m kalın. Zemin 126×94, `Bounds` görünmez sınır (üst girişler dışarı açılmasın).
  `Maze_minimap.png` (1 px = 1 m duvar maskesi) → Minimap `MAP_MIN/MAX` ile birebir.
- **İçe aktarılan haritalar** (`asset model/haritalar/*.glb`, rehber `HARITALAR_TEKNIK_REHBERI_AI.md` — dosyalarla doğrulandı):
  `NetworkManager.MAPS` id embassy/quantum/desert/forest/hospital/subway/warehouse/port (+ dokulu `.gltf` sürümler desert_v3/forest_v3, `Map3_Col_v3/`, `Map4_Orman_v3/`; MAPS `convex_props` = `CONVEX_KEYWORDS` adlı nesnelere trimesh yerine sadeleştirilmiş dolu convex (trimesh kabuğuna giren oyuncu kilitleniyordu; kavisli kabuk/köşe parçaları `CONVEX_EXCLUDE` ile trimesh kalır — Çöl v3 Quonset hangar duvarlarının convex'i hangar köşelerinde görünmez blok yapıyordu), `outer_world` = `_build_outer_world` harita dışına görsel zemin + kaya kuşağı, güney sırası alçak) → hepsi `scenes/world/ImportedMap.tscn`
  (+ `glb` yolu, `max_team` 3/5/5/4/2/3/4/5 — `get_map_max_team`, `set_map` takım boyutunu kırpar, Lobby format seçeneklerini kapatır). `ImportedMap.gd`:
  GLB'yi örnekler (`MapModel`), `HIDDEN_KEYWORDS` gizler (`CardVisual_*` + **takım spawn platformları `Pad_Team*`** — kullanıcı:
  takım bölgeleri işaretli olmasın; çarpışmaları da yok), mesh başına trimesh çarpışma (`NO_COLLISION_KEYWORDS`: yaprak/su/neon/holo/Pad_Team/Decal/Scatter/Grass — yeni harita üretim kuralları `asset model/haritalar/HARITA_PROMPTLARI.md`), kenar `Bounds`; 3 fizik karesi sonra spawn/kart/kapıyı zemine ışınla oturtur +
  `TeamManager.register_spawn_points` (SpawnPoints çocukları SIRAYLA takım 0-3), 1 m yükseklik taraması (hücre boyu kutu
  `cast_motion` = hücrenin EN YÜKSEK yüzeyi; tek ışın 0.4 m ince duvarları kaçırıyordu) → `_wall` maskesi. Zemini olmayan hücre
  (Liman su havuzu, çarpışmasız) → `_build_void_walls` görünmez kutu, `VOID_WALL_LAYER` 16: sadece oyuncu çarpar (Player maskesine
  eklenir), mermi/bomba/lamba/görüş ışınları maske 1 → geçer; boşluğa komşu hücreler 0.5 m alt hücre ışınıyla ayrıca kapatılır
  (rampa/gövde kısmi hücreleri). Kaya engeli `_build_rock_blockers` (Rock/Boulder/Cliff, ≥0.9 m): taşın üstünde aynı katmanda görünmez prizma → üstüne çıkılıp duvarlara atlanamaz (kullanıcı), mermi geçer; bot ızgarası `_mark_rock_cells`. Duvar tepesi engeli `_build_wall_top_blockers` (adında "Wall" geçen ≥2.2 m mesh'ler + MapMoments duvarları; tepenin üstünde başlayan kutular) → hiçbir duvarın üstünde durulamaz; yeni haritada duvar adında "Wall" olmalı. `water_floor` (Liman): su mesh'i aynı katmanda güvenlik zemini. Haritanın 4 m altına düşen
  yerel oyuncu kendi spawn'ına ışınlanır (`FALL_RESCUE_DEPTH`). MAPS `water_emission` (Liman 0.15) →
  `minimap_texture/min/max` (Minimap `_check_map_source`), güç noktaları (`PowerupManager.set_points`), otomatik duvar lambaları
  (Marker3D + `WallLamps.rebuild()`; GLB'lerin WallLamps/PowerupPoints grupları BOŞ). Tohumlu RNG (harita id). **PERFORMANS (2026-11-13, v3 ani droplar):** `_prewarm_render` (`_finish`'ten önce, perde açıkken) her (malzeme, mesh) çiftinin opak+saydam (0.5) kopyasını,
  geçici gölgeli Spot/Omni ışığı ve minik `SmokeCloud` (`prewarm` bayrağı: kendi solmaz) kamera önüne koyup 6 kare sonra siler → ilk karede 173 ms shader/pipeline derleme hitch'i kalktı (~19 ms);
  `_optimize_render` (sadece `convex_props` v3): Decal/Grass/Scatter `cast_shadow` kapalı + 70 m `visibility_range_end`, Water/Neon/LED/Beacon/Holo/Glass/GlowRing gölgesiz (her gölgeli fener/Halo yüzlerce yamayı yeniden çiziyordu);
  görüş engeli taraması 30 Hz + taramada en fazla 6 ağaç tepesi (oyuncuya en yakın); WallLamps titreşimi 30 Hz + kameradan 60 m ötesi atlanır; ProximityReveal/Door durağan halde her kare yazmaz.
  AÇIK: her oyuncuda gölgeli SpotLight + gölgeli Halo (20 oyuncu = 20+20 gölge) — uzak/takım arkadaşı Halo'yu gölgesiz yapmak sıradaki aday; 20 bot host yükü ölçülmedi. **Görüş engeli:**
  `_physics_process` kameradan yerel oyuncuya (0.35/1.1/1.8 m) ışın → araya giren mesh (trimesh body'nin ebeveyni, zemin/arazi
  hariç) + doğruyu kesen ağaç tepesi AABB'si `transparency` 0.72 — SADECE saklarken (kullanıcı kuralı). Labirent tek mesh → yok. Bitince `map_ready` → GameManager `_wait_map_ready()`
  (oyuncu/kart/kapı doğmadan önce; Labirent'te sinyal yok → beklemez). Kurulum 1.2-3.6 s. `_get_marker_positions` artık Node3D +
  `find_child` kabul eder. Player nişan düzlemi = oyuncu y + 0.9 (engebeli arazi).
  **Basamak:** Player tscn'deki BoxShape (keskin alt kenar 10 cm'ye takılıyordu) `_use_capsule_shape()` ile runtime'da kapsül
  (r 0.35, h 1.8); `_try_step_up` (move_and_slide öncesi, `test_move` ile) `STEP_HEIGHT` 0.42 m'ye kadar kenara çıkarır.
  **Adil kart/kapı:** `_spawn_card_and_door` → `_fair_points`: spawn'a `DOOR_MIN_FROM_SPAWN` 25 m / `CARD_MIN_FROM_SPAWN` 15 m'den
  yakın aday elenir (hiç kalmazsa en uzaklar). Kapı tabelaları dekor (hepsi aynı, ipucu vermez).
- `CardPoints` / `DoorPoints` (Map.tscn Marker3D'leri): `GameManager._spawn_card_and_door()` → `_get_marker_positions()`
  rastgele birini seçer (eski sabit koordinatlar duvara denk geliyordu). `TeamManager.get_spawn_position` ofseti ±0.6 m.
- `Card.gd` (Area3D): `_on_body_entered` — sadece local oyuncu + ölü değil + kart yok + pickup-blocked değilse →
  host ise `GameManager.handle_card_pickup()` direkt, client ise `request_card_pickup.rpc_id(1,...)`.
- **Çıkış TERMİNALİ (E · kartı okut, 2026-12-25; çemberde durmak artık YETMEZ):** `DoorTerminal.gd` (Door `_init`'te ekler; kodla kurulan çanta, yuva sayısı = `card_count`, ÇARPIŞMASI YOK — gizli çıkışı ele vermesin;
  takılan kart TUTUCU düğümle açılır, `mesh.visible` ProximityReveal'in). Yerel E → `Player.use_terminal` → `GameManager.request_terminal(pid, start)` → host `_host_terminal` (`_terminal_peer`) → `_update_door_unlock` (`DOOR_UNLOCK_TIME` 5 s / ölüm maçı 3.5 s) → `_door_unlock_rpc`;
  `get_unlocking_peer()` = terminalde çalışan (HER modda). `get_terminal_state(pid)` NONE/WAITING/READY (menzil `TERMINAL_RANGE` 2 m, kart taşıyan tüm takım çemberde) → HUD `_update_terminal_prompt`, E, bot, host ortak. Biri basar, diğer taşıyıcılar serbest.
  Player `_update_terminal` (her peer: `_term_t` sayacı, host oranına ±0.3 sn), `_handle_terminal_input`: YENİ hareket/ateş/bıçak/zıplama/çömelme/Q → `cancel_terminal` → ilerleme 0 (başlarken basılı yön sayılmaz). Poz = `TerminalWork` klibi (`anims/Working On Device.fbx`, tam gövde, üst katman kapalı, `HandRifle.stowed`),
  cepten kart çıkarma = `TerminalHands.gd` (sağ kol IK). Kart zaman çizelgesi `DoorTerminal.cards_time/filled_at` (ilk 1 sn + kart başına 0.6, toplam sürenin İÇİNDE). Test: `tools/test_terminal_net.gd` (host+client), `test_bots.gd -- C`; maç gerçekten bittiği için `APPDATA`'yı geçici klasöre çevir.
  Çemberde canlı rakip varken ilerleme durur; taşıyıcı çıkar/ölürse 0. `door_unlock_changed`
  sinyali → HUD; `Door.gd` `door_unlock`'u okur (görsel: `_init`'te eklenen yer çemberi **TAHLİYE NOKTASI** görünümü (kapı modeli yok — tscn BoxMesh `mesh = null`,
  düğüm ProximityReveal listesinde): `spatial_door_zone.gdshader` ince kesintisiz çember ("O"; ortadaki oklar kullanıcı isteğiyle KALDIRILDI) + çember etrafında uçuşan toz (`_build_dust`, görünürlüğü ProximityReveal `_factor`'ından — gizli çıkışı ele vermesin),
  `spatial_door_beam.gdshader` 7 m ışık sütunu (additive, yukarı kayan bantlar), HEPSİ KEHRİBAR (kullanıcı, 2026-12-25: yeşil değil), kilit açılırken
  parlaklaşma + hızlanma (`active`); yazı/etiket YOK (kullanıcı)) + HUD: taşıyıcıya
  `_carrier_bar` (karakterin başı üstünde, `unproject_position` ile takip eder, kalan sn) / takım KORU / rakip DURDUR → üst `_unlock_panel`. `request_card_delivery` RPC bilerek etkisiz (client kilidi atlayamasın); Door `_on_body_entered` boş
  (tscn bağlantısı duruyor). Başlangıç güçleri bildirimsiz (`_set_item_rpc(..., silent=true)`).
- **`PowerupManager.gd`** (Map.tscn → `PowerupManager` Node; RPC'ler bu node path'iyle, tüm peer'larda aynı):
  host `_process` → `SPAWN_INTERVAL` (8-15s) aralıkla `PowerupPoints/Point*` (33 köşe, `tools/maze_corners.py`)
  üzerinde `_spawn_rpc(id, type, pos, lifetime 5-10s)`, `MAX_ACTIVE=3`, ömür dolunca `_despawn_rpc`.
  Tipler `Type {BOMB, HEAL, INTEL_SAT, ENEMY_SAT, FLASH, SMOKE, TRAP}` (index sabit — Powerup.gd/Minimap sayıyla kullanır), görünüm/isim `INFO` (HUD/Minimap/Powerup ortak).
  **YENİ GÜÇLER (2026-11-05, geliştirmesiz/sabit; spec `docs/ux/new-powers.md`)** — Type sonuna `INVIS`=7, `SPECIAL_GUN`=8, `TRAP_BREAKER`=9; ağırlık 10/5/10;
  test tuşları 4 / `-` / `=`. **Görünmezlik** `INVIS_DURATION` 6 s: Q → host `_invis_rpc` → `Player.set_invisible(active, duration)` (yerel zamanlayıcı, `invisibility_changed`);
  görsel karar YEREL `Player.is_hidden_from_local()` (görünmez + yerel oyuncu başka takım): gövde/tüfek/fener/ad/kart işareti/`_fx_light` gizli, Minimap bu oyuncuyu normal+uydu çizmez;
  kendisi/takımı `InvisibilityShimmer.gdshader` overlay (SelfVisibility overlay'i kaydedilip geri konur). Ateş (normal/özel) veya bıçak → `_invis_break_rpc` (any_peer, sender doğrulanır) anında bozar; adım sesi kalır.
  Bitişte RAKİP de gövdeyi tam shimmer'la görüp `SHIMMER_FADE_TIME`'da normale dönüşünü izler (kullanıcı: "mordan kendi rengine" geçiş herkese; ölümde yok).
  **Özel silah:** Q = hazırla/vazgeç (`_request_special_set(want)` → `_special_gun_rpc(peer, armed)` → `Player.set_special_armed`, `special_armed_changed`; slot dolu kalır, Crosshair kırmızı saçılmasız);
  lazer `SpecialGunFx.build_laser` SADECE yerel oyuncuda (kullanıcı: nişanı başkası görmez), `_aim_special_laser` her kare namludan `_get_aim_target`'a
  yönlenip boyu ölçeklenir (uç = nişangah); sol tık basışı = TEK atış `Weapon.fire_special(peer, team, aim)` (yön namludan nişana) → `_spawn_special_bullet` (hız 160, `SPECIAL_DAMAGE` 999, menzil 1000, `pierce_walls`, `Bullet.make_special` + `SpecialGunFx.build_tracer`);
  yerel `PowerupManager.local_special_fired()` → host slotu boşaltır + armed=false. Mermi çömelmeyi GEÇMEZ (`Player.DAMAGE_SPECIAL`=4 — 2/3 bıçakla çakışırdı; çömelmeye bağışık değil), takım arkadaşından geçer, ilk rakipte durur; kill feed ikonu HUD'da.
  **Tuzak çözücü** (glif `⊘` — `✂` Windows'ta emojiye düşüyordu): tuzakta değilken Q → "Tuzak çözücü boşa kullanıldı", slot BOŞALIR (kullanıcı isteği); tuzaktaysa slot boşalır, `Trap.self_rescue`=true, `TRAP_SELF_RESCUE_TIME` 3 s (arkadaş 4 s), hasar kesilmez.
  Senkron mevcut `_trap_rescue_sync_rpc(id, ratio, rescuer)`; `rescuer == trapped_peer` = kendi kendine (HUD "ÇÖZÜLÜYOR"/"… KENDİNİ ÇÖZÜYOR"), XP yok. Ölüm slotu + armed'i sıfırlar.
  **TEK UYDU:** ENEMY_SAT artık doğmaz (WEIGHTS'te yok, test tuşu 4 kaldırıldı); INTEL_SAT tüm takımların oyuncuları + kart taşıyıcı.
  Yükseltilebilen değerler (iyileştirme 35, yarıçaplar, fitiller, atış, sis 10 s, uydu 8 s, tuzak) sabit DEĞİL → `PowerTrees.BASE` + `_m(peer)`.
  **SMOKE** (sis bombası, test 8): `_throw_bomb(..., flash=false, smoke=true)` → `_bomb_rpc(..., smoke)` → Bomb.gd `is_smoke`
  fitil (`SMOKE_FUSE`) sonra `SmokeCloud.gd` bırakır (YEREL görsel, her peer): **hacimsel sis FogVolume** (CS:GO tarzı; eski parçacık
  sürümü 'kare kare' görünüyordu), elipsoid `SMOKE_RADIUS` 6 m × 3.6 m, `DENSITY` 6 (opak), NoiseTexture3D + yavaş dönme,
  0.9 sn'de patlayıp büyür, `SMOKE_DURATION` 15 s sonra 3.5 s'de seyrelir. Haritanın Environment'ında hacimsel sis normalde
  KAPALI: ilk bulut açar (global density 0), son bulut `_exit_tree`'de eski ayarlara döndürür (`_active_count`).
  FogMaterial `emission` (0.45) gri kütlenin karanlıkta seçilmesini sağlar. Ölçüm 1080p: 1 bulut ~-%15 FPS, 2. bulut ~0 ek.
  Kısa donmalarda kopma olmasın: NetworkManager `_relax_timeout` ENet peer timeout 15-30 s (varsayılan ~5 s).
  **FLASH** bomba gibi atılır (`_throw_bomb(..., flash=true)`, `_bomb_rpc(..., flash)`), hasarsız. Patlama etkileri YEREL:
  `Bomb.exploded(pos, is_flash)` → `_on_bomb_exploded`: bomba → yakınlığa göre `CameraController.add_trauma()` (BOMB_SHAKE_RANGE 16 m);
  flaş → FLASH_RADIUS 11 m + duvar ışını + bakış yönü (sırtı dönük ~%35) → `flashed(strength)` → HUD `_blind_rect` beyaz ekran.
  Flaş atanı ve takımını da kör eder. Hasar/iyileşme görseli: `Player._sync_health` farkı → `flash_fx()` (her peer'da karakter
  kırmızı/yeşil parlar, `_fx_light` layer 20) + local `healed(amount)` → HUD yeşil vinyet; HUD kırmızı vinyet hasar miktarıyla ölçeklenir.
  **Başlangıç gücü:** `GameManager._begin_actual_game_rpc` (TÜM peer'lar, sadece maç başı — migration/respawn'da DEĞİL) →
  `grant_starting_items()` ANINDA, RPC'siz: herkes `players` listesinden `STARTING_ITEMS[karakter]`'i yerel `_set_item_rpc()` ile yazar (Tank/Runner Bomba, Visioner Uydu, Sniper Flaş, Medic Sağlık).
  **Medic sağlığı:** `_medic_heal_target` — nişana ≤2.5 m ve Medic'e ≤6 m yaralı takım arkadaşı; yoksa yaralıysa kendisi,
  değilse menzildeki en yaralı arkadaş → `_medic_heal_rpc` bildirim. Diğer karakterler sağlığı sadece kendine kullanır.
  Alma: `Powerup.gd` yerel oyuncu ≤1.3 m + slot boşsa `local_touched` → `_request_pickup` (host: mesafe/ölü/slot
  kontrolü) → `_set_item_rpc(peer, type)` (herkese; `inventory` peer→type, tek slot). Ölünce `kill_happened` → slot boşalır.
  Kullanma: `Q` (`_unhandled_key_input`, sohbette değilken) → `_request_use(aim)` host:
  HEAL +60 (`_sync_health`), BOMB `_throw_bomb` (maks 12 m, duvara ışınla kırpılır) → `_bomb_rpc` (Bomb.gd görsel) +
  `_detonate_later` (r=4 m, 75→%35 düşüş, duvar arkası/dost/kendisi hasarsız, `take_damage(dmg, peer)` → kill kredisi),
  INTEL_SAT → `_reveal_rpc(team, "all_players", 8 s)`: Minimap TÜM oyuncuları çizer, kart/kapı GÖSTERİLMEZ; kart birinin
  üzerindeyse o taşıyıcı sarı elmas+halka ile işaretlenir. ENEMY_SAT → `"enemies"` 6 s (sadece düşmanlar).
  `reveal_until` o takımda; diğer takımlara "konumunuz tespit edildi" uyarısı.
  **TEST MODU** (`TEST_MODE = OS.is_debug_build()` — editörden çalıştırınca açık, export'ta kapalı; host da debug olmalı):
  **Test tuşları RAKAM (F tuşu YOK — editör içinde F1/F5/F6/F7/F8 editör kısayolu, F8 oyunu DURDURUR)**: 7 → `test_show_objectives` (yerel: Minimap kart ◆ + kapı ■, ProximityReveal kart/kapıyı mesafesiz gösterir).
  1 Bomba / 2 Sağlık / 3 Uydu / 6 Flaş / 8 Sis / 9 Tuzak → `_request_test_give` (slotu değiştirir), 5 → `_request_test_spawn`
  (önüne rastgele güç, 15 s ömür), 0 → `_request_test_trap` (önüne takımsız `team -1` tuzak — kendi tuzağın seni yakalamadığı için tek başına yakalanma testi). HUD skor panelinin altında tuş hatırlatıcısı (`_setup_test_hint`). **U** (debug) → `scenes/ui/AlertTestPanel.gd` sağda düğme listesi: her uyarı bandı/hedef çipi/kapı kilidi görünümünü HUD'un gerçek çizimiyle (`_show_banner`, `debug_objective`, `debug_unlock`) gösterir + ÖLÜM BANDI / ÖLDÜRME BİLDİRİMİ bölümleri (her karakter silahı, bıçak, bomba, tuzak, özel; HUD `debug_death(info)` — `_debug_death_t` geri sayım boyunca bandı açık tutar — / `debug_kill`), oyun durumuna dokunmaz; açıkken fare serbest + `ChatBox.is_typing` ile oyuncu girdisi kilitli; U/ESC kapatır. Sinyaller: `inventory_changed`, `reveal_started`, `notice` (HUD banner).
  Geç katılan client 1.5 s sonra `_request_sync`. HUD envanter slotu oyuncu kartının sağında.
- **`WallLamps.gd`** (Map.tscn → `WallLamps` Node3D, çocukları `Lamp*` Marker3D — `tools/maze_lamps.py` üretir,
  32 adet, editörde taşınabilir): her marker'da armatür + emissive ampul + OmniLight (gölgesiz, r=6.5) +
  `LightShaft.gdshader` huzmesi (additive, kenar/aşağı sönümlü). Marker -Z'si koridora bakar, y=2.75 (duvar tepesi 3 m).
  Tip lamba sırasına göre seed'li RNG ile (her client'ta aynı): STEADY %55 sodyum, FLICKER %30 floresan patlamalı,
  DYING %15 çoğunlukla sönük. Tamamen yerel görsel, ağ yok.
- `ProximityReveal.gd` (Card.tscn + Door.tscn + Powerup child Node; alt ağacın tümünü tarar): parent'ın OmniLight3D/Label3D/MeshInstance3D'lerini SADECE
  yerel oyuncu yaklaşınca açar (`reveal_far`→`reveal_near` smoothstep + fade). Kart 8→3 m (Card.gd), kapı 10→4 m (Door.gd) ve
  kapı `carrier_only` (`Door.DOOR_CARRIER_ONLY`): SADECE kart taşıyan görür. MAPS `emission_scale`/`lamp_scale` (Kuantum 0.35/0.4):
  ImportedMap `_scale_emission` malzemeyi kopyalayıp surface override verir (paylaşılan kaynak tekrar kısılmasın).
  Tamamen yerel görsel, ağ/mantık yok; Area3D çarpışması etkilenmez.
- **`SceneLighting.gd`** (statik, preload; "sinematik karanlık" post-process): Map/ImportedMap `_ready` → `apply_node` (WorldEnvironment'a
  ÇALIŞMA ANINDA yazar, default_env.tres'e dokunmaz), GameSettings.apply_all → `apply_tree` (oyunda ayar değişince). ACES + exposure, soğuk mavi
  ortam, hafif mavi derinlik pusu, kontrast/doygunluk (hepsi ~bedava); glow (seviye 2-4) Yüksek+ (`shadows`≥2, ~3.2 ms), SSAO yarım çöz. sadece Ultra
  (~2.5 ms) — ölçüm 1600×900 iGPU. Player: fener `FLASHLIGHT_COLOR` hafif sıcak + `Flashlight/Halo` turuncu OmniLight (`_setup_halo_light`, r 4.5,
  dual-paraboloid) HERKESE görünür (kullanıcı: ışık = konum ele verir); fenerin çocuğu → ölüm/görünmezlikte otomatik gizli.
  **Işık LOD (20 oyuncu FPS spike'ı):** fener + Halo gölgesi SADECE yerel oyuncuda hep açık; uzaklarda Halo gölgesiz + motor `distance_fade` (~45 m'de söner),
  fener `distance_fade` 55-65 m + `distance_fade_shadow` 40 m, statik `Player._update_light_lod` (~4.5 Hz, tek sıralama, histerezis) kameraya en yakın `REMOTE_SHADOW_SPOTS` 3 uzak fenere gölge açar; headless'ta kapalı.
  **Canlı ayar:** TestTuning "Ortam Işığı" grubu (`ambient_energy`, `light_exposure`, `fog_density_mult`, `light_contrast`, renk) → `apply_node` sonunda `_apply_tuning` bu dosyadaki sabitleri EZER; kalıcı değişiklikte ikisini + `reset_defaults` birlikte güncelle.
- `CameraController.gd`: Player'ın child'ı DEĞİL, Map.tscn'de bağımsız Camera3D. `GameManager.local_player_spawned`
  sinyaline bağlanır. Exponential lerp (`1-exp(-7*delta)`), PITCH -50°. **FOV `FOV_DEG` 40** (kullanıcı: FOV 75'te kenar duvarları devriliyor, yakın/uzak
  karakter boyu çok farklıydı) — `OFFSET` = eski `BASE_OFFSET (0,14,12)` × tan(37.5°)/tan(20°) ≈ ×2.11 (kamera–oyuncu ~39 m, ekran ortası kapsamı aynı).
  Kameradan mesafeyle çalışan eşikler bu yüzden +20 m: SceneLighting `FOG_DENSITY` 0.0019, Player `REMOTE_*` ışık sönmeleri, WallLamps `ACTIVE_DIST` 80,
  ImportedMap `DETAIL_VIS_END` 90 — FOV değişirse bunları da güncelle.
  **Harita sınırı (kullanıcı: kamera sınırın arkasını göstermesin):** ebeveyn harita `get_camera_limits()` → yarı düzlemler `Vector3(nx, nz, d)` (n·p ≤ d;
  ImportedMap `_play_planes` = duvarlarla aynı, Map.gd Labirent ±62/±46). `_clamp_look` bakış noktasını clampf mantığıyla içeri iter: ekranın zemin izi
  (`_footprint`, önbellekli) düzlemleri geçmez. İz ileride `FAR_VIEW_CAP` 16 m'de kesilir (üst kenar ~50 m öteye bakıyor), yanlar oyuncu satırının genişliği ×
  `SIDE_VIEW_FRACTION` 0.85 (yamuk üst kısım sayılsa kenardaki oyuncu ekrandan çıkardı).
  **Öldüreni izleme (2026-12-24, kullanıcı):** `kill_happened` (kurban yerel) → `DEATH_WATCH_DELAY` 0.6 sn ceset, sonra doğana kadar öldüren (`_update_focus`; yalnız yerel, ağ yok). Öldüren görünmezse/öldüyse/ayrıldıysa
  odak son yerde kalır; kendi kendini öldürmede ve benchmark'ta yok. `is_watching_killer()` + `get_focus_position()` → SfxListener (ses oradan) ve ImportedMap görüş engeli taraması. ProximityReveal cesede bağlı kalır (kart/kapı bilgisi sızmaz).
- **ImportedMap sınır duvarları:** varsayılan model AABB karesi; MAPS `play_octagon` = zemin mesh adı → o mesh'e oturan düzgün SEKİZGEN duvar (Kuantum
  `Lab_Main_Titanium_Deck`, iç yarıçap 58.78 — kare duvar köşelerde sekizgenin dışını açık bırakıyordu). MAPS `hide_meshes` → gizli + çarpışmasız
  (Kuantum `Subterranean_Coolant_Pool`: güverte altındaki 92 m havuzun köşeleri sekizgenin dışına "mavi taban" olarak taşıyordu).

---

## scenes/ui/ — menü/lobi/karakter seçimi/HUD

- **MainMenu.gd** (BF1 düzeni): UI tamamen kodla (tscn sadece kök). Sol: logo + operatör kartı (ad `user://settings.cfg`, profil seviyesi/XP).
  Sağ üst gezinme `OYNA | PROFİL | AYARLAR` (`_nav_button`, TabButton). OYNA → `_set_play_open` alt menü (`PLAY_ITEMS` ODALAR/ODA KUR/KOD İLE KATIL,
  sağa yaslı, sırayla belirir; ODALAR yanında `_rooms_badge` oda sayısı). Madde hover/odak → `_set_item_lit`: arkasında
  `canvas_ui_menu_beam.gdshader` fener lekesi + toz (`intensity` tween) + `▸` + `MenuBackground3D.focus_light(nokta)` (3D fener fareyi
  bırakıp maddeye kilitlenir, `release_light`). Maddeye tık → `_open_play_panel(key)`: `_make_blur_layer` (BlurBackdrop) + cam kart
  (`PLAY_CARD_SIZE` sayfaya göre, ekranı kaplamaz), başlık sayfa adı, sayfalar `_pages` + `_status_lbl`. Panel kapalıyken `_set_status`
  → alt orta `_toast`. ESC sırası: şifre modalı → oyun paneli → profil → alt menü. Oda keşfi (`_update_listening`) alt menü veya panel açıkken.
  PROFİL tam ekran bölüm (üst çubuk gizli; bkz. "Profil / XP").
  **ODALAR + ODA KUR = "Yatay kart" (2026-12-22, kullanıcı HTML'den A'yı seçti: `UI-Design/oda_kur_ve_odalar_yatay_tasarimlar.html`):** 1620×840; STEAM/LAN çubuğu başlık satırında
  (`_transport_bar`, KOD sayfasında başlığın altına taşınır). ODAYI KUR + `_create_summary` + `_status_lbl` kaydırma alanının DIŞINDA sabit alt şeritte (düğme asla aşağıda kalmaz).
  ODA KUR: solda `MapPreviewBanner` (büyük resim + 11 `MapThumb`), sağda ayarlar; başlık yanı açıklama `_play_notes`, `_update_create_summary`. ODALAR: solda hep açık filtreler
  (`_build_filter_column`, `_on_filter_pressed`; açılır liste yok), sağda `_build_room_row` (harita resmi + `_room_detail_text`). Yeni harita → `MapThumb.SHORT_NAMES`'e kısa ad ekle.
  **HIZLI KATIL (2026-12-25):** iki menü tasarımında da ilk madde → `_start_quick_join` (seçili STEAM/LAN'da arar; ODALAR filtreleri uygulanmaz) → `RoomManager.quick_join_candidates` (şifresiz + lobide + yeri var + aynı sürüm, en kalabalık önce)
  → `join_server`; ret/zaman aşımında `NetworkManager.cancel_join` + sıradaki oda (en çok `QUICK_MAX_TRIES`). Oda yoksa pencerede TEKRAR DENE / ODA KUR. Bağlantıyı biz kapatırken `_closing_join` migration/menü akışını susturur. Test: `tools/test_quick_join.gd` (host+client).
  FORMAT düğmeleri `_size_buttons`, sağda "n OYUNCU"; `_update_size_options` haritanın `max_team`'i üstünü kapatır,
  son seçim `settings.cfg [room]`) → `create_server(..., {map, team_size})` (yayına ilk andan doğru girer; Lobby ⚙ ile sonra da değişir).
  Arka plan `MenuBackground3D` (aşağıda). **Müzik** `scenes/audio/MenuMusic.gd` (statik; player ROOT'ta → sahne geçişinde kesilmez): MainMenu + Lobby `play` (çalıyorsa dokunmaz),
  CharacterSelect `duck` (sürer, -10 dB ≈ yarı ses), HUD `stop` (oyun başlayınca 1.5 sn söner) — kullanıcı isteği. Dosya `audio/music/background-music.mp3` (kullanıcının AI ile ürettiği),
  döngü, "Music" kanalı, -10 dB'ye 2.5 sn'de açılır; dosya yoksa sessiz. `NetworkManager.create_server/join_server`
  çağırır, `server_created`/`joined_server`/`connection_failed`/`kicked` sinyallerini dinler.
- **Lobby.gd** = "Kart Okuyucu Rafı" (2026-12-29, kullanıcı seçimi: `UI-Design/lobi_kart_okuyucu_rafi.html`): UI kodla, MenuBackground3D (fare feneri kendi takımının rengine döner).
  Yerleşim 1920×1080 MUTLAK tasarım pikseli × `_k` (`_fit_layout`, UI ölçeği etkisiz); düğüm ÖLÇEKLENMEZ (yazı keskin), `_k` değişince `_rebuild_stage`. Üstte YALNIZ oda adı + oda kodu/KOPYALA/ARKADAŞ DAVET ET (Steam)/ODA AYARLARI (yalnız host)/AYRIL.
  4 kart = `LobbyTeamCard.gd` (kartın her yerine tıkla → `request_change_team`; üzerine gelince ilk boş yuvada kendi adın; `refresh(members, size, can_add_bot, my_name, fresh)` yalnız değişen yuvayı yeniden kurar; eğik kartta dolu çubuk `_bar` ile çizilir, draw_rect basamak yapar).
  Altında takım seçmeyenler şeridi (`_dock`; takımdayken tıkla → `request_change_team(-1)`, `_style_dock`), sağda harita resmi + ODA AYARLARI özeti (`_refresh_settings`: Oyuncu, Format, Oyun modu, Güçler, Silah, bot varsa Botlar), altta sohbet (`ChatBox.ui_k`) | üç şart (`_set_check`) + HAZIRIM/OYUNU BAŞLAT.
  **Kurallar (kullanıcı):** yuva yüksekliği her formatta aynı; KATIL düğmesi, takım sembolü, toplu bot düğmesi, "eksik oyuncu" yazısı YOK; hazır yuva = takım rengi, hazır değil = beyaz; oda sahibinin adının başında kehribar taç (`IconSet` "crown"; TAB tablosunda da var), yuvada ad + HAZIR/BEKLİYOR tek satır, "ODA SAHİBİ"/"SEN"/"OYUNCU" yazısı YOK, yalnız botta "BOT" etiketi; HAZIRSIN düğmesi BEYAZ;
  mod yazısı "TAKIMLI / 2 KARTLI", "TAKIMLI / 30 DK", "HERKES TEK / 1 KARTLI", "HERKES TEK / 30 DK" (`_mode_text`; ekranda "ÖLÜM MAÇI"/"DEATHMATCH" yazılmaz, kodda `deathmatch` kalır).
  **ODA AYARLARI penceresi** `_open_settings()`: bulanık arka planlı modal (dışına tıkla/✕/ESC kapatır), 1620×840, solda `MapPreviewBanner`, sağda `SegmentPicker.gd`. **TASLAK mantığı:** kontroller sadece taslağı değiştirir → `_update_draft_ui` farkı hesaplar,
  **KAYDET** (`_on_save_settings`) hepsini birlikte `NetworkManager.set_*` ile uygular; kapatmak taslağı atar. Açılışta `_load_draft`.
- **MenuBackground3D.gd** (SubViewportContainer, `preload(...).new()` — MainMenu + Lobby en alta ekler, üstüne `MenuOverlay.gdshader`
  vinyeti): kendi World3D'li SubViewport; `MenuFloor.gdshader` ızgara zemin (lit, çizgiler ışıkta belirgin), `SOLDIER_COUNT=5`
  CharacterModel asker (`apply_outfit` farklı karakterler, Player ile aynı modifier zinciri UpperBodyLayer(AimIdle) → SpineTwist →
  HandRifle + nişan düzeltmesi, `HandRifle.build_rifle_mesh()`), Walk/Idle, rastgele hedef + ara ara durup tarama + ayrışma,
  her birinde SpotLight feneri (ilk 3'ü gölgeli) + küçük gövde ışığı. Fare: yukarıdan fareye bakan SpotLight (`light_color`).
  **Not:** `set_anchors_and_offsets_preset` kullan — `set_anchors_preset` ofsetleri koruyup boyutu 0 bırakıyordu.
- **Crosshair.gd** (HUD `_root`'a ekler): fare yerine nişangah, açıkken `MOUSE_MODE_HIDDEN` (`_exit_tree` geri açar).
  Boşluk = oyuncuya ekran mesafesi × tan(`weapon.spread_degrees`), atışta tepme, şarjör halkası (`reload_time`).
  Gizli: ölü / sohbete yazarken / `allowed=false` (HUD: pause/oyun sonu).
- **ChatBox.gd** (class_name, PanelContainer): `mode` LOBBY (hep açık, `chat_history` gösterir) / GAME (lobi geçmişi
  YOK, sadece maç içi mesajlar `_game_lines`; kapalıyken her mesaj `SHOW_TIME=4.5`s görünür + `FADE_TIME` söner).
  Enter aç/gönder, Tab kanal (HERKES/TAKIM), Esc kapat, T (GAME) takım kanalıyla aç, `/t` `/a` önekleri.
  `_input()` ile tuşları GUI'den önce yakalar. **`static var is_typing`** → Player.gd hareket/ateş/reload'u, HUD TAB'ı kilitler.
  Oyuncu metni BBCode'a `[`→`[lb]` ile kaçışlanır. Lobby (alt sol) + HUD (oyuncu kartı üstü) kullanır.
- **CharacterSelect.gd**: 5 karakter kartı, her biri SubViewport içinde Player.tscn önizlemesi
  Üst çubuk: sağda kalan süre (son 10 sn kehribar), solda ODADAN AYRIL (+ESC; 3 sn içinde ikinci basış ayrılır).
  (`set_script(null)` ile kodsuz, sadece görsel; kamera/ışık CharacterMesh'in 180° çevrili yönüne göre ayarlı).
  **`sv.own_world_3d = true` şart** — yoksa 5 SubViewport aynı World3D'yi paylaşır, tüm modeller her kartta üst üste görünür.
  Önizlemede `CharacterMesh.apply_outfit(char_name)` çağrılır; ana ışık nötr, karakter rengi sadece arka kenar ışığı.
  Seçim → `NetworkManager.request_select_character()`.
- **HUD.gd**: UI tamamen kodla (tscn sadece CanvasLayer), UITheme paleti, tüm katmanlar `_root` (mouse IGNORE) altında.
  Sol üst skor paneli KALDIRILDI (kullanıcı; skor TAB tablosunda), hedef çipi + uyarı bandı (üst orta; `_carrier_peer` card_picked_up/dropped ile
  güncellenir), kill feed (sağ üst), oyuncu kartı (sol alt, güç slotuyla ORTAK yükseklik `STATUS_BOX_H` 173, takım yazısı YOK — takım = karakter adının rengi; güç slotu `SIDE_COL_X`; karakter, can, mermi; şarjör ilerlemesi `weapon.reload_time` tween'i),
  Minimap (sağ alt, "TAKTİK HARİTA" başlığı yok), düşük can/hasar vinyeti, ölüm ekranı (`_local_player.is_dead` poll + `RESPAWN_TIME=3` geri sayım),
  **TAB skor tablosu = `Scoreboard.gd`** (2026-12-23, kullanıcı HTML'den iki modda da C'yi seçti: `UI-Design/arayuz_once_sonra_ve_skor_tablosu.html`): takım modu yatay şeritler (1320×610; büyük skor + "Lider/n geride" + lidere göre çubuk + 5 oyuncu hücresi;
  kartlı modda çubuk/lider yok, "Takımında n / N kart var"), ölüm maçı BÜTÜN oyuncular tek listede (satır 32 px, 20 kişi 768 px; "n. sıradasın" yazısı YOK — kullanıcı). Takım sırası SABİT (lobi), KALIN yazı yok, rakip takımın karakteri gizli, kart ikonu yalnız kendi takımında, ölüm maçında takım rengi yok.
  Açıkken kill/skor/kart/oyuncu sinyalleriyle yenilenir. HUD `_top` katmanı (skor tablosu + maç sonu) `_root`'un üstünde: maç sonu görünürken `_root` gizli (göstergeler arkada kalmaz), TAB yine açılır.
  **TAB basılıyken fare serbest** (2026-12-30, `UI-Design/susturma_lobi_ve_tab_tablosu.html`): `_set_scoreboard` → `GameSettings.board_open` (Player: ateş/bıçak/terminal iptali kapalı, yürüme sürer) + `cursor_hold` (nişan `cursor_pos`'ta bekler, kapanınca oradan sürer).
  Satırlar açılıştaki sırada SABİT (`_order`/`_ranks`), sayılar `_live` ile yerinde güncellenir; tablo yalnız `_signature()` değişince yeniden kurulur (düğmeler kaybolmasın).
- **Susturma (yazı + ses)** — `scenes/settings/MuteList.gd` (statik, preload; yalnız YEREL, ağa gitmez) + `scenes/ui/MuteButton.gd` (`make(pid, kutu, ikon, tür)`, tür "text"/"voice", kendini tazeler; `is_muted(kind, pid)` / `set_muted(kind, pid, on)`, ses düğmesi yalnız `can_mute_voice` = duyduğun grup): Scoreboard, LobbyTeamCard (`_add_mute`: satırın üzerine gelince belirir, susturulmuşta kırmızı işaret kalır), Lobby takımsız çipleri. Kendinde/botta düğme yok.
  Steam anahtarı `players[pid]["steam_id"]` (host `_steam_id_of`, mesajda da var) → `user://muted.cfg` kalıcı; LAN anahtarı "peer|ad" oda boyunca (`disconnect_all` → `reset_session`), aynı adla dönünce/host değişince sürer. ChatBox eski satırları da gizler, geri açınca döndürür.
  Test: `tools/test_mute.gd` (`-- team`, `-- solo`, `-- host` + `-- client`; hepsi 7777 portunu kullanır → team/solo/bot testleri aynı anda ÇALIŞTIRILMAZ).
- **Sesli sohbet (2026-12-30, LAN + Steam; gerçek mikrofonla iki PC'de henüz DENENMEDİ)** — `scenes/audio/VoiceChat.gd` = `NetworkManager.voice` (çocuk "VoiceChat", RPC için ad SABİT) + `VoiceCodec.gd` (IMA ADPCM, 16 kHz mono, 40 ms = 324 bayt). Plan/kararlar: docs/SESLI_SOHBET_PLANI.md.
  C basılı → `_capture` → `feed` → `_voice_up` (unreliable, kanal 2 — GodotSteam 3'ü reddeder) → HOST `_route` alıcıları seçer (`listeners_of`/`same_group`: takım, takımsızlar kendi arasında, ölüm maçında herkes, ölü konuşamaz, bot yok; `_spend` taşkın sınırı; `_line_is_free` hat doluysa ses atılır)
  → `_voice_down` → `_receive` (susturulmuşsa atılır; "Voice" kanalı, konumsuz, tampon ≤ 0,2 sn). Mikrofon ODAYA GİRERKEN açılır (açma ~0,3 sn donduruyor), izin `voice_mic` ""/"on"/"off" → MainMenu `_ask_mic_permission` bir kez sorar; headless/Dummy ses/`--sysbench`'te ASLA açılmaz. Ses kaydedilmez.
  **Steam odası:** ses `SteamManager.voice_*` (Steam Voice sarmalayıcıları) ← `_update_steam`: mikrofonu Steam yalnız C basılıyken açar (cihaz Steam ayarından), bırakınca kuyruk okunur; ESC/ölüm/sohbetle kesilirse kuyruk atılır; hat doluluğu `send_delay`, bayt sınırı `BYTES_PER_SEC`.
  Konuşan sınırı ve otomatik kısma YOK (kullanıcı). Yayın kesilir: ESC (`voice.blocked`), sohbet yazma, odak kaybı, ölüm. Arayüz: `scenes/ui/VoiceWave.gd` (adın yanında 3 çubuk: lobi, skor tablosu), `VoiceList.gd` (HUD'da sohbetin üstünde konuşanlar), AYARLAR → SES (`vol_Voice`, `voice_on`, `voice_mic`, `mic_device`).
  Test: `tools/test_voice.gd` (kurallar; `-- host|ally|foe`; `-- mig_host|mig_a|mig_b`; görüntü `-- lobby|ui|uisolo shots=`), yapay sesle, 7777 portu.
- **HUD.gd (devam):**
  **Kural yazısı** "EN ÇOK ÖLDÜREN TAKIM KAZANIR" yalnız maç başında `RULE_SHOW_TIME` 6 sn (`_update_rule_chip`), sonra süre/skor göstergesi kalır.
  **Süreli maç göstergesi = `TimedScoreBar.gd`** (2026-12-24, kullanıcı HTML'den takımlı B + herkes tek D seçti: `UI-Design/ust_skor_cubugu_tasarimlari.html`): takımlı = üst ortada eğik şerit, süre ortada, solda mavi/kırmızı, sağda yeşil/sarı
  (yalnız oyuncusu olan takımlar; ilk yarı solda), kendi takımının altında beyaz çizgi. Herkes tek = süre ortada, ilk üç sol üstte (`solo_list`, HUD `_root`'a eklenir); yerel oyuncu ilk üçte değilse GÖSTERİLMEZ (kullanıcı), hedef çipi gizli (`_objective_hidden`).
  Skorlar 0,15 sn'de bir okunur (sinyal yok). Debug tuş listesi (`_test_hint`) herkes tekte listenin altına iner. **Maç sonu başlığı** sonucun kendisi (ölüm maçı "n. SIRA", kartlı ölüm maçı ZAFER/YENİLGİ); kehribar yalnız XP kartında.
  **Uyarı kuralları (kullanıcı):** uyarı metinlerinde EMOJİ/SEMBOL YOK (⚠◆✕▶✚… kaldırıldı), "[Q] kullan" yazılmaz, "Tuzak çözücü boşa kullanıldı" yok.
  TAVSİYELER ("Kartı bul ve al", "Kapıya koş, çemberde kal", "Ateş edersen görünür olursun"…) bant/çipe YAZILMAZ → `_show_tip(text)`: sağ kenarın ortası (~110 px içeride),
  beyaz, kalın değil, 0.3 sn belirir/3 sn kalır/0.9 sn söner; kaynaklar: `_update_objective` (tavsiye DEĞİŞİNCE, `_last_obj_tip`), kilit paneli ilk belirişi, KİLİT SIFIRLANDI,
  görünmezlik/özel silah, PowerupManager `tip(text)` sinyali (tuzak). Kapı kilidi: saniye YOK, yazının yanında dolan çember `RingProgress` (HUD iç sınıfı; `_unlock_bar`, taşıyıcı `_carrier_bar_fill`).
  Kart ikonu = küçük dikey dikdörtgen (`_set_card_icon`; skor tablosunda taşıyıcı adının önünde, elmas değil).
  Hedef çipi çoklu kartta: çerçevesiz "KARTLAR" + altında ortalı kart başına mini kart ikonu `_card_slots` (alınmış = beyaz, yerde = soluk gri; "TÜM KARTLAR SİZDE"/"… TOPLADI" de AYNI görünüm — beyaz, çerçevesiz, `_plain_caps_font` kalın değil 19 px), ESC pause, oyun sonu (`_end_overlay`, ZAFER/YENİLGİ). "Ana Menüye Dön" → `GameManager.return_to_menu()`.
  **Ölüm bandı** `DeathRecap.gd` (= `_death_overlay`, dar mantıksal ekranda `_fit_band` küçültür → Minimap'e değmez, `SIDE_RESERVE`; BF1 tarzı alt bant: öldüren amblem/ad/karakter/leş-ölüm/kalan can/"SEN – RAKİP" `_duel`,
  silah (`_method_key`: bomba/tuzak aynı hasar türü → yerel `_trapped_seen_ms` ile ayrılır), halka geri sayım; öldürenin gücü GÖSTERİLMEZ — kullanıcı istemedi) ←
  `_present_death`. **Öldürme bildirimi** `KillNotice.gd` (orta alt `BOTTOM_OFFSET` 110; gri duman YOK (kullanıcı 2026-11-18: stilize/parlak); additive (blend_add) kırmızı/bordo dikey kıvılcımlar `STREAK_COUNT` + titreyen dijital kareler `SQUARE_COUNT`, alanın altından dikey süzülür, yana dağılmaz, üstü en fazla `TOP_OVERSHOOT` 22 px geçer; arkada normal karışımlı hafif koyu okunurluk lekesi `_shade`; panel ölçek 0→1.3 (0.2 sn)→1.0 (0.1 sn), bekleme, sonra yukarı 50 px süzülüp söner, toplam ~1.65 sn — tek Control + tek shader) ← `_present_kill`;
  bu öldürme XP nedenleri (`KILL_XP_REASONS`) sol XP akışında tekrar yazılmaz.
  **Silah resimleri** `scenes/ui/WeaponRender.gd` (statik, preload): `HandRifle.build_weapon_mesh/build_knife_model` modelini saydam SubViewport'ta ortografik yandan
  (namlu sağa, köşe noktalarından sıkı çerçeve) **düz BEYAZ siluet** (CS:GO tarzı, ışıksız beyaz malzeme — kullanıcı) olarak bir kez çizip önbelleğe alır; HUD `_setup_death_overlay` → `prewarm`, `make_rect(key, size)` (key = karakter / "knife").
  DeathRecap: mermi → öldürenin silahı, bıçak → bıçak (bomba/tuzak/özel beyaz çizgi ikon). **Kullanıcı kuralları:** ölüm bandında "ETKİSİZ HALE GETİRİLDİN" başlığı,
  "SENİ ÖLDÜREN", CAN, LEŞ, ÖLÜM YOK (amblem + ad + SEN – RAKİP + silah + geri sayım kalır). KillNotice = SADECE kafatası + altında kurban adı (beyaz, kalın değil) —
  başlık/"+XP"/silah ikonu YOK (`show_kill(victim_name)`); öldürme XP'si bu yüzden hiçbir yerde yazmıyor (XP akışı `KILL_XP_REASONS`'ı atlıyor). Headless'ta çizim yok.
  Oyun mantığına dokunmaz — sadece sinyal dinler.

---

## Kritik GDScript/Godot 4.6 tuzakları (tekrar düşmemek için)

- `Object.get(key)` — Dictionary.get'in aksine **tek argüman alır**, varsayılan değer parametresi yok.
- `absf/clampf/minf/maxf` kullan (strict variant tipi, Godot 4.6).
- Sahne geçişi `_ready()` içindeyse `change_scene_to_file.call_deferred(...)`.
- `global_position` ayarlamadan önce `add_child()` çağrılmış olmalı (tree içinde olmalı).
- `await` sonrası node kontrolü: `queue_free()` sonrası obje null DEĞİL, `is_instance_valid()` kullan.
- Collision disable'ı physics callback içinde yaparken `set_deferred("disabled", true)`.
- RPC çağırmadan önce `multiplayer.get_peers().size() > 0` kontrolü (bağlı peer yoksa hata).
- Hasar/skor/kart gibi yetkili state değişiklikleri SADECE host'ta işlenir — host guard'ı unutma.
- **CPUParticles3D:** sahneye ekleyip SONRA `global_position` verilen yayıcı hiç çizilmiyor (fizik interpolasyonu açık) → önce konumlanmış Node3D taşıyıcı, yayıcıyı onun çocuğu yap (`scenes/fx/BloodFx`/`DustFx`).
- `get_meta(k, null)`: anahtar yoksa varsayılan null olduğunda Godot HATA basar → `has_meta` ile kontrol et.
- `AnimationPlayer.speed_scale = 0` pozu dondururken **geçişi (blend) de durdurur** → yeni animasyona hiç geçilmez.
  Durağan poz gerekiyorsa ayrı tek-karelik döngü klibi kullan (ör. `CrouchIdle`).

Detaylı "neden böyle yapıldı" gerekçeleri, kronolojik özellik geçmişi ve test yöntemi: [docs/PROJE_GECMISI.md](docs/PROJE_GECMISI.md).
