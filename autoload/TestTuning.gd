## TestTuning.gd (Autoload)
## Oyun çalışırken (F5) Editör → Scene → Remote → TestTuning üzerinden
## kamera, özel güçler, karakter hızı ve silah/reload değerlerini canlı değiştirmek için.
## Sadece geçici test içindir; oyun kapanınca varsayılan değerlere döner.

extends Node

signal camera_changed
signal self_rim_changed
signal powerup_changed
signal character_changed(char_name: String)
signal powerup_spawn_requested

# ─────────────────────────────────────────────
# Hızlı Test Aksiyonları (Remote Inspector'dan kutucuğa tıkla)
# ─────────────────────────────────────────────
@export_group("Hızlı Test Aksiyonları")
@export var varsayilanlara_sifirla: bool = false:
	set(v):
		varsayilanlara_sifirla = false
		if v and is_inside_tree():
			reset_defaults()

@export var hemen_guc_dogur: bool = false:
	set(v):
		hemen_guc_dogur = false
		if v and is_inside_tree():
			_request_spawn_powerup()

# ─────────────────────────────────────────────
# Dash (Çift Ctrl)
# ─────────────────────────────────────────────
@export_group("Dash (Çift Ctrl)")
@export_range(0.1, 0.8, 0.02) var dash_double_tap_window: float = 0.28
@export_range(0.1, 1.5, 0.05) var dash_duration: float = 0.7
@export_range(0.5, 15.0, 0.25) var dash_distance: float = 7.9
@export_range(0.5, 5.0, 0.1) var dash_anim_speed: float = 2.2
@export_range(0.0, 1.0, 0.05) var dash_stamina: float = 0.25
@export_range(0.0, 3.0, 0.05) var dash_cooldown: float = 0.4

# ─────────────────────────────────────────────
# Kamera
# ─────────────────────────────────────────────
@export_group("Kamera")
@export_range(20.0, 90.0, 0.5) var camera_fov_deg: float = 40.0:
	set(v):
		camera_fov_deg = v
		_notify_camera()

@export_range(-85.0, -15.0, 0.5) var camera_pitch: float = -50.0:
	set(v):
		camera_pitch = v
		_notify_camera()

@export var camera_base_offset: Vector3 = Vector3(0.0, 10.0, 8.0):
	set(v):
		camera_base_offset = v
		_notify_camera()

@export_range(1.0, 30.0, 0.5) var camera_follow_speed: float = 7.0:
	set(v):
		camera_follow_speed = v
		_notify_camera()

# ─────────────────────────────────────────────
# Bıçak & Kamera Sarsıntısı
# ─────────────────────────────────────────────
@export_group("Bıçak Kamera Sarsıntısı")
@export_range(0.0, 3.0, 0.05) var knife_cam_punch: float = 0.7
@export_range(0.0, 1.0, 0.02) var knife_cam_trauma: float = 0.0
@export_range(-10.0, 10.0, 0.1) var knife_cam_rot_x: float = 0.0
@export_range(-10.0, 10.0, 0.1) var knife_cam_rot_y: float = 0.0
@export_range(-10.0, 10.0, 0.1) var knife_cam_rot_z: float = 0.0

@export_subgroup("Yay & Trauma Detay")
@export_range(5.0, 40.0, 0.5) var cam_punch_omega: float = 18.0
@export_range(0.1, 1.5, 0.05) var cam_punch_zeta: float = 0.6
## Patlama sarsıntısı genliği (m). Diğer sarsıntılar CameraController.SHAKE_MAX_OFFSET'i kullanır.
@export_range(0.0, 2.0, 0.05) var cam_shake_max_offset: float = 1.2
## Patlamadan dışa doğru kamera itmesi (m, yakınlıkla ölçeklenir)
@export_range(0.0, 3.0, 0.05) var cam_blast_punch: float = 0.8
@export var cam_shake_max_rot: Vector3 = Vector3(0.0, 0.0, 2.5)
@export_range(0.2, 6.0, 0.1) var cam_shake_decay: float = 1.4
@export_range(5.0, 60.0, 1.0) var cam_shake_freq: float = 28.0

