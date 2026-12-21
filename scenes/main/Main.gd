## Main.gd
## Giriş noktası – yükleme ekranını açar, ana menüyü iş parçacığında yükler (açılışta birkaç saniyelik donma vardı),
## sonra geçer. Menünün ilk kareleri (3D arka plan, gölgelendirici derleme) da perdenin arkasında geçer.

extends Node

const LOADING := preload("res://scenes/ui/LoadingScreen.gd")
const WELCOME_BACK := preload("res://scenes/ui/WelcomeBack.gd")
const MENU_PATH := "res://scenes/ui/MainMenu.tscn"
const MENU_SETTLE_FRAMES := 8
const BENCHMARK := preload("res://scenes/benchmark/Benchmark.gd")
const PATCH_UPDATER := preload("res://scenes/updater/PatchUpdater.gd")


func _ready() -> void:
	UITheme.apply(get_tree())
	# Sistem testi: `--sysbench` → menü yerine otomatik botlu ölçüm maçı (scenes/benchmark/Benchmark.gd)
	if BENCHMARK.requested():
		var bench: Node = BENCHMARK.new()
		bench.name = "Benchmark"
		get_tree().root.add_child.call_deferred(bench)
		return
	LOADING.open(get_tree(), "YÜKLENİYOR", "Sistem başlatılıyor")
	_load_menu()


func _load_menu() -> void:
	var tree := get_tree()
	# Perde çizilsin
	await tree.process_frame
	await tree.process_frame
	# GitHub'da yeni yama varsa indirip oyunu yeniden başlatır (editörde/headless'ta atlanır)
	if await PATCH_UPDATER.run(tree, LOADING):
		return
	var packed: PackedScene = null
	var want_wb: bool = WELCOME_BACK.should_show() and ResourceLoader.exists(WELCOME_BACK.MODEL_PATH)
	var menu_req := ResourceLoader.load_threaded_request(MENU_PATH, "", true) == OK
	var wb_req := want_wb and ResourceLoader.load_threaded_request(WELCOME_BACK.MODEL_PATH) == OK
	if menu_req or wb_req:
		var p_menu := []
		var p_wb := []
		while true:
			var m_st := ResourceLoader.load_threaded_get_status(MENU_PATH, p_menu) if menu_req else ResourceLoader.THREAD_LOAD_LOADED
			var w_st := ResourceLoader.load_threaded_get_status(WELCOME_BACK.MODEL_PATH, p_wb) if wb_req else ResourceLoader.THREAD_LOAD_LOADED
			var m_prog := 1.0 if m_st != ResourceLoader.THREAD_LOAD_IN_PROGRESS else (float(p_menu[0]) if not p_menu.is_empty() else 0.0)
			var w_prog := 1.0 if w_st != ResourceLoader.THREAD_LOAD_IN_PROGRESS else (float(p_wb[0]) if not p_wb.is_empty() else 0.0)
			LOADING.set_progress(tree, (m_prog * 0.6 + w_prog * 0.4) if wb_req else m_prog)
			if m_st != ResourceLoader.THREAD_LOAD_IN_PROGRESS and w_st != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				break
			await tree.process_frame
		if menu_req:
			packed = ResourceLoader.load_threaded_get(MENU_PATH) as PackedScene
		if wb_req:
			WELCOME_BACK.set_preloaded_model(ResourceLoader.load_threaded_get(WELCOME_BACK.MODEL_PATH) as PackedScene)
	LOADING.set_progress(tree, 1.0)
	if packed == null:
		packed = load(MENU_PATH) as PackedScene
	tree.change_scene_to_packed(packed)
	LOADING.close(tree, MENU_SETTLE_FRAMES)
