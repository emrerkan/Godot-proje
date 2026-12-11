## BackendClient.gd — Supabase REST / RPC / Edge Function istemcisi (statik sınıf, autoload YOK).
##
## Akış:
##   1. `sync_on_startup()` → `POST /functions/v1/auth-steam` (Steam varsa bilet, Godot editöründe dev_id)
##      → Supabase JWT alır → `POST /rest/v1/rpc/rpc_get_player_bundle` ile profil, yükseltme, güç,
##      istatistik ve güncel LiveOps görev/ağaçlarını çekip yerel önbelleği günceller.
##   2. Maç sonu (`report_match`), ödül alma (`claim_quest` / `claim_all_quests`) ve satın alma
##      (`buy_upgrade` / `buy_power`) çağrıları arka planda Supabase RPC'lerini çalıştırır.
##   3. İnternet yoksa veya `--offline` / `--sysbench` / headless test çalışıyorsa oyun yerel önbellekle
##      sorunsuz devam eder; editörde test hiçbir zaman kilitlenmez.
##
## DİKKAT: Döngüsel `preload` oluşmaması için PlayerProfile / MatchStats / QuestManager `load()` ile alınır.

extends RefCounted

const SUPABASE_URL := "https://qimqyeirrgxoalaodiht.supabase.co"
const PUBLISHABLE_KEY := "sb_publishable_WJT379q5zjuWY-icapMwyw_7FfmOnGK"
const DEV_ACCOUNT_PATH := "user://dev_account.cfg"
const REQUEST_TIMEOUT_SEC := 10.0


class Events extends RefCounted:
	signal synced(ok: bool)
	signal auth_changed(logged_in: bool, steam_id: String, mode: String)


static var _events: Events = null
static var _access_token: String = ""
static var _refresh_token: String = ""
static var _expires_at: int = 0
static var _steam_id: String = ""
static var _auth_mode: String = ""
static var _syncing: bool = false
static var _logged_in: bool = false
static var _online: bool = true
static var _last_display_name: String = "Operator"


static func events() -> Events:
	if _events == null:
		_events = Events.new()
	return _events


static func is_logged_in() -> bool:
	return _logged_in and not _access_token.is_empty()


static func is_online() -> bool:
	return _online


static func get_steam_id() -> String:
	return _steam_id


static func get_auth_mode() -> String:
	return _auth_mode


static func is_disabled() -> bool:
	if DisplayServer.get_name() == "headless":
		return not OS.get_cmdline_user_args().has("--enable-backend")
	for arg: String in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg == "--offline" or arg == "--sysbench":
			return true
	return false


static func _get_or_create_dev_id() -> String:
	for arg: String in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--dev-id="):
			var custom := arg.substr(9).strip_edges()
			if custom.begins_with("dev_") and custom.length() >= 8:
				return custom

	var cfg := ConfigFile.new()
	if cfg.load(DEV_ACCOUNT_PATH) == OK:
		var saved := String(cfg.get_value("dev", "id", "")).strip_edges()
		if saved.begins_with("dev_") and saved.length() >= 8:
			return saved

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var bytes := PackedByteArray()
	bytes.resize(6)
	for i in 6:
		bytes[i] = rng.randi_range(0, 255)
	var new_id := "dev_%s" % bytes.hex_encode()
	cfg.set_value("dev", "id", new_id)
	cfg.save(DEV_ACCOUNT_PATH)
	return new_id


static func _get_host_node() -> Node:
	var loop := Engine.get_main_loop()
	if not (loop is SceneTree):
		return null
	var root := (loop as SceneTree).root
	if root == null:
		return null
	var host := root.get_node_or_null("_TdBackendHost")
	if host == null:
		host = Node.new()
		host.name = "_TdBackendHost"
		root.call_deferred("add_child", host)
	return host


