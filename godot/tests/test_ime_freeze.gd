extends SceneTree
## 矢印キーフリーズ＋Tab 誤動作の仮説検証 (調査報告書
## arrow_freeze_investigation.md の切り分け手順に対応)。
## 仮説: IME 変換中テキストが残ると Main._input の IME ゲート
## (main.gd:3963-3969) がキーイベントを処理済みにせず落とし、
## イベントは GUI へ流れてフォーカス中の TextEdit が消費する
## (Tab=タブ文字、矢印=キャレット移動)。発言すると直るのは
## 新しい発言サイクルで IME が再同期するため、という読み。
##
## headless では実 IME を作れない (DisplayServer.ime_set_text
## は Godot 4.7 の GDScript API に無い) ため、機構を3部に
## 分けて実証する:
##   第1部: ゲートで落ちたイベントの行き先。実物の PhiCharacter
##     の入力欄にフォーカスし、誰も消費しないキーイベントを
##     実入力経路 (Input.parse_input_event) で流すと、Tab は
##     タブ文字として入力欄に入り、矢印はキャレット移動に
##     なるだけで何も送られない (症状そのもの)。
##   第2部: キャラクタ側 IME ゲート (phi_character.gd:6395、
##     _ime_test_forced で固定)。変換中は矢印・Tab・Enter が
##     全て素通りし、変換が解けて発言を送るサイクルの後は
##     矢印・Tab が回復する。
##   第3部: 実物の Main でワイヤトレースを有効にし、キー記録
##     (KEY ... ime=...) がゲート判定より前に残ることを確認
##     する (実機では落下キーに ime=true が付くことの裏付け)。
##   第4部: 第145段の修正。変換中でも Tab・Esc・矢印は
##     ime_nav_passthrough で通り、フォーカス移動と地図操作が
##     生きること。Enter・文字キーは従来どおり守ること。
##   第5部: Main のゲートがタブ側の ime_composing() に揃った
##     ため、強制した変換中が実 Main のトレースに ime=true
##     として残り、実入力経路の Tab が切替として届くこと。
##
## 使い方: godot --headless --path . -s tests/test_ime_freeze.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

var _failures := 0
var _checks := 0
var _tab: PhiCharacter = null
var _main: Node = null
var _mtab: PhiCharacter = null
var _phase := 0
var _frames := 0
var _trace_found := ""
var _trace_tab_found := ""
var _part5_focus_before := false


func _check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func _check_eq(a: Variant, b: Variant, label: String) -> void:
	_checks += 1
	if a != b:
		_failures += 1
		printerr("FAIL: ", label, " (got ", a, ", want ", b, ")")


func _key(keycode: Key, physical: Key = KEY_NONE) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = keycode
	ev.physical_keycode = physical if physical != KEY_NONE else keycode
	return ev


func _feed(keycode: Key) -> void:
	Input.parse_input_event(_key(keycode))
	var up := _key(keycode)
	up.pressed = false
	Input.parse_input_event(up)


func _initialize() -> void:
	# 第3部用に、WireTrace を有効にした設定ファイルを先に置く。
	var cfg := ConfigFile.new()
	cfg.set_value("Debug", "WireTrace", true)
	cfg.save("user://ime_freeze_config.ini")
	var config := PhiConfig.new()
	config.log_auto_save = false
	var font := PhiFont.make_ui_font()
	var bold := PhiFont.make_bold_font()
	_tab = PhiCharacter.new()
	_tab.setup(GameAssets.new(), config, font, bold, PhiLogFilter.new(), PhiTagMenu.parse(PhiTagMenu.DEFAULT_XML))
	root.add_child(_tab)
	_tab.position = Vector2.ZERO
	_tab.size = Vector2(1280, 1024)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	_frames += 1
	match _phase:
		0:
			if _frames >= 3:
				_part1_setup()
				_phase = 1
				_frames = 0
		1:
			if _frames >= 3:
				_part1_tab_check()
				_phase = 2
				_frames = 0
		2:
			if _frames >= 3:
				_part1_arrow_check()
				_part2_gate()
				_phase = 3
				_frames = 0
		3:
			if _frames >= 2:
				_part3_setup()
				_phase = 4
				_frames = 0
		4:
			if _frames >= 5:
				_mtab = _main.call("_create_tab")
				_main.call("_activate_tab", _mtab)
				_phase = 5
				_frames = 0
		5:
			if _frames >= 3:
				_mtab.session.wire_trace = true
				_mtab.session.wire_trace_lines.clear()
				_feed(KEY_UP)
				_phase = 6
				_frames = 0
		6:
			_poll_trace()
			if not _trace_found.is_empty() or _frames >= 20:
				_part3_check()
				_part4_gate()
				_phase = 7
				_frames = 0
		7:
			if _frames >= 2:
				_part5_setup()
				_phase = 8
				_frames = 0
		8:
			_poll_trace_tab()
			if not _trace_tab_found.is_empty() or _frames >= 20:
				_part5_check()
				print("test_ime_freeze: ", _checks, " checks, ", _failures, " failures")
				quit(1 if _failures > 0 else 0)