# ─────────────────────────────────────────────
# Kendi Karakter Parıltısı (SelfVisibility + BodyLight)
# ─────────────────────────────────────────────
@export_group("Kendi Karakter Parıltısı")
@export var self_rim_enabled: bool = true:
	set(v):
		self_rim_enabled = v
		_notify_self_rim()

@export var self_rim_color: Color = Color(1.0, 1.0, 1.0, 1.0):
	set(v):
		self_rim_color = v
		_notify_self_rim()

@export_range(0.5, 8.0, 0.05) var self_rim_power: float = 3.0:
	set(v):
		self_rim_power = v
		_notify_self_rim()

@export_range(0.0, 2.0, 0.02) var self_rim_strength: float = 0.1:
	set(v):
		self_rim_strength = v
		_notify_self_rim()

@export_subgroup("Gövde Işığı (BodyLight)")
@export var body_light_enabled: bool = true:
	set(v):
		body_light_enabled = v
		_notify_self_rim()

@export var body_light_color: Color = Color(1.0, 0.80, 0.60, 1.0):
	set(v):
		body_light_color = v
		_notify_self_rim()

@export_range(0.0, 8.0, 0.05) var body_light_energy: float = 1.6:
	set(v):
		body_light_energy = v
		_notify_self_rim()

@export_range(0.5, 8.0, 0.1) var body_light_range: float = 5.0:
	set(v):
		body_light_range = v
		_notify_self_rim()

# ─────────────────────────────────────────────
# Ortam Işığı (haritanın genel karanlığı — SceneLighting.gd)
# L tuşu test aydınlatması AÇIKKEN bu değerler etkisizdir.
# ─────────────────────────────────────────────
@export_group("Ortam Işığı")
## Karanlık bölgelerin aydınlığı (fener/lamba ışığını değiştirmez). İlk denenecek ayar.
@export_range(0.0, 8.0, 0.05) var ambient_energy: float = 2.55:
	set(v):
		ambient_energy = v
		_notify_lighting()

## Tüm görüntünün pozlaması (fener ve lambalar dahil her şeyi parlatır)
@export_range(0.2, 6.0, 0.05) var light_exposure: float = 2.55:
	set(v):
		light_exposure = v
		_notify_lighting()

## Pus yoğunluğu çarpanı (1 = haritanın kendi değeri, 0 = pus yok)
@export_range(0.0, 4.0, 0.05) var fog_density_mult: float = 1.35:
	set(v):
		fog_density_mult = v
		_notify_lighting()

@export_range(0.5, 2.0, 0.01) var light_contrast: float = 1.05:
	set(v):
		light_contrast = v
		_notify_lighting()

## Açıkken haritanın kendi ortam rengi yerine aşağıdaki renk kullanılır
@export var ambient_color_override: bool = false:
	set(v):
		ambient_color_override = v
		_notify_lighting()

@export var ambient_color: Color = Color(0.10, 0.125, 0.22, 1.0):
	set(v):
		ambient_color = v
		_notify_lighting()

# ─────────────────────────────────────────────
# Özel Güçler (Spawn & Süre)
# ─────────────────────────────────────────────
@export_group("Özel Güçler")
@export_range(0.0, 30.0, 0.5) var powerup_first_spawn_delay: float = 8.0:
	set(v):
		powerup_first_spawn_delay = v
		_notify_powerup()

@export_range(0.5, 30.0, 0.5) var powerup_spawn_interval_min: float = 5.0:
	set(v):
		powerup_spawn_interval_min = v
		_notify_powerup()

@export_range(0.5, 30.0, 0.5) var powerup_spawn_interval_max: float = 10.0:
	set(v):
		powerup_spawn_interval_max = v
		_notify_powerup()

@export_range(1.0, 60.0, 0.5) var powerup_lifetime_min: float = 8.0:
	set(v):
		powerup_lifetime_min = v
		_notify_powerup()

@export_range(1.0, 60.0, 0.5) var powerup_lifetime_max: float = 14.0:
	set(v):
		powerup_lifetime_max = v
		_notify_powerup()