static func _post_json(url: String, body: Dictionary, use_bearer: bool) -> Dictionary:
	var loop := Engine.get_main_loop()
	if not (loop is SceneTree):
		return {"ok": false, "status": 0, "error": "no_tree"}
	var tree := loop as SceneTree
	var host := _get_host_node()
	if host == null:
		return {"ok": false, "status": 0, "error": "no_host"}
	if not host.is_inside_tree():
		await tree.process_frame
		if not is_instance_valid(host) or not host.is_inside_tree():
			return {"ok": false, "status": 0, "error": "host_not_ready"}

	var http := HTTPRequest.new()
	http.timeout = REQUEST_TIMEOUT_SEC
	host.add_child(http)

	var headers := PackedStringArray([
		"Content-Type: application/json",
		"apikey: %s" % PUBLISHABLE_KEY,
	])
	if use_bearer and not _access_token.is_empty():
		headers.append("Authorization: Bearer %s" % _access_token)

	var payload_str := JSON.stringify(body)
	var err := http.request(url, headers, HTTPClient.METHOD_POST, payload_str)
	if err != OK:
		http.queue_free()
		return {"ok": false, "status": 0, "error": "request_failed_%d" % err}

	var result: Array = await http.request_completed
	http.queue_free()

	var req_result: int = int(result[0])
	var code: int = int(result[1])
	var raw_bytes: PackedByteArray = result[3]
	var text := raw_bytes.get_string_from_utf8()

	if req_result != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "status": code, "error": "transport_%d" % req_result}

	var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else {}
	if code < 200 or code >= 300:
		return {"ok": false, "status": code, "error": "http_%d" % code, "data": parsed}

	return {"ok": true, "status": code, "data": parsed}


static func _set_online_state(v: bool) -> void:
	_online = v
	var qm: Script = load("res://scenes/profile/QuestManager.gd")
	if qm != null and qm.has_method("set_online_state"):
		qm.call("set_online_state", v)


static func _ensure_authenticated(display_name: String = "") -> bool:
	if is_disabled():
		return false
	if not display_name.is_empty():
		_last_display_name = display_name
	var now_sec := int(Time.get_unix_time_from_system())
	if _logged_in and not _access_token.is_empty() and (_expires_at == 0 or now_sec < _expires_at - 60):
		return true

	# TODO (Steam çıkışı): GodotSteam entegre edildiğinde `steam_ticket` buradan doldurulacak.
	var auth_body: Dictionary = {
		"dev_id": _get_or_create_dev_id(),
		"display_name": _last_display_name,
	}

	var resp: Dictionary = await _post_json("%s/functions/v1/auth-steam" % SUPABASE_URL, auth_body, false)
	if not bool(resp.get("ok", false)) or not (resp.get("data", null) is Dictionary):
		_logged_in = false
		_set_online_state(false)
		return false

	var data: Dictionary = resp["data"]
	var token := String(data.get("access_token", ""))
	if token.is_empty():
		_logged_in = false
		_set_online_state(false)
		return false

	_access_token = token
	_refresh_token = String(data.get("refresh_token", ""))
	_expires_at = int(data.get("expires_at", 0))
	_steam_id = String(data.get("steam_id", ""))
	_auth_mode = String(data.get("mode", "dev"))
	_logged_in = true
	_set_online_state(true)
	events().auth_changed.emit(true, _steam_id, _auth_mode)
	return true


static func _call_rpc(fn_name: String, params: Dictionary = {}) -> Dictionary:
	if is_disabled():
		return {"ok": false, "error": "disabled"}
	if not await _ensure_authenticated():
		return {"ok": false, "error": "offline"}
	var resp: Dictionary = await _post_json("%s/rest/v1/rpc/%s" % [SUPABASE_URL, fn_name], params, true)
	if not bool(resp.get("ok", false)):
		if int(resp.get("status", 0)) == 401:
			# Token süresi dolmuş olabilir — bir kez yeniden giriş dene
			_access_token = ""
			_logged_in = false
			if await _ensure_authenticated():
				resp = await _post_json("%s/rest/v1/rpc/%s" % [SUPABASE_URL, fn_name], params, true)
		if not bool(resp.get("ok", false)) and int(resp.get("status", 0)) == 0:
			_set_online_state(false)
	else:
		_set_online_state(true)
	return resp


