## PatchUpdater.gd (statik, Main.gd preload eder)
## Açılışta, yükleme perdesi açıkken GitHub Releases'teki manifesti (version.json) okur; yeni yama varsa indirir,
## boyut + SHA-256 doğrular, user://patches/'e koyar ve oyunu YENİDEN BAŞLATIR — yama bir sonraki açılışta
## autoload/PatchBoot.gd tarafından her şeyden önce yüklenir (aynı oturumda yüklemek autoload'ların preload'larını güncellemez).
## Hiçbir hata oyunu kilitlemez: internet yok / GitHub yanıt vermiyor / release yok → sessizce mevcut sürümle devam.
## Yama üretimi: tools/build_patch.ps1. Plan: docs/STEAM_MULTIPLAYER_VE_PATCHER_PLANI.md

extends RefCounted

const MANIFEST_URL := "https://github.com/dizzgame/test/releases/latest/download/version.json"
const MANIFEST_TIMEOUT := 4.0      # sn — internet yoksa açılışı en fazla bu kadar geciktirir
const DOWNLOAD_TIMEOUT := 600.0    # sn — yama indirmesi
const TMP_FILE := "user://patches/download.tmp"
const RESTART_DELAY := 1.2         # sn — "yeniden başlatılıyor" yazısı okunabilsin

## Son çalıştırmanın sonucu (test/teşhis için): skipped / offline / up_to_date / base_required / bad_manifest /
## download_failed / verify_failed / installed
static var last_result := ""


## Main.gd: `await PATCH_UPDATER.run(get_tree(), LOADING)`. Yama kurulduysa oyunu yeniden başlatır ve true döner
## (çağıran menüyü yüklemeye devam ETMEMELİ).
static func run(tree: SceneTree, loading: GDScript) -> bool:
	last_result = "skipped"
	var url := _manifest_url()
	if not _should_run(url):
		return false
	var boot := tree.root.get_node_or_null("PatchBoot")
	var cur_version: String = String(boot.get("version")) if boot else "0.0.0"
	var cur_base: String = String(boot.get("base_version")) if boot else "0.0.0"

	loading.set_subtitle(tree, tr_s("Güncelleme denetleniyor"))
	var http := HTTPRequest.new()
	http.timeout = MANIFEST_TIMEOUT
	http.use_threads = true
	# Kök kurulurken (Main._ready) doğrudan add_child hata verir → ertelenmiş ekle, bir kare bekle
	tree.root.add_child.call_deferred(http)
	while not http.is_inside_tree():  # process_frame ertelenmiş çağrılardan ÖNCE gelir
		await tree.process_frame
	var res: Array = await _request(http, url)
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS or int(res[1]) != 200:
		last_result = "offline"
		print("PatchUpdater: manifest alınamadı (sonuç %d, HTTP %d)" % [int(res[0]), int(res[1])])
		return _finish(http, tree, loading, false)
	var data: Variant = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	if not (data is Dictionary) or not _valid_manifest(data):
		last_result = "bad_manifest"
		return _finish(http, tree, loading, false)
	var m: Dictionary = data
	var m_version := String(m["version"])
	var m_base := String(m["base_version"])
	if m_base != cur_base:
		# Yama başka bir tam kuruluma göre üretilmiş. Daha yeni bir paket çıktıysa oyuncuya söyle.
		if _compare_versions(m_base, cur_base) > 0:
			last_result = "base_required"
			_menu_notice(tree, "Yeni tam sürüm gerekli — güncel oyun paketini geliştiriciden iste")
		else:
			last_result = "up_to_date"
		return _finish(http, tree, loading, false)
	if _compare_versions(m_version, cur_version) <= 0:
		last_result = "up_to_date"
		return _finish(http, tree, loading, false)

	# ── İndir ──
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://patches"))
	_remove(TMP_FILE)
	var size := int(m["size_bytes"])
	var title := tr_s("Güncelleme indiriliyor (v%s — %s)") % [m_version, _format_size(size)]
	loading.set_subtitle(tree, title)
	loading.set_progress(tree, 0.0)
	http.timeout = DOWNLOAD_TIMEOUT
	http.download_file = TMP_FILE
	var holder: Array = []
	http.request_completed.connect(func(r: int, c: int, h: PackedStringArray, b: PackedByteArray) -> void:
		holder.append([r, c, h, b]), CONNECT_ONE_SHOT)
	if http.request(String(m["patch_url"])) != OK:
		last_result = "download_failed"
		return _finish(http, tree, loading, false)
	while holder.is_empty():
		if size > 0:
			loading.set_progress(tree, clampf(float(http.get_downloaded_bytes()) / float(size), 0.0, 1.0))
		await tree.process_frame
	var dl: Array = holder[0]
	http.download_file = ""
	if int(dl[0]) != HTTPRequest.RESULT_SUCCESS or int(dl[1]) != 200:
		last_result = "download_failed"
		_remove(TMP_FILE)
		_menu_notice(tree, "Güncelleme indirilemedi — mevcut sürümle devam ediliyor")
		return _finish(http, tree, loading, false)

	# ── Doğrula ──
	var got_size := _file_size(TMP_FILE)
	var got_hash := FileAccess.get_sha256(TMP_FILE).to_lower()
	if got_size != size or got_hash != String(m["sha256"]).to_lower():
		last_result = "verify_failed"
		_remove(TMP_FILE)
		_menu_notice(tree, "Güncelleme dosyası bozuk indi — mevcut sürümle devam ediliyor")
		return _finish(http, tree, loading, false)

	# ── Kur: kalıcı ad + aktif kayıt. Eski yamaları PatchBoot bir sonraki açılışta siler
	# (şu an yüklü olan .pck Windows'ta kilitli, burada silinemez). ──
	var final_path := "user://patches/patch_%s.pck" % m_version.validate_filename()
	_remove(final_path)
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(TMP_FILE), ProjectSettings.globalize_path(final_path)) != OK:
		last_result = "download_failed"
		_remove(TMP_FILE)
		return _finish(http, tree, loading, false)
	var cfg := ConfigFile.new()
	cfg.set_value("patch", "version", m_version)
	cfg.set_value("patch", "base", m_base)
	cfg.set_value("patch", "file", final_path)
	cfg.set_value("patch", "sha256", got_hash)
	cfg.set_value("patch", "notes", String(m.get("notes", "")))
	if cfg.save("user://patches/active.cfg") != OK:
		last_result = "download_failed"
		return _finish(http, tree, loading, false)
	last_result = "installed"
	http.queue_free()
	loading.set_progress(tree, 1.0)
	loading.set_subtitle(tree, tr_s("Güncelleme kuruldu (v%s) — oyun yeniden başlatılıyor") % m_version)
	print("PatchUpdater: v%s kuruldu, yeniden başlatılıyor" % m_version)
	await tree.create_timer(RESTART_DELAY).timeout
	if not OS.get_cmdline_args().has("--patch-no-restart"):
		OS.set_restart_on_exit(true, OS.get_cmdline_args())
	tree.quit()
	return true


