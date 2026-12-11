extends SceneTree
## Görev sistemi kapsamlı headless otomatik testi (Aşama 1).
## Çalıştır: Godot.exe --headless --path . --script tools/test_quests.gd
## Kullanıcının gerçek `user://quests.cfg` ve `user://profile.cfg` dosyalarına DOKUNMAZ:
## - Görevler `user://test_quests_auto.cfg` üzerinde izole edilir ve bitişte silinir.
## - `user://profile.cfg` ham baytları test öncesi yedeklenip bitişte birebir geri yüklenir.

const TEST_QUEST_SAVE := "user://test_quests_auto.cfg"

const QUEST_SCRIPTS: Array[String] = [
	"res://scenes/profile/QuestManager.gd",
	"res://scenes/profile/MatchEventCollector.gd",
	"res://scenes/ui/IconSet.gd",
	"res://scenes/ui/QuestRewardBadges.gd",
	"res://scenes/ui/QuestTreeCanvas.gd",
	"res://scenes/ui/QuestPage.gd",
	"res://scenes/ui/UpgradePage.gd",
	"res://scenes/ui/MenuCards3D.gd",
	"res://scenes/ui/MainMenu.gd",
	"res://scenes/ui/MatchEndOverlay.gd",
	"res://scenes/ui/HUD.gd",
]


class ErrLog extends Logger:
	var mutex := Mutex.new()
	var errors: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		var kind := "SCRIPT ERROR" if error_type == ERROR_TYPE_SCRIPT else "ERROR"
		var msg := rationale if not rationale.is_empty() else code
		mutex.lock()
		errors.append("%s: %s (%s:%d %s)" % [kind, msg, file, line, function])
		mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass

	func get_errors() -> Array[String]:
		mutex.lock()
		var out := errors.duplicate()
		mutex.unlock()
		return out


var _log := ErrLog.new()
var _fails: Array[String] = []
var _passed := 0

var _had_profile_cfg := false
var _profile_cfg_bytes := PackedByteArray()


func _initialize() -> void:
	OS.add_logger(_log)
	_run_all.call_deferred()


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_passed += 1
		return true
	_fails.append(msg)
	printerr("FAIL: %s" % msg)
	return false


func _backup_profile() -> void:
	var profile_script := load("res://scenes/profile/PlayerProfile.gd")
	var save_path := String(profile_script.SAVE_PATH)
	_had_profile_cfg = FileAccess.file_exists(save_path)
	if _had_profile_cfg:
		_profile_cfg_bytes = FileAccess.get_file_as_bytes(save_path)


