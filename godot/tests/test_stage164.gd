extends SceneTree
## 第164段のテスト: 新マップ 21x15 (中央7x7・端追従) の最終仕様。
## - 地図モードは 7x7 / 11x11 / 新マップ 21x15 の3つだけ。
##   5x5 はメニュー・ツールバー・キー・設定選択から廃止し、
##   旧 MapSize=40 は 7x7 へ、旧 DeadZoneCamera=true は
##   新マップ希望 (315) へ移行する。独立トグルは無い。
## - ログイン・登録後・世界移動ではまず 7x7 で入り、希望が
##   11 なら size=121、新マップなら size=315 を送る。
## - 315 要求にサーバが size=121 と返したら未対応としてその
##   接続では 11x11 へ落とす (希望は保持し、次で再試行)。
## - 古いサーバが 315 を無視して 7x7 のままなら、再送後に
##   11x11 要求へフォールバックする。
## - 新マップは北固定専用。回転を選ぶと 11x11 回転表示へ
##   落ち、北固定へ戻すと希望が新マップなら再要求する。
## - #m315 C/M/H/E/O/. を w=21,h=15,size=11,selfCell として
##   読む。カメラ移動量0では地図固定で自キャラだけ滑らせ、
##   端追従では出た軸だけ地図を1マス滑らせる。snap は滑らせない。
##
## 使い方: godot --headless --path . -s tests/test_stage164.gd

const Main := preload("res://scripts/main.gd")

var _checks := 0
var _failures := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func _cells(shift_x: int, shift_y: int = 0) -> Array:
	## 列・行ごとに違うチップ。カメラが (shift_x, shift_y) 動いた絵。
	var out: Array = []
	for y in range(15):
		for x in range(21):
			out.append({"chip": 0x41 + ((x + shift_x + (y + shift_y) * 3) % 20),
				"attr": 0})
	return out