@export_range(0, 30, 1) var powerup_max_active: int = 5:
	set(v):
		powerup_max_active = v
		_notify_powerup()

@export_subgroup("Doğma Ağırlıkları (0 = doğmaz)")
@export_range(0, 100, 1) var weight_bomb: int = 22:
	set(v):
		weight_bomb = v
		_notify_powerup()

@export_range(0, 100, 1) var weight_heal: int = 22:
	set(v):
		weight_heal = v
		_notify_powerup()

@export_range(0, 100, 1) var weight_flash: int = 18:
	set(v):
		weight_flash = v
		_notify_powerup()

@export_range(0, 100, 1) var weight_smoke: int = 16:
	set(v):
		weight_smoke = v
		_notify_powerup()

@export_range(0, 100, 1) var weight_intel_sat: int = 16:
	set(v):
		weight_intel_sat = v
		_notify_powerup()

@export_range(0, 100, 1) var weight_trap: int = 14:
	set(v):
		weight_trap = v
		_notify_powerup()

@export_range(0, 100, 1) var weight_invis: int = 13:
	set(v):
		weight_invis = v
		_notify_powerup()

@export_range(0, 100, 1) var weight_trap_breaker: int = 13:
	set(v):
		weight_trap_breaker = v
		_notify_powerup()

@export_range(0, 100, 1) var weight_special_gun: int = 8:
	set(v):
		weight_special_gun = v
		_notify_powerup()

# ─────────────────────────────────────────────
# Karakterler & Silahlar
# ─────────────────────────────────────────────
@export_group("Karakterler & Silahlar")

@export_subgroup("Tank")
@export_range(1.0, 25.0, 0.25) var tank_speed: float = 5.5:
	set(v):
		tank_speed = v
		_notify_character("Tank")
@export_range(10.0, 500.0, 5.0) var tank_health: float = 150.0:
	set(v):
		tank_health = v
		_notify_character("Tank")
@export_range(1.0, 500.0, 1.0) var tank_damage: float = 17.0:
	set(v):
		tank_damage = v
		_notify_character("Tank")
@export_range(0.02, 3.0, 0.01) var tank_fire_rate: float = 0.10:
	set(v):
		tank_fire_rate = v
		_notify_character("Tank")
@export_range(1, 200, 1) var tank_max_ammo: int = 30:
	set(v):
		tank_max_ammo = v
		_notify_character("Tank")
@export_range(0.1, 10.0, 0.1) var tank_reload_time: float = 2.0:
	set(v):
		tank_reload_time = v
		_notify_character("Tank")
@export_range(0.0, 25.0, 0.25) var tank_spread_degrees: float = 3.0:
	set(v):
		tank_spread_degrees = v
		_notify_character("Tank")
@export_range(5.0, 200.0, 1.0) var tank_bullet_speed: float = 37.0:
	set(v):
		tank_bullet_speed = v
		_notify_character("Tank")
@export_range(5.0, 500.0, 1.0) var tank_max_distance: float = 45.0:
	set(v):
		tank_max_distance = v
		_notify_character("Tank")

@export_subgroup("Visioner")
@export_range(1.0, 25.0, 0.25) var visioner_speed: float = 8.0:
	set(v):
		visioner_speed = v
		_notify_character("Visioner")
@export_range(10.0, 500.0, 5.0) var visioner_health: float = 100.0:
	set(v):
		visioner_health = v
		_notify_character("Visioner")
@export_range(1.0, 500.0, 1.0) var visioner_damage: float = 18.0:
	set(v):
		visioner_damage = v
		_notify_character("Visioner")
@export_range(0.02, 3.0, 0.01) var visioner_fire_rate: float = 0.09:
	set(v):
		visioner_fire_rate = v
		_notify_character("Visioner")
@export_range(1, 200, 1) var visioner_max_ammo: int = 28:
	set(v):
		visioner_max_ammo = v
		_notify_character("Visioner")
@export_range(0.1, 10.0, 0.1) var visioner_reload_time: float = 1.7:
	set(v):
		visioner_reload_time = v
		_notify_character("Visioner")
