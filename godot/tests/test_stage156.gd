extends SceneTree
## 第156段のテスト: 時間帯 (朝・昼・夕・夜) 対応。
## - 申告 (#ex-switch tod=1) がログイン/新規作成後/世界移動後の
##   再申告の行に入る。
## - パーサが #fx tod auto/off/fixed/flow/clock をイベント化し、
##   読めない形と未知の #fx 種別を捨てる。
## - 固定スケジュール (朝06-09/昼09-16/夕16-19/夜19-翌06) の
##   境界判定と、境界60秒クロスフェード。
## - fade 補間、flow 補間 (elapsed/then auto・hold)、clock の
##   仮想時計進行、単調時計からの外挿 (寝て復帰しても現在時刻
##   から判定できること)。
## - 再描画判定 (フェード中・境界跨ぎ・flow 進行中だけ続く)。
## - 切断・世界移動で昼 (無色) へリセットされる。
## ネットワーク無しで検証する。
##
## 使い方: godot --headless --path . -s tests/test_stage156.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

var _checks := 0
var _failures := 0

const MORNING := Color(0.79, 0.84, 0.92)
const DAY := Color(1.0, 1.0, 1.0)
const EVENING := Color(1.03, 0.72, 0.51)
const NIGHT := Color(0.23, 0.31, 0.53)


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


func check_color(c: Color, want: Color, label: String) -> void:
	_checks += 1
	if absf(c.r - want.r) > 0.001 or absf(c.g - want.g) > 0.001 \
			or absf(c.b - want.b) > 0.001:
		_failures += 1
		printerr("FAIL: ", label, " (got ", str(c), ", want ", str(want), ")")


