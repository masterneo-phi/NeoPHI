extends SceneTree
## 第92段のテスト: 行単位の送信。空行の Enter では直前に
## 送った行を再発言しない (2027-01-01 実機報告)。
## 送信はキャレットのある行だけが対象 (2026-11-23 ユーザー
## 決定): 履歴の行でも、書き換えた行でも、貼った複数行でも、
## その行だけが送られ、他の行は送られない。
##
## 使い方: godot --headless --path . -s tests/test_stage92.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

const Main := preload("res://scripts/main.gd")

var _checks := 0
var _failures := 0
var _tab: Variant = null


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func _initialize() -> void:
	call_deferred("_run")


func _queue() -> Array:
	return _tab.session.get("_send_queue")


func _run() -> void:
	var main: Node = Main.new()
	var iso := ProjectSettings.globalize_path("user://stage92_tabs.ini")
	OS.execute("rm", ["-f", iso])
	main.set("_tab_session_path", "user://stage92_tabs.ini")
	var isoc := ProjectSettings.globalize_path("user://stage92_cfg.ini")
	OS.execute("rm", ["-f", isoc])
	main.set("_config_path", "user://stage92_cfg.ini")
	root.add_child(main)
	await process_frame
	await process_frame
	_tab = main.call("_active_tab")
	var tab: Variant = _tab
	tab.input_box.grab_focus()
	# 1回目の発言。
	tab.input_box.text = "こんにちは"
	tab.submit_input()
	check(_queue().size() == 1, "s92 first speech queued")
	var first: Variant = _queue()[0]
	# 下書きが空のまま Enter → 何も送られない (再発言しない)。
	tab.submit_input()
	check(_queue().size() == 1, "s92 empty enter does not resend")
	tab.submit_input()
	check(_queue().size() == 1, "s92 empty enter again does not resend")
	# 空 Enter の後も、続けて打った文はその行として送れる。
	tab.input_box.text = tab.input_box.text + "つづきです"
	tab.input_box.set_caret_line(1)
	tab.input_box.set_caret_column(5)
	tab.submit_input()
	check(_queue().size() == 2, "s92 draft after empty enter queued")
	check(_queue()[1] != first, "s92 draft after empty enter is new text")
	# 送った文を書き換えると、書き換えた文が送られる
	# (再発言にはならない)。
	tab.input_box.text = "かきかえた文"
	tab.submit_input()
	check(_queue().size() == 3, "s92 edited history queued as draft")
	# 履歴を消すと、再発言はしない。
	tab.clear_input_history()
	var before := _queue().size()
	tab.submit_input()
	check(_queue().size() == before, "s92 no resend after history clear")
	# -- 行単位の送信 (2026-11-23 ユーザー決定) --
	# 2行を順に送って履歴を作る。
	tab.input_box.text = "いち行目"
	tab.input_box.set_caret_line(0)
	tab.input_box.set_caret_column(4)
	tab.submit_input()
	check(_queue().size() == before + 1, "s92 line1 queued")
	tab.input_box.text = "いち行目\nにぎょう目"
	tab.input_box.set_caret_line(1)
	tab.input_box.set_caret_column(5)
	tab.submit_input()
	check(_queue().size() == before + 2, "s92 line2 queued")
	check(_queue()[before + 1] == "にぎょう目", "s92 line2 only")
	# 履歴の行で Enter → その行だけが送られ、下の行は送られない。
	tab.input_box.set_caret_line(0)
	tab.input_box.set_caret_column(0)
	tab.submit_input()
	check(_queue().size() == before + 3, "s92 history line sends one only")
	check(_queue()[before + 2] == "いち行目", "s92 history line content")
	# 履歴の行を書き換えて Enter → 書き換えた行だけが送られる。
	tab.input_box.text = "いち行目\nにぎょう目・改\n"
	tab.input_box.set_caret_line(1)
	tab.input_box.set_caret_column(7)
	tab.submit_input()
	check(_queue().size() == before + 4, "s92 edited line sends one only")
	check(_queue()[before + 3] == "にぎょう目・改", "s92 edited line content")
	# 送った直後の空行 Enter では再発言しない。同じ文を送る
	# 時は履歴のその行にキャレットを置いて Enter する。
	tab.submit_input()
	check(_queue().size() == before + 4, "s92 empty enter after edit no resend")
	tab.input_box.set_caret_line(1)
	tab.submit_input()
	check(_queue().size() == before + 5, "s92 history line enter resends")
	check(_queue()[before + 4] == "にぎょう目・改", "s92 history line content again")
	# 複数行を貼っても、Enter はキャレット行だけを送る。
	tab.input_box.text = "ぺーすと1\nぺーすと2\nぺーすと3"
	tab.input_box.set_caret_line(1)
	tab.input_box.set_caret_column(0)
	tab.submit_input()
	check(_queue().size() == before + 6, "s92 paste sends caret line only")
	check(_queue()[before + 5] == "ぺーすと2", "s92 paste caret line content")
	# 途中行の Enter でキャレットが最終行へ飛ばない
	# (2027-01-01 実機報告)。次の行へ進み、Enter を続ければ
	# 複数行を順に送れる。最終行を送ったら新しい空行へ進み、
	# そこでの Enter では再発言しない。
	tab.input_box.text = "あ\nあ\nあ"
	tab.input_box.set_caret_line(0)
	tab.input_box.set_caret_column(1)
	tab.submit_input()
	check(tab.input_box.get_caret_line() == 1,
		"s92 caret moves to next line, not last")
	check(tab.input_box.get_caret_column() == 1,
		"s92 caret column kept on next line")
	tab.submit_input()
	check(tab.input_box.get_caret_line() == 2,
		"s92 caret advances line by line")
	tab.submit_input()
	check(_queue().size() == before + 9,
		"s92 three lines sent in order")
	check(tab.input_box.get_caret_line() == 3
		and tab.input_box.get_caret_column() == 0,
		"s92 caret on new empty line after last line")
	tab.submit_input()
	check(_queue().size() == before + 9,
		"s92 no resend from new empty line")
	# 追加発言の先入れも、途中行の送信では末尾へ引っ張らない。
	# 最終行まで送り切った時に初めて次の下書きへ入る。
	tab.input_box.text = "x\ny\nz"
	tab.set("_history_boundary", 0)
	tab.set_talk_add("（定型）")
	tab.input_box.set_caret_line(0)
	tab.input_box.set_caret_column(1)
	tab.submit_input()
	check(tab.input_box.get_caret_line() == 1,
		"s92 talkadd does not pull caret to end mid-lines")
	check(tab.input_box.text == "x\ny\nz\n",
		"s92 talkadd not prefilled mid-lines")
	tab.input_box.set_caret_line(2)
	tab.input_box.set_caret_column(1)
	tab.submit_input()
	check(tab.input_box.text == "x\ny\nz\n（定型）",
		"s92 talkadd prefilled after last line")
	tab.set_talk_add("")
	# Enter 長押し (OS リピート) で複数行を順に送り、末尾の
	# 空行では止まる (2027-01-02 実機報告)。echo が TextEdit
	# へ抜けて空行を挿入しないことも見る。
	tab.input_box.grab_focus()
	await process_frame
	tab.input_box.text = "ながおし1\nながおし2\nながおし3"
	tab.input_box.set_caret_line(0)
	tab.input_box.set_caret_column(0)
	var hold_before := _queue().size()
	for i in range(8):
		var ev := InputEventKey.new()
		ev.keycode = KEY_ENTER
		ev.physical_keycode = KEY_ENTER
		ev.pressed = true
		ev.echo = i > 0
		root.push_input(ev)
		await process_frame
	check(_queue().size() == hold_before + 3,
		"s92 enter hold sends pasted lines once each")
	check(_queue()[hold_before] == "ながおし1" \
		and _queue()[hold_before + 1] == "ながおし2" \
		and _queue()[hold_before + 2] == "ながおし3",
		"s92 enter hold order")
	check(tab.input_box.text == "ながおし1\nながおし2\nながおし3\n",
		"s92 enter hold inserts no blank lines")
	# 追加発言の先入れ分は長押しの繰り返しでは送らず、
	# 押し直しでは送れる (先入れし直しの連発防止)。
	tab.set_talk_add("（定型）")
	tab.input_box.set_caret_line(tab.input_box.get_line_count() - 1)
	var talk_before := _queue().size()
	for i in range(4):
		var ev2 := InputEventKey.new()
		ev2.keycode = KEY_ENTER
		ev2.physical_keycode = KEY_ENTER
		ev2.pressed = true
		ev2.echo = true
		root.push_input(ev2)
		await process_frame
	check(_queue().size() == talk_before,
		"s92 enter repeat does not send talk-add prefill")
	var ev3 := InputEventKey.new()
	ev3.keycode = KEY_ENTER
	ev3.physical_keycode = KEY_ENTER
	ev3.pressed = true
	root.push_input(ev3)
	await process_frame
	check(_queue().size() == talk_before + 1 \
		and _queue()[talk_before] == "（定型）",
		"s92 fresh enter sends talk-add prefill")
	tab.set_talk_add("")
	print("test_stage92: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
