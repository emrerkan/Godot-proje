## QuestManager.gd — Veri odaklı görev motoru (bağımsız + ağaç/DAG görevler, UTC sıfırlama, idempotent ödül).
## Statik sınıf (autoload ve class_name YOK — kullananlar `preload` eder).
##
## Aşama 1: tanımlar `res://data/quests_default.json`, ilerleme `user://quests.cfg`.
## Aşama 2 (Supabase): depolama ve ödül doğrulaması bu dosya içinden `BackendClient` ile değişir;
## UI ve `MatchEventCollector` çağrıları sabit kalır.

extends RefCounted

const PROFILE := preload("res://scenes/profile/PlayerProfile.gd")
const LANG := preload("res://scenes/settings/Lang.gd")
const BACKEND := preload("res://scenes/profile/BackendClient.gd")

const DEFAULT_DATA_PATH := "res://data/quests_default.json"
const DEFAULT_SAVE_PATH := "user://quests.cfg"
const SAVE_VERSION := 1
const EXPIRED_CLAIM_WINDOW_SEC := 7 * 86400


class Events extends RefCounted:
	signal quests_changed()
	signal claim_finished(quest_id: String, reset_key: String, ok: bool, rewards: Array, error_code: String)


static var _events: Events = null
static var _save_path: String = DEFAULT_SAVE_PATH
static var _data_path: String = DEFAULT_DATA_PATH
static var _loaded: bool = false
static var _now_override: int = -1
static var _online: bool = true

static var _trees: Dictionary = {}            # tree_id -> normalize edilmiş ağaç tanımı
static var _tree_order: Array[String] = []    # sort_order + id sıralı
static var _quests: Dictionary = {}           # quest_id -> normalize edilmiş görev tanımı
static var _quest_order: Array[String] = []   # sort_order + id sıralı
## "%s|%s" % [quest_id, reset_key] -> {quest_id, reset_key, current_value, status, completed_at, claimed_at}
static var _progress: Dictionary = {}


# ─────────────────────────────────────────────
#  Sinyal Taşıyıcı & Test Yardımcıları
# ─────────────────────────────────────────────

static func events() -> Events:
	if _events == null:
		_events = Events.new()
	return _events


static func _set_save_path_for_tests(path: String) -> void:
	_save_path = path
	_progress.clear()
	_loaded = false


static func _set_now_for_tests(unix_sec: int) -> void:
	_now_override = unix_sec


static func set_online_for_tests(v: bool) -> void:
	_online = v


static func set_online_state(v: bool) -> void:
	if _online == v:
		return
	_online = v
	events().quests_changed.emit()


static func is_online() -> bool:
	return _online


static func _now() -> int:
	if _now_override >= 0:
		return _now_override
	return int(Time.get_unix_time_from_system())


static func debug_set_progress(quest_id: String, value: int, reset_key: String = "") -> void:
	_ensure_loaded()
	if not _quests.has(quest_id):
		return
	var qdef: Dictionary = _quests[quest_id]
	var cat := String(qdef["category"])
	var rkey := reset_key if not reset_key.is_empty() else current_reset_key(cat)
	var target: int = int(qdef["target_value"])
	var clamped: int = clampi(value, 0, target)
	var pkey := _pkey(quest_id, rkey)
	var now_ts := _now()
	var status := "completed" if clamped >= target else "active"
	var comp_at := now_ts if status == "completed" else 0
	_progress[pkey] = {
		"quest_id": quest_id,
		"reset_key": rkey,
		"current_value": clamped,
		"status": status,
		"completed_at": comp_at,
		"claimed_at": 0,
	}
	save()
	events().quests_changed.emit()


# ─────────────────────────────────────────────
#  Depolama & Tanım Yükleme
# ─────────────────────────────────────────────

static func _ensure_loaded() -> void:
	if not _loaded:
		load_quests()


## Tanımları ve kayıtlı ilerlemeyi diskten yeniden yükler.
## DİKKAT: `const QM := preload("...QuestManager.gd")` üzerinden `QM.reload()` çağrısı
## Godot'nun yerleşik `Script.reload(false)` metoduna düşüp tüm statik alanları sıfırlar;
## dışarıdan her zaman `load_quests()` çağırın (PlayerProfile.load_profile / MatchStats.load_stats ile aynı desen).
static func load_quests() -> void:
	_loaded = true
	_trees.clear()
	_tree_order.clear()
	_quests.clear()
	_quest_order.clear()
	_progress.clear()
	_load_definitions(_data_path)
	_load_progress(_save_path)


static func reload() -> void:
	load_quests()


static func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", SAVE_VERSION)
	var out := {}
	for pkey: Variant in _progress.keys():
		var rec: Variant = _progress[pkey]
		if rec is Dictionary:
			out[String(pkey)] = (rec as Dictionary).duplicate()
	cfg.set_value("progress", "records", out)
	cfg.save(_save_path)


