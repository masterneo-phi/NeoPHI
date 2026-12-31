extends SceneTree
## 第174段: ログ色 D 案と窓の不透明度設定 (2027-01-01 ユーザー決定)。
## フロート窓の地は #171b23・既定不透明度85%、青・赤など暗い色
## だけ明るくする。白地の旧スタイルとプレビュー (dark_log=false)
## は従来色のまま。不透明度は 30〜100% で設定に残る。
##
## 使い方: godot --headless --path . -s tests/test_stage174.gd

const Main := preload("res://scripts/main.gd")

var _failures := 0
var _checks := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func check_eq(a: Variant, b: Variant, label: String) -> void:
	_checks += 1
	if a != b:
		_failures += 1
		printerr("FAIL: ", label, " (got ", a, ", want ", b, ")")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# (1) D 案の色表と任意色の底上げ。
	check_eq(PhiTags.DARK_LOG_BG, "#171b23", "s174 ground")
	check_eq(PhiTags.dark_log_color("blue"), "#7aa8ff", "s174 blue")
	check_eq(PhiTags.dark_log_color("red"), "#ff7a6b", "s174 red")
	check_eq(PhiTags.dark_log_color("navy"), "#8b9dff", "s174 navy")
	check_eq(PhiTags.dark_log_color("maroon"), "#d98c74", "s174 maroon")
	check_eq(PhiTags.dark_log_color("green"), "#3fbf5f", "s174 green")
	check_eq(PhiTags.dark_log_color("teal"), "#2fbfae", "s174 teal")
	check_eq(PhiTags.dark_log_color("purple"), "#c792ea", "s174 purple")
	check_eq(PhiTags.dark_log_color("+mp"), "#7aa8ff", "s174 +mp")
	check_eq(PhiTags.dark_log_color("-hp"), "#ff7a6b", "s174 -hp")
	check_eq(PhiTags.dark_log_color("white"), "white", "s174 white untouched")
	check_eq(PhiTags.dark_log_color("#00ffff"), "#00ffff", "s174 bright hex untouched")
	check_eq(PhiTags.dark_log_color("#ffff00"), "#ffff00", "s174 yellow untouched")
	var lifted := PhiTags.dark_log_color("#123456")
	check(PhiTags.dark_log_contrast(Color.html(lifted)) >= 4.5,
		"s174 arbitrary dark hex lifted to 4.5: " + lifted)
	check(PhiTags.dark_log_contrast(Color.html("#7aa8ff")) > 7.0,
		"s174 blue contrast")
	check(PhiTags.dark_log_contrast(Color.html("#ff7a6b")) > 6.5,
		"s174 red contrast")

	# (2) タグ変換は dark_log の時だけ寄せる。
	check_eq(PhiTags.to_bbcode("/*color=blue*/青/*.*/", 16),
		"[color=blue]青[/color]", "s174 preview keeps blue")
	check_eq(PhiTags.to_bbcode("/*color=blue*/青/*.*/", 16, {}, true),
		"[color=#7aa8ff]青[/color]", "s174 dark log blue")
	check_eq(PhiTags.to_bbcode("/*color=+mp*/魔/*.*/", 16, {}, true),
		"[color=#7aa8ff]魔[/color]", "s174 dark log +mp")
	check_eq(PhiTags.to_bbcode("/*color=red*/赤/*.*/", 16, {"red": "#800000"}, true),
		"[color=#d98c74]赤[/color]", "s174 skin colour lifted")
	check_eq(PhiCharacter.tagged_bbcode_line("/*color=red*/赤/*.*/", 16),
		"[color=red]赤[/color]", "s174 dock line keeps red")
	check_eq(PhiCharacter.tagged_bbcode_line("/*color=red*/赤/*.*/", 16, {}, true),
		"[color=#ff7a6b]赤[/color]", "s174 float line red")

	# (3) 設定の既定・往復・範囲。
	var cfg := PhiConfig.new()
	check_eq(cfg.log_window_opacity, 85, "s174 opacity default 85")
	cfg.log_window_opacity = 55
	cfg.save_file("user://stage174_cfg.ini")
	var cfg2 := PhiConfig.new()
	cfg2.load_file("user://stage174_cfg.ini")
	check_eq(cfg2.log_window_opacity, 55, "s174 opacity roundtrip")
	cfg2.reset()
	check_eq(cfg2.log_window_opacity, 85, "s174 opacity reset")
	var raw := ConfigFile.new()
	raw.set_value("Disp", "LogWindowOpacity", 5)
	raw.save("user://stage174_raw.ini")
	var cfg3 := PhiConfig.new()
	cfg3.load_file("user://stage174_raw.ini")
	check_eq(cfg3.log_window_opacity, 30, "s174 opacity clamped low")

	# (4) 実タブ: 起動時の地、設定変更の即時反映、旧スタイルの色。
	for p in ["user://stage174_tabs.ini", "user://stage174_main.ini"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	var main: Node = Main.new()
	main.set("_tab_session_path", "user://stage174_tabs.ini")
	main.set("_config_path", "user://stage174_main.ini")
	root.add_child(main)
	await process_frame
	await process_frame
	var tab: PhiCharacter = main.call("_active_tab")
	main.call("_activate_tab", tab)
	await process_frame
	var config: PhiConfig = main.get("_config")
	tab.map_view.size = Vector2(1380, 700)
	config.ui_style = "new"
	tab.apply_ui_style()
	var log_float := tab.get("_log_float") as PanelContainer
	var input_float := tab.get("_input_float") as PanelContainer
	var lbox := log_float.get_theme_stylebox("panel") as StyleBoxFlat
	var ibox := input_float.get_theme_stylebox("panel") as StyleBoxFlat
	check_eq(lbox.bg_color.to_html(false), "171b23", "s174 log ground at startup")
	check(absf(lbox.bg_color.a - 0.85) < 0.01, "s174 log opacity 85 at startup")
	check(absf(ibox.bg_color.a - 0.85) < 0.01, "s174 chat opacity 85 at startup")
	check(str(tab.call("time_prefix_bbcode", "21:41")).contains("[color=#2fbfae]"),
		"s174 float time colour")
	config.log_window_opacity = 50
	tab.apply_log_window_opacity()
	check(absf(lbox.bg_color.a - 0.50) < 0.01, "s174 opacity change applies to log")
	check(absf(ibox.bg_color.a - 0.50) < 0.01, "s174 opacity change applies to chat")
	# 設定ダイアログに不透明度の行があり、現在値が入る。
	main.call("_show_display_size_dialog")
	var spin := main.get("_display_log_opacity_spin") as SpinBox
	check(spin != null and int(spin.value) == 50, "s174 dialog shows opacity")
	check(spin != null and spin.min_value == 30.0 and spin.max_value == 100.0,
		"s174 dialog opacity range")
	# 旧スタイルへ切り替えると時刻色は従来の teal に戻る。
	config.ui_style = "old"
	tab.apply_ui_style()
	check(str(tab.call("time_prefix_bbcode", "21:41")).contains("[color=#008080]"),
		"s174 dock time colour unchanged")
	config.ui_style = "new"
	tab.apply_ui_style()
	check(str(tab.call("time_prefix_bbcode", "21:41")).contains("[color=#2fbfae]"),
		"s174 float time colour after switch back")
	check(absf(lbox.bg_color.a - 0.50) < 0.01,
		"s174 opacity survives style switch")

	print("test_stage174: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
