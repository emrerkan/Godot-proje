## Main.gd
## Giriş noktası – yükleme ekranını açar, ana menüyü iş parçacığında yükler (açılışta birkaç saniyelik donma vardı),
## sonra geçer. Menünün ilk kareleri (3D arka plan, gölgelendirici derleme) da perdenin arkasında geçer.

extends Node

const LOADING := preload("res://scenes/ui/LoadingScreen.gd")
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
	if ResourceLoader.load_threaded_request(MENU_PATH, "", true) == OK:
		var prog := []
		while ResourceLoader.load_threaded_get_status(MENU_PATH, prog) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			LOADING.set_progress(tree, float(prog[0]) if not prog.is_empty() else 0.0)
			await tree.process_frame
		packed = ResourceLoader.load_threaded_get(MENU_PATH) as PackedScene
	LOADING.set_progress(tree, 1.0)
	if packed == null:
		packed = load(MENU_PATH) as PackedScene
	tree.change_scene_to_packed(packed)
	LOADING.close(tree, MENU_SETTLE_FRAMES)
