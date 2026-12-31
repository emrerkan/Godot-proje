## PlayerProfile.gd — kalıcı oyuncu profili: XP + KARAKTER BAŞINA yükseltmeler.
## Statik sınıf (autoload değil — editör açıkken project.godot'ya dokunmuyoruz). Kullananlar `preload` eder.
##
## Şimdilik yerel dosya (user://profile.cfg). Steam sürümünde depolama Steam Cloud / sunucuya taşınacak —
## o yüzden tüm okuma/yazma bu dosyada toplandı (load_profile/save). Not: yerel dosya elle değiştirilebilir (hile riski,
## bkz docs/PROJE_GECMISI.md "XP fikir havuzu").
##
## Ekonomi: tek bir harcanabilir XP havuzu (`xp`), hangi karaktere harcanacağına oyuncu karar verir.
## Fiyat o KARAKTERİN toplam yükseltme sayısıyla katlanır → her açılış daha zor:
##   fiyat = COST_BASE × COST_GROWTH ^ (karakterin aldığı yükseltme sayısı)
## Her stat en fazla MAX_LEVEL. Seviyeler oyunda NetworkManager.players[peer]["upgrades"] ile herkese yayılır,
## Player.initialize `multipliers()` ile uygular (can/hasar tüm peer'larda aynı olsun diye).

class_name PlayerProfile
extends RefCounted

const SAVE_PATH := "user://profile.cfg"
const MAX_LEVEL := 5
const COST_BASE := 150.0
const COST_GROWTH := 1.18
const CHARACTERS: Array[String] = ["Tank", "Visioner", "Runner", "Sniper", "Medic"]

## Stat sırası UI'da da bu sırayla gösterilir. per_level = seviye başına oran.
const STATS: Array[String] = ["health", "speed", "damage", "weapon", "stamina"]
const STAT_INFO := {
	"health":  {"name": "CAN",          "per_level": 0.025},
	"speed":   {"name": "HIZ",          "per_level": 0.015},
	"damage":  {"name": "HASAR",        "per_level": 0.02},
	"weapon":  {"name": "SİLAH",        "per_level": 0.03},
	"stamina": {"name": "DAYANIKLILIK", "per_level": 0.05},
}

## Etki cümleleri (yüzde dili, mutlak sayı yok). "weapon" yalnız şarjör süresini söyler: reload çarpanı
## tam 1 - seviye × per_level (atış aralığı ayrı, daha zayıf ayarlı — bkz multipliers) → söylenen yüzde dürüst.
const STAT_EFFECT := {
	"health": "Can %%%d artar",
	"speed": "Hareket hızı %%%d artar",
	"damage": "Mermi hasarı %%%d artar",
	"weapon": "Şarjör süresi %%%d kısalır",
	"stamina": "Koşu ve çömelme süresi %%%d uzar",
}

static var xp := 0                 # harcanabilir
static var total_xp := 0           # şimdiye kadar kazanılan (profil seviyesi)
static var upgrades := {}          # karakter → {stat: seviye}
static var powers := {}            # HESAP GENELİ güç ağaçları: ağaç → [düğüm id] (PowerTrees.gd)
static var _loaded := false

const POWER_TREES := preload("res://scenes/profile/PowerTrees.gd")
const BACKEND := preload("res://scenes/profile/BackendClient.gd")


# ─────────────────────────────────────────────
#  Depolama
# ─────────────────────────────────────────────

static func load_profile() -> void:
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	xp = int(cfg.get_value("profile", "xp", 0))
	total_xp = int(cfg.get_value("profile", "total_xp", 0))
	for c in CHARACTERS:
		upgrades[c] = sanitize(cfg.get_value("upgrades", c, {}))
	powers = POWER_TREES.sanitize(cfg.get_value("powers", "owned", {}))


static func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("profile", "xp", xp)
	cfg.set_value("profile", "total_xp", total_xp)
	for c: String in upgrades:
		cfg.set_value("upgrades", c, upgrades[c])
	cfg.set_value("powers", "owned", powers)
	cfg.save(SAVE_PATH)


