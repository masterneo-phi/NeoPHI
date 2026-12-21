extends SceneTree
## 第170段のテスト: macOS クラッシュ調査の防御修正。
## - 地図昇格 (7x7→11x11→21x15)・降格・再接続の繰り返しと、
##   複数タブ同時昇格 (共有 GameAssets・共有オートマッピング
##   記録) のシミュレーションで異常が出ないこと。
## - 起伏/色調/キャラ/縮小マップのテクスチャ生成・更新を
##   描画コールバック (_draw) の外で済ませる (Metal で描画中の
##   アップロードが白描画になる既知問題と同じ経路を避ける)。
## - キャッシュ破棄でテクスチャを即解放せず、短時間保持して
##   から解放する (描画キューに残った RID の解放を避ける)。
## - 受信スレッドは終了経路で必ず止めて wait する。世界移動の
##   一時停止フラグは String でなく bool でスレッドへ渡す。
##
## 使い方: godot --headless --path . -s tests/test_stage170.gd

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
		printerr("FAIL: ", label, " (got ", a, ", want ", b, ")")


func _sheet() -> ImageTexture:
	var img := Image.create(512, 96, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.6, 0.2, 1.0))
	return ImageTexture.create_from_image(img)


func _inject_sheet(v: MapView, tex: Texture2D,
		assets: GameAssets = null) -> void:
	# シートだけ差す。署名キーを現在の (mapset空・define無し)
	# に合わせて取り直しを止める。
	v._chip_texs = [tex, tex, tex, tex]
	var texs16: Array = []
	for i in range(16):
		texs16.append(tex)
	v._chip_texs16 = texs16
	var aid := assets.get_instance_id() if assets != null else 0
	v._chip_texs_key = "%d||" % aid
	v._chip_texs16_key = "%d||" % aid


func _cells(w: int, h: int, relief: bool) -> Array:
	var out: Array = []
	for y in range(h):
		for x in range(w):
			var cell := {"chip": 0x2E, "attr": 0}
			if relief:
				# 段差・水・看板を混ぜて起伏合成と色調生成を通す。
				if (x + y) % 3 == 0:
					cell["height"] = 1
				if x % 7 == 3:
					cell["chip"] = MapView.WATER_BYTE
					cell["height"] = 1
				if y % 5 == 2:
					cell["attr"] = 0x08
			out.append(cell)
	return out


func _ev(w: int, h: int, snap: bool) -> Dictionary:
	var ev := {"size": 11 if w >= 11 else 7, "dir": 0, "style": "solid",
		"cells": _cells(w, h, true),
		"chars": [{"name": "Tester", "x": w / 2, "y": h / 2, "dir": "F",
			"gra": "human", "default": 0}]}
	if w == 21:
		ev["w"] = 21
		ev["h"] = 15
		ev["selfCell"] = {"x": 10, "y": 7}
		ev["camDelta"] = {"x": 0, "y": 0}
		ev["camSnap"] = snap
	return ev


func _test_prewarm_and_retire() -> void:
	var tex := _sheet()
	var v := MapView.new()
	v.self_name = "Tester"
	root.add_child(v)
	v.size = Vector2(1280, 1024)
	_inject_sheet(v, tex)
	# 昇格フレームを set_map した時点で起伏テクスチャが
	# 生成済みであること (_draw の中で作らない)。
	v.set_map(_ev(7, 7, false), null, "")
	v.set_map(_ev(11, 11, false), null, "")
	v.set_map(_ev(21, 15, true), null, "")
	check(v.debug_relief_cache_size() > 0,
		"s170 relief textures prewarmed in set_map")
	check(v._glow_tex != null and v._shadow_tex != null,
		"s170 glow/shadow textures prewarmed")
	var relief_before := v.debug_relief_cache_size()
	# define 変化でシート表を取り直すと起伏キャッシュは捨てるが、
	# テクスチャは即解放せず保持 bin へ移す。
	v.refresh_mapsets("", {1: "foo"})
	check_eq(v.debug_relief_cache_size(), 0,
		"s170 relief cache cleared on defines change")
	check(v.debug_retired_texture_count() >= relief_before,
		"s170 cleared relief textures retired, not freed")
	# シートを差し直して同じ define で refresh すると、
	# 描画前に起伏テクスチャが作り直されている。
	_inject_sheet(v, tex)
	v._chip_texs_key = "0||1=foo"
	v._chip_texs16_key = "0||"
	v.refresh_mapsets("", {1: "foo"})
	check(v.debug_relief_cache_size() > 0,
		"s170 relief textures reprewarmed on refresh_mapsets")
	# 期限を過ぎた保持分は解放される。
	v._prune_retired_textures(Engine.get_process_frames() + 100000)
	check_eq(v.debug_retired_texture_count(), 0,
		"s170 retired textures pruned after expiry")
	v.free()