func _ev(shift_x: int, self_x: int, delta_x: int, snap: bool,
		shift_y: int = 0, self_y: int = 7, delta_y: int = 0) -> Dictionary:
	return {"size": 11, "w": 21, "h": 15, "cells": _cells(shift_x, shift_y),
		"selfCell": {"x": self_x, "y": self_y},
		"camDelta": {"x": delta_x, "y": delta_y}, "camSnap": snap}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_config()
	_test_actions()
	_test_login_lines()
	_test_parser_and_view()
	await _test_negotiation()
	print("stage164: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)


func _test_config() -> void:
	check(PhiConfig.new().map_size == 315,
		"s164 default map size is new map 315")
	var path := OS.get_temp_dir().path_join("neophi_stage164_config.ini")
	# 旧 5x5 (MapSize=40) は 7x7 へ移行する。
	var old := ConfigFile.new()
	old.set_value("Map", "MapSize", 40)
	old.save(path)
	var cfg := PhiConfig.new()
	check(cfg.load_file(path), "s164 old config loads")
	check(cfg.map_size == 57, "s164 MapSize=40 migrates to 57")
	# 旧デッドゾーンカメラ on は新マップ希望へ移行する。
	var old2 := ConfigFile.new()
	old2.set_value("Map", "MapSize", 121)
	old2.set_value("Map", "DeadZoneCamera", true)
	old2.save(path)
	var cfg2 := PhiConfig.new()
	check(cfg2.load_file(path), "s164 deadzone config loads")
	check(cfg2.map_size == 315, "s164 DeadZoneCamera=true migrates to 315")
	# 新マップ希望は保存・復元でき、旧キーは書き戻さない。
	check(cfg2.save_file(path), "s164 config save")
	var text := FileAccess.get_file_as_string(path)
	check(text.contains("MapSize=315"), "s164 saved MapSize=315")
	check(not text.contains("DeadZoneCamera"), "s164 DeadZoneCamera not saved")
	var cfg3 := PhiConfig.new()
	check(cfg3.load_file(path) and cfg3.map_size == 315,
		"s164 MapSize=315 roundtrip")
	DirAccess.remove_absolute(path)


func _test_actions() -> void:
	check(PhiActions.get_action("M5x5").is_empty(), "s164 M5x5 action removed")
	check(PhiActions.get_action("DeadZoneCamera").is_empty(),
		"s164 DeadZoneCamera toggle removed")
	var def: Dictionary = PhiActions.get_action("M21x15")
	check(str(def.get("caption", "")) == "新マップ 21x15",
		"s164 M21x15 caption")
	check(str(def.get("send", "")) == "#ex-map size=315",
		"s164 M21x15 sends size=315")
	var disp: Array = []
	for menu in PhiActions.MENUS:
		if str(menu.get("name", "")) == "表示":
			disp = menu.get("items", [])
	check(disp.has("M21x15") and disp.has("M11x11") and disp.has("M7x7"),
		"s164 disp menu has three map modes")
	check(not disp.has("M5x5") and not disp.has("DeadZoneCamera"),
		"s164 disp menu has no 5x5 / deadzone toggle")
	check(not PhiActions.TOOLBAR.has("M5x5"), "s164 toolbar has no M5x5")
	check(PhiActions.TOOLBAR.has("M21x15"),
		"s164 toolbar has M21x15")
	check(PhiKeys.key_send("Digit5", true, false, true) == "",
		"s164 Shift+Alt+5 removed")
	check(PhiKeys.key_send("Numpad5", true, false, true) == "",
		"s164 Shift+Alt+Numpad5 removed")
	check(PhiKeys.key_send("Digit7", true, false, true) == "#ex-map size=57",
		"s164 Shift+Alt+7 stays")
	check(PhiKeys.key_send("Digit9", true, false, true) == "#ex-map size=121",
		"s164 Shift+Alt+9 stays")


func _test_login_lines() -> void:
	# 接続時はまず 7x7。deadzone 申告はもう送らない。
	var lines := PhiSession.login_lines("guest", 57, "solid")
	check(lines.has("#ex-map size=57"), "s164 login enters at 7x7")
	check(not lines.has("#ex-switch deadzone=1"),
		"s164 login has no deadzone declaration")
	var reg := PhiSession.post_register_lines(57, "solid")
	check(reg.has("#ex-map size=57"), "s164 post-register enters at 7x7")
	check(not reg.has("#ex-switch deadzone=1"),
		"s164 post-register has no deadzone declaration")
	# 世界移動の到着バーストも、前の世界で 315 でもまず 7x7。
	var s := PhiSession.new()
	s.desired_map_size = 315
	s.map_size = 315
	s.set("_dst_tcp", StreamPeerTCP.new())
	s.set("_transfer_host", "127.0.0.1")
	s.set("_transfer_port", 20017)
	s.call("_complete_transfer")
	var out := Cp932.decode(s.get("_out_buffer"))
	check(out.contains("#ex-map size=57"), "s164 transfer enters at 7x7")
	check(not out.contains("#ex-map size=315"),
		"s164 transfer does not ask 315 in the burst")
	check(s.map_size == 57 and s.desired_map_size == 315,
		"s164 transfer keeps desire, resets current")


func _test_parser_and_view() -> void:
	# サーバの実寸返事はイベントになる。
	var reply_parser := PhiParser.new()
	var replies := reply_parser.feed("#ex-map size=121".to_ascii_buffer())
	check(replies.size() == 1 and str(replies[0].get("type", "")) == "mapSizeReply"
		and int(replies[0].get("size", 0)) == 121, "s164 size reply parsed")

	# パーサ: C + M + H + E + O + 終端で 21x15 イベントになる。
	var parser := PhiParser.new()
	parser.feed("#m315 C 12 7 1 0 0".to_ascii_buffer())
	var m := PackedByteArray()
	m.append_array("#m315 M F 00000000:".to_ascii_buffer())
	for i in range(315):
		m.append(0x2E)
		m.append(0x08)
	m.append_array(" \n".to_ascii_buffer())
	parser.feed(m)
	var hline := PackedByteArray()
	hline.append_array("#m315 H ".to_ascii_buffer())
	for i in range(315):
		hline.append(0x30 + (1 if i == 0 else 0))
	parser.feed(hline)
	var eline := PackedByteArray()
	eline.append_array("#m315 E ".to_ascii_buffer())
	for i in range(315):
		eline.append_array("=0".to_ascii_buffer() if i == 0 else "00".to_ascii_buffer())
	parser.feed(eline)
	# O 行: 右下隅 (20,14) のキャラ。欄は #m121 O と同じ並び。
	var oline := "#m315 O C0001:20 14 F %-31s 00 %-15s # 00 000000 \n" % ["Tester", "human"]
	parser.feed(oline.to_ascii_buffer())
	var evs := parser.feed("#m315 .".to_ascii_buffer())
	check(evs.size() == 1, "s164 map event")
	if evs.size() == 1:
		var ev: Dictionary = evs[0]
		check(MapView.grid_dims(ev) == Vector2i(21, 15), "s164 dims 21x15")
		check(int(ev.get("size", 0)) == 11, "s164 size stays 11")
		check(MapView.self_cell_of(ev) == Vector2i(12, 7), "s164 selfCell")
		check(int(ev["camDelta"]["x"]) == 1, "s164 camDelta east 1")
		check(not bool(ev["camSnap"]), "s164 not snap")
		check((ev["cells"] as Array).size() == 315, "s164 315 cells")
		check(int(ev["cells"][0].get("height", 0)) != 0, "s164 height row")
		check(int(ev["cells"][0].get("edge_r", 0)) != 0, "s164 edge row")
		var chars: Array = ev.get("chars", [])
		check(chars.size() == 1 and int(chars[0].get("x", -1)) == 20
			and int(chars[0].get("y", -1)) == 14, "s164 O line corner")

	var v := MapView.new()
	# 自由範囲内: 地図固定、自キャラだけ東へ滑る。
	v._event = _ev(0, 10, 0, false)
	v._detect_scroll(_ev(0, 11, 0, false))
	check(v._prev_cells.is_empty(), "s164 deadzone keeps map fixed")
	check(v._self_sliding and v._self_slide_from == Vector2(-1, 0),
		"s164 self slides east")
	check(v._scroll_t == 0.0, "s164 self slide starts")
	# 端追従: 自キャラ画面位置は端 (12) のまま、カメラ東1マス。
	v._event = _ev(0, 12, 0, false)
	v._detect_scroll(_ev(1, 12, 1, false))
	check(v._deadzone_scroll and v._scroll_from == Vector2(1, 0),
		"s164 edge follow slides map 1: %s" % str(v._scroll_from))
	check(v._dz_self_counter == Vector2(-1, 0),
		"s164 self stays at edge: %s" % str(v._dz_self_counter))
	check(not v._prev_cells.is_empty(), "s164 edge follow keeps prev cells")
	# 縦の端追従も同じ。
	v._event = _ev(0, 10, 0, false, 0, 9, 0)
	v._detect_scroll(_ev(0, 10, 0, false, 1, 9, 1))
	check(v._deadzone_scroll and v._scroll_from == Vector2(0, 1)
		and v._dz_self_counter == Vector2(0, -1),
		"s164 vertical edge follow")
	# snap: 滑らせない。
	v._event = _ev(0, 10, 0, false)
	v._detect_scroll(_ev(4, 10, 0, true))
	check(v._scroll_t == 1.0 and v._prev_cells.is_empty(), "s164 snap no slide")


func _test_negotiation() -> void:
	var main: Node = Main.new()
	for p in ["user://stage164_tabs.ini", "user://stage164_cfg.ini"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	main.set("_tab_session_path", "user://stage164_tabs.ini")
	main.set("_config_path", "user://stage164_cfg.ini")
	root.add_child(main)
	await process_frame
	await process_frame
	var tab: Variant = main.call("_active_tab")
	var session: Variant = tab.get("session")
	var queue: Array = session.get("_send_queue")
	session.set("_state", "open")

	# (1) 新マップ希望: まず 7x7 で入り、落ち着いてから 315。
	session.desired_map_size = 315
	session.map_size = 57
	session.map_style = "solid"
	tab.set("_map_dim_now", 7)
	tab.set("_map_w_now", 7)
	tab.set("_map_h_now", 7)
	tab.call("_on_bigmap_session_opened")
	queue.clear()
	tab.call("_check_bigmap_watchdog", 1000)
	check(session.map_size == 57, "s164 upgrade waits to settle")
	tab.call("_check_bigmap_watchdog", 1800)
	check(session.map_size == 315 and queue.has("#ex-map size=315"),
		"s164 upgrade asks size=315")

	# (2) サーバが size=121 と返したら未対応: この接続では
	# 11x11 へ落ち、希望 315 は保持する。送り直しはしない。
	queue.clear()
	tab.call("_on_event", {"type": "mapSizeReply", "size": 121})
	check(session.map_size == 121, "s164 reply 121 drops to 11x11")
	check(bool(tab.get("_newmap_fell_back")), "s164 newmap fallback latched")
	check(session.desired_map_size == 315, "s164 desire kept after fallback")
	check(queue.is_empty(), "s164 no resend after reply 121")
	tab.set("_map_dim_now", 11)
	tab.set("_map_w_now", 11)
	tab.set("_map_h_now", 11)
	tab.call("_check_bigmap_watchdog", 100000)
	check(session.map_size == 121, "s164 stays 11x11 on this connection")

	# (3) 次の世界 (接続の仕切り直し) では新マップを再試行する。
	session.map_size = 57
	tab.set("_map_dim_now", 7)
	tab.set("_map_w_now", 7)
	tab.set("_map_h_now", 7)
	tab.call("_on_bigmap_session_opened")
	check(not bool(tab.get("_newmap_fell_back")),
		"s164 fallback cleared on next world")
	queue.clear()
	tab.call("_check_bigmap_watchdog", 2000)
	tab.call("_check_bigmap_watchdog", 2800)
	check(session.map_size == 315 and queue.has("#ex-map size=315"),
		"s164 retries 315 on next world")

	# (4) 古いサーバが 315 を無視して 7x7 のまま: 再送を
	# 尽くしたら 11x11 要求へフォールバックする。
	queue.clear()
	for t in [2801, 4301, 4302, 5802]:
		tab.call("_check_bigmap_watchdog", t)
	check(session.map_size == 315, "s164 still retrying 315")
	tab.call("_check_bigmap_watchdog", 5803)
	tab.call("_check_bigmap_watchdog", 7303)
	check(session.map_size == 121, "s164 ignored 315 falls back to 121")
	check(queue.has("#ex-map size=121"), "s164 fallback asks size=121")
	check(session.desired_map_size == 315,
		"s164 desire kept after ignore fallback")

	# (5) メニューで新マップを選ぶと北固定になって 315 を
	# 要求し、設定にも希望として残る。
	main.get("_config").map_size = 121
	main.get("_config").map_style = "turn"
	session.desired_map_size = 121
	session.map_style = "turn"
	session.map_size = 121
	queue.clear()
	main.call("_do_action", "M21x15")
	check(queue == ["#ex-map style=solid", "#ex-map size=315"],
		"s164 pick new map: solid then 315: %s" % str(queue))
	check(main.get("_config").map_size == 315
		and main.get("_config").map_style == "solid",
		"s164 pick new map remembered")

	# (6) 回転を選ぶと 11x11 回転表示へ落ち、希望は残る。
	# 北固定へ戻すと新マップを再要求する。
	tab.set("_map_dim_now", 11)
	tab.set("_map_w_now", 21)
	tab.set("_map_h_now", 15)
	queue.clear()
	main.call("_do_action", "MTurn")
	check(queue == ["#ex-map size=121", "#ex-map style=turn"],
		"s164 turn drops to 11x11 turn: %s" % str(queue))
	check(main.get("_config").map_size == 315
		and main.get("_config").map_style == "turn",
		"s164 turn keeps new map desire")
	check(session.map_size == 121, "s164 turn effective is 121")
	queue.clear()
	main.call("_do_action", "MSolid")
	check(queue == ["#ex-map style=solid", "#ex-map size=315"],
		"s164 solid re-asks 315: %s" % str(queue))
	check(session.map_size == 315, "s164 solid effective is 315")

	# (7) 11x11 希望の接続は 7x7 から 121 へ昇格する (回帰)。
	session.desired_map_size = 121
	session.map_size = 57
	session.map_style = "solid"
	tab.set("_map_dim_now", 7)
	tab.set("_map_w_now", 7)
	tab.set("_map_h_now", 7)
	tab.call("_on_bigmap_session_opened")
	queue.clear()
	tab.call("_check_bigmap_watchdog", 1000)
	tab.call("_check_bigmap_watchdog", 1800)
	check(session.map_size == 121 and queue.has("#ex-map size=121"),
		"s164 11x11 desire upgrades to 121")

	session.set("_state", "idle")
	main.queue_free()