static func _load_definitions(path: String) -> void:
	if not FileAccess.file_exists(path):
		push_warning("QuestManager: görev tanım dosyası bulunamadı: %s" % path)
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("QuestManager: görev tanım dosyası açılamadı: %s" % path)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		push_warning("QuestManager: görev JSON ayrıştırılamadı: %s" % path)
		return
	var root: Dictionary = parsed

	var raw_trees: Variant = root.get("trees", [])
	if raw_trees is Array:
		for item: Variant in raw_trees:
			if not (item is Dictionary):
				continue
			var td := _normalize_tree(item as Dictionary)
			var tid := String(td["id"])
			if tid.is_empty():
				continue
			_trees[tid] = td
			if not _tree_order.has(tid):
				_tree_order.append(tid)
	_tree_order.sort_custom(func(a: String, b: String) -> bool:
		var sa: int = int(_trees[a]["sort_order"])
		var sb: int = int(_trees[b]["sort_order"])
		if sa != sb:
			return sa < sb
		return a < b
	)

	var raw_quests: Variant = root.get("quests", [])
	if raw_quests is Array:
		for item: Variant in raw_quests:
			if not (item is Dictionary):
				continue
			var qd := _normalize_quest(item as Dictionary)
			var qid := String(qd["id"])
			if qid.is_empty():
				continue
			_quests[qid] = qd
			if not _quest_order.has(qid):
				_quest_order.append(qid)
	_quest_order.sort_custom(func(a: String, b: String) -> bool:
		var sa: int = int(_quests[a]["sort_order"])
		var sb: int = int(_quests[b]["sort_order"])
		if sa != sb:
			return sa < sb
		return a < b
	)


static func _normalize_tree(raw: Dictionary) -> Dictionary:
	var raw_i18n: Variant = raw.get("i18n", {})
	return {
		"id": String(raw.get("id", "")),
		"category": String(raw.get("category", "career")),
		"icon_id": String(raw.get("icon_id", "damage")),
		"sort_order": int(raw.get("sort_order", 100)),
		"is_active": bool(raw.get("is_active", true)),
		"starts_at": raw.get("starts_at", null),
		"ends_at": raw.get("ends_at", null),
		"i18n": (raw_i18n as Dictionary).duplicate(true) if raw_i18n is Dictionary else {},
	}


static func _normalize_quest(raw: Dictionary) -> Dictionary:
	var tid_raw: Variant = raw.get("tree_id", null)
	var tid := "" if tid_raw == null else String(tid_raw)

	var prereqs: Array[String] = []
	var raw_pr: Variant = raw.get("prereq_quest_ids", [])
	if raw_pr is Array:
		for p: Variant in raw_pr:
			var ps := String(p)
			if not ps.is_empty() and not prereqs.has(ps):
				prereqs.append(ps)

	var pmode := String(raw.get("prereq_mode", "all"))
	if pmode != "any":
		pmode = "all"

	var col_raw: Variant = raw.get("ui_col", null)
	var row_raw: Variant = raw.get("ui_row", null)
	var ui_col: int = -1 if col_raw == null else int(col_raw)
	var ui_row: int = -1 if row_raw == null else int(row_raw)

	var raw_filters: Variant = raw.get("filters", {})
	var filters_dict: Dictionary = (raw_filters as Dictionary).duplicate(true) if raw_filters is Dictionary else {}

	var raw_rewards: Variant = raw.get("rewards", [])
	var rewards_arr: Array = []
	if raw_rewards is Array:
		for r: Variant in raw_rewards:
			if r is Dictionary:
				var rd: Dictionary = (r as Dictionary).duplicate(true)
				if rd.has("amount"):
					rd["amount"] = int(rd["amount"])
				if rd.has("duration_sec"):
					rd["duration_sec"] = int(rd["duration_sec"])
				rewards_arr.append(rd)

	var raw_i18n: Variant = raw.get("i18n", {})
	var target_val: int = maxi(1, int(raw.get("target_value", 1)))

	return {
		"id": String(raw.get("id", "")),
		"tree_id": tid,
		"category": String(raw.get("category", "daily")),
		"event_type": String(raw.get("event_type", "")),
		"filters": filters_dict,
		"target_value": target_val,
		"rewards": rewards_arr,
		"i18n": (raw_i18n as Dictionary).duplicate(true) if raw_i18n is Dictionary else {},
		"prereq_quest_ids": prereqs,
		"prereq_mode": pmode,
		"ui_col": ui_col,
		"ui_row": ui_row,
		"icon_id": String(raw.get("icon_id", "damage")),
		"sort_order": int(raw.get("sort_order", 100)),
		"is_active": bool(raw.get("is_active", true)),
		"starts_at": raw.get("starts_at", null),
		"ends_at": raw.get("ends_at", null),
	}


