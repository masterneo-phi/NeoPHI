extends SceneTree
## 第66段: 5x5 (クラシック地図) の実サーバ不具合 2 件。
## (1) 分身: 7x7 から 5x5 へ切り替えると、前のモードのキャラ行
##     (自分) が残って (3,3) に表示され、さらに #name でグラ名が
##     届いて自分の名前がグラ名に化け、合成した自分が (2,3) に
##     グラ名ラベルで出る。対策: 地図の大きさが変わったら前
##     フレームのキャラ行を捨てる / グラ名と一致する名前は
##     プレイヤー名として取り込まない / 自分行の判定にグラ名
##     行も含める。
## (2) 11x11 へ戻れない: 11x11 未対応サーバ (rel5g 系は size=121 を
##     無視する) では、明示的に 11x11 を要求した時も応答が無い
##     ので 7x7 へ落とし直す必要がある。対策: 送った
##     #ex-map size= をセッションが覚え、落とし直しの判断に使う。

const Main := preload("res://scripts/main.gd")

var _checks := 0
var _failures := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("FAIL: ", label)


func _pad_bytes(text: String, width: int) -> PackedByteArray:
	var b := Cp932.encode(text)
	while b.size() < width:
		b.append(0x20)
	return b


func _m57_m() -> PackedByteArray:
	var b := PackedByteArray()
	b.append_array("#m57 M S 00000000:".to_ascii_buffer())
	for i in 49:
		b.append(0x2E)
		b.append(0x80)
	b.append(0x20)
	return b


func _m57_o(id: int, x: int, y: int, name: String, gra: String) -> PackedByteArray:
	var b := PackedByteArray()
	b.append_array(("#m57 O C%04x:%d %d %s " % [id, x, y, "B"]).to_ascii_buffer())
	b.append_array(_pad_bytes(name, 31))
	b.append_array(" 40 ".to_ascii_buffer())
	b.append_array(_pad_bytes(gra, 15))
	b.append_array(" # 40 ".to_ascii_buffer())
	return b


func _v6_o(id: int, x: int, y: int, name: String, gra: String) -> PackedByteArray:
	var b := PackedByteArray()
	b.append_array(("#v6 O C%04x:%02d %02d %s " % [id, x, y, "B"]).to_ascii_buffer())
	b.append_array(_pad_bytes(name, 31))
	b.append_array(" 40 ".to_ascii_buffer())
	b.append_array(_pad_bytes(gra, 15))
	b.append_array(" # 40 ".to_ascii_buffer())
	return b


func _v6_frame_with_self() -> Dictionary:
	# 9x7 (turn 形式) の v6 フレーム。selfCell は (4, 4) で、
	# 自分行は実名 KURO / グラ名 elb_cat を持つ。
	var parser := PhiParser.new()
	var evs := _map_events(_feed_all(parser, [
		"#v6 M B 00000000 9 7".to_ascii_buffer(),
		_v6_o(7, 4, 4, "KURO", "elb_cat"),
		"#v6 .".to_ascii_buffer()]))
	return evs[0] if evs.size() == 1 else {}


