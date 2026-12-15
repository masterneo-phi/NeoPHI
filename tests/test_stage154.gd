extends SceneTree
## 第154段のテスト: オートマッピング縮小マップのサイズ調整。
## - 既定 256px、128〜512px の範囲で設定に保存される。
## - 表示メニュー「オートマッピングのサイズ...」から開き、
##   スライダーでその場でプレビュー、キャンセルで元に戻り、
##   確定で全タブへ反映されて保存される。
## - 地図領域が狭い時やログ窓と重なる時も領域内へ収まる。
##
## 使い方: godot --headless --path . -s tests/test_stage154.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

const Main := preload("res://scripts/main.gd")

var _checks := 0
var _failures := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func check_eq(a: Variant, b: Variant, label: String) -> void:
	_checks += 1
	if a != b:
		_failures += 1
		printerr("FAIL: ", label, " (got ", str(a), ", want ", str(b), ")")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_config_and_rect()
	await _test_dialog()
	print("test_stage154: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)


func _test_config_and_rect() -> void:
	var cfg := PhiConfig.new()
	check_eq(cfg.automap_size, 256, "automap size defaults to 256")
	cfg.automap_size = 352
	var path := "user://stage154_cfg.ini"
	check(cfg.save_file(path), "config save")
	var cfg2 := PhiConfig.new()
	check(cfg2.load_file(path), "config load")
	check_eq(cfg2.automap_size, 352, "automap size persists")
	cfg2.reset()
	check_eq(cfg2.automap_size, 256, "reset restores automap size")

	# 範囲外の設定値は読み込み時に収める。
	var bad := ConfigFile.new()
	bad.set_value("Map", "AutoMapSize", 9999)
	bad.save(path)
	var cfg3 := PhiConfig.new()
	cfg3.load_file(path)
	check_eq(cfg3.automap_size, PhiConfig.MAX_AUTOMAP_SIZE,
		"oversize config clamped")
	bad.set_value("Map", "AutoMapSize", 1)
	bad.save(path)
	cfg3.load_file(path)
	check_eq(cfg3.automap_size, PhiConfig.MIN_AUTOMAP_SIZE,
		"undersize config clamped")

	check_eq(PhiActions.kind_of("AutoMapSize"), "automap-size-dialog",
		"size action kind")
	check(PhiActions.enabled_when("AutoMapSize", false),
		"size action enabled offline")
	var items: Array = []
	for menu in PhiActions.MENUS:
		if str(menu.get("name", "")) == "表示":
			items = menu["items"]
	check_eq(items.find("AutoMapSize"), items.find("AutoMap") + 1,
		"size action follows automap toggle")
	check_eq(items.find("AutoMapList"), items.find("AutoMapSize") + 1,
		"list follows size action")

	# 希望サイズどおり右上へ置ける。
	var rect := MapView.automap_rect_for(Vector2(1280, 1024), 352, Rect2())
	check_eq(rect, Rect2(1280 - 352 - 8, 8, 352, 352),
		"requested size at top right")
	# 狭い領域では領域へ収まる大きさまでだけ縮む。
	rect = MapView.automap_rect_for(Vector2(500, 400), 512, Rect2())
	check_eq(rect.size, Vector2(384, 384),
		"large size shrinks only to fit narrow view")
	check(rect.position.x >= 8 and rect.end.x <= 492.01
		and rect.end.y <= 392.01, "shrunk rect stays inside narrow view")
	# ログ窓と重なる時は左へ逃げる。
	rect = MapView.automap_rect_for(Vector2(1280, 1024), 256,
		Rect2(900, 8, 372, 300))
	check_eq(rect.position.x, 900 - 256 - 8, "avoid log window to left")
	# 左にも下にも入らない巨大なログ窓でも画面外へ出ない。
	rect = MapView.automap_rect_for(Vector2(640, 480), 352,
		Rect2(180, 8, 452, 452))
	check(rect.position.x >= 8 and rect.position.y >= 8
		and rect.end.x <= 632.01 and rect.end.y <= 472.01,
		"rect stays inside view when avoidance impossible")
	check_eq(MapView.automap_rect_for(Vector2(60, 60), 256, Rect2()),
		Rect2(), "tiny view hides minimap")


func _test_dialog() -> void:
	var main: Node = Main.new()
	var tab_path := "user://stage154_start.ini"
	var cfg_path := "user://stage154_main_cfg.ini"
	OS.execute("rm", ["-f", ProjectSettings.globalize_path(tab_path)])
	OS.execute("rm", ["-f", ProjectSettings.globalize_path(cfg_path)])
	main.set("_tab_session_path", tab_path)
	main.set("_config_path", cfg_path)
	root.add_child(main)
	await process_frame
	await process_frame
	var tab: Variant = main.call("_active_tab")
	var mv: Variant = tab.get("map_view")
	var config: PhiConfig = main.get("_config")
	check_eq(config.automap_size, 256, "main config default size")
	check_eq(mv.get("automap_size"), 256.0, "map view default size")

	# 開いてスライダーを動かすと、設定を変えずにプレビューする。
	main.call("_do_action", "AutoMapSize")
	await process_frame
	var dialog: ConfirmationDialog = main.get("_automap_size_dialog")
	var slider: HSlider = main.get("_automap_size_slider")
	var spin: SpinBox = main.get("_automap_size_spin")
	check(dialog != null and dialog.visible, "size dialog opens")
	check_eq(int(slider.value), 256, "slider starts at current size")
	slider.value = 400
	await process_frame
	check_eq(int(spin.value), 400, "spin follows slider")
	check_eq(mv.get("automap_size"), 400.0, "preview reaches map view")
	check_eq(config.automap_size, 256, "preview does not change config")

	# キャンセルで元の大きさへ戻る。
	dialog.canceled.emit()
	await process_frame
	check(not dialog.visible, "cancel hides dialog")
	check_eq(mv.get("automap_size"), 256.0, "cancel restores preview")
	check_eq(config.automap_size, 256, "cancel keeps config")

	# 数値欄から変えて確定すると、反映されて保存される。
	main.call("_do_action", "AutoMapSize")
	await process_frame
	spin.value = 352
	await process_frame
	check_eq(int(slider.value), 352, "slider follows spin")
	check_eq(mv.get("automap_size"), 352.0, "spin preview reaches map view")
	dialog.confirmed.emit()
	dialog.hide()
	await process_frame
	check_eq(config.automap_size, 352, "confirm changes config")
	check_eq(mv.get("automap_size"), 352.0, "confirm keeps map size")
	var saved := PhiConfig.new()
	check(saved.load_file(cfg_path), "saved config loads")
	check_eq(saved.automap_size, 352, "confirm persists size")

	main.queue_free()
	await process_frame
