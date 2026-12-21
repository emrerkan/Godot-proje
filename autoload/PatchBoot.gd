## PatchBoot.gd (Autoload — LİSTEDE İLK SIRADA OLMALI)
## İndirilmiş yamayı (.pck) oyunun geri kalanı belleğe girmeden yükler. GameManager/NetworkManager autoload'ları
## Player/Map/profil betiklerini preload ettiği için yama Main.gd'de yüklenirse onlar ESKİ kalırdı (ölçüldü) —
## bu yüzden yükleme burada, _init()'te yapılır.
## KURAL: Bu dosya HİÇBİR şeyi preload etmez, class_name/başka autoload kullanmaz (aksi halde o dosyalar yamadan önce yüklenir).
## İndirme/doğrulama scenes/updater/PatchUpdater.gd'de; yeni yama bir SONRAKİ açılışta (yeniden başlatma) buradan yüklenir.

extends Node

const VERSION_FILE := "res://data/version.json"
const PATCH_DIR := "user://patches"
const ACTIVE_FILE := "user://patches/active.cfg"

## Çalışan oyunun sürümü (yama yüklendiyse yamanın sürümü)
var version: String = "0.0.0"
## İlk kurulum paketinin sürümü — yamalar buna göre üretilir
var base_version: String = "0.0.0"
var patch_loaded := false
## Yüklenen yamanın dosya yolu (yoksa boş)
var patch_path := ""


func _init() -> void:
	var info := read_version_file()
	base_version = String(info.get("base", "0.0.0"))
	version = String(info.get("version", base_version))
	if skip_requested():
		return
	var cfg := ConfigFile.new()
	if cfg.load(ACTIVE_FILE) != OK:
		return
	var p_base := String(cfg.get_value("patch", "base", ""))
	var p_file := String(cfg.get_value("patch", "file", ""))
	# Farklı bir tam kurulum için üretilmiş yama (oyuncu yeni paketi kurdu) → yüklenmez, kaydı temizlenir
	if p_base != base_version or p_file.is_empty() or not FileAccess.file_exists(p_file):
		clear_active()
		_remove_stale_patches("")
		return
	if not ProjectSettings.load_resource_pack(p_file, true):
		push_warning("PatchBoot: yama yüklenemedi, temel sürümle devam: %s" % p_file)
		clear_active()
		_remove_stale_patches("")
		return
	patch_loaded = true
	patch_path = p_file
	_remove_stale_patches(p_file)
	info = read_version_file()
	version = String(info.get("version", String(cfg.get_value("patch", "version", version))))
	print("PatchBoot: yama yüklendi v%s (base v%s)" % [version, base_version])


## Editörde ve `--no-patch` ile yama YÜKLENMEZ (yamalı sürüm açılışta çökerse kurtarma yolu)
static func skip_requested() -> bool:
	if OS.has_feature("editor"):
		return true
	return OS.get_cmdline_args().has("--no-patch") or OS.get_cmdline_user_args().has("--no-patch")


static func read_version_file() -> Dictionary:
	var f := FileAccess.open(VERSION_FILE, FileAccess.READ)
	if f == null:
		return {}
	var data: Variant = JSON.parse_string(f.get_as_text())
	return data if data is Dictionary else {}


## Aktif olmayan eski yamalar + yarım indirme (yeni yama kurulurken eskisi yüklü/kilitli olduğu için orada silinemiyor)
static func _remove_stale_patches(keep: String) -> void:
	var dir := DirAccess.open(PATCH_DIR)
	if dir == null:
		return
	for f: String in dir.get_files():
		var full := PATCH_DIR.path_join(f)
		if full != keep and (f.ends_with(".pck") or f.ends_with(".tmp")):
			dir.remove(f)


static func clear_active() -> void:
	if FileAccess.file_exists(ACTIVE_FILE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ACTIVE_FILE))


## "0.1.10" > "0.1.9" — sayısal karşılaştırma. a>b → 1, eşit → 0, a<b → -1
static func compare_versions(a: String, b: String) -> int:
	var pa := a.strip_edges().trim_prefix("v").split(".")
	var pb := b.strip_edges().trim_prefix("v").split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return 1 if x > y else -1
	return 0
