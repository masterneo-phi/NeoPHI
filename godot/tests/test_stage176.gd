extends SceneTree
## 第176段: Hi の H 復帰・地名表示の固定サイズ・裸の画像 URL。
## - H (修飾なし) と Alt+H の両方で hi。チャット欄フォーカス時は
##   handle_key が文字入力に譲る (既存の (7) が担う)。
## - 世界名ヘッダーは倍率連動でなくメニュー文字サイズ固定
##   (11x11 以上で倍率が下がり読めなくなる報告)。
## - 看板の裸の画像 URL (Metro_Map.png) もログに画像で出る。

const Main := preload("res://scripts/main.gd")

var _checks := 0
var _failures := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	check(PhiKeys.key_send("KeyH") == "hi", "H sends hi")
	check(PhiKeys.key_send("KeyH", false, false, true) == "hi", "Alt+H sends hi")
	var bare := PhiImages.inline_spans(
		"地図 http://www.tofup.net/metro/img_box/Metro_Map.png です http://h.example/page.html")
	check(bare.size() == 1, "bare image url span only")
	check(str(bare[0]["url"]) == "http://www.tofup.net/metro/img_box/Metro_Map.png",
		"bare span url")
	check(PhiImages.inline_spans("/*img=http://h.example/a.png*/").size() == 1,
		"tag span not doubled")

	var main: Node = Main.new()
	for p in ["user://stage176_tabs.ini", "user://stage176_cfg.ini"]:
		OS.execute("rm", ["-f", ProjectSettings.globalize_path(p)])
	main.set("_tab_session_path", "user://stage176_tabs.ini")
	main.set("_config_path", "user://stage176_cfg.ini")
	root.add_child(main)
	await process_frame
	await process_frame
	var tab: Variant = main.call("_active_tab")
	var config: Variant = main.get("_config")
	config.log_image_disp = true
	config.ui_style = "old"
	tab.call("apply_ui_style")
	tab.log_view.custom_minimum_size = Vector2(600, 200)
	# 地名ヘッダーはメニューサイズ。倍率を下げても縮まない。
	tab.map_view.zoom = 1
	tab.call("refresh_ui_font_size")
	check(tab.world_header.get_theme_font_size("font_size") == config.menu_font_size,
		"world header uses menu font size at zoom 1")
	# 裸 URL の取得済み画像がログ行内に出る。
	var img := Image.create(40, 120, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0.6, 0))
	var url := "http://www.tofup.net/metro/img_box/Metro_Map.png"
	PhiCharacter.store_image_texture(url, ImageTexture.create_from_image(img))
	await process_frame
	var h0: int = tab.log_view.get_content_height()
	tab.log_message("log", "地図 " + url, "地図 " + url)
	await process_frame
	check(tab.log_view.get_content_height() >= h0 + 100,
		"bare image url embedded inline")
	var entry: Dictionary = tab.get("_log_lines").back()
	check((entry["imgs"] as Array).has(url), "entry records bare url")
	print("stage176: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