@export_range(0.0, 25.0, 0.25) var visioner_spread_degrees: float = 2.5:
	set(v):
		visioner_spread_degrees = v
		_notify_character("Visioner")
@export_range(5.0, 200.0, 1.0) var visioner_bullet_speed: float = 37.0:
	set(v):
		visioner_bullet_speed = v
		_notify_character("Visioner")
@export_range(5.0, 500.0, 1.0) var visioner_max_distance: float = 35.0:
	set(v):
		visioner_max_distance = v
		_notify_character("Visioner")

@export_subgroup("Runner")
@export_range(1.0, 25.0, 0.25) var runner_speed: float = 10.0:
	set(v):
		runner_speed = v
		_notify_character("Runner")
@export_range(10.0, 500.0, 5.0) var runner_health: float = 75.0:
	set(v):
		runner_health = v
		_notify_character("Runner")
@export_range(1.0, 500.0, 1.0) var runner_damage: float = 13.0:
	set(v):
		runner_damage = v
		_notify_character("Runner")
@export_range(0.02, 3.0, 0.01) var runner_fire_rate: float = 0.06:
	set(v):
		runner_fire_rate = v
		_notify_character("Runner")
@export_range(1, 200, 1) var runner_max_ammo: int = 40:
	set(v):
		runner_max_ammo = v
		_notify_character("Runner")
@export_range(0.1, 10.0, 0.1) var runner_reload_time: float = 1.2:
	set(v):
		runner_reload_time = v
		_notify_character("Runner")
@export_range(0.0, 25.0, 0.25) var runner_spread_degrees: float = 3.5:
	set(v):
		runner_spread_degrees = v
		_notify_character("Runner")
@export_range(5.0, 200.0, 1.0) var runner_bullet_speed: float = 35.0:
	set(v):
		runner_bullet_speed = v
		_notify_character("Runner")
@export_range(5.0, 500.0, 1.0) var runner_max_distance: float = 25.0:
	set(v):
		runner_max_distance = v
		_notify_character("Runner")

@export_subgroup("Sniper")
@export_range(1.0, 25.0, 0.25) var sniper_speed: float = 7.0:
	set(v):
		sniper_speed = v
		_notify_character("Sniper")
@export_range(10.0, 500.0, 5.0) var sniper_health: float = 80.0:
	set(v):
		sniper_health = v
		_notify_character("Sniper")
@export_range(1.0, 500.0, 1.0) var sniper_damage: float = 120.0:
	set(v):
		sniper_damage = v
		_notify_character("Sniper")
@export_range(0.02, 3.0, 0.01) var sniper_fire_rate: float = 1.3:
	set(v):
		sniper_fire_rate = v
		_notify_character("Sniper")
@export_range(1, 200, 1) var sniper_max_ammo: int = 5:
	set(v):
		sniper_max_ammo = v
		_notify_character("Sniper")
@export_range(0.1, 10.0, 0.1) var sniper_reload_time: float = 2.5:
	set(v):
		sniper_reload_time = v
		_notify_character("Sniper")
@export_range(0.0, 25.0, 0.25) var sniper_spread_degrees: float = 0.0:
	set(v):
		sniper_spread_degrees = v
		_notify_character("Sniper")
@export_range(5.0, 200.0, 1.0) var sniper_bullet_speed: float = 90.0:
	set(v):
		sniper_bullet_speed = v
		_notify_character("Sniper")
@export_range(5.0, 500.0, 1.0) var sniper_max_distance: float = 400.0:
	set(v):
		sniper_max_distance = v
		_notify_character("Sniper")

@export_subgroup("Medic")
@export_range(1.0, 25.0, 0.25) var medic_speed: float = 7.5:
	set(v):
		medic_speed = v
		_notify_character("Medic")
@export_range(10.0, 500.0, 5.0) var medic_health: float = 110.0:
	set(v):
		medic_health = v
		_notify_character("Medic")
@export_range(1.0, 500.0, 1.0) var medic_damage: float = 45.0:
	set(v):
		medic_damage = v
		_notify_character("Medic")