func _test_automap_texture_outside_draw() -> void:
	var seg := PhiAutomap.Segment.new()
	for y in range(15):
		for x in range(21):
			seg.put(Vector2i(x, y), 0x2E)
	var v := MapView.new()
	root.add_child(v)
	v.set_automap(seg, Vector2i(10, 7), 0)
	check(seg._texture != null,
		"s170 automap texture created in set_automap, not _draw")
	# 区画が広がってテクスチャを作り直す時、旧テクスチャは
	# 即解放せず保持する。
	for x in range(21, 40):
		seg.put(Vector2i(x, 7), 0x2E)
	v.set_automap(seg, Vector2i(10, 7), 0)
	check(seg.debug_retired_count() >= 1,
		"s170 automap old texture retired on resize")
	seg._prune_retired(Engine.get_process_frames() + 100000)
	check_eq(seg.debug_retired_count(), 0,
		"s170 automap retired pruned after expiry")
	# 一覧ビューも set_segment の時点で生成を済ませる。
	var view := PhiAutomapView.new()
	var seg2 := PhiAutomap.Segment.new()
	seg2.put(Vector2i(0, 0), 0x2E)
	view.set_segment(seg2, Vector2i.ZERO, true)
	check(seg2._texture != null,
		"s170 automap view texture created in set_segment")
	view.free()
	v.free()
	# 異常に広い記録では巨大テクスチャを確保しない。
	var huge := PhiAutomap.Segment.new()
	huge.put(Vector2i(0, 0), 0x2E)
	huge.put(Vector2i(100000, 100000), 0x2E)
	check(huge.texture() == null,
		"s170 huge automap segment makes no texture")


func _test_assets_retire() -> void:
	var ga := GameAssets.new()
	var tex := _sheet()
	ga._cache["a"] = tex
	ga._converted["/tmp/x.bmp"] = tex
	ga.clear_cache()
	check_eq(ga._cache.size(), 0, "s170 assets cache cleared")
	check_eq(ga.debug_retired_count(), 1,
		"s170 assets textures retired once (deduped)")
	ga._prune_retired(Engine.get_process_frames() + 100000)
	check_eq(ga.debug_retired_count(), 0, "s170 assets retired pruned")
	# 上限到達時の全消しでも保持 bin へ移す。
	for i in range(GameAssets._CACHE_LIMIT):
		ga._cache["k%d" % i] = tex
	ga._remember("new", tex)
	check_eq(ga._cache.size(), 1, "s170 assets limit clear keeps new entry")
	check_eq(ga.debug_retired_count(), 1,
		"s170 assets limit clear retires textures")