func _v6_r(row: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.append_array(("#v6 R %02d " % row).to_ascii_buffer())
	for i in 33:
		b.append(0x2E)
		b.append(0x80)
	b.append(0x20)
	return b


func _v6_frame_33x25_solid() -> Dictionary:
	# 実地 (NEO → phidm-v6 転送追随) で捕れた到着フレームの形。
	# 33x25 solid、selfCell は (16, 12)。到着マスには他の
	# プレイヤー (Second) が同居していて、自分行より先に並ぶ。
	var parser := PhiParser.new()
	var lines: Array = ["#ex-map style=solid".to_ascii_buffer(),
		"#v6 M B 00000000 33 25".to_ascii_buffer()]
	for y in 25:
		lines.append(_v6_r(y))
	lines.append(_v6_o(1, 16, 12, "Second", "human"))
	lines.append(_v6_o(3, 16, 12, "KURO", "elb_cat"))
	lines.append("#v6 .".to_ascii_buffer())
	var evs := _map_events(_feed_all(parser, lines))
	return evs[0] if evs.size() == 1 else {}


func _padded_name_event() -> Dictionary:
	# 転送で受け取ったキャラへの #name は、グラ名が 15 文字幅に
	# 空白埋めされて届く (実地で捕れた到着バーストの行)。
	var parser := PhiParser.new()
	var evs := parser.feed("#name elb_cat        ".to_ascii_buffer())
	return evs[0] if evs.size() == 1 else {}


func _classic_m() -> PackedByteArray:
	var b := PackedByteArray()
	b.append_array("#map M W 00000000:".to_ascii_buffer())
	for i in 25:
		b.append(0x2E)
		b.append(0x2E)
	for i in 50:
		b.append(0x20)
	return b


func _classic_c(index: int, x: int, y: int, name: String, gra: String) -> PackedByteArray:
	var b := PackedByteArray()
	b.append_array(("#map C%02d:%d %d %s " % [index, x, y, "B"]).to_ascii_buffer())
	b.append_array(_pad_bytes(name, 31))
	b.append_array(" 40 ".to_ascii_buffer())
	b.append_array(_pad_bytes(gra, 15))
	b.append_array(" # 40 ".to_ascii_buffer())
	return b


func _feed_all(parser: PhiParser, lines: Array) -> Array:
	var events: Array = []
	for line in lines:
		events.append_array(parser.feed(line))
	return events


func _map_events(events: Array) -> Array:
	var out: Array = []
	for e in events:
		if str(e.get("type", "")) == "map":
			out.append(e)
	return out


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# --- (1a) モード切替で前フレームのキャラ行が残らない ---
	var parser := PhiParser.new()
	var ev57 := _map_events(_feed_all(parser, [
		_m57_m(), _m57_o(1, 3, 3, "KURO", "elb_cat"), "#m57 .".to_ascii_buffer()]))
	check(ev57.size() == 1 and int(ev57[0]["size"]) == 7, "m57 frame parsed")
	check((ev57[0]["chars"] as Array).size() == 1, "m57 self row present")
	# 5x5 へ切替: クラシックフレームにキャラ行が無ければ残らない
	var ev5 := _map_events(_feed_all(parser, [
		_classic_m(), "#map .".to_ascii_buffer()]))
	check(ev5.size() == 1 and int(ev5[0]["size"]) == 5, "classic frame parsed")
	check((ev5[0]["chars"] as Array).size() == 0, "stale chars cleared on size change")
	# 同じモードの間は、行が来ないフレームでもキャラを引き継ぐ
	var ev5b := _map_events(_feed_all(parser, [
		_classic_c(0, 0, 0, "OTHER", "t_man"), _classic_m(), "#map .".to_ascii_buffer()]))
	check((ev5b[0]["chars"] as Array).size() == 1, "classic char row parsed")
	var ev5c := _map_events(_feed_all(parser, [
		_classic_m(), "#map .".to_ascii_buffer()]))
	check((ev5c[0]["chars"] as Array).size() == 1, "chars persist within classic mode")
	# 7x7 へ戻す時も残らない
	var ev57b := _map_events(_feed_all(parser, [
		_m57_m(), "#m57 .".to_ascii_buffer()]))
	check((ev57b[0]["chars"] as Array).size() == 0, "stale chars cleared returning to m57")

	# --- (2a) セッションが要求した大きさを覚える ---
	var session := PhiSession.new()
	session.send_text("#ex-map size=121")
	check(session.map_size == 121, "session tracks size=121 request")
	session.send_line("#ex-map size=40")
	check(session.map_size == 40, "session tracks size=40 request")
	session.send_text("hello")
	check(session.map_size == 40, "plain text does not change tracked size")

	# --- Main を立てる (タブ復元は隔離) ---
	var main: Node = Main.new()
	var iso := ProjectSettings.globalize_path("user://stage66_tabs.ini")
	OS.execute("rm", ["-f", iso])
	main.set("_tab_session_path", "user://stage66_tabs.ini")
	# 共有ホームの設定・タブセッションを読むと結果が環境で揺れるため、
	# 専用パスへ隔離し、add_child の前に消しておく。
	for p in ["user://stage66_cfg.ini"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	main.set("_config_path", "user://stage66_cfg.ini")
	root.add_child(main)
	await process_frame
	await process_frame
	var tab: Variant = main.call("_active_tab")

	# --- (1b) グラ名はプレイヤー名にならない ---
	tab.call("_on_event", {"type": "status", "name": "KURO"})
	check(str(tab.call("player_name")) == "KURO", "player name from status")
	tab.set("_self_gra", "elb_cat")
	tab.call("_on_event", {"type": "notice", "name": "elb_cat"})
	check(str(tab.call("player_name")) == "KURO", "#name gra does not poison player name")
	tab.call("_on_event", {"type": "status", "name": "elb_cat"})
	check(str(tab.call("player_name")) == "KURO", "status gra does not poison player name")
	tab.call("_on_event", {"type": "notice", "name": "KURO"})
	check(str(tab.call("player_name")) == "KURO", "real name still accepted")

	# --- (1c) 自分行 (グラ名入り) は自分として扱い、分身しない ---
	var cells5: Array = []
	for i in 25:
		cells5.append({"chip": 2, "attr": 0})
	var ev_fix: Dictionary = {"type": "map", "size": 5, "cells": cells5,
		"chars": [{"id": 0, "x": 2, "y": 3, "dir": "B", "name": "elb_cat",
			"gra": "elb_cat", "status": 0x40, "gigant": "#", "layer": 0, "default": 0x40}]}
	tab.call("_fixup_classic_self", ev_fix)
	check((ev_fix["chars"] as Array).size() == 1, "gra-named self row not duplicated")
	check(str(ev_fix["chars"][0]["name"]) == "KURO", "gra-named self row renamed to player name")
	var ev_syn: Dictionary = {"type": "map", "size": 5, "cells": cells5, "chars": []}
	tab.call("_fixup_classic_self", ev_syn)
	check((ev_syn["chars"] as Array).size() == 1, "self synthesized when no row")
	check(str(ev_syn["chars"][0]["name"]) == "KURO", "synthesized self uses player name")

	# --- (2b) 明示的に 11x11 を要求したら、未対応サーバでは 7x7 へ ---
	# (第68段改: 応答が無ければ数回送り直してから諦める)
	var tsession: Variant = tab.get("session")
	tsession.map_size = 57
	tab.call("do_send_action", "M11x11")
	check(int(tsession.map_size) == 121, "M11x11 request tracked in session")
	var ev_classic: Dictionary = {"type": "map", "size": 5, "cells": cells5, "chars": [], "dir": 4}
	tab.call("_on_event", ev_classic)
	check(int(tsession.map_size) == 121, "no instant fallback on a non-11x11 frame")
	tsession.set("_state", "open")
	tab.set("_bigmap_attempts", 0)
	tab.set("_bigmap_watch_since", 0)
	for t in [1000, 2500, 2501, 4001, 4002, 5502]:
		tab.call("_check_bigmap_watchdog", t)
	check(int(tsession.map_size) == 57, "watchdog gives up to 57 after retries")
	check(bool(tab.get("_bigmap_fell_back")) == true, "fallback latched after retries")
	tsession.set("_state", "idle")

	# --- (3) 洪水時はログの切り詰めを後回しにせず即行う ---
	for i in 5:
		tab.call("log_message", "log", "flood line %d" % i)
	var hist := (tab.get("_log_lines") as Array).size()
	tab.call("_flush_log_batch")
	check(int(tab.get("_log_view_lines")) == hist, "log view has rendered lines")
	var pend: Array[PackedByteArray] = []
	for i in 250:
		pend.append("dummy".to_ascii_buffer())
	tsession.set("_pending_lines", pend)
	tab.set("_log_view_lines", 9999)
	tab.call("_rebuild_log_view")
	check(bool(tab.get("_img_rebuild_queued")) == true, "rebuild deferred while flooding")
	check(int(tab.get("_log_view_lines")) == 9999, "deferred rebuild did not run")
	tab.call("_rebuild_log_view", true)
	check(int(tab.get("_log_view_lines")) == hist, "forced rebuild trims during flood")
	check(bool(tab.get("_img_rebuild_queued")) == false, "forced rebuild clears queue flag")
	var empty_pend: Array[PackedByteArray] = []
	tsession.set("_pending_lines", empty_pend)

	# --- (4) v6: #name / #status の名前欄はグラ名で届く ---
	# phidm-v6 の print_status は MD_M57 の時しか実名を出さず、
	# #name もグラ名を送る (send_cg_name)。実名は v6 フレームの
	# 自分行の名前欄にしか無いので、そこから取り直す。
	var vframe := _v6_frame_with_self()
	check(not vframe.is_empty() and bool(vframe.get("v6", false)), "v6 frame parsed")
	check(int(vframe["selfCell"]["x"]) == 4 and int(vframe["selfCell"]["y"]) == 4,
		"v6 selfCell is the self row cell")
	# (4a) 新規接続: 名前未確定のままグラ名が先に届く
	tab.set("_player_name", "")
	tab.set("_self_gra", "")
	tab.call("_on_event", {"type": "notice", "name": "elb_cat"})
	tab.call("_on_event", _v6_frame_with_self())
	check(str(tab.call("player_name")) == "KURO", "v6 self row restores real name (fresh tab)")
	check(str(tab.call("tab_title")) == "KURO", "tab title is real name after v6 frame")
	check(str(tab.get("_self_gra")) == "elb_cat", "self gra learned from v6 self row")
	tab.call("_on_event", {"type": "status", "name": "elb_cat"})
	check(str(tab.call("player_name")) == "KURO", "later gra status does not poison again")
	# (4b) 転送追随: 実名はあるが _self_gra 未学習のまま到着し、
	# 到着バーストのグラ名 status で化ける
	tab.set("_player_name", "KURO")
	tab.set("_self_gra", "")
	tab.call("_on_event", {"type": "status", "name": "elb_cat"})
	tab.call("_on_event", _v6_frame_with_self())
	check(str(tab.call("player_name")) == "KURO", "v6 self row restores real name (transfer)")
	check(str(tab.call("tab_title")) == "KURO", "tab title restored after transfer burst")
	# (4c) 実名が安定している時は自分行で書き換えない
	tab.call("_on_event", {"type": "status", "name": "KURO"})
	tab.call("_on_event", _v6_frame_with_self())
	check(str(tab.call("player_name")) == "KURO", "stable real name untouched by v6 frame")

	# --- (5) 転送追随でタブの接続先が移動先へ合う ---
	# セッションは _complete_transfer で自分の host/port を移動先へ
	# 差し替えるが、タブ側 (再接続・保存の元) は connect_to でしか
	# 更新されなかった。追随完了でタブ側も合わせる。
	tab.set("host", "10.0.0.9")
	tab.set("port", 20030)
	var tsess2: Variant = tab.get("session")
	tsess2.set("host", "10.0.0.10")
	tsess2.set("port", 20096)
	tsess2.emit_signal("transfer_completed")
	check(str(tab.get("host")) == "10.0.0.10", "tab host follows transfer destination")
	check(int(tab.get("port")) == 20096, "tab port follows transfer destination")
	var state5: Dictionary = tab.call("session_state")
	check(str(state5["host"]) == "10.0.0.10" and int(state5["port"]) == 20096,
		"session state saves the destination")

	# --- (6) 転送追随: 空白埋めグラ名の #name で化ける (実地) ---
	# 移動先 (phidm-v6) はゲート転送で受け取ったキャラのグラ名を
	# 15 文字幅に空白埋めして #name で送る。空白付きの候補は
	# _self_gra と一致せず素通りしてプレイヤー名に化け、化けた
	# 名前は v6 自分行のグラ (空白なし) とも一致しないため、
	# 実名の取り込みが二重に外れてタブ題名がグラ名のまま
	# 固まっていた (直接ログインでは空白なしで届くので直る)。
	var f33 := _v6_frame_33x25_solid()
	check(not f33.is_empty() and bool(f33.get("v6", false)), "33x25 v6 frame parsed")
	check(int(f33["selfCell"]["x"]) == 16 and int(f33["selfCell"]["y"]) == 12,
		"33x25 solid selfCell is (16, 12)")
	var pad_ev := _padded_name_event()
	check(str(pad_ev.get("name", "")) == "elb_cat        ",
		"padded #name reaches the character unstripped")
	# (6a) 追随時、実名は保持済みで _self_gra も学習済み:
	# 空白埋めグラ名はグラ名として弾く。
	tab.set("_player_name", "KURO")
	tab.set("_self_gra", "elb_cat")
	tab.call("_on_event", pad_ev)
	check(str(tab.call("player_name")) == "KURO",
		"padded gra #name does not poison a held real name")
	tab.call("_on_event", _v6_frame_33x25_solid())
	check(str(tab.call("tab_title")) == "KURO", "title stays real name (held-name follow)")
	# (6b) 追随時、名前が未確定: 空白埋めグラ名が入っても
	# 空白なしで入り、到着フレームの自分行から実名に戻る。
	tab.set("_player_name", "")
	tab.set("_self_gra", "elb_cat")
	tab.call("_on_event", pad_ev)
	check(str(tab.call("player_name")) == "elb_cat",
		"padded gra #name stored without padding (unset follow)")
	tab.call("_on_event", _v6_frame_33x25_solid())
	check(str(tab.call("player_name")) == "KURO",
		"v6 self row restores real name (unset follow, cellmate first)")
	check(str(tab.call("tab_title")) == "KURO", "tab title is real name (unset follow)")
	check(str(tab.get("_self_gra")) == "elb_cat",
		"self gra not overwritten by the cellmate row")
	# (6c) 既に空白入りのグラ名に化けている状態からでも、
	# 到着フレームで実名に戻る。
	tab.set("_player_name", "elb_cat        ")
	tab.set("_self_gra", "elb_cat")
	tab.call("_on_event", _v6_frame_33x25_solid())
	check(str(tab.call("player_name")) == "KURO",
		"v6 self row restores real name (pre-poisoned padded name)")
	check(str(tab.call("tab_title")) == "KURO", "tab title is real name (pre-poisoned)")
	tab.call("_on_event", {"type": "status", "name": "elb_cat"})
	check(str(tab.call("player_name")) == "KURO",
		"later gra status does not poison after padded follow")

	print("test_stage66: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