@export_range(0.02, 3.0, 0.01) var medic_fire_rate: float = 0.32:
	set(v):
		medic_fire_rate = v
		_notify_character("Medic")
@export_range(1, 200, 1) var medic_max_ammo: int = 10:
	set(v):
		medic_max_ammo = v
		_notify_character("Medic")
@export_range(0.1, 10.0, 0.1) var medic_reload_time: float = 2.0:
	set(v):
		medic_reload_time = v
		_notify_character("Medic")
@export_range(0.0, 25.0, 0.25) var medic_spread_degrees: float = 1.5:
	set(v):
		medic_spread_degrees = v
		_notify_character("Medic")
@export_range(5.0, 200.0, 1.0) var medic_bullet_speed: float = 40.0:
	set(v):
		medic_bullet_speed = v
		_notify_character("Medic")
@export_range(5.0, 500.0, 1.0) var medic_max_distance: float = 55.0:
	set(v):
		medic_max_distance = v
		_notify_character("Medic")

var _suppress_signals: bool = false


func _notify_camera() -> void:
	if not _suppress_signals and is_inside_tree():
		camera_changed.emit()


func _notify_self_rim() -> void:
	if not _suppress_signals and is_inside_tree():
		self_rim_changed.emit()


## Ortam ışığını açık haritaya hemen uygular. `load`: autoload derlenirken sahne betikleri zincirleme yüklenmesin.
func _notify_lighting() -> void:
	if not _suppress_signals and is_inside_tree():
		load("res://scenes/world/SceneLighting.gd").apply_tree(get_tree())


func _notify_powerup() -> void:
	if not _suppress_signals and is_inside_tree():
		powerup_changed.emit()


func _notify_character(char_name: String) -> void:
	if not _suppress_signals and is_inside_tree():
		character_changed.emit(char_name)


func _request_spawn_powerup() -> void:
	if is_inside_tree():
		powerup_spawn_requested.emit()


func get_character_stats(char_name: String) -> Dictionary:
	match char_name:
		"Tank":     return {"health": tank_health, "speed": tank_speed}
		"Visioner": return {"health": visioner_health, "speed": visioner_speed}
		"Runner":   return {"health": runner_health, "speed": runner_speed}
		"Sniper":   return {"health": sniper_health, "speed": sniper_speed}
		"Medic":    return {"health": medic_health, "speed": medic_speed}
		_:          return {"health": visioner_health, "speed": visioner_speed}


func get_weapon_config(char_name: String, base_cfg: Dictionary) -> Dictionary:
	var cfg: Dictionary = base_cfg.duplicate()
	var prefix := char_name.to_lower()
	if not (prefix in ["tank", "visioner", "runner", "sniper", "medic"]):
		prefix = "visioner"
	cfg["damage"]         = get(prefix + "_damage")
	cfg["fire_rate"]      = get(prefix + "_fire_rate")
	cfg["max_ammo"]       = get(prefix + "_max_ammo")
	cfg["reload_time"]    = get(prefix + "_reload_time")
	cfg["spread_degrees"] = get(prefix + "_spread_degrees")
	cfg["bullet_speed"]   = get(prefix + "_bullet_speed")
	cfg["max_distance"]   = get(prefix + "_max_distance")
	return cfg


## PowerupManager.Type enum indeksleriyle eşleşen ağırlık sözlüğü
func get_powerup_weights() -> Dictionary:
	return {
		0: weight_bomb,          # Type.BOMB
		1: weight_heal,          # Type.HEAL
		2: weight_intel_sat,     # Type.INTEL_SAT
		4: weight_flash,         # Type.FLASH
		5: weight_smoke,         # Type.SMOKE
		6: weight_trap,          # Type.TRAP
		7: weight_invis,         # Type.INVIS
		8: weight_special_gun,   # Type.SPECIAL_GUN
		9: weight_trap_breaker,  # Type.TRAP_BREAKER
	}


func get_powerup_spawn_interval() -> Vector2:
	var lo := minf(powerup_spawn_interval_min, powerup_spawn_interval_max)
	var hi := maxf(powerup_spawn_interval_min, powerup_spawn_interval_max)
	return Vector2(lo, hi)


