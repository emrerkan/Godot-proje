## QuestRewardBadges.gd — Görev ekranı için kural çipleri, ödül rozetleri ve kehribar bildirim nişanı fabrikası.
## Sınıf adı YOK (global class cache'e bağımlı olmasın) — kullanan dosya `preload` eder.
## Tüm ikonlar IconSet.gd vektörleri üzerinden çizilir (emoji/Unicode sembolü kullanılmaz).

extends RefCounted

const ICONS := preload("res://scenes/ui/IconSet.gd")
const LANG := preload("res://scenes/settings/Lang.gd")

const CHIP_RADIUS := 4
const BADGE_META_LABEL := &"amber_badge_label"

const BG_NEUTRAL := Color(1.0, 1.0, 1.0, 0.06)
const BORDER_NEUTRAL := Color(1.0, 1.0, 1.0, 0.30)
const BG_DIM := Color(1.0, 1.0, 1.0, 0.04)
const BORDER_DIM := Color(1.0, 1.0, 1.0, 0.22)
const BG_CLAIMED := Color(1.0, 1.0, 1.0, 0.03)
const BORDER_CLAIMED := Color(1.0, 1.0, 1.0, 0.16)
const BG_COSMETIC := Color(1.0, 1.0, 1.0, 0.06)
const BORDER_COSMETIC := Color(1.0, 1.0, 1.0, 0.34)


## Görev `filters` sözlüğünden otomatik taktik kural çipleri üretir.
static func make_rule_chips(filters: Dictionary) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 7)
	flow.add_theme_constant_override("v_separation", 6)
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE

	if filters.is_empty():
		return flow

	# PvP / Bot Eğitimi kuralı
	if filters.has("has_bots") and filters["has_bots"] is bool:
		var has_bots: bool = filters["has_bots"]
		if not has_bots:
			flow.add_child(_make_chip(
				"pvp", "SADECE PvP",
				BG_NEUTRAL, BORDER_NEUTRAL, UITheme.TEXT, UITheme.TEXT,
				UITheme.font_caps, 14, 14.0, false, 1, 9.0, 4.0
			))
		else:
			flow.add_child(_make_chip(
				"bot", "BOT EĞİTİMİ",
				Color(UITheme.SIGNAL, 0.08), Color(UITheme.SIGNAL, 0.42),
				UITheme.SIGNAL, UITheme.SIGNAL,
				UITheme.font_caps, 14, 14.0, false, 1, 9.0, 4.0
			))

	# Bıçak modu / silah kısıtı
	if _filter_matches_value(filters.get("weapon", null), "knife") \
			or _filter_matches_value(filters.get("mode", null), "knife"):
		flow.add_child(_make_chip(
			"knife", "SADECE BIÇAK",
			BG_DIM, BORDER_DIM, UITheme.TEXT_DIM, UITheme.TEXT_DIM,
			UITheme.font_caps, 14, 14.0, false, 1, 9.0, 4.0
		))

	# Kartlı mod
	if _filter_matches_value(filters.get("mode", null), "cards") or filters.has("card_count"):
		flow.add_child(_make_chip(
			"card", "KARTLI MOD",
			BG_DIM, BORDER_DIM, UITheme.TEXT_DIM, UITheme.TEXT_DIM,
			UITheme.font_caps, 14, 14.0, false, 1, 9.0, 4.0
		))

	# Minimum insan oyuncu sayısı
	var hc: Variant = filters.get("human_count", null)
	if hc is Dictionary and (hc as Dictionary).has("gte"):
		var min_players: int = int((hc as Dictionary)["gte"])
		var player_txt: String = String(TranslationServer.translate("%d+ OYUNCU")) % min_players
		flow.add_child(_make_chip(
			"", player_txt,
			BG_DIM, BORDER_DIM, UITheme.TEXT_DIM, UITheme.TEXT_DIM,
			UITheme.font_caps, 14, 0.0, true, 1, 9.0, 4.0
		))

	# Bot zorluk filtresi
	if filters.has("bot_difficulty"):
		var bd: Variant = filters["bot_difficulty"]
		if bd is String:
			var diff_key: String = _bot_difficulty_key(String(bd))
			var disable_tr: bool = diff_key == ""
			var diff_txt: String = diff_key if not disable_tr else String(bd).to_upper()
			flow.add_child(_make_chip(
				"", diff_txt,
				BG_DIM, BORDER_DIM, UITheme.TEXT_DIM, UITheme.TEXT_DIM,
				UITheme.font_caps, 14, 0.0, disable_tr, 1, 9.0, 4.0
			))
		elif bd is Array and not (bd as Array).is_empty():
			var summary: String = _bot_difficulty_array_summary(bd as Array)
			if summary != "":
				flow.add_child(_make_chip(
					"", summary,
					BG_DIM, BORDER_DIM, UITheme.TEXT_DIM, UITheme.TEXT_DIM,
					UITheme.font_caps, 14, 0.0, true, 1, 9.0, 4.0
				))

	return flow


