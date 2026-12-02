extends SceneTree
## 第145段: 窓のリサイズの連続中は、ログ全体の描き直し
## (一番重い処理) を後回しにし、落ち着いてから1回だけ
## 最終サイズで描き直す。イーグルアイ表示の描き直しも
## 同じく後回しにする。
## - リサイズ直後の描き直し要求は保留され、落ち着くまで
##   実行されない (画像の合わせ幅が古いまま残る)。
## - 落ち着いた後は描き直しが実行され、行は欠落しない。
## - リサイズと無関係の描き直し要求は従来どおり即座に
##   (次フレームで) 実行される。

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
	var main: Node = Main.new()
	var iso := ProjectSettings.globalize_path("user://stage145_tabs.ini")
	OS.execute("rm", ["-f", iso])
	main.set("_tab_session_path", "user://stage145_tabs.ini")
	var isoc := ProjectSettings.globalize_path("user://stage145_cfg.ini")
	OS.execute("rm", ["-f", isoc])
	main.set("_config_path", "user://stage145_cfg.ini")
	root.add_child(main)
	await process_frame
	await process_frame
	var tab: Variant = main.call("_active_tab")
	var config: Variant = main.get("_config")
	config.log_image_disp = true
	config.ui_style = "old"
	tab.call("apply_ui_style")
	# 画像入りのログを用意する (リサイズ時の描き直し対象)。
	var img := Image.create(40, 60, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 1))
	var tex := ImageTexture.create_from_image(img)
	var url := "http://example.com/stage145.png"
	PhiCharacter.store_image_texture(url, tex)
	tab.set("_log_batching", true)
	tab.log_message("log", "S145_FIRST", "S145_FIRST")
	var raw := "S145_IMG /*img=" + url + "*/"
	tab.log_message("log", PhiTags.plain_text(raw), raw)
	tab.log_message("log", "S145_LAST", "S145_LAST")
	tab.set("_log_batching", false)
	tab.call("_flush_log_batch")
	await process_frame
	# まず通常の描き直しで、画像の合わせ幅を確定させる。
	tab.call("_rebuild_log_view")
	await process_frame
	check(float(tab.get("_img_fit_width")) == tab.log_view.size.x \
		and float(tab.get("_img_fit_width")) > 0.0,
		"initial rebuild sets fit width")
	# リサイズを模す: 合わせ幅を古くし、resized を起こす。
	# 要求は保留され、落ち着くまでは描き直しは予約すら
	# されない (通常経路の予約フラグは立たない)。
	tab.set("_img_fit_width", 1.0)
	tab.log_view.resized.emit()
	# リサイズの信号の中では描き直しは走らず、保留になる
	# (同期的に観測する。フレームを跨ぐと落ち着き判定が
	# 先に進んでしまう)。
	check(float(tab.get("_img_fit_width")) == 1.0,
		"rebuild deferred during resize burst")
	check(not bool(tab.get("_img_rebuild_queued")),
		"no rebuild queued while settling")
	check(bool(tab.get("_log_resize_rebuild_pending")),
		"resize rebuild pending while settling")
	# 落ち着くまで待つ (猶予 250ms + 再確認タイマ 300ms)。
	await create_timer(0.9).timeout
	await process_frame
	check(float(tab.get("_img_fit_width")) == tab.log_view.size.x,
		"rebuild runs after settle at final width")
	check(not bool(tab.get("_img_rebuild_queued")),
		"queue flag cleared after settled rebuild")
	check(not bool(tab.get("_log_resize_rebuild_pending")),
		"resize pending flag cleared after settled rebuild")
	var parsed: String = tab.log_view.get_parsed_text()
	check(parsed.contains("S145_FIRST") and parsed.contains("S145_LAST"),
		"no log lines lost across deferred rebuild")
	# リサイズと無関係の描き直し要求は、従来どおり即座に
	# (次フレームで) 実行される。
	tab.set("_img_fit_width", 2.0)
	tab.call("_queue_log_rebuild")
	await process_frame
	await process_frame
	check(float(tab.get("_img_fit_width")) == tab.log_view.size.x,
		"non-resize rebuild still runs promptly")
	# --- イーグルアイ: リサイズの連続中は描き直しを保留 ---
	var eagle := PhiEagleView.new()
	root.add_child(eagle)
	var cells: Array = []
	for i in range(25):
		cells.append({"chip": 0x2E, "attr": 0})
	eagle.set_event({"width": 5, "height": 5, "cells": cells}, null, "", 1.0)
	eagle.size = Vector2(200, 200)
	await process_frame
	eagle.size = Vector2(260, 260)
	eagle.size = Vector2(320, 320)
	check(eagle.debug_resize_pending(),
		"eagle redraw pending during resize burst")
	await create_timer(0.5).timeout
	check(not eagle.debug_resize_pending(),
		"eagle redraw released after settle")
	print("stage145: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