# -- 第1部: 落ちたイベントは TextEdit が消費する -------------------

func _part1_setup() -> void:
	_tab.input_box.text = "あいう"
	_tab.input_box.grab_focus()
	_tab.input_box.set_caret_line(0)
	_tab.input_box.set_caret_column(3)
	_feed(KEY_TAB)


func _part1_tab_check() -> void:
	# Tab が handle_key に届いていればフォーカス切替になる。
	# 落ちて TextEdit に渡ると、タブ文字が入りフォーカスは残る。
	_check(_tab.input_box.text.contains("\t"), "freeze dropped Tab inserts a tab char into the input box (got [%s])" % _tab.input_box.text)
	_check(_tab.input_box.has_focus(), "freeze focus stays in the input box after dropped Tab")
	_feed(KEY_LEFT)


func _part1_arrow_check() -> void:
	# 矢印はキャレット移動に消費され、移動コマンドは送られない。
	var queue: Array = _tab.session.get("_send_queue")
	_check(queue.is_empty(), "freeze dropped arrow sends no movement (got %s)" % [queue])
	_check_eq(_tab.input_box.get_caret_column(), 3, "freeze dropped arrow only moves the caret")


# -- 第2部: キャラクタ側ゲートと発言サイクルでの回復 ---------------

func _part2_gate() -> void:
	var tab := _tab
	var queue: Array = tab.session.get("_send_queue")
	queue.clear()
	tab.set("_ime_test_forced", 1)
	_check(tab.ime_composing(), "freeze forced composing")
	# 第159段: 入力欄フォーカス時の矢印は文節移動として捨てる。
	# TextEdit のキャレット移動にすると、続けて打った時に
	# 確定済みの最後の1文字が消えることがある。
	_check(tab.handle_key(_key(KEY_UP, KEY_UP)), "freeze arrow swallowed while composing and focused (stage 159)")
	_check(tab.get("_held_moves").is_empty(), "freeze no held move while composing")
	# Tab は変換中でもフォーカス切替として働く (第145段)。
	# ここが直っていないと、残存した変換文字列から抜け出せない。
	_check(tab.handle_key(_key(KEY_TAB)), "freeze tab toggles focus while composing")
	_check(not tab.input_box.has_focus(), "freeze tab releases focus while composing")
	_check(tab.handle_key(_key(KEY_TAB)), "freeze tab toggles back while composing")
	_check(tab.input_box.has_focus(), "freeze focus kept while composing")
	_check(tab.handle_key(_key(KEY_ENTER)), "freeze enter swallowed while composing (stage 159)")
	_check(queue.is_empty(), "freeze nothing sent while composing")
	# 変換が解けて、新しい発言を送るサイクルが回ると回復する。
	tab.set("_ime_test_forced", 0)
	tab.input_box.text = "もどる"
	_check(tab.handle_key(_key(KEY_ENTER)), "freeze enter submits after compose ends")
	_check_eq(queue, ["もどる"], "freeze speech sent after compose ends")
	queue.clear()
	# 回復の実順序: 送信後もフォーカスは入力欄に残る (第89段)
	# ので、まず Tab で地図側へ移す (Tab はフォーカス判定より
	# 前に処理される)。その後の矢印が移動として届く。
	_check(tab.handle_key(_key(KEY_TAB)), "freeze tab works after speech cycle")
	_check(not tab.input_box.has_focus(), "freeze tab moves focus to the map side after recovery")
	_check(tab.handle_key(_key(KEY_UP, KEY_UP)), "freeze arrow works after speech cycle")
	_check_eq(tab.get("_held_moves").size(), 1, "freeze held move registered after recovery")
	tab.release_held_move(_key(KEY_UP, KEY_UP))


# -- 第3部: 実 Main のトレースはゲートより前にキーを残す -------------