static func _load_progress(path: String) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	var raw_records: Variant = cfg.get_value("progress", "records", {})
	if not (raw_records is Dictionary):
		return
	for key_v: Variant in (raw_records as Dictionary).keys():
		var rec_v: Variant = (raw_records as Dictionary)[key_v]
		if not (rec_v is Dictionary):
			continue
		var d: Dictionary = rec_v
		var qid := String(d.get("quest_id", ""))
		var rkey := String(d.get("reset_key", ""))
		if qid.is_empty() or rkey.is_empty():
			continue
		var st := String(d.get("status", "active"))
		if st != "active" and st != "completed" and st != "claimed":
			st = "active"
		var cur: int = maxi(0, int(d.get("current_value", 0)))
		if _quests.has(qid):
			cur = mini(cur, int(_quests[qid]["target_value"]))
		_progress[_pkey(qid, rkey)] = {
			"quest_id": qid,
			"reset_key": rkey,
			"current_value": cur,
			"status": st,
			"completed_at": maxi(0, int(d.get("completed_at", 0))),
			"claimed_at": maxi(0, int(d.get("claimed_at", 0))),
		}


static func _pkey(quest_id: String, reset_key: String) -> String:
	return "%s|%s" % [quest_id, reset_key]


# ─────────────────────────────────────────────
#  UTC Sıfırlama Anahtarı & Geri Sayım
# ─────────────────────────────────────────────

static func current_reset_key(category: String) -> String:
	var now_ts := _now()
	if category == "daily":
		var dt := Time.get_datetime_dict_from_unix_time(now_ts)
		return "%04d-%02d-%02d" % [int(dt["year"]), int(dt["month"]), int(dt["day"])]
	if category == "weekly":
		return _iso_week_key(now_ts)
	return "permanent"


static func _iso_week_key(unix_sec: int) -> String:
	var dt := Time.get_datetime_dict_from_unix_time(unix_sec)
	var iso_wday: int = 7 if int(dt["weekday"]) == 0 else int(dt["weekday"])
	var sec_into_day: int = int(dt["hour"]) * 3600 + int(dt["minute"]) * 60 + int(dt["second"])
	var day_start: int = unix_sec - sec_into_day
	var thursday_unix: int = day_start + (4 - iso_wday) * 86400
	var thu_dt := Time.get_datetime_dict_from_unix_time(thursday_unix)
	var iso_year: int = int(thu_dt["year"])
	var jan1_unix: int = Time.get_unix_time_from_datetime_dict({
		"year": iso_year, "month": 1, "day": 1, "hour": 0, "minute": 0, "second": 0,
	})
	var thu_doy: int = int(floori(float(thursday_unix - jan1_unix) / 86400.0))
	var iso_week: int = int(floori(float(thu_doy) / 7.0)) + 1
	return "%04d-W%02d" % [iso_year, iso_week]


static func seconds_until_reset(category: String) -> int:
	var now_ts := _now()
	var dt := Time.get_datetime_dict_from_unix_time(now_ts)
	var sec_into_day: int = int(dt["hour"]) * 3600 + int(dt["minute"]) * 60 + int(dt["second"])
	if category == "daily":
		return 86400 - sec_into_day
	if category == "weekly":
		var iso_wday: int = 7 if int(dt["weekday"]) == 0 else int(dt["weekday"])
		var sec_into_week: int = (iso_wday - 1) * 86400 + sec_into_day
		return 7 * 86400 - sec_into_week
	return -1


# ─────────────────────────────────────────────
#  Durum Makinesi & Filtre Eşleştirme
# ─────────────────────────────────────────────

static func _parse_time_bound(v: Variant) -> int:
	if v == null:
		return -1
	if v is int or v is float:
		return int(v)
	if v is String:
		var s := (v as String).strip_edges()
		if s.is_empty():
			return -1
		var ts := Time.get_unix_time_from_datetime_string(s)
		return int(ts) if ts > 0 else -1
	return -1


static func _is_def_live(def: Dictionary, now_ts: int) -> bool:
	if not bool(def.get("is_active", true)):
		return false
	var starts := _parse_time_bound(def.get("starts_at", null))
	if starts >= 0 and now_ts < starts:
		return false
	var ends := _parse_time_bound(def.get("ends_at", null))
	if ends >= 0 and now_ts >= ends:
		return false
	return true


static func _is_quest_done(quest_id: String) -> bool:
	if not _quests.has(quest_id):
		return false
	var qdef: Dictionary = _quests[quest_id]
	var rkey := current_reset_key(String(qdef["category"]))
	var rec: Variant = _progress.get(_pkey(quest_id, rkey), null)
	if not (rec is Dictionary):
		return false
	var st := String((rec as Dictionary).get("status", "active"))
	return st == "completed" or st == "claimed"


static func _are_prereqs_met(qdef: Dictionary) -> bool:
	var prereqs: Array = qdef.get("prereq_quest_ids", [])
	if prereqs.is_empty():
		return true
	var pmode := String(qdef.get("prereq_mode", "all"))
	if pmode == "any":
		for pid_v: Variant in prereqs:
			if _is_quest_done(String(pid_v)):
				return true
		return false
	for pid_v: Variant in prereqs:
		if not _is_quest_done(String(pid_v)):
			return false
	return true