## Çoklu ödül rozetleri üretir (`xp`, `xp_boost`/`boost`, `slot`/`entitlement`, `cosmetic`).
## `compact=false` detay paneli için yatay saran `HFlowContainer`, `compact=true` liste satırı için sağa yaslı `VBoxContainer` döner.
static func make_reward_chips(rewards: Array, compact: bool = false, claimed: bool = false) -> Control:
	var container: Control
	if compact:
		var vbox := VBoxContainer.new()
		vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		vbox.add_theme_constant_override("separation", 4)
		vbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		container = vbox
	else:
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 8)
		flow.add_theme_constant_override("v_separation", 6)
		flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		container = flow

	var font_sz: int = 14 if compact else 15
	var pad_h: float = 8.0 if compact else 10.0
	var pad_v: float = 3.0 if compact else 5.0
	var icon_sz: float = 13.0 if compact else 15.0
	var diamond_sz: float = 10.0 if compact else 11.0

	for raw: Variant in rewards:
		if not (raw is Dictionary):
			continue
		var r: Dictionary = raw as Dictionary
		var rtype: String = String(r.get("type", "")).to_lower()
		var chip: PanelContainer

		match rtype:
			"xp":
				var amount: int = int(r.get("amount", 0))
				var xp_txt: String = "+%d XP" % amount
				var bg: Color = BG_CLAIMED if claimed else Color(UITheme.ACCENT, 0.09)
				var border: Color = BORDER_CLAIMED if claimed else Color(UITheme.ACCENT, 0.48)
				var fg: Color = UITheme.TEXT_DIM if claimed else UITheme.ACCENT
				chip = _make_chip(
					"diamond", xp_txt,
					bg, border, fg, fg,
					UITheme.font_mono, font_sz, diamond_sz, true, 1, pad_h, pad_v
				)
			"xp_boost", "boost":
				var boost_lbl: String = _resolve_reward_label(r, "+XP BOOST")
				var bg: Color = BG_CLAIMED if claimed else Color(UITheme.ACCENT, 0.09)
				var border: Color = BORDER_CLAIMED if claimed else Color(UITheme.ACCENT, 0.55)
				var fg: Color = UITheme.TEXT_DIM if claimed else UITheme.ACCENT
				chip = _make_chip(
					"boost", boost_lbl,
					bg, border, fg, fg,
					UITheme.font_caps, font_sz, icon_sz, true, 1, pad_h, pad_v
				)
			"slot", "entitlement":
				var slot_lbl: String = _resolve_reward_label(r, String(r.get("entitlement_key", "BONUS")).to_upper())
				var bg: Color = BG_CLAIMED if claimed else Color(UITheme.SIGNAL, 0.08)
				var border: Color = BORDER_CLAIMED if claimed else Color(UITheme.SIGNAL, 0.48)
				var fg: Color = UITheme.TEXT_DIM if claimed else UITheme.SIGNAL
				chip = _make_chip(
					"gift", slot_lbl,
					bg, border, fg, fg,
					UITheme.font_caps, font_sz, icon_sz, true, 1, pad_h, pad_v
				)
			_:
				var fallback_lbl: String = String(r.get("item_id", "REWARD")).to_upper()
				var cos_lbl: String = _resolve_reward_label(r, fallback_lbl)
				var bg: Color = BG_CLAIMED if claimed else BG_COSMETIC
				var border: Color = BORDER_CLAIMED if claimed else BORDER_COSMETIC
				var fg: Color = UITheme.TEXT_DIM if claimed else UITheme.TEXT
				chip = _make_chip(
					"trophy", cos_lbl,
					bg, border, fg, fg,
					UITheme.font_caps, font_sz, icon_sz, true, 1, pad_h, pad_v
				)

		if compact:
			chip.size_flags_horizontal = Control.SIZE_SHRINK_END
		container.add_child(chip)

	return container