## Oyun açılışında veya ana menüye dönüşte çağrılır: Steam/Dev girişi + tam profil/görev senkronu.
static func sync_on_startup(display_name: String = "") -> void:
	if is_disabled() or _syncing:
		return
	var clean_name := display_name.strip_edges()
	if not clean_name.is_empty():
		_last_display_name = clean_name
	_syncing = true
	var resp: Dictionary = await _call_rpc("rpc_get_player_bundle", {"p_display_name": _last_display_name})
	_syncing = false
	if not bool(resp.get("ok", false)) or not (resp.get("data", null) is Dictionary):
		events().synced.emit(false)
		return

	var bundle: Dictionary = resp["data"]
	var prof_script: Script = load("res://scenes/profile/PlayerProfile.gd")
	if prof_script != null and prof_script.has_method("apply_remote_bundle"):
		prof_script.call(
			"apply_remote_bundle",
			bundle.get("profile", {}),
			bundle.get("upgrades", []),
			bundle.get("powers", []),
		)

	var stats_script: Script = load("res://scenes/profile/MatchStats.gd")
	if stats_script != null and stats_script.has_method("apply_remote_bundle"):
		stats_script.call(
			"apply_remote_bundle",
			bundle.get("stats_by_char", []),
			bundle.get("recent_matches", []),
		)

	var qm_script: Script = load("res://scenes/profile/QuestManager.gd")
	if qm_script != null and qm_script.has_method("apply_remote_bundle"):
		qm_script.call(
			"apply_remote_bundle",
			bundle.get("quest_trees", []),
			bundle.get("quest_definitions", []),
			bundle.get("quest_progress", []),
		)

	events().synced.emit(true)


static func reconnect() -> void:
	sync_on_startup(_last_display_name)


static func report_match(payload: Dictionary) -> void:
	if is_disabled():
		return
	var resp: Dictionary = await _call_rpc("rpc_report_match", {"p_payload": payload})
	if not bool(resp.get("ok", false)) or not (resp.get("data", null) is Dictionary):
		return
	var data: Dictionary = resp["data"]
	if bool(data.get("duplicate", false)):
		return
	if data.has("new_xp"):
		var prof_script: Script = load("res://scenes/profile/PlayerProfile.gd")
		if prof_script != null and prof_script.has_method("sync_xp_from_server"):
			prof_script.call("sync_xp_from_server", int(data["new_xp"]), int(data.get("xp_gained", 0)))


static func claim_quest(quest_id: String, reset_key: String) -> void:
	if is_disabled():
		return
	var resp: Dictionary = await _call_rpc("rpc_claim_quest", {
		"p_quest_id": quest_id,
		"p_reset_key": reset_key,
	})
	if bool(resp.get("ok", false)) and resp.get("data", null) is Dictionary:
		var data: Dictionary = resp["data"]
		if bool(data.get("claimed", false)) and data.has("new_xp"):
			var prof_script: Script = load("res://scenes/profile/PlayerProfile.gd")
			if prof_script != null and prof_script.has_method("sync_xp_from_server"):
				prof_script.call("sync_xp_from_server", int(data["new_xp"]), 0)


static func claim_all_quests() -> void:
	if is_disabled():
		return
	var resp: Dictionary = await _call_rpc("rpc_claim_all_quests", {})
	if bool(resp.get("ok", false)) and resp.get("data", null) is Dictionary:
		var data: Dictionary = resp["data"]
		if data.has("new_xp"):
			var prof_script: Script = load("res://scenes/profile/PlayerProfile.gd")
			if prof_script != null and prof_script.has_method("sync_xp_from_server"):
				prof_script.call("sync_xp_from_server", int(data["new_xp"]), 0)


static func buy_upgrade(character_id: String, stat_key: String) -> void:
	if is_disabled():
		return
	var resp: Dictionary = await _call_rpc("rpc_buy_upgrade", {
		"p_character_id": character_id,
		"p_stat_key": stat_key,
	})
	if bool(resp.get("ok", false)) and resp.get("data", null) is Dictionary:
		var data: Dictionary = resp["data"]
		if bool(data.get("ok", false)) and data.has("new_xp"):
			var prof_script: Script = load("res://scenes/profile/PlayerProfile.gd")
			if prof_script != null and prof_script.has_method("sync_xp_from_server"):
				prof_script.call("sync_xp_from_server", int(data["new_xp"]), 0)


static func buy_power(tree_id: String, node_id: String) -> void:
	if is_disabled():
		return
	var resp: Dictionary = await _call_rpc("rpc_buy_power", {
		"p_tree_id": tree_id,
		"p_node_id": node_id,
	})
	if bool(resp.get("ok", false)) and resp.get("data", null) is Dictionary:
		var data: Dictionary = resp["data"]
		if bool(data.get("ok", false)) and data.has("new_xp"):
			var prof_script: Script = load("res://scenes/profile/PlayerProfile.gd")
			if prof_script != null and prof_script.has_method("sync_xp_from_server"):
				prof_script.call("sync_xp_from_server", int(data["new_xp"]), 0)