static func _compute_status(quest_id: String, reset_key: String) -> String:
	var rec: Variant = _progress.get(_pkey(quest_id, reset_key), null)
	if rec is Dictionary:
		var st := String((rec as Dictionary).get("status", "active"))
		if st == "completed" or st == "claimed":
			return st
	if not _quests.has(quest_id):
		return "locked"
	var qdef: Dictionary = _quests[quest_id]
	if String(qdef["tree_id"]).is_empty() and (qdef["prereq_quest_ids"] as Array).is_empty():
		return "active"
	return "active" if _are_prereqs_met(qdef) else "locked"


static func _values_equal(a: Variant, b: Variant) -> bool:
	if a is bool and b is bool:
		return a == b
	if a is bool or b is bool:
		return false
	if (a is int or a is float) and (b is int or b is float):
		return is_equal_approx(float(a), float(b))
	return a == b


static func _matches_filters(event_meta: Dictionary, filters: Dictionary) -> bool:
	for key_v: Variant in filters.keys():
		var key := String(key_v)
		if not event_meta.has(key):
			return false
		var actual: Variant = event_meta[key]
		var expected: Variant = filters[key_v]
		if expected is Array:
			var matched := false
			for item: Variant in (expected as Array):
				if _values_equal(actual, item):
					matched = true
					break
			if not matched:
				return false
		elif expected is Dictionary:
			if not (actual is int or actual is float):
				return false
			var num := float(actual)
			var cond: Dictionary = expected
			if cond.has("gte") and num < float(cond["gte"]):
				return false
			if cond.has("lte") and num > float(cond["lte"]):
				return false
			if cond.has("gt") and num <= float(cond["gt"]):
				return false
			if cond.has("lt") and num >= float(cond["lt"]):
				return false
		else:
			if not _values_equal(actual, expected):
				return false
	return true


static func _xp_from_rewards(rewards: Array) -> int:
	var total := 0
	for r: Variant in rewards:
		if r is Dictionary and String((r as Dictionary).get("type", "")) == "xp":
			total += maxi(0, int((r as Dictionary).get("amount", 0)))
	return total


static func _has_timed_reward(rewards: Array) -> bool:
	for r: Variant in rewards:
		if r is Dictionary:
			var rd: Dictionary = r
			if bool(rd.get("timed", false)) or int(rd.get("duration_sec", 0)) > 0:
				return true
	return false


static func _extract_lang_field_map(i18n_dict: Dictionary, field: String) -> Dictionary:
	var out := {}
	for code_v: Variant in i18n_dict.keys():
		var code := String(code_v)
		var entry: Variant = i18n_dict[code_v]
		if entry is Dictionary and (entry as Dictionary).has(field):
			out[code] = String((entry as Dictionary)[field])
		elif entry is String:
			out[code] = String(entry)
	return out


# ─────────────────────────────────────────────
#  Maç Olaylarını İşleme
# ─────────────────────────────────────────────