static func _ensure_loaded() -> void:
	if not _loaded:
		load_profile()


# ─────────────────────────────────────────────
#  XP
# ─────────────────────────────────────────────

static func add_xp(amount: int) -> void:
	_ensure_loaded()
	if amount <= 0:
		return
	xp += amount
	total_xp += amount
	save()


## Yarıda bırakılan maçın XP'sini geri alır (GameManager.forfeit_match_xp)
static func restore_xp(p_xp: int, p_total: int) -> void:
	_ensure_loaded()
	xp = maxi(0, p_xp)
	total_xp = maxi(xp, p_total)
	save()


static func get_xp() -> int:
	_ensure_loaded()
	return xp


static func get_total_xp() -> int:
	_ensure_loaded()
	return total_xp


## Belirli toplam XP'nin karşılık geldiği profil seviyesi
static func level_for_xp(txp: int) -> int:
	return int(floor(sqrt(maxf(float(txp), 0.0) / 250.0))) + 1


## Belirli seviyenin başlangıç toplam XP eşiği (Sv 1 = 0, Sv 2 = 250, Sv 3 = 1000...)
static func xp_for_level(lv: int) -> int:
	var n := maxi(lv - 1, 0)
	return 250 * n * n


## Profil seviyesi (gösterim): her seviye bir öncekinden biraz daha fazla XP ister
static func profile_level() -> int:
	_ensure_loaded()
	return level_for_xp(total_xp)


# ─────────────────────────────────────────────
#  Yükseltmeler
# ─────────────────────────────────────────────

## Geçersiz/eksik anahtarları temizler, seviyeleri 0..MAX_LEVEL'a kırpar (ağdan gelen veri için de kullanılır)
static func sanitize(raw: Variant) -> Dictionary:
	var out := {}
	var d: Dictionary = raw if raw is Dictionary else {}
	for s in STATS:
		out[s] = clampi(int(d.get(s, 0)), 0, MAX_LEVEL)
	return out


static func get_levels(character: String) -> Dictionary:
	_ensure_loaded()
	return sanitize(upgrades.get(character, {}))


static func upgrade_count(character: String) -> int:
	var n := 0
	var lv := get_levels(character)
	for s in STATS:
		n += int(lv[s])
	return n


static func next_cost(character: String) -> int:
	return int(round(COST_BASE * pow(COST_GROWTH, upgrade_count(character)) / 5.0)) * 5


static func can_upgrade(character: String, stat: String) -> bool:
	return get_levels(character)[stat] < MAX_LEVEL and get_xp() >= next_cost(character)


static func buy(character: String, stat: String) -> bool:
	if not STAT_INFO.has(stat) or not can_upgrade(character, stat):
		return false
	var cost := next_cost(character)
	var lv := get_levels(character)
	lv[stat] = int(lv[stat]) + 1
	upgrades[character] = lv
	xp -= cost
	save()
	BACKEND.buy_upgrade(character, stat)
	return true


# ─────────────────────────────────────────────
#  Güç ağaçları (hesap geneli, fiyat ağaç başına — PowerTrees.gd)
# ─────────────────────────────────────────────

static func get_powers() -> Dictionary:
	_ensure_loaded()
	return POWER_TREES.sanitize(powers)


static func has_power(tree: String, node_id: String) -> bool:
	return (get_powers().get(tree, []) as Array).has(node_id)


static func power_cost(tree: String) -> int:
	return POWER_TREES.next_cost(get_powers(), tree)


## Açılabilir mi: alınmamış, ön koşulu açık, XP yetiyor
static func can_buy_power(tree: String, node_id: String) -> bool:
	var n := POWER_TREES.get_node_def(tree, node_id)
	if n.is_empty() or has_power(tree, node_id):
		return false
	if n["req"] != "" and not has_power(tree, n["req"]):
		return false
	return get_xp() >= power_cost(tree)


