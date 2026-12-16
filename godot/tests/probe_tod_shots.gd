extends SceneTree
## 時間帯 (第156段) の表示スクリーンショット撮影用プローブ
## (テストではない)。使い方:
##   xvfb-run -a godot --path . -s tests/probe_tod_shots.gd
## 実クライアント (Main) を起動し、合成場面を朝・昼・夕・夜の
## fixed 色調で PNG 保存する。名前ラベルとコンパスに色調が
## 掛からないことも目視できる。

const OUT_DIR := "/home/hatch/workspace/your_files/"
const Main := preload("res://scripts/main.gd")


func _cells() -> Array:
	var cells: Array = []
	for y in range(11):
		for x in range(11):
			var chip := 0x3A # 草 :
			var attr := 0
			if (x == 1 and y == 1) or (x == 2 and y == 2) \
					or (x == 9 and y == 1) or (x == 8 and y == 2) \
					or (x == 1 and y == 8) or (x == 9 and y == 9):
				chip = 0x54 # 木 T
			if x >= 7 and y >= 6 and x <= 9 and y <= 8:
				chip = 0x5F # 水 _
			if y == 5:
				chip = 0x6F # 道 o
			if x >= 3 and x <= 5 and y >= 7 and y <= 9:
				chip = 0x20 # 床
				if x == 3 or x == 5 or y == 7 or y == 9:
					chip = 0x23 # 壁 #
			if x == 4 and y == 8:
				attr = 0x20 # アイテム overlay
			var cell := {"chip": chip, "attr": attr}
			if y == 3 and x >= 1 and x <= 4:
				cell["edge_d"] = MapView.EDGE_FENCE
			cells.append(cell)
	return cells


func _frame() -> Dictionary:
	return {"type": "map", "size": 11, "dir": 0, "style": "solid",
		"cells": _cells(),
		"chars": [
			{"x": 5, "y": 5, "dir": "B", "name": "Guest",
				"gra": "human", "gigant": "#", "default": 0},
			{"x": 3, "y": 4, "dir": "F", "name": "Villager",
				"gra": "human", "gigant": "#", "default": 0},
			{"x": 7, "y": 4, "dir": "L", "name": "Merchant",
				"gra": "human", "gigant": "#", "default": 0},
		]}


func _init() -> void:
	_run()


func _shot(path: String) -> void:
	await process_frame
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(path)
	print("saved ", path, " ", img.get_size())


func _run() -> void:
	var dir := DirAccess.open("user://")
	if dir != null:
		for f in ["probe_tod_tabs.ini", "probe_tod_main.ini"]:
			if dir.file_exists(f):
				dir.remove(f)
	var main: Node = Main.new()
	main.set("_tab_session_path", "user://probe_tod_tabs.ini")
	main.set("_config_path", "user://probe_tod_main.ini")
	root.add_child(main)
	await process_frame
	await process_frame
	var tab: Node = main.call("_active_tab")
	var mv: Node = tab.get("map_view")
	for child in mv.get_children():
		if child is TextureRect:
			(child as CanvasItem).visible = false # タイトルロゴだけ隠す
	mv.call("set_map", _frame(), tab.get("_assets"), "", {})
	mv.get("compass").visible = true
	# 色味が見えるよう、浮動ログ窓・入力窓・TALK ボタンを隠す。
	for key in ["_log_float", "_input_float", "_talk_button"]:
		var ctl: Variant = tab.get(key)
		if ctl != null:
			(ctl as CanvasItem).visible = false
	for phase in ["morning", "day", "evening", "night"]:
		tab.call("_handle_fx", {"type": "fx", "kind": "tod",
			"mode": "fixed", "phase": phase, "fade": 0})
		await _shot(OUT_DIR + "tod_" + phase + "_20261216.png")
	quit()