static func apply_match_events(match_events: Array) -> Array[Dictionary]:
	_ensure_loaded()
	var deltas: Array[Dictionary] = []
	if match_events.is_empty():
		return deltas

	var now_ts := _now()
	# 1) Maç anlık görüntüsü: yalnızca başlangıçta `active` olan görevler bu maçta olay toplar.
	#    `locked` görevler bu maçta asla ilerlemez; ön koşulu dolarsa maç sonunda `newly_unlocked` olur.
	var active_snapshot: Array[String] = []
	var locked_snapshot: Array[String] = []
	var prev_values: Dictionary = {}
	var rkeys: Dictionary = {}
	for qid: String in _quest_order:
		var qdef: Dictionary = _quests[qid]
		if not _is_def_live(qdef, now_ts):
			continue
		var rkey := current_reset_key(String(qdef["category"]))
		rkeys[qid] = rkey
		var st := _compute_status(qid, rkey)
		if st == "active":
			active_snapshot.append(qid)
			var rec: Variant = _progress.get(_pkey(qid, rkey), null)
			prev_values[qid] = int((rec as Dictionary).get("current_value", 0)) if rec is Dictionary else 0
		elif st == "locked":
			locked_snapshot.append(qid)

	# 2) Olayları anlık aktif görevlerle eşleştir
	var changed := false
	var touched: Dictionary = {}
	var newly_completed: Dictionary = {}
	for ev_v: Variant in match_events:
		if not (ev_v is Dictionary):
			continue
		var ev: Dictionary = ev_v
		var ev_type := String(ev.get("event_type", ""))
		if ev_type.is_empty():
			continue
		var raw_meta: Variant = ev.get("meta", {})
		var ev_meta: Dictionary = raw_meta if raw_meta is Dictionary else {}
		for qid: String in active_snapshot:
			var qdef: Dictionary = _quests[qid]
			if String(qdef["event_type"]) != ev_type:
				continue
			var rkey: String = rkeys[qid]
			var pkey := _pkey(qid, rkey)
			var existing: Variant = _progress.get(pkey, null)
			var cur_status := String((existing as Dictionary).get("status", "active")) if existing is Dictionary else "active"
			if cur_status != "active":
				continue
			if not _matches_filters(ev_meta, qdef["filters"]):
				continue
			var target: int = int(qdef["target_value"])
			var cur_val: int = int((existing as Dictionary).get("current_value", 0)) if existing is Dictionary else 0
			var next_val: int = mini(cur_val + 1, target)
			if next_val == cur_val:
				continue
			var rec_dict: Dictionary
			if existing is Dictionary:
				rec_dict = existing
			else:
				rec_dict = {
					"quest_id": qid,
					"reset_key": rkey,
					"current_value": 0,
					"status": "active",
					"completed_at": 0,
					"claimed_at": 0,
				}
				_progress[pkey] = rec_dict
			rec_dict["current_value"] = next_val
			changed = true
			touched[qid] = true
			if next_val >= target:
				rec_dict["status"] = "completed"
				rec_dict["completed_at"] = now_ts
				newly_completed[qid] = true

	# 3) Önceden kilitli olup ön koşulları artık sağlanan düğümler
	var newly_unlocked_ids: Array[String] = []
	for qid: String in locked_snapshot:
		if _are_prereqs_met(_quests[qid]):
			newly_unlocked_ids.append(qid)

	# 4) Kaydet & sinyal yay
	if changed:
		save()
		events().quests_changed.emit()

	# 5) Delta listesi oluştur
	for qid_v: Variant in touched.keys():
		var qid := String(qid_v)
		var qdef: Dictionary = _quests[qid]
		var rkey: String = rkeys[qid]
		var rec: Dictionary = _progress[_pkey(qid, rkey)]
		var prev_v: int = int(prev_values.get(qid, 0))
		var new_v: int = int(rec["current_value"])
		var target_v: int = int(qdef["target_value"])
		var tid := String(qdef["tree_id"])
		var tree_name_map: Dictionary = {}
		if not tid.is_empty() and _trees.has(tid):
			tree_name_map = _extract_lang_field_map(_trees[tid]["i18n"], "name")
		deltas.append({
			"quest_id": qid,
			"title_i18n": _extract_lang_field_map(qdef["i18n"], "title"),
			"category": String(qdef["category"]),
			"tree_id": tid,
			"tree_name_i18n": tree_name_map,
			"icon_id": String(qdef["icon_id"]),
			"prev_value": prev_v,
			"new_value": new_v,
			"target_value": target_v,
			"delta": new_v - prev_v,
			"status_after": String(rec["status"]),
			"newly_completed": bool(newly_completed.get(qid, false)),
			"newly_unlocked": false,
		})

	for qid: String in newly_unlocked_ids:
		var qdef: Dictionary = _quests[qid]
		var tid := String(qdef["tree_id"])
		var tree_name_map: Dictionary = {}
		if not tid.is_empty() and _trees.has(tid):
			tree_name_map = _extract_lang_field_map(_trees[tid]["i18n"], "name")
		deltas.append({
			"quest_id": qid,
			"title_i18n": _extract_lang_field_map(qdef["i18n"], "title"),
			"category": String(qdef["category"]),
			"tree_id": tid,
			"tree_name_i18n": tree_name_map,
			"icon_id": String(qdef["icon_id"]),
			"prev_value": 0,
			"new_value": 0,
			"target_value": int(qdef["target_value"]),
			"delta": 0,
			"status_after": "active",
			"newly_completed": false,
			"newly_unlocked": true,
		})

	# 6) Öncelik sırası: newly_completed -> newly_unlocked -> en yüksek new_value/target_value oranlı active
	deltas.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra := 0 if bool(a["newly_completed"]) else (1 if bool(a["newly_unlocked"]) else 2)
		var rb := 0 if bool(b["newly_completed"]) else (1 if bool(b["newly_unlocked"]) else 2)
		if ra != rb:
			return ra < rb
		var ratio_a := float(int(a["new_value"])) / maxf(float(int(a["target_value"])), 1.0)
		var ratio_b := float(int(b["new_value"])) / maxf(float(int(b["target_value"])), 1.0)
		if not is_equal_approx(ratio_a, ratio_b):
			return ratio_a > ratio_b
		if int(a["delta"]) != int(b["delta"]):
			return int(a["delta"]) > int(b["delta"])
		return String(a["quest_id"]) < String(b["quest_id"])
	)
	return deltas


# ─────────────────────────────────────────────
#  Salt-Okunur UI Sorguları
# ─────────────────────────────────────────────

static func localize(i18n_dict: Dictionary, field: String = "") -> String:
	if i18n_dict.is_empty():
		return ""
	var lang: String = LANG.current()
	var order: Array[String] = []
	if not lang.is_empty():
		order.append(lang)
	if not order.has("en"):
		order.append("en")
	if not order.has("tr"):
		order.append("tr")
	for k: Variant in i18n_dict.keys():
		var ks := String(k)
		if not order.has(ks):
			order.append(ks)
	for code: String in order:
		if not i18n_dict.has(code):
			continue
		var entry: Variant = i18n_dict[code]
		if entry is String:
			var s := String(entry)
			if not s.is_empty():
				return s
		elif entry is Dictionary:
			var d: Dictionary = entry
			if not field.is_empty():
				if d.has(field):
					var v := String(d[field])
					if not v.is_empty():
						return v
			else:
				for fk: String in ["title", "name", "label", "desc"]:
					if d.has(fk) and not String(d[fk]).is_empty():
						return String(d[fk])
	return ""


