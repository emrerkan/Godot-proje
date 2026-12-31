## Oyunun animasyon kütüphanesini kurar → anims/character_anims.res
## TÜM klipler Mixamo'dan; retarget_lib.gd ile kendi iskeletimize (asset model/karakterler/iskelet.scn) aktarılır.
## Kullanım (proje kökünde, editör kapalıyken):
##   godot --headless --path . --script tools/build_anim_library.gd
extends SceneTree

const MODEL := "res://asset model/karakterler/iskelet.scn"
const OUT := "res://anims/character_anims.res"
## [dosya, kütüphanedeki ad, seçenekler]
##   loop       : döngü            pingpong: gidip gelen döngü (uzun beklemede dikiş görünmesin)
##   in_place   : kök hareketi atılır (hareketi oyunda fizik yapar)
##   keep_height: in_place ile; kalça yüksekliği klipten gelir (takla, kayma, çömelme)
##   span       : klibin kullanılan bölümü (sn)
##   ground     : her karede alçak ayak yere oturtulur (havalanma olmayan klipler)
##   lower      : kalça bu kadar (m) alçalır, ayaklar yerinde kalır (daha derin çömelme)
##   stride     : adım boyu bu kata uzar (kısa adımlı klip oyun hızında çırpınmasın)
const CLIPS: Array[Array] = [
	["Breathing Idle.fbx", "Idle", {"loop": true, "ground": true}],
	["Walking_Mixamo.fbx", "Walk", {"loop": true, "in_place": true, "keep_height": true, "ground": true}],
	["Running_Mixamo.fbx", "Run", {"loop": true, "in_place": true, "keep_height": true}],
	["Crouch Walking_Mixamo.fbx", "CrouchWalk", {"loop": true, "in_place": true, "keep_height": true, "ground": true, "lower": 0.13}],
	# Geri gidiş (Player._backpedal): yüz nişanda, bacaklar öne bakar
	["Yeni_Mixamo/Walking Backwards.fbx", "WalkBack", {"loop": true, "in_place": true, "keep_height": true, "ground": true, "stride": 1.4}],
	["Yeni_Mixamo/Run Backwards.fbx", "RunBack", {"loop": true, "in_place": true, "keep_height": true, "lower": 0.04, "stride": 1.6}],
	["Yeni_Mixamo/Walk Crouching Backward.fbx", "CrouchBack", {"loop": true, "in_place": true, "keep_height": true, "ground": true, "lower": 0.10}],
	["Standing React Death Backward_Mixamo.fbx", "Death", {}],
	# Üst gövde katmanı (UpperBodyLayer): AimIdle/FireStand/FireWalk/Reload/Toss/HitReact; Dying tam gövde
	["Basic Shooter Pack/rifle aiming idle.fbx", "AimIdle", {"loop": true}],
	["NotWalkFire.fbx", "FireStand", {"loop": true}],
	["WalkFiring Rifle.fbx", "FireWalk", {"loop": true}],
	["Reloading.fbx", "Reload", {}],
	["Basic Shooter Pack/toss grenade.fbx", "Toss", {}],
	["Basic Shooter Pack/hit reaction.fbx", "HitReact", {}],
	["Dying.fbx", "Dying", {}],
	["Jump.fbx", "JumpRun", {"in_place": true}],                              # havada ~0.07-0.67 sn
	["Front Flip.fbx", "FrontFlip", {"in_place": true, "keep_height": true}],
	["Backflip.fbx", "BackFlip", {"in_place": true, "keep_height": true}],
	["Stabbing.fbx", "Stab", {"in_place": true}],                             # sağ el ~0.5 sn'de ileri saplar
	["Running Slide.fbx", "DashSlide", {"in_place": true, "keep_height": true}],
	["Working On Device.fbx", "TerminalWork", {"in_place": true, "keep_height": true, "pingpong": true}],
	# Kalanında karakter doğrulup kollarını sallıyor
	["Injured Hurting Idle.fbx", "TrapHurt", {"in_place": true, "keep_height": true, "pingpong": true, "span": Vector2(1.4, 3.6), "ground": true}],
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var model: Node3D = (load(MODEL) as PackedScene).instantiate()
	get_root().add_child(model)
	# tools/.gdignore yüzünden res:// değil, script'in disk yolundan yüklenir
	var retarget: Script = load(get_script().resource_path.get_base_dir().path_join("retarget_lib.gd"))
	var lib := AnimationLibrary.new()
	for clip in CLIPS:
		var path: String = "res://anims/" + clip[0]
		var o: Dictionary = clip[2]
		if not FileAccess.file_exists(path):
			push_error("YOK: " + path)
			quit(1)
			return
		var anim: Animation = retarget.retarget(path, get_root(), model, o.has("in_place"), o.has("keep_height"))
		if o.has("span"):
			anim = retarget.trim(anim, o["span"])
		if o.has("ground"):
			retarget.ground_feet(anim, model)
		if o.has("lower") or o.has("stride"):
			retarget.adjust_legs(anim, model, o.get("lower", 0.0), o.get("stride", 1.0))
		anim.loop_mode = Animation.LOOP_PINGPONG if o.has("pingpong") else (Animation.LOOP_LINEAR if o.has("loop") else Animation.LOOP_NONE)
		lib.add_animation(StringName(clip[1]), anim)
		print("%-44s → %-12s %.2f sn, %d iz" % [clip[0], clip[1], anim.length, anim.get_track_count()])
	var err := ResourceSaver.save(lib, OUT)
	print("kaydedildi ", OUT, " err=", err)
	quit()