func _restore_profile() -> void:
	var profile_script := load("res://scenes/profile/PlayerProfile.gd")
	var save_path := String(profile_script.SAVE_PATH)
	if _had_profile_cfg:
		var f := FileAccess.open(save_path, FileAccess.WRITE)
		if f != null:
			f.store_buffer(_profile_cfg_bytes)
			f.close()
	else:
		if FileAccess.file_exists(save_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	profile_script.xp = 0
	profile_script.total_xp = 0
	profile_script.upgrades = {}
	profile_script.powers = {}
	profile_script._loaded = false
	if _had_profile_cfg:
		profile_script.load_profile()


func _reset_test_quests(qm: Script) -> void:
	var abs_path := ProjectSettings.globalize_path(TEST_QUEST_SAVE)
	if FileAccess.file_exists(TEST_QUEST_SAVE):
		DirAccess.remove_absolute(abs_path)
	qm._set_save_path_for_tests(TEST_QUEST_SAVE)
	qm._set_now_for_tests(-1)
	qm.set_online_for_tests(true)
	qm.load_quests()


func _cleanup_test_quests(qm: Script) -> void:
	var abs_path := ProjectSettings.globalize_path(TEST_QUEST_SAVE)
	if FileAccess.file_exists(TEST_QUEST_SAVE):
		DirAccess.remove_absolute(abs_path)
	qm._set_save_path_for_tests(qm.DEFAULT_SAVE_PATH)
	qm._set_now_for_tests(-1)
	qm.set_online_for_tests(true)


func _run_all() -> void:
	# Headless test hizli kapandiginda Sfx WorkerThreadPool yuklemesi yarida kesilip cikista cokmesin
	var sfx := load("res://scenes/audio/Sfx.gd")
	sfx._setup_done = true
	var ui_theme := load("res://scenes/ui/UITheme.gd")
	ui_theme.apply(self)

	_backup_profile()

	var qm: Script = load("res://scenes/profile/QuestManager.gd")
	var collector: Script = load("res://scenes/profile/MatchEventCollector.gd")
	var profile: Script = load("res://scenes/profile/PlayerProfile.gd")
	var lang: Script = load("res://scenes/settings/Lang.gd")

	_test_compile_and_instantiate()
	_test_bot_pvp_isolation(qm, collector)
	_test_pvp_events(qm, collector)
	_test_dag_locked_all_any(qm, collector)
	_test_abandon_match(qm, collector)
	_test_idempotent_claim_and_timed_boost(qm, profile)
	_test_live_lang_switch(qm, lang)
	await _test_ui_instantiation_and_signals(qm)

	_cleanup_test_quests(qm)
	_restore_profile()
	lang.apply("tr")

	var errs := _log.get_errors()
	_check(errs.is_empty(), "Motor/script hatalari olustu (%d): %s" % [errs.size(), "; ".join(errs.slice(0, 10))])
	OS.remove_logger(_log)

	if _fails.is_empty():
		print("QUEST_TEST: PASS | checks=%d | errors=0" % _passed)
		quit(0)
	else:
		print("QUEST_TEST: FAIL | passed=%d failed=%d | %s" % [_passed, _fails.size(), "; ".join(_fails)])
		quit(1)


func _test_compile_and_instantiate() -> void:
	print("[1/8] Derleme ve yukleme kontrolu...")
	for path: String in QUEST_SCRIPTS:
		var res := load(path)
		if _check(res != null, "Betik yuklenemedi: %s" % path):
			var gd := res as GDScript
			_check(gd != null and gd.can_instantiate(), "Betik orneklenemiyor: %s" % path)


func _test_bot_pvp_isolation(qm: Script, collector: Script) -> void:
	print("[2/8] Kabul Kriteri 1: Bot / PvP izolasyonu...")
	_reset_test_quests(qm)
	collector.begin_match({
		"has_bots": true,
		"human_count": 1,
		"bot_difficulty": "easy",
		"map": "Labirent",
		"mode": "cards",
		"character": "Tank",
	})
	for i in 3:
		collector.record_event("kill", {"weapon": "knife"})
	collector.record_event("match_complete", {"result": "win"})
	var deltas: Array = collector.flush_to_quests()
	_check(not deltas.is_empty(), "Bot macinda bot_easy deltasi beklenirdi")

	var knife_q: Dictionary = qm.get_quest_view("daily_knife_3")
	var combat_q: Dictionary = qm.get_quest_view("combat_root")
	var bot_q: Dictionary = qm.get_quest_view("bot_easy")
	_check(int(knife_q.get("current_value", -1)) == 0, "Bot macinda daily_knife_3 0 olmali")
	_check(int(combat_q.get("current_value", -1)) == 0, "Bot macinda combat_root 0 olmali")
	_check(int(bot_q.get("current_value", -1)) == 1, "Bot macinda bot_easy 1 olmali")


func _test_pvp_events(qm: Script, collector: Script) -> void:
	print("[3/8] Kabul Kriteri 2: PvP olaylari...")
	_reset_test_quests(qm)
	collector.begin_match({
		"has_bots": false,
		"human_count": 4,
		"map": "Labirent",
		"mode": "cards",
		"character": "Tank",
	})
	for i in 3:
		collector.record_event("kill", {"weapon": "knife"})
	for i in 2:
		collector.record_event("card_pickup", {})
	collector.record_event("card_extract_win", {"was_carrier": true, "card_count": 2})
	collector.record_event("match_mvp", {})
	var deltas: Array = collector.flush_to_quests()
	_check(deltas.size() >= 4, "PvP olaylarindan en az 4 delta beklenirdi (%d)" % deltas.size())

	var knife_q: Dictionary = qm.get_quest_view("daily_knife_3")
	var card_q: Dictionary = qm.get_quest_view("daily_card_pickup_2")
	var ex_q: Dictionary = qm.get_quest_view("weekly_extract_3")
	var mvp_q: Dictionary = qm.get_quest_view("weekly_mvp_2")
	_check(int(knife_q.get("current_value", -1)) == 3 and String(knife_q.get("status", "")) == "completed",
		"daily_knife_3 completed (3/3) olmali")
	_check(int(card_q.get("current_value", -1)) == 2 and String(card_q.get("status", "")) == "completed",
		"daily_card_pickup_2 completed (2/2) olmali")
	_check(int(ex_q.get("current_value", -1)) == 1, "weekly_extract_3 1 olmali")
	_check(int(mvp_q.get("current_value", -1)) == 1, "weekly_mvp_2 1 olmali")


func _test_dag_locked_all_any(qm: Script, collector: Script) -> void:
	print("[4/8] Kabul Kriteri 3: DAG locked + all/any kapilari...")
	_reset_test_quests(qm)

	_check(String(qm.get_quest_view("combat_a1").get("status", "")) == "locked", "Baslangicta combat_a1 locked olmali")
	_check(String(qm.get_quest_view("combat_final_mvp").get("status", "")) == "locked", "Baslangicta combat_final_mvp locked olmali")
	_check(String(qm.get_quest_view("ex_final").get("status", "")) == "locked", "Baslangicta ex_final locked olmali")

	# Tek macta 25 bicak oldurmesi: locked olan combat_a1 ayni macta ilerlememeli!
	collector.begin_match({
		"has_bots": false,
		"human_count": 4,
		"map": "Labirent",
		"mode": "cards",
		"character": "Tank",
	})
	for i in 25:
		collector.record_event("kill", {"weapon": "knife"})
	collector.flush_to_quests()

	_check(String(qm.get_quest_view("combat_root").get("status", "")) == "completed",
		"combat_root 25 oldurmeyle completed olmali")
	var a1_view: Dictionary = qm.get_quest_view("combat_a1")
	var b1_view: Dictionary = qm.get_quest_view("combat_b1")
	_check(String(a1_view.get("status", "")) == "active" and int(a1_view.get("current_value", -1)) == 0,
		"combat_root completed olunca odul alinmadan combat_a1 active (0) acilmali")
	_check(String(b1_view.get("status", "")) == "active" and int(b1_view.get("current_value", -1)) == 0,
		"combat_root completed olunca odul alinmadan combat_b1 active (0) acilmali")

	# extract_ops: `any` kapisi
	qm.debug_set_progress("ex_root", 5)
	_check(String(qm.get_quest_view("ex_final").get("status", "")) == "locked",
		"ex_a1/ex_b1 bitmeden ex_final locked kalmali")
	qm.debug_set_progress("ex_a1", 5)
	_check(String(qm.get_quest_view("ex_final").get("status", "")) == "active",
		"any kapili ex_final yalniz ex_a1 tamamlaninca hemen acilmali")

	# combat_ops: `all` kapisi
	qm.debug_set_progress("combat_a1", 15)
	qm.debug_set_progress("combat_a2", 50)
	qm.debug_set_progress("combat_b1", 50)
	_check(String(qm.get_quest_view("combat_final_mvp").get("status", "")) == "locked",
		"all kapili combat_final_mvp yalniz combat_a2 tamamlaninca locked kalmali")
	qm.debug_set_progress("combat_b2", 100)
	_check(String(qm.get_quest_view("combat_final_mvp").get("status", "")) == "active",
		"combat_b2 de tamamlaninca combat_final_mvp acilmali")


func _test_abandon_match(qm: Script, collector: Script) -> void:
	print("[5/8] Kabul Kriteri 4: Erken cikis (abandoned)...")
	_reset_test_quests(qm)
	collector.begin_match({
		"has_bots": false,
		"human_count": 4,
		"map": "Labirent",
		"mode": "cards",
		"character": "Tank",
	})
	for i in 5:
		collector.record_event("kill", {"weapon": "knife"})
	collector.record_event("card_pickup", {})
	collector.abandon()
	var deltas: Array = collector.flush_to_quests()
	_check(deltas.is_empty(), "abandon() sonrasi flush_to_quests() bos donmeli")
	_check(int(qm.get_quest_view("daily_knife_3").get("current_value", -1)) == 0,
		"abandon() sonrasi daily_knife_3 0 kalmali")
	_check(int(qm.get_quest_view("combat_root").get("current_value", -1)) == 0,
		"abandon() sonrasi combat_root 0 kalmali")


func _test_idempotent_claim_and_timed_boost(qm: Script, profile: Script) -> void:
	print("[6/8] Kabul Kriteri 5: Idempotent ODULU AL ve TUMUNU AL korumasi...")
	_reset_test_quests(qm)
	profile.load_profile()
	var xp_before: int = profile.get_xp()
	var total_before: int = profile.get_total_xp()

	qm.debug_set_progress("daily_knife_3", 3) # +450 XP
	var ok1: bool = qm.request_claim("daily_knife_3")
	_check(ok1, "1. request_claim('daily_knife_3') true donmeli")
	_check(profile.get_xp() == xp_before + 450, "1. claim sonrasi XP +450 olmali")
	_check(profile.get_total_xp() == total_before + 450, "1. claim sonrasi total_xp +450 olmali")

	var ok2: bool = qm.request_claim("daily_knife_3")
	_check(not ok2, "2. request_claim('daily_knife_3') false donmeli (idempotent)")
	_check(profile.get_xp() == xp_before + 450, "2. claim cift XP eklememeli")

	# Sureli boost korumasi
	qm.debug_set_progress("event_night_ops_10", 10)  # +1000 XP + timed xp_boost
	qm.debug_set_progress("daily_card_pickup_2", 2)  # +350 XP (sureli degil)
	var eligible: Array = qm.get_claim_all_eligible()
	var elig_ids: Array[String] = []
	for q: Dictionary in eligible:
		elig_ids.append(String(q.get("id", "")))
	_check(elig_ids.has("daily_card_pickup_2"), "daily_card_pickup_2 claim_all listesinde olmali")
	_check(not elig_ids.has("event_night_ops_10"), "event_night_ops_10 claim_all disinda tutulmali")
	_check(qm.get_timed_excluded_count() == 1, "get_timed_excluded_count() == 1 olmali")

	var res: Dictionary = qm.request_claim_all()
	_check(int(res.get("claimed_count", -1)) == 1, "request_claim_all yalniz 1 gorev almali")
	_check(int(res.get("total_xp", -1)) == 350, "request_claim_all total_xp 350 olmali")
	_check(String(qm.get_quest_view("event_night_ops_10").get("status", "")) == "completed",
		"event_night_ops_10 TUMUNU AL sonrasi completed kalmali")


func _test_live_lang_switch(qm: Script, lang: Script) -> void:
	print("[7/8] Kabul Kriteri 6: Canli TR <-> EN dil degisimi...")
	_reset_test_quests(qm)
	lang.apply("tr")
	var q_tr: Dictionary = qm.get_quest_view("daily_knife_3")
	_check(String(q_tr.get("title", "")) == "Keskin Hamle",
		"TR baslik 'Keskin Hamle' olmali: %s" % String(q_tr.get("title", "")))
	_check(tr("ÖDÜLÜ AL") == "ÖDÜLÜ AL", "TR tr('ÖDÜLÜ AL') == 'ÖDÜLÜ AL' olmali")
	_check(tr("ÖDÜL ALINDI") == "ÖDÜL ALINDI", "TR tr('ÖDÜL ALINDI') == 'ÖDÜL ALINDI' olmali")

	lang.apply("en")
	var q_en: Dictionary = qm.get_quest_view("daily_knife_3")
	_check(String(q_en.get("title", "")) == "Sharp Strike",
		"EN baslik 'Sharp Strike' olmali: %s" % String(q_en.get("title", "")))
	_check(tr("ÖDÜLÜ AL") == "CLAIM REWARD",
		"EN tr('ÖDÜLÜ AL') == 'CLAIM REWARD' olmali: %s" % tr("ÖDÜLÜ AL"))
	_check(tr("ÖDÜL ALINDI") == "CLAIMED",
		"EN tr('ÖDÜL ALINDI') == 'CLAIMED' olmali: %s" % tr("ÖDÜL ALINDI"))
	_check(tr("ALINDI") == "TAKEN",
		"CharacterSelect tr('ALINDI') == 'TAKEN' korunmali: %s" % tr("ALINDI"))


func _test_ui_instantiation_and_signals(qm: Script) -> void:
	print("[8/8] UI sahne ornekleme, yukseklik ve sinyal sizintisi kontrolu...")
	_reset_test_quests(qm)
	qm.debug_set_progress("daily_knife_3", 3)
	qm.debug_set_progress("daily_card_pickup_2", 1)

	var ev: Object = qm.events()
	var base_qc: int = ev.get_signal_connection_list("quests_changed").size()
	var base_cf: int = ev.get_signal_connection_list("claim_finished").size()

	var upgrade_s: GDScript = load("res://scenes/ui/UpgradePage.gd")
	var quest_page_s: GDScript = load("res://scenes/ui/QuestPage.gd")
	var canvas_s: GDScript = load("res://scenes/ui/QuestTreeCanvas.gd")
	var end_s: GDScript = load("res://scenes/ui/MatchEndOverlay.gd")
	var cards_s: GDScript = load("res://scenes/ui/MenuCards3D.gd")

	var upgrade_page: Control = upgrade_s.new()
	var quest_page: Control = quest_page_s.new()
	var canvas: Control = canvas_s.new()
	var end_overlay: Control = end_s.new()
	var menu_cards: Control = cards_s.new()

	var root_win: Window = get_root()
	root_win.add_child(upgrade_page)
	root_win.add_child(quest_page)
	root_win.add_child(canvas)
	root_win.add_child(end_overlay)
	root_win.add_child(menu_cards)

	await process_frame
	await process_frame

	upgrade_page.call("refresh")
	upgrade_page.call("open_quests_tab", true)
	var up_min_h: float = upgrade_page.get_combined_minimum_size().y
	_check(up_min_h > 0.0 and up_min_h <= 1080.0,
		"UpgradePage minimum yukseklik 1080p icine sigmali (%.1f)" % up_min_h)

	quest_page.call("refresh", true)
	canvas.call("set_tree_data", qm.get_tree_nodes("combat_ops"), "combat_root")
	canvas.call("refresh_tree_data", qm.get_tree_nodes("combat_ops"), "combat_root")

	var sample_deltas: Array = [
		{
			"quest_id": "daily_knife_3",
			"title_i18n": {"tr": "Keskin Hamle", "en": "Sharp Strike"},
			"category": "daily",
			"tree_id": "",
			"tree_name_i18n": {},
			"icon_id": "knife",
			"prev_value": 1,
			"new_value": 3,
			"target_value": 3,
			"delta": 2,
			"status_after": "completed",
			"newly_completed": true,
			"newly_unlocked": false,
		},
	]
	end_overlay.call("present", 0, true, Color(0.25, 0.55, 1.0), "card",
		{"kills": 5, "deaths": 1}, 250, [{"reason": "Zafer", "amount": 250, "count": 1}],
		1000, 1000, 10.0, true, [], 0, sample_deltas)

	menu_cards.call("set_profile_badge", 3)
	menu_cards.call("set_cards_active", false)

	await process_frame

	upgrade_page.queue_free()
	quest_page.queue_free()
	canvas.queue_free()
	end_overlay.queue_free()
	menu_cards.queue_free()

	await process_frame
	await process_frame

	var after_qc: int = ev.get_signal_connection_list("quests_changed").size()
	var after_cf: int = ev.get_signal_connection_list("claim_finished").size()
	_check(after_qc == base_qc, "quests_changed sinyal sizintisi (%d -> %d)" % [base_qc, after_qc])
	_check(after_cf == base_cf, "claim_finished sinyal sizintisi (%d -> %d)" % [base_cf, after_cf])