static func get_quest_view(quest_id: String, reset_key: String = "") -> Dictionary:
	_ensure_loaded()
	if not _quests.has(quest_id):
		return {}
	var qdef: Dictionary = _quests[quest_id]
	var cat := String(qdef["category"])
	var cur_rkey := current_reset_key(cat)
	var rkey := reset_key if not reset_key.is_empty() else cur_rkey
	var pkey := _pkey(quest_id, rkey)
	var rec_v: Variant = _progress.get(pkey, null)
	var rec: Dictionary = rec_v if rec_v is Dictionary else {}
	var status := _compute_status(quest_id, rkey)
	var now_ts := _now()

	var expired_claimable := false
	var days_left_to_claim := 0
	var is_expired_cycle := (rkey != cur_rkey) or (not _is_def_live(qdef, now_ts))
	if is_expired_cycle and status == "completed":
		var comp_at := int(rec.get("completed_at", 0))
		var age := maxi(0, now_ts - comp_at)
		if comp_at > 0 and age <= EXPIRED_CLAIM_WINDOW_SEC:
			expired_claimable = true
			days_left_to_claim = clampi(ceili(float(EXPIRED_CLAIM_WINDOW_SEC - age) / 86400.0), 1, 7)

	var filters_copy: Dictionary = (qdef["filters"] as Dictionary).duplicate(true)
	var rewards_copy: Array = (qdef["rewards"] as Array).duplicate(true)
	var i18n_copy: Dictionary = (qdef["i18n"] as Dictionary).duplicate(true)
	var hb: Variant = filters_copy.get("has_bots", null)
	var is_pvp_only := (hb is bool and not bool(hb))
	var is_bot_only := (hb is bool and bool(hb))

	return {
		"id": quest_id,
		"tree_id": String(qdef["tree_id"]),
		"category": cat,
		"event_type": String(qdef["event_type"]),
		"filters": filters_copy,
		"target_value": int(qdef["target_value"]),
		"current_value": int(rec.get("current_value", 0)),
		"status": status,
		"reset_key": rkey,
		"completed_at": int(rec.get("completed_at", 0)),
		"claimed_at": int(rec.get("claimed_at", 0)),
		"rewards": rewards_copy,
		"xp_reward": _xp_from_rewards(rewards_copy),
		"has_timed_reward": _has_timed_reward(rewards_copy),
		"i18n": i18n_copy,
		"title": localize(i18n_copy, "title"),
		"desc": localize(i18n_copy, "desc"),
		"prereq_quest_ids": (qdef["prereq_quest_ids"] as Array).duplicate(),
		"prereq_mode": String(qdef["prereq_mode"]),
		"ui_col": int(qdef["ui_col"]),
		"ui_row": int(qdef["ui_row"]),
		"icon_id": String(qdef["icon_id"]),
		"sort_order": int(qdef["sort_order"]),
		"expired_claimable": expired_claimable,
		"days_left_to_claim": days_left_to_claim,
		"is_pvp_only": is_pvp_only,
		"is_bot_only": is_bot_only,
	}


static func get_standalone_quests(category: String) -> Array[Dictionary]:
	_ensure_loaded()
	var now_ts := _now()
	var cur_rkey := current_reset_key(category)

	# 1) 7 günlük süresi dolmuş ödül alma penceresindeki tamamlanmış kayıtlar (en üstte)
	var expired_list: Array[Dictionary] = []
	for rec_v: Variant in _progress.values():
		if not (rec_v is Dictionary):
			continue
		var rec: Dictionary = rec_v
		if String(rec.get("status", "")) != "completed":
			continue
		var qid := String(rec.get("quest_id", ""))
		var rkey := String(rec.get("reset_key", ""))
		if not _quests.has(qid):
			continue
		var qdef: Dictionary = _quests[qid]
		if not String(qdef["tree_id"]).is_empty():
			continue
		if String(qdef["category"]) != category:
			continue
		var is_old_cycle := (rkey != cur_rkey)
		var is_inactive := not _is_def_live(qdef, now_ts)
		if not is_old_cycle and not is_inactive:
			continue
		var comp_at := int(rec.get("completed_at", 0))
		var age := maxi(0, now_ts - comp_at)
		if comp_at <= 0 or age > EXPIRED_CLAIM_WINDOW_SEC:
			continue
		expired_list.append(get_quest_view(qid, rkey))

	expired_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["days_left_to_claim"]) != int(b["days_left_to_claim"]):
			return int(a["days_left_to_claim"]) < int(b["days_left_to_claim"])
		if int(a["sort_order"]) != int(b["sort_order"]):
			return int(a["sort_order"]) < int(b["sort_order"])
		if String(a["id"]) != String(b["id"]):
			return String(a["id"]) < String(b["id"])
		return String(a["reset_key"]) < String(b["reset_key"])
	)

	# 2) Güncel döngüdeki aktif bağımsız görevler
	var out: Array[Dictionary] = []
	for item: Dictionary in expired_list:
		out.append(item)
	for qid: String in _quest_order:
		var qdef: Dictionary = _quests[qid]
		if not String(qdef["tree_id"]).is_empty():
			continue
		if String(qdef["category"]) != category:
			continue
		if not _is_def_live(qdef, now_ts):
			continue
		out.append(get_quest_view(qid, cur_rkey))
	return out