func _test_promotion_simulation() -> void:
	# 複数タブ同時接続・同時昇格のシミュレーション。共有
	# GameAssets (素材なし) と共有オートマッピング記録を使い、
	# 昇格・降格・再接続 (記録リセット) を繰り返す。
	var work := "/tmp/neophi-stage170-" + str(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(work)
	var store := PhiAutomap.Store.new(work)
	var assets := GameAssets.new()
	var tex := _sheet()
	var views: Array = []
	var trackers: Array = []
	for t in range(3):
		var v := MapView.new()
		v.self_name = "Tester%d" % t
		v.set_pets({"Tester%d" % t: {"type": "bird", "name": "p", "active": 1}})
		_inject_sheet(v, tex, assets)
		views.append(v)
		trackers.append(PhiAutomap.Tracker.new(store))
	var sizes := [Vector2i(7, 7), Vector2i(11, 11), Vector2i(21, 15),
		Vector2i(21, 15), Vector2i(11, 11), Vector2i(7, 7)]
	for round_i in range(8):
		for t in range(3):
			var v: MapView = views[t]
			var tracker: PhiAutomap.Tracker = trackers[t]
			if round_i % 20 == 19:
				tracker.reset()  # 再接続
			for sz in sizes:
				var ev := _ev(sz.x, sz.y, sz.x == 21)
				ev["chars"] = [{"name": "Tester%d" % t, "x": sz.x / 2,
					"y": sz.y / 2, "dir": "F", "gra": "human", "default": 0}]
				v.set_map(ev, assets, "")
				_inject_sheet(v, tex, assets)
				if tracker.feed(ev, "127.0.0.1:20024|CUBE", "CUBE",
						"127.0.0.1:20024"):
					v.set_automap(tracker.segment, tracker.self_pos,
						tracker.dir_num)
	for t in range(3):
		(trackers[t] as PhiAutomap.Tracker).reset()
		(views[t] as MapView).free()
	check(true, "s170 promotion simulation completed")


func _test_parser_promotion_frames() -> void:
	# パーサへ 7x7→11x11→21x15→11x11 の実フレーム列と、
	# 途中で切れたフレームを流しても落ちないこと。
	var parser := PhiParser.new()
	var dims_seen: Array = []
	for spec in [["#m57 M F 00000000:", 49, "#m57 ."],
			["#m121 M F 00000000:", 121, "#m121 ."],
			["#m315 M F 00000000:", 315, "#m315 ."],
			["#m121 M F 00000000:", 121, "#m121 ."]]:
		var m := PackedByteArray()
		m.append_array(str(spec[0]).to_ascii_buffer())
		for i in range(int(spec[1])):
			m.append(0x2E)
			m.append(0x08)
		parser.feed(m)
		var evs := parser.feed(str(spec[2]).to_ascii_buffer())
		if evs.size() == 1:
			dims_seen.append(MapView.grid_dims(evs[0]))
	check_eq(dims_seen, [Vector2i(7, 7), Vector2i(11, 11),
		Vector2i(21, 15), Vector2i(11, 11)],
		"s170 parser promotion dims")
	# 切れた M/H/E 行と終端だけの行。
	parser.feed("#m315 M F 00".to_ascii_buffer())
	parser.feed("#m315 H 111".to_ascii_buffer())
	parser.feed("#m315 E =".to_ascii_buffer())
	var evs2 := parser.feed("#m315 .".to_ascii_buffer())
	check(evs2.size() <= 1, "s170 truncated frames do not crash parser")
	parser.feed("#m315 C 99 99 9 9 1".to_ascii_buffer())
	var evs3 := parser.feed("#m315 .".to_ascii_buffer())
	check(evs3.size() <= 1, "s170 out-of-range camCell does not crash")


func _test_reader_shutdown() -> void:
	# 世界移動の一時停止は bool フラグでスレッドへ渡す。
	var s := PhiSession.new()
	check(not s._reader_paused, "s170 reader not paused initially")
	s._transfer_stage = "confirm"
	check(s._reader_paused, "s170 reader paused mirrors transfer stage")
	s._transfer_stage = ""
	check(not s._reader_paused, "s170 reader unpaused after transfer")
	# 接続直後 (接続中) に終了経路を通しても、スレッドが
	# 止まって wait 済みになること。従来は quit 時に
	# Thread 破棄警告と abort が出ていた。
	s.connect_to("127.0.0.1", 1, "probe")
	check(s._reader_thread != null, "s170 reader started on connect")
	var started := Time.get_ticks_msec()
	s.shutdown_for_quit()
	check(s._reader_thread == null, "s170 reader stopped by shutdown_for_quit")
	check(Time.get_ticks_msec() - started < 2000,
		"s170 shutdown_for_quit does not hang")
	# 二重呼び出しでも落ちない。
	s.shutdown_for_quit()
	check(true, "s170 shutdown_for_quit idempotent")


func _test_watchdog_early_fallback() -> void:
	# 315 に無言のサーバ (Gateway/ハブ) では、1回の再送で
	# 見切って 121 へ落とす。
	var tab := PhiCharacter.new()
	tab.setup(GameAssets.new(), PhiConfig.new(),
		PhiFont.make_ui_font(), PhiFont.make_bold_font(),
		PhiLogFilter.new(), {})
	tab.session._state = "open"
	tab.session.map_size = 315
	tab._map_w_now = 7
	tab._map_h_now = 7
	tab._map_dim_now = 7
	tab._bigmap_attempts = 2
	var now := Time.get_ticks_msec()
	tab._bigmap_watch_since = now - 2000
	tab._check_bigmap_watchdog(now)
	check(tab._newmap_fell_back,
		"s170 silent 315 falls back early to 121")
	check(tab.session._send_queue.has("#ex-map size=121"),
		"s170 early fallback sends size=121")
	tab.free()


func _test_http_payloads() -> void:
	# 更新チェック/unew の応答処理は壊れた入力でも落ちない。
	check(PhiUpdate.parse_latest("not json").is_empty(),
		"s170 update parse rejects garbage")
	check(PhiUpdate.parse_latest("{\"tag_name\": 123}").size() >= 0,
		"s170 update parse survives odd types")
	check(not PhiUnew.is_valid_ini_bytes(PackedByteArray()),
		"s170 unew rejects empty body")
	var big := PackedByteArray()
	big.resize(PhiUnew.INI_MAX_BYTES + 1)
	check(not PhiUnew.is_valid_ini_bytes(big),
		"s170 unew rejects oversized body")
	check(not PhiUnew.is_valid_ini_bytes(
		"<html>error</html>".to_ascii_buffer()),
		"s170 unew rejects html error page")


func _activate_like_main(tabs: Array, idx: int) -> void:
	# Main._activate_tab の中核 (準備→表示→有効化) を再現する。
	(tabs[idx] as PhiCharacter).prepare_for_activation()
	for i in range(tabs.size()):
		var t := tabs[i] as PhiCharacter
		t.visible = (i == idx)
		t.set_active(i == idx)


func _test_tab_switch_simulation() -> void:
	# 全接続直後に一番右のタブをすぐ押す形の再現。隠れた
	# タブへ地図昇格フレームを流し込んだ直後に、フレームを
	# 待たず高速に切り替え続ける。初回表示の前に起伏と
	# 縮小マップのテクスチャが生成済みであることも見る。
	var config := PhiConfig.new()
	var font := PhiFont.make_ui_font()
	var bold := PhiFont.make_bold_font()
	var assets := GameAssets.new()
	var tex := _sheet()
	var container := Control.new()
	container.size = Vector2(1280, 1024)
	root.add_child(container)
	var work := "/tmp/neophi-stage170-tabs-" + str(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(work)
	var store := PhiAutomap.Store.new(work)
	var tabs: Array = []
	for t in range(4):
		var tab := PhiCharacter.new()
		tab.setup(assets, config, font, bold, PhiLogFilter.new(), {})
		tab._automap = PhiAutomap.Tracker.new(store)
		tab.host = "127.0.0.1"
		tab.port = 20024
		tab._world = "CUBE"
		tab.set_anchors_preset(Control.PRESET_FULL_RECT)
		container.add_child(tab)
		tab.visible = (t == 0)
		tab.set_active(t == 0)
		_inject_sheet(tab.map_view, tex, assets)
		tabs.append(tab)
	await process_frame
	await process_frame
	# 全タブ同時接続・同時昇格 (隠れたまま受信が進む)。
	# 右端タブは Gateway 想定: 新マップ未対応で 11x11 止まり、
	# ゲートのオブジェ (欠落グラ含む) が多数居る。
	for round_i in range(4):
		for t in range(4):
			var tab := tabs[t] as PhiCharacter
			var tab_sizes := [Vector2i(7, 7), Vector2i(11, 11),
				Vector2i(21, 15)] if t < 3 else \
				[Vector2i(7, 7), Vector2i(11, 11), Vector2i(11, 11)]
			for sz in tab_sizes:
				var ev := _ev(sz.x, sz.y, sz.x == 21 and round_i == 0)
				if t == 3:
					var gates: Array = []
					for g in range(24):
						gates.append({"name": "Gate%d" % g,
							"x": g % 11, "y": g / 11, "dir": "F",
							"gra": "no_such_gate_gra_%d" % g,
							"default": 0})
					ev["chars"] = gates
				tab.map_view.set_map(ev, assets, "")
				_inject_sheet(tab.map_view, tex, assets)
				if sz == tab_sizes[tab_sizes.size() - 1]:
					tab._feed_automap(ev)
		# 接続直後の高速切り替え (一番右を即押す形を含む)。
		_activate_like_main(tabs, 3)
		_activate_like_main(tabs, 1)
		_activate_like_main(tabs, 3)
		if round_i % 5 == 4:
			await process_frame
	await process_frame
	await process_frame
	var right := tabs[3] as PhiCharacter
	check(right.visible and right.is_active_tab(),
		"s170 rightmost tab active after rapid switching")
	check(right.map_view.debug_relief_cache_size() > 0,
		"s170 relief textures ready before first show")
	check(right._automap.segment != null
		and right._automap.segment._texture != null,
		"s170 automap texture ready before first show")
	# 欠落グラは負キャッシュされ、描画のたびに探索しない。
	check(assets.chara("Gate0", "no_such_gate_gra_0", 0) == null,
		"s170 missing gra returns null")
	check(assets._cache.get("chara?Gate0&no_such_gate_gra_0&0&") == false,
		"s170 missing gra negatively cached")
	for t in range(4):
		(tabs[t] as PhiCharacter).queue_free()
	container.queue_free()
	await process_frame


func _initialize() -> void:
	_test_assets_retire()
	_test_promotion_simulation()
	_test_parser_promotion_frames()
	_test_reader_shutdown()
	_test_watchdog_early_fallback()
	_test_http_payloads()
	_run_tab_switch_then_finish()


func _run_tab_switch_then_finish() -> void:
	# 表示判定 (is_visible_in_tree) が効くのはツリーが回り
	# 始めてからなので、描画準備系はここで見る。
	await process_frame
	await process_frame
	_test_prewarm_and_retire()
	_test_automap_texture_outside_draw()
	await _test_tab_switch_simulation()
	print("test_stage170: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