## Yama yalnız dışa aktarılmış oyunda çalışır. Headless'ta sadece test için açık manifest adresi verilirse.
static func _should_run(url: String) -> bool:
	if OS.has_feature("editor"):
		return false
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	if args.has("--no-patch") or args.has("--sysbench"):
		return false
	if DisplayServer.get_name() == "headless" and url == MANIFEST_URL:
		return false
	return true


static func _manifest_url() -> String:
	for a: String in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if a.begins_with("--patch-url="):
			return a.trim_prefix("--patch-url=")
	return MANIFEST_URL


static func _valid_manifest(m: Dictionary) -> bool:
	for k: String in ["version", "base_version", "patch_url", "sha256", "size_bytes"]:
		if not m.has(k):
			return false
	return String(m["sha256"]).length() == 64 and int(m["size_bytes"]) > 0 \
		and String(m["patch_url"]).begins_with("http")


static func _request(http: HTTPRequest, url: String) -> Array:
	if http.request(url) != OK:
		return [HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray()]
	return await http.request_completed


static func _finish(http: HTTPRequest, tree: SceneTree, loading: GDScript, ret: bool) -> bool:
	if is_instance_valid(http):
		http.cancel_request()
		http.queue_free()
	loading.set_subtitle(tree, tr_s("Sistem başlatılıyor"))
	loading.set_progress(tree, -1.0)
	if last_result != "skipped":
		print("PatchUpdater: ", last_result)
	return ret


## Ana menü açılınca gösterilecek tek seferlik mesaj (GameManager.menu_notice — MainMenu tr() ile gösterir)
static func _menu_notice(tree: SceneTree, text: String) -> void:
	var gm := tree.root.get_node_or_null("GameManager")
	if gm:
		gm.set("menu_notice", text)


static func _compare_versions(a: String, b: String) -> int:
	var pa := a.strip_edges().trim_prefix("v").split(".")
	var pb := b.strip_edges().trim_prefix("v").split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return 1 if x > y else -1
	return 0


static func tr_s(text: String) -> String:
	return TranslationServer.translate(text)


static func _format_size(bytes: int) -> String:
	if bytes >= 1048576:
		return "%.1f MB" % (bytes / 1048576.0)
	return "%d KB" % maxi(1, bytes / 1024)


static func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f else -1


static func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