static func get_trees(category: String = "") -> Array[Dictionary]:
	_ensure_loaded()
	var now_ts := _now()
	var out: Array[Dictionary] = []
	for tid: String in _tree_order:
		var tdef: Dictionary = _trees[tid]
		if not category.is_empty() and String(tdef["category"]) != category:
			continue
		var nodes := get_tree_nodes(tid)
		var unclaimed := 0
		var done := 0
		for n: Dictionary in nodes:
			var st := String(n["status"])
			if st == "completed":
				unclaimed += 1
				done += 1
			elif st == "claimed":
				done += 1
		if not _is_def_live(tdef, now_ts) and unclaimed == 0:
			continue
		var i18n_copy: Dictionary = (tdef["i18n"] as Dictionary).duplicate(true)
		out.append({
			"id": tid,
			"category": String(tdef["category"]),
			"i18n": i18n_copy,
			"name": localize(i18n_copy, "name"),
			"desc": localize(i18n_copy, "desc"),
			"icon_id": String(tdef["icon_id"]),
			"sort_order": int(tdef["sort_order"]),
			"total_nodes": nodes.size(),
			"done_nodes": done,
			"unclaimed_nodes": unclaimed,
		})
	return out


static func get_tree_nodes(tree_id: String) -> Array[Dictionary]:
	_ensure_loaded()
	var now_ts := _now()
	var out: Array[Dictionary] = []
	for qid: String in _quest_order:
		var qdef: Dictionary = _quests[qid]
		if String(qdef["tree_id"]) != tree_id:
			continue
		var rkey := current_reset_key(String(qdef["category"]))
		var view := get_quest_view(qid, rkey)
		if not _is_def_live(qdef, now_ts) and not bool(view["expired_claimable"]):
			continue
		out.append(view)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["ui_col"]) != int(b["ui_col"]):
			return int(a["ui_col"]) < int(b["ui_col"])
		if int(a["ui_row"]) != int(b["ui_row"]):
			return int(a["ui_row"]) < int(b["ui_row"])
		if int(a["sort_order"]) != int(b["sort_order"]):
			return int(a["sort_order"]) < int(b["sort_order"])
		return String(a["id"]) < String(b["id"])
	)
	return out


static func _collect_claimable(category: String = "", tree_id: String = "") -> Array[Dictionary]:
	_ensure_loaded()
	var now_ts := _now()
	var out: Array[Dictionary] = []
	for rec_v: Variant in _progress.values():
		if not (rec_v is Dictionary):
			continue
		var rec: Dictionary = rec_v
		if String(rec.get("status", "")) != "completed":
			continue
		var qid := String(rec.get("quest_id", ""))
		var rkey := String(rec.get("reset_key", ""))
		if not _quests.has(qid):
			continue
		var qdef: Dictionary = _quests[qid]
		if not category.is_empty() and String(qdef["category"]) != category:
			continue
		if not tree_id.is_empty() and String(qdef["tree_id"]) != tree_id:
			continue
		var cur_rkey := current_reset_key(String(qdef["category"]))
		var is_expired := (rkey != cur_rkey) or (not _is_def_live(qdef, now_ts))
		if is_expired:
			var comp_at := int(rec.get("completed_at", 0))
			var age := maxi(0, now_ts - comp_at)
			if comp_at <= 0 or age > EXPIRED_CLAIM_WINDOW_SEC:
				continue
		out.append(get_quest_view(qid, rkey))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a["expired_claimable"]) != bool(b["expired_claimable"]):
			return bool(a["expired_claimable"])
		if String(a["category"]) != String(b["category"]):
			return String(a["category"]) < String(b["category"])
		if int(a["sort_order"]) != int(b["sort_order"]):
			return int(a["sort_order"]) < int(b["sort_order"])
		if String(a["id"]) != String(b["id"]):
			return String(a["id"]) < String(b["id"])
		return String(a["reset_key"]) < String(b["reset_key"])
	)
	return out


static func get_unclaimed_count(category: String = "", tree_id: String = "") -> int:
	return _collect_claimable(category, tree_id).size()


static func get_claim_all_eligible() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for q: Dictionary in _collect_claimable():
		if not bool(q["has_timed_reward"]):
			out.append(q)
	return out


static func get_timed_excluded_count() -> int:
	var n := 0
	for q: Dictionary in _collect_claimable():
		if bool(q["has_timed_reward"]):
			n += 1
	return n


# ─────────────────────────────────────────────
#  Ödül Alma (İdempotent)
# ─────────────────────────────────────────────