static func buy_power(tree: String, node_id: String) -> bool:
	if not can_buy_power(tree, node_id):
		return false
	var cost := power_cost(tree)
	var p := get_powers()
	var owned: Array = p.get(tree, [])
	owned.append(node_id)
	p[tree] = owned
	powers = POWER_TREES.sanitize(p)
	xp -= cost
	save()
	BACKEND.buy_power(tree, node_id)
	return true


# ─────────────────────────────────────────────
#  Supabase Senkronu (BackendClient çağırır)
# ─────────────────────────────────────────────

static func apply_remote_bundle(profile_raw: Variant, upgrades_raw: Variant, powers_raw: Variant) -> void:
	_ensure_loaded()
	if profile_raw is Dictionary and not (profile_raw as Dictionary).is_empty():
		var p: Dictionary = profile_raw
		xp = maxi(0, int(p.get("xp", xp)))
		total_xp = maxi(xp, int(p.get("total_xp", total_xp)))

	var next_upgrades := {}
	for c in CHARACTERS:
		next_upgrades[c] = sanitize({})
	if upgrades_raw is Array:
		for item: Variant in upgrades_raw:
			if not (item is Dictionary):
				continue
			var d: Dictionary = item
			var c := String(d.get("character_id", ""))
			var s := String(d.get("stat_key", ""))
			if CHARACTERS.has(c) and STATS.has(s):
				next_upgrades[c][s] = clampi(int(d.get("level", 0)), 0, MAX_LEVEL)
	upgrades = next_upgrades

	var raw_p := {}
	if powers_raw is Array:
		for item: Variant in powers_raw:
			if not (item is Dictionary):
				continue
			var d: Dictionary = item
			var t := String(d.get("tree_id", ""))
			var n := String(d.get("node_id", ""))
			if t.is_empty() or n.is_empty():
				continue
			if not raw_p.has(t):
				raw_p[t] = []
			(raw_p[t] as Array).append(n)
	powers = POWER_TREES.sanitize(raw_p)
	save()


static func sync_xp_from_server(server_xp: int, xp_delta: int = 0) -> void:
	_ensure_loaded()
	var clamped := maxi(0, server_xp)
	var diff := clamped - xp
	xp = clamped
	if xp_delta > 0:
		total_xp = maxi(total_xp, total_xp + maxi(0, xp_delta - maxi(0, diff)))
	elif diff > 0:
		total_xp += diff
	total_xp = maxi(total_xp, xp)
	save()


## Seviyelerden çarpanlar — Player.initialize ve CharacterSelect kullanır
static func multipliers(levels: Variant) -> Dictionary:
	var lv := sanitize(levels)
	var w: float = lv["weapon"] * STAT_INFO["weapon"]["per_level"]
	return {
		"health":    1.0 + lv["health"] * STAT_INFO["health"]["per_level"],
		"speed":     1.0 + lv["speed"] * STAT_INFO["speed"]["per_level"],
		"damage":    1.0 + lv["damage"] * STAT_INFO["damage"]["per_level"],
		"reload":    1.0 - w,               # şarjör süresi çarpanı (küçük = hızlı; Lv5: -%15)
		"fire_rate": 1.0 - w / 3.0,         # atış aralığı çarpanı (küçük = hızlı; Lv5: -%5)
		"stamina":   1.0 + lv["stamina"] * STAT_INFO["stamina"]["per_level"],
	}


## Seviyenin yüzde karşılığı (ör. 5 → 25)
static func stat_percent(stat: String, level: int) -> int:
	return int(round(level * float(STAT_INFO[stat]["per_level"]) * 100.0))


## "Can %25 artar"; level 0 → "Henüz yükseltilmedi"
static func stat_effect_text(stat: String, level: int) -> String:
	if level <= 0 or not STAT_EFFECT.has(stat):
		return String(TranslationServer.translate("Henüz yükseltilmedi"))
	return String(TranslationServer.translate(STAT_EFFECT[stat])) % stat_percent(stat, level)