func get_powerup_lifetime() -> Vector2:
	var lo := minf(powerup_lifetime_min, powerup_lifetime_max)
	var hi := maxf(powerup_lifetime_min, powerup_lifetime_max)
	return Vector2(lo, hi)


func reset_defaults() -> void:
	_suppress_signals = true
	dash_double_tap_window = 0.28
	dash_duration = 0.7
	dash_distance = 7.9
	dash_anim_speed = 2.2
	dash_stamina = 0.25
	dash_cooldown = 0.4

	camera_fov_deg = 40.0
	camera_pitch = -50.0
	camera_base_offset = Vector3(0.0, 10.0, 8.0)
	camera_follow_speed = 7.0

	knife_cam_punch = 0.7
	knife_cam_trauma = 0.0
	knife_cam_rot_x = 0.0
	knife_cam_rot_y = 0.0
	knife_cam_rot_z = 0.0
	cam_punch_omega = 18.0
	cam_punch_zeta = 0.6
	cam_shake_max_offset = 1.2
	cam_blast_punch = 0.8
	cam_shake_max_rot = Vector3(0.0, 0.0, 2.5)
	cam_shake_decay = 1.4
	cam_shake_freq = 28.0

	self_rim_enabled = true
	self_rim_color = Color(1.0, 1.0, 1.0, 1.0)
	self_rim_power = 3.0
	self_rim_strength = 0.1
	body_light_enabled = true
	body_light_color = Color(1.0, 0.80, 0.60, 1.0)
	body_light_energy = 1.6
	body_light_range = 5.0

	ambient_energy = 2.55
	light_exposure = 2.55
	fog_density_mult = 1.35
	light_contrast = 1.05
	ambient_color_override = false
	ambient_color = Color(0.10, 0.125, 0.22, 1.0)

	powerup_first_spawn_delay = 8.0
	powerup_spawn_interval_min = 5.0
	powerup_spawn_interval_max = 10.0
	powerup_lifetime_min = 8.0
	powerup_lifetime_max = 14.0
	powerup_max_active = 5
	weight_bomb = 22
	weight_heal = 22
	weight_flash = 18
	weight_smoke = 16
	weight_intel_sat = 16
	weight_trap = 14
	weight_invis = 13
	weight_trap_breaker = 13
	weight_special_gun = 8

	tank_speed = 5.5; tank_health = 150.0; tank_damage = 17.0; tank_fire_rate = 0.10; tank_max_ammo = 30; tank_reload_time = 2.0; tank_spread_degrees = 3.0; tank_bullet_speed = 37.0; tank_max_distance = 45.0
	visioner_speed = 8.0; visioner_health = 100.0; visioner_damage = 18.0; visioner_fire_rate = 0.09; visioner_max_ammo = 28; visioner_reload_time = 1.7; visioner_spread_degrees = 2.5; visioner_bullet_speed = 37.0; visioner_max_distance = 35.0
	runner_speed = 10.0; runner_health = 75.0; runner_damage = 13.0; runner_fire_rate = 0.06; runner_max_ammo = 40; runner_reload_time = 1.2; runner_spread_degrees = 3.5; runner_bullet_speed = 35.0; runner_max_distance = 25.0
	sniper_speed = 7.0; sniper_health = 80.0; sniper_damage = 120.0; sniper_fire_rate = 1.3; sniper_max_ammo = 5; sniper_reload_time = 2.5; sniper_spread_degrees = 0.0; sniper_bullet_speed = 90.0; sniper_max_distance = 400.0
	medic_speed = 7.5; medic_health = 110.0; medic_damage = 45.0; medic_fire_rate = 0.32; medic_max_ammo = 10; medic_reload_time = 2.0; medic_spread_degrees = 1.5; medic_bullet_speed = 40.0; medic_max_distance = 55.0

	_suppress_signals = false
	if is_inside_tree():
		camera_changed.emit()
		self_rim_changed.emit()
		_notify_lighting()
		powerup_changed.emit()
		character_changed.emit("")