static func request_claim(quest_id: String, reset_key: String = "") -> bool:
	_ensure_loaded()
	if not _quests.has(quest_id):
		return false
	var qdef: Dictionary = _quests[quest_id]
	var cur_rkey := current_reset_key(String(qdef["category"]))
	var rkey := reset_key if not reset_key.is_empty() else cur_rkey
	if not _online:
		events().claim_finished.emit(quest_id, rkey, false, [], "offline")
		return false
	var pkey := _pkey(quest_id, rkey)
	var rec_v: Variant = _progress.get(pkey, null)
	if not (rec_v is Dictionary):
		return false
	var rec: Dictionary = rec_v
	if String(rec.get("status", "")) != "completed":
		return false
	var now_ts := _now()
	var is_expired := (rkey != cur_rkey) or (not _is_def_live(qdef, now_ts))
	if is_expired:
		var comp_at := int(rec.get("completed_at", 0))
		if comp_at <= 0 or maxi(0, now_ts - comp_at) > EXPIRED_CLAIM_WINDOW_SEC:
			return false
	rec["status"] = "claimed"
	rec["claimed_at"] = now_ts
	save()
	var rewards: Array = (qdef["rewards"] as Array).duplicate(true)
	var xp_reward := _xp_from_rewards(rewards)
	if xp_reward > 0:
		PROFILE.add_xp(xp_reward)
	BACKEND.claim_quest(quest_id, rkey)
	events().claim_finished.emit(quest_id, rkey, true, rewards, "")
	events().quests_changed.emit()
	return true


static func request_claim_all() -> Dictionary:
	_ensure_loaded()
	if not _online:
		events().claim_finished.emit("__all__", "", false, [], "offline")
		return {"claimed_count": 0, "total_xp": 0}
	var eligible := get_claim_all_eligible()
	if eligible.is_empty():
		return {"claimed_count": 0, "total_xp": 0}
	var now_ts := _now()
	var claimed_count := 0
	var total_xp := 0
	for q: Dictionary in eligible:
		var qid := String(q["id"])
		var rkey := String(q["reset_key"])
		var rec_v: Variant = _progress.get(_pkey(qid, rkey), null)
		if not (rec_v is Dictionary):
			continue
		var rec: Dictionary = rec_v
		if String(rec.get("status", "")) != "completed":
			continue
		rec["status"] = "claimed"
		rec["claimed_at"] = now_ts
		claimed_count += 1
		total_xp += int(q["xp_reward"])
	if claimed_count == 0:
		return {"claimed_count": 0, "total_xp": 0}
	save()
	if total_xp > 0:
		PROFILE.add_xp(total_xp)
	BACKEND.claim_all_quests()
	events().claim_finished.emit("__all__", "", true, [{"type": "xp", "amount": total_xp}], "")
	events().quests_changed.emit()
	return {"claimed_count": claimed_count, "total_xp": total_xp}


# ─────────────────────────────────────────────
#  Supabase LiveOps Senkronu (BackendClient çağırır)
# ─────────────────────────────────────────────

static func apply_remote_bundle(raw_trees: Variant, raw_defs: Variant, raw_progress: Variant) -> void:
	_ensure_loaded()
	if raw_trees is Array and not (raw_trees as Array).is_empty():
		_trees.clear()
		_tree_order.clear()
		var t_list: Array[Dictionary] = []
		for item: Variant in (raw_trees as Array):
			if item is Dictionary:
				var td := _normalize_tree(item as Dictionary)
				if not String(td["id"]).is_empty():
					t_list.append(td)
		t_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var sa := int(a["sort_order"])
			var sb := int(b["sort_order"])
			return sa < sb if sa != sb else String(a["id"]) < String(b["id"])
		)
		for td: Dictionary in t_list:
			var tid := String(td["id"])
			_trees[tid] = td
			_tree_order.append(tid)

	if raw_defs is Array and not (raw_defs as Array).is_empty():
		_quests.clear()
		_quest_order.clear()
		var q_list: Array[Dictionary] = []
		for item: Variant in (raw_defs as Array):
			if item is Dictionary:
				var qd := _normalize_quest(item as Dictionary)
				if not String(qd["id"]).is_empty():
					q_list.append(qd)
		q_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var sa := int(a["sort_order"])
			var sb := int(b["sort_order"])
			return sa < sb if sa != sb else String(a["id"]) < String(b["id"])
		)
		for qd: Dictionary in q_list:
			var qid := String(qd["id"])
			_quests[qid] = qd
			_quest_order.append(qid)

	if raw_progress is Array:
		_progress.clear()
		for item: Variant in (raw_progress as Array):
			if not (item is Dictionary):
				continue
			var d: Dictionary = item
			var qid := String(d.get("quest_id", ""))
			var rkey := String(d.get("reset_key", ""))
			if qid.is_empty() or rkey.is_empty():
				continue
			_progress[_pkey(qid, rkey)] = {
				"quest_id": qid,
				"reset_key": rkey,
				"current_value": maxi(0, int(d.get("current_value", 0))),
				"status": String(d.get("status", "active")),
				"completed_at": _parse_time_bound(d.get("completed_at", 0)),
				"claimed_at": _parse_time_bound(d.get("claimed_at", 0)),
			}

	save()
	events().quests_changed.emit()
