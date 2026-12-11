## MatchEventCollector.gd — Maç içi atomik görev olay toplayıcısı (sıfır maç içi ağ/disk yükü).
## Statik sınıf (autoload ve class_name YOK — kullananlar `preload` eder).
##
## Maç başında `begin_match(ctx)` ile açılır, GameManager ve PowerupManager kancaları `record_event(...)`
## ile yerel olayları bellekte toplar. Yalnızca normal maç sonunda `flush_to_quests()` ile QuestManager'a
## aktarılır; erken çıkışta `abandon()` tamponu siler. Host migration'da snapshot üzerinden kayıpsız taşınır.

extends RefCounted

const QUESTS := preload("res://scenes/profile/QuestManager.gd")

static var _match_id: String = ""
static var _active: bool = false
static var _flushed: bool = false
static var _ctx: Dictionary = {}
static var _events: Array[Dictionary] = []


static func _generate_uuid() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var bytes := PackedByteArray()
	bytes.resize(16)
	for i in 16:
		bytes[i] = rng.randi_range(0, 255)
	bytes[6] = (bytes[6] & 0x0F) | 0x40
	bytes[8] = (bytes[8] & 0x3F) | 0x80
	var hex := bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [
		hex.substr(0, 8),
		hex.substr(8, 4),
		hex.substr(12, 4),
		hex.substr(16, 4),
		hex.substr(20, 12),
	]


static func begin_match(ctx: Dictionary) -> void:
	var provided_id := String(ctx.get("match_id", "")).strip_edges()
	_match_id = provided_id if not provided_id.is_empty() else _generate_uuid()
	_active = true
	_flushed = false
	_events.clear()
	_ctx = {
		"has_bots": bool(ctx.get("has_bots", false)),
		"human_count": maxi(0, int(ctx.get("human_count", 0))),
		"bot_difficulty": String(ctx.get("bot_difficulty", "")),
		"map": String(ctx.get("map", "")),
		"mode": String(ctx.get("mode", "")),
		"character": String(ctx.get("character", "")),
	}


## Maç boyunca herhangi bir bot görüldüğünde `has_bots = true` kilitlenir (geri `false` olmaz).
static func mark_has_bots() -> void:
	_ctx["has_bots"] = true
	for ev: Dictionary in _events:
		var m: Variant = ev.get("meta", null)
		if m is Dictionary:
			(m as Dictionary)["has_bots"] = true


static func record_event(event_type: String, meta: Dictionary = {}) -> void:
	if not _active or _flushed or event_type.is_empty():
		return
	var merged: Dictionary = {
		"character": String(_ctx.get("character", "")),
		"map": String(_ctx.get("map", "")),
		"mode": String(_ctx.get("mode", "")),
		"has_bots": bool(_ctx.get("has_bots", false)),
		"human_count": int(_ctx.get("human_count", 0)),
		"bot_difficulty": String(_ctx.get("bot_difficulty", "")),
	}
	for key_v: Variant in meta.keys():
		merged[key_v] = meta[key_v]
	if bool(_ctx.get("has_bots", false)):
		merged["has_bots"] = true
	_events.append({
		"event_type": event_type,
		"meta": merged,
	})


static func flush_to_quests() -> Array[Dictionary]:
	if not _active or _flushed:
		return []
	_flushed = true
	_active = false
	var batch: Array = _events.duplicate(true)
	return QUESTS.apply_match_events(batch)


static func abandon() -> void:
	_events.clear()
	_active = false
	_flushed = false
	_match_id = ""
	_ctx.clear()


static func is_active() -> bool:
	return _active and not _flushed


static func get_match_id() -> String:
	return _match_id


static func get_event_count() -> int:
	return _events.size()


static func get_events() -> Array:
	return _events.duplicate(true)


static func get_context() -> Dictionary:
	return _ctx.duplicate(true)


static func get_migration_snapshot() -> Dictionary:
	return {
		"match_id": _match_id,
		"ctx": _ctx.duplicate(true),
		"events": _events.duplicate(true),
		"active": _active,
		"flushed": _flushed,
	}


static func restore_migration_snapshot(snap: Dictionary) -> void:
	if snap.is_empty():
		return
	_match_id = String(snap.get("match_id", ""))
	var raw_ctx: Variant = snap.get("ctx", {})
	_ctx = (raw_ctx as Dictionary).duplicate(true) if raw_ctx is Dictionary else {}
	_events.clear()
	var raw_events: Variant = snap.get("events", [])
	if raw_events is Array:
		for ev_v: Variant in (raw_events as Array):
			if ev_v is Dictionary:
				_events.append((ev_v as Dictionary).duplicate(true))
	_active = bool(snap.get("active", false))
	_flushed = bool(snap.get("flushed", false))