func _avg(a: Color, b: Color) -> Color:
	return Color((a.r + b.r) / 2.0, (a.g + b.g) / 2.0, (a.b + b.b) / 2.0)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_declare_and_parser()
	_test_schedule()
	_test_fade_flow_clock()
	await _test_tab()
	print("test_stage156: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)


func _test_declare_and_parser() -> void:
	var lines := PhiSession.login_lines("X")
	check(lines.has("#ex-switch tod=1"), "login_lines に tod=1 の申告")
	check(lines.find("#ex-switch tod=1") > lines.find("#ex-switch scene=1"),
		"login_lines で tod は scene の後")
	check(PhiSession.login_lines(null).has("#ex-switch tod=1"),
		"login_lines (世界移動後) に tod=1 の申告")
	var post := PhiSession.post_register_lines()
	check(post.has("#ex-switch tod=1"), "post_register_lines に tod=1 の申告")
	check(post.find("#ex-switch tod=1") > post.find("#ex-switch scene=1"),
		"post_register_lines で tod は scene の後")

	var parser := PhiParser.new()
	var evs := parser.feed(Cp932.encode("#fx tod auto 43200 1000"))
	check(evs.size() == 1 and evs[0].get("type") == "fx"
		and evs[0].get("kind") == "tod" and evs[0].get("mode") == "auto"
		and int(evs[0].get("sec", -1)) == 43200
		and int(evs[0].get("fade", -1)) == 1000, "#fx tod auto イベント")
	evs = parser.feed(Cp932.encode("#fx tod off 500"))
	check(evs.size() == 1 and evs[0].get("mode") == "off"
		and int(evs[0].get("fade", -1)) == 500, "#fx tod off イベント")
	evs = parser.feed(Cp932.encode("#fx tod fixed night 3000"))
	check(evs.size() == 1 and evs[0].get("mode") == "fixed"
		and evs[0].get("phase") == "night"
		and int(evs[0].get("fade", -1)) == 3000, "#fx tod fixed イベント")
	evs = parser.feed(Cp932.encode(
		"#fx tod flow 64800 2000 10000 hold evening night"))
	check(evs.size() == 1 and evs[0].get("mode") == "flow"
		and int(evs[0].get("sec", -1)) == 64800
		and int(evs[0].get("elapsed", -1)) == 2000
		and int(evs[0].get("dur", -1)) == 10000
		and evs[0].get("then") == "hold"
		and (evs[0].get("phases", []) as Array) == ["evening", "night"],
		"#fx tod flow イベント")
	evs = parser.feed(Cp932.encode(
		"#fx tod flow 21600 0 60000 auto night morning day"))
	check(evs.size() == 1 and evs[0].get("then") == "auto"
		and (evs[0].get("phases", []) as Array).size() == 3,
		"#fx tod flow 3フェーズ")
	evs = parser.feed(Cp932.encode("#fx tod clock 64800 0"))
	check(evs.size() == 1 and evs[0].get("mode") == "clock"
		and int(evs[0].get("sec", -1)) == 64800, "#fx tod clock イベント")
	evs = parser.feed(Cp932.encode("#fx tod auto 86400 0"))
	check(evs.size() == 1 and int(evs[0].get("sec", -1)) == 0,
		"sec=86400 は0時に正規化")

	# 読めない形は捨てる。
	for bad in ["#fx tod", "#fx tod maybe 0", "#fx tod auto 43200",
			"#fx tod auto -1 0", "#fx tod auto 86401 0",
			"#fx tod auto 43200 -5", "#fx tod auto noon 0",
			"#fx tod off", "#fx tod off 0 extra",
			"#fx tod fixed dusk 0", "#fx tod fixed night",
			"#fx tod flow 0 0 1000 hold night",
			"#fx tod flow 0 0 1000 later evening night",
			"#fx tod flow 0 0 1000 hold evening dusk",
			"#fx tod flow 0 -1 1000 hold evening night",
			"#fx tod clock 90000 0"]:
		check(parser.feed(Cp932.encode(bad)).is_empty(),
			"不正な tod は無視: " + bad)
	# 未知の #fx 種別は従来どおり無視。既存 kind は壊れない。
	check(parser.feed(Cp932.encode("#fx nosuch 1 2")).is_empty(),
		"未知の #fx 種別は無視")
	evs = parser.feed(Cp932.encode("#fx scene on"))
	check(evs.size() == 1 and evs[0].get("kind") == "scene",
		"#fx scene は従来どおり")


func _test_schedule() -> void:
	# 境界の前後 (06:00/09:00/16:00/19:00)。
	check_eq(MapView.tod_phase_at(21599.0), "night", "05:59:59 は夜")
	check_eq(MapView.tod_phase_at(21600.0), "morning", "06:00 は朝")
	check_eq(MapView.tod_phase_at(32399.0), "morning", "08:59:59 は朝")
	check_eq(MapView.tod_phase_at(32400.0), "day", "09:00 は昼")
	check_eq(MapView.tod_phase_at(57599.0), "day", "15:59:59 は昼")
	check_eq(MapView.tod_phase_at(57600.0), "evening", "16:00 は夕")
	check_eq(MapView.tod_phase_at(68399.0), "evening", "18:59:59 は夕")
	check_eq(MapView.tod_phase_at(68400.0), "night", "19:00 は夜")
	check_eq(MapView.tod_phase_at(0.0), "night", "00:00 は夜")
	check_eq(MapView.tod_phase_at(86400.0 + 43200.0), "day",
		"86400 を超えても正規化")

	# フェーズ色そのもの。
	check_color(MapView.tod_phase_color("morning"), MORNING, "朝の乗算色")
	check_color(MapView.tod_phase_color("day"), DAY, "昼の乗算色")
	check_color(MapView.tod_phase_color("evening"), EVENING, "夕の乗算色")
	check_color(MapView.tod_phase_color("night"), NIGHT, "夜の乗算色")

	# auto: 境界から遠ければフェーズ色、境界ちょうどは中間、
	# 境界±30秒の外側はフェーズ色に戻る。
	check_color(MapView.tod_auto_color(43200.0), DAY, "auto 正午は昼色")
	check_color(MapView.tod_auto_color(72000.0), NIGHT, "auto 20時は夜色")
	check_color(MapView.tod_auto_color(21600.0), _avg(NIGHT, MORNING),
		"auto 06:00 は夜と朝の中間")
	check_color(MapView.tod_auto_color(32400.0), _avg(MORNING, DAY),
		"auto 09:00 は朝と昼の中間")
	check_color(MapView.tod_auto_color(57600.0), _avg(DAY, EVENING),
		"auto 16:00 は昼と夕の中間")
	check_color(MapView.tod_auto_color(68400.0), _avg(EVENING, NIGHT),
		"auto 19:00 は夕と夜の中間")
	check_color(MapView.tod_auto_color(21600.0 - 31.0), NIGHT,
		"auto 境界31秒前は夜色")
	check_color(MapView.tod_auto_color(21600.0 + 31.0), MORNING,
		"auto 境界31秒後は朝色")
	# クロスフェードは単調に寄っていく (06:00 前後)。
	var c1 := MapView.tod_auto_color(21600.0 - 20.0)
	var c2 := MapView.tod_auto_color(21600.0)
	var c3 := MapView.tod_auto_color(21600.0 + 20.0)
	check(c1.r < c2.r and c2.r < c3.r and c1.b < c2.b and c2.b < c3.b,
		"境界クロスフェードは単調")
	check(MapView.tod_in_boundary_window(21600.0 - 30.0),
		"境界30秒前は窓の中")
	check(not MapView.tod_in_boundary_window(21600.0 - 31.0),
		"境界31秒前は窓の外")
	check(not MapView.tod_in_boundary_window(43200.0), "正午は窓の外")


func _test_fade_flow_clock() -> void:
	var mv := MapView.new()
	# fixed + fade: 受信時の色 (白) から目標色へ。
	mv.call("_apply_tod", {"kind": "tod", "mode": "fixed",
		"phase": "night", "fade": 2000}, 1000.0)
	check_color(mv.tod_color_at(1000.0), DAY, "fade 開始は受信時の色")
	check_color(mv.tod_color_at(1001.0), _avg(DAY, NIGHT), "fade 中間")
	check_color(mv.tod_color_at(1002.0), NIGHT, "fade 終了は夜色")
	check_color(mv.tod_color_at(2000.0), NIGHT, "fixed は夜のまま")
	check(mv.tod_needs_redraw(1001.0), "fade 中は再描画")
	check(not mv.tod_needs_redraw(1002.0), "fade 後は再描画しない")
	# off + fade: 夜から無色へ。
	mv.call("_apply_tod", {"kind": "tod", "mode": "off", "fade": 1000},
		2000.0)
	check_color(mv.tod_color_at(2000.0), NIGHT, "off fade 開始は夜色")
	check_color(mv.tod_color_at(2000.5), _avg(NIGHT, DAY), "off fade 中間")
	check_color(mv.tod_color_at(2001.0), DAY, "off は無色")
	# fade=0 は即時。
	mv.call("_apply_tod", {"kind": "tod", "mode": "fixed",
		"phase": "evening", "fade": 0}, 3000.0)
	check_color(mv.tod_color_at(3000.0), EVENING, "fade=0 は即夕色")

	# auto: sec を単調時計で外挿する。05:59:50 受信。
	mv.call("_apply_tod", {"kind": "tod", "mode": "auto",
		"sec": 21590, "fade": 0}, 100.0)
	check(mv.tod_needs_redraw(100.0), "auto 境界窓では再描画")
	check_color(mv.tod_color_at(110.0), _avg(NIGHT, MORNING),
		"auto 外挿で06:00は中間")
	check_color(mv.tod_color_at(100.0 + 3610.0), MORNING,
		"auto 外挿で07:00は朝色")
	check(not mv.tod_needs_redraw(100.0 + 3610.0),
		"auto 境界から遠ければ再描画しない")
	# 寝て復帰: 正午受信のまま8時間進んでも現在時刻で判定。
	mv.call("_apply_tod", {"kind": "tod", "mode": "auto",
		"sec": 43200, "fade": 0}, 0.0)
	check_color(mv.tod_color_at(7.0 * 3600.0), _avg(EVENING, NIGHT),
		"auto 7時間後は19:00の中間")
	check_color(mv.tod_color_at(8.0 * 3600.0), NIGHT, "auto 8時間後は夜色")
	check_color(mv.tod_color_at(18.0 * 3600.0), _avg(NIGHT, MORNING),
		"auto 翌06:00は夜と朝の中間")
	check_color(mv.tod_color_at(19.0 * 3600.0), MORNING,
		"auto 翌07:00は朝へ回る")
	# auto + fade: 受信時の色から auto 色へ寄せる。
	mv.call("_apply_tod", {"kind": "tod", "mode": "fixed",
		"phase": "night", "fade": 0}, 0.0)
	mv.call("_apply_tod", {"kind": "tod", "mode": "auto",
		"sec": 43200, "fade": 2000}, 10.0)
	check_color(mv.tod_color_at(10.0), NIGHT, "auto fade 開始は夜色")
	check_color(mv.tod_color_at(11.0), _avg(NIGHT, DAY), "auto fade 中間")
	check_color(mv.tod_color_at(12.0), DAY, "auto fade 終了は昼色")

	# clock: 仮想時計 (18:00) から auto 進行する。
	mv.call("_apply_tod", {"kind": "tod", "mode": "clock",
		"sec": 64800, "fade": 0}, 0.0)
	check_color(mv.tod_color_at(0.0), EVENING, "clock 18:00は夕色")
	check_color(mv.tod_color_at(3600.0), _avg(EVENING, NIGHT),
		"clock 1時間後は19:00の中間")
	check_color(mv.tod_color_at(7200.0), NIGHT, "clock 2時間後は夜色")

	# flow hold: 夕→夜を10秒で。終了後は夜で固定。
	mv.call("_apply_tod", {"kind": "tod", "mode": "flow", "sec": 64800,
		"elapsed": 0, "dur": 10000, "then": "hold",
		"phases": ["evening", "night"]}, 0.0)
	check_color(mv.tod_color_at(0.0), EVENING, "flow 開始は夕色")
	check_color(mv.tod_color_at(5.0), _avg(EVENING, NIGHT), "flow 中間")
	check_color(mv.tod_color_at(10.0), NIGHT, "flow 終了は夜色")
	check_color(mv.tod_color_at(9999.0), NIGHT, "flow hold は夜のまま")
	check(mv.tod_needs_redraw(5.0), "flow 進行中は再描画")
	check(not mv.tod_needs_redraw(10.0), "flow hold 終了後は再描画しない")
	# flow elapsed: 途中参加は進んだ位置から。
	mv.call("_apply_tod", {"kind": "tod", "mode": "flow", "sec": 64800,
		"elapsed": 5000, "dur": 10000, "then": "hold",
		"phases": ["evening", "night"]}, 100.0)
	check_color(mv.tod_color_at(100.0), _avg(EVENING, NIGHT),
		"flow elapsed ぶん進んだ位置から")
	check_color(mv.tod_color_at(105.0), NIGHT, "flow elapsed 後5秒で終了")
	# flow 3フェーズの補間 (純関数)。
	check_color(MapView.tod_flow_color(["morning", "day", "evening"], 0.25),
		_avg(MORNING, DAY), "flow 3フェーズ 1/4")
	check_color(MapView.tod_flow_color(["morning", "day", "evening"], 0.5),
		DAY, "flow 3フェーズ 中間フェーズ")
	check_color(MapView.tod_flow_color(["morning", "day", "evening"], 0.75),
		_avg(DAY, EVENING), "flow 3フェーズ 3/4")
	# flow then auto: 終了後は sec 基準の auto へ。
	mv.call("_apply_tod", {"kind": "tod", "mode": "flow", "sec": 43200,
		"elapsed": 0, "dur": 1000, "then": "auto",
		"phases": ["evening", "night"]}, 0.0)
	check_color(mv.tod_color_at(0.5), _avg(EVENING, NIGHT),
		"flow then auto 進行中は補間")
	check_color(mv.tod_color_at(2.0), DAY,
		"flow then auto 終了後は正午の昼色")
	# flow dur=0 は即終了扱い。
	mv.call("_apply_tod", {"kind": "tod", "mode": "flow", "sec": 43200,
		"elapsed": 0, "dur": 0, "then": "hold",
		"phases": ["evening", "night"]}, 0.0)
	check_color(mv.tod_color_at(0.0), NIGHT, "flow dur=0 は末尾フェーズ")

	# reset で無色へ。
	mv.reset_tod()
	check_color(mv.tod_color_at(0.0), DAY, "reset_tod で無色")
	check(mv.tod_debug_state().is_empty(), "reset_tod で状態が空")
	check(not mv.tod_needs_redraw(0.0), "reset 後は再描画しない")
	mv.free()


func _frame() -> Dictionary:
	var cells: Array = []
	for i in range(121):
		cells.append({"chip": 0x3A, "attr": 0})
	return {"type": "map", "size": 11, "dir": 0, "style": "solid",
		"cells": cells, "chars": []}


func _test_tab() -> void:
	var config := PhiConfig.new()
	config.log_auto_save = false
	var tab := PhiCharacter.new()
	tab.setup(GameAssets.new(), config, PhiFont.make_ui_font(),
		PhiFont.make_bold_font(), PhiLogFilter.new(), {})
	root.add_child(tab)
	tab.size = Vector2(1280, 1024)
	await process_frame
	var now := Time.get_ticks_msec() / 1000.0
	check(tab.map_view.tod_debug_state().is_empty(), "初期状態は色調なし")

	# #fx tod が MapView へ届く。
	tab.call("_handle_fx", {"type": "fx", "kind": "tod", "mode": "fixed",
		"phase": "night", "fade": 0})
	check_color(tab.map_view.tod_color_at(now), NIGHT,
		"#fx tod fixed night が効く")
	# #fx clear では時間帯は消えない。
	tab.call("_handle_fx", {"type": "fx", "kind": "clear"})
	check_color(tab.map_view.tod_color_at(now), NIGHT,
		"#fx clear で時間帯は消えない")
	# 幻影ビュー中もサーバ判定のモードをそのまま表示する。
	tab.call("_handle_fx", {"type": "fx", "kind": "scene", "on": true})
	tab.call("_handle_fx", {"type": "fx", "kind": "tod", "mode": "fixed",
		"phase": "day", "fade": 0})
	check_color(tab.map_view.tod_color_at(now), DAY,
		"幻影中も tod をそのまま表示")
	tab.call("_handle_fx", {"type": "fx", "kind": "scene", "on": false})

	# 世界移動でリセットされ、再申告に tod=1 が入る。
	tab.call("_handle_fx", {"type": "fx", "kind": "tod", "mode": "fixed",
		"phase": "night", "fade": 0})
	tab.set("_ex_redeclared", true)
	tab.session.host = "127.0.0.1"
	tab.session.port = 20023
	tab.call("_on_transfer_completed")
	check(tab.map_view.tod_debug_state().is_empty(),
		"世界移動で時間帯がリセットされる")
	check_color(tab.map_view.tod_color_at(now), DAY, "世界移動後は無色")
	tab.session.set("_send_queue", [] as Array[String])
	tab._on_event(_frame())
	var queue: Array = tab.session.get("_send_queue")
	check(queue.has("#ex-switch tod=1"), "世界移動後の再申告に tod=1")
	check(queue.has("#ex-switch scene=1") and queue.has("#ex-switch edge=1"),
		"世界移動後の再申告に scene/edge も従来どおり")

	# 切断でもリセットされる。
	tab.call("_handle_fx", {"type": "fx", "kind": "tod", "mode": "fixed",
		"phase": "evening", "fade": 0})
	check_color(tab.map_view.tod_color_at(now), EVENING, "切断前は夕色")
	tab.call("_on_session_closed")
	check(tab.map_view.tod_debug_state().is_empty(),
		"切断で時間帯がリセットされる")
	check_color(tab.map_view.tod_color_at(now), DAY, "切断後は無色")

	tab.queue_free()
	await process_frame