## Pahlı kehribar bildirim sayacı rozeti (`diamond` + mono sayı). `count <= 0` ise gizli başlar.
static func make_amber_badge(count: int = 0) -> PanelContainer:
	var badge := PanelContainer.new()
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.add_theme_stylebox_override(
		"panel",
		UITheme.style(Color(UITheme.ACCENT, 0.14), CHIP_RADIUS, UITheme.ACCENT, 2, 8.0, 3.0)
	)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(row)

	var dot: Control = ICONS.make("diamond", 10.0, UITheme.ACCENT)
	row.add_child(dot)

	var lbl := UITheme.label("", 14, UITheme.ACCENT, UITheme.font_mono)
	lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(lbl)

	badge.set_meta(BADGE_META_LABEL, lbl)
	update_amber_badge(badge, count)
	return badge


## Kehribar bildirim sayacını günceller: `<= 0` gizler, `1..9` sayıyı, `> 9` ise `"9+"` gösterir.
static func update_amber_badge(badge: PanelContainer, count: int) -> void:
	if badge == null:
		return
	if count <= 0:
		badge.visible = false
		return
	var lbl: Label = badge.get_meta(BADGE_META_LABEL, null) as Label
	if lbl != null:
		lbl.text = "9+" if count > 9 else str(count)
	badge.visible = true


## Sade kehribar elmas nişanı (`IconSet` `"diamond"`).
static func make_diamond_dot(size_px: float = 10.0) -> Control:
	return ICONS.make("diamond", size_px, UITheme.ACCENT)


# ─────────────────────────────────────────────
#  İç Yardımcılar
# ─────────────────────────────────────────────

static func _make_chip(
		icon_id: String,
		text: String,
		bg: Color,
		border: Color,
		text_col: Color,
		icon_col: Color,
		font: Font,
		font_size: int,
		icon_px: float,
		disable_auto_translate: bool,
		border_w: int,
		pad_h: float,
		pad_v: float
) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.add_theme_stylebox_override(
		"panel",
		UITheme.style(bg, CHIP_RADIUS, border, border_w, pad_h, pad_v)
	)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)

	if icon_id != "" and icon_px > 0.0:
		row.add_child(ICONS.make(icon_id, icon_px, icon_col))

	var lbl := UITheme.label(text, font_size, text_col, font)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if disable_auto_translate:
		lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	row.add_child(lbl)

	return panel


static func _filter_matches_value(val: Variant, expected: String) -> bool:
	if val is String:
		return String(val) == expected
	if val is Array:
		var arr: Array = val as Array
		return arr.size() == 1 and String(arr[0]) == expected
	return false


static func _bot_difficulty_key(diff: String) -> String:
	match diff.to_lower():
		"hard": return "ZOR BOT"
		"medium": return "ORTA BOT"
		"easy": return "KOLAY BOT"
	return ""


static func _bot_difficulty_array_summary(diffs: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for item: Variant in diffs:
		var raw: String = String(item).to_lower()
		match raw:
			"easy": parts.append(String(TranslationServer.translate("KOLAY")))
			"medium": parts.append(String(TranslationServer.translate("ORTA")))
			"hard": parts.append(String(TranslationServer.translate("ZOR")))
			_:
				if raw != "":
					parts.append(raw.to_upper())
	if parts.is_empty():
		return ""
	return "%s %s" % ["/".join(parts), String(TranslationServer.translate("BOT"))]


static func _resolve_reward_label(reward: Dictionary, fallback: String) -> String:
	var i18n_raw: Variant = reward.get("label_i18n", null)
	if i18n_raw is Dictionary:
		var d: Dictionary = i18n_raw as Dictionary
		var loc: String = LANG.current()
		if d.has(loc) and String(d[loc]) != "":
			return String(d[loc])
		if d.has("en") and String(d["en"]) != "":
			return String(d["en"])
		if d.has("tr") and String(d["tr"]) != "":
			return String(d["tr"])
		for k: Variant in d.keys():
			if String(d[k]) != "":
				return String(d[k])
	var plain: String = String(reward.get("label", ""))
	if plain != "":
		return plain
	return fallback