func _part3_setup() -> void:
	var ps := load("res://main.tscn") as PackedScene
	_main = ps.instantiate()
	_main.set("_tab_session_path", "user://ime_freeze_tabs.ini")
	_main.set("_config_path", "user://ime_freeze_config.ini")
	# 共有ホームの設定・タブセッションを読むと結果が環境で揺れるため、
	# 専用パスへ隔離し、add_child の前に消しておく。
	for p in ["user://ime_freeze_tabs.ini"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	root.add_child(_main)


func _poll_trace() -> void:
	if _mtab == null or _mtab.session == null:
		return
	for ln in _mtab.session.wire_trace_lines:
		if "KEY" in ln and "code=ArrowUp" in ln:
			_trace_found = ln
			return


func _part3_check() -> void:
	_check(not _trace_found.is_empty(), "freeze KEY trace line recorded in Main._input")
	if not _trace_found.is_empty():
		print("trace excerpt: ", _trace_found)
		_check("ime=false" in _trace_found, "freeze trace carries the ime flag (headless=false)")


# -- 第4部: 変換中でも Tab・Esc・矢印は生きる (第145段の修正) ----

func _part4_gate() -> void:
	var tab := _tab
	var queue: Array = tab.session.get("_send_queue")
	queue.clear()
	tab.set("_ime_test_forced", 1)
	_check(tab.ime_composing(), "fix forced composing")
	# フォーカスが地図側にある時の矢印は、変換中でも移動になる。
	_check(not tab.input_box.has_focus(), "fix focus starts on the map side")
	_check(tab.handle_key(_key(KEY_UP, KEY_UP)), "fix arrow moves while composing")
	_check_eq(tab.get("_held_moves").size(), 1, "fix held move registered while composing")
	tab.release_held_move(_key(KEY_UP, KEY_UP))
	# 離すと保留中の1歩が送られる (第77段)。ここでは消費する。
	_check_eq(queue.size(), 1, "fix tap sends one step while composing")
	queue.clear()
	# Tab で入力欄へ移ると、矢印は文節移動として捨てる (第159段)。
	_check(tab.handle_key(_key(KEY_TAB)), "fix tab grabs focus while composing")
	_check(tab.input_box.has_focus(), "fix focus in the input box")
	_check(tab.handle_key(_key(KEY_LEFT)), "fix arrow swallowed while composing and focused (stage 159)")
	_check(tab.get("_held_moves").is_empty(), "fix no held move while composing and focused")
	# Esc で入力欄から抜けられる。
	_check(tab.handle_key(_key(KEY_ESCAPE)), "fix escape handled while composing")
	_check(not tab.input_box.has_focus(), "fix escape releases focus while composing")
	# Enter と文字キーは変換中は従来どおり守る (第79段・第88段)。
	tab.input_box.grab_focus()
	tab.input_box.text = "てすと"
	_check(tab.handle_key(_key(KEY_ENTER)), "fix enter swallowed while composing (stage 159)")
	_check(queue.is_empty(), "fix nothing sent by enter while composing")
	tab.input_box.release_focus()
	var a_ev := _key(KEY_A)
	a_ev.unicode = 97
	_check(not tab.handle_key(a_ev), "fix character key still passes while composing")
	var ctrl_up := _key(KEY_UP, KEY_UP)
	ctrl_up.ctrl_pressed = true
	_check(not tab.handle_key(ctrl_up), "fix ctrl+arrow still passes while composing")
	_check(tab.get("_held_moves").is_empty(), "fix no held move by ctrl+arrow while composing")
	# 抜け道の判定そのもの。
	_check(tab.ime_nav_passthrough(_key(KEY_TAB)), "fix passthrough tab")
	_check(tab.ime_nav_passthrough(_key(KEY_KP_8)), "fix passthrough numpad 8")
	_check(not tab.ime_nav_passthrough(_key(KEY_ENTER)), "fix no passthrough enter")
	_check(not tab.ime_nav_passthrough(a_ev), "fix no passthrough character key")
	tab.set("_ime_test_forced", -1)


# -- 第5部: 実 Main のゲートもタブ側の判定で動く (第145段) --------

func _part5_setup() -> void:
	_mtab.set("_ime_test_forced", 1)
	_mtab.session.wire_trace_lines.clear()
	_part5_focus_before = _mtab.input_box.has_focus()
	_feed(KEY_TAB)


func _poll_trace_tab() -> void:
	if _mtab == null or _mtab.session == null:
		return
	for ln in _mtab.session.wire_trace_lines:
		if "KEY" in ln and "code=Tab" in ln and "ime=true" in ln:
			_trace_tab_found = ln
			return


func _part5_check() -> void:
	# Main のゲートがタブ側の ime_composing() を見るようになった
	# ため、強制した変換中がトレースに ime=true として残る。
	_check(not _trace_tab_found.is_empty(), "fix Main trace records forced composing as ime=true")
	if not _trace_tab_found.is_empty():
		print("trace excerpt: ", _trace_tab_found)
	# 変換中でも、実入力経路の Tab がフォーカス切替として届く。
	_check(_mtab.input_box.has_focus() != _part5_focus_before, "fix Tab toggles focus through Main while composing")
	_mtab.set("_ime_test_forced", -1)
