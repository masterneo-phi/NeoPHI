extends SceneTree
## 第159段のテスト: Windows で変換後に続けて打ち込むと
## 確定済みの最後の1文字が消える問題への対策。
## - 変換中・入力欄フォーカス時の編集キー (矢印・Backspace・
##   Enter・Space 等) は IME の操作として捨て、TextEdit の
##   キャレット移動・選択・本文削除にしない。確定文字は通す。
## - 変換の切れ目で削除キーの意図無しに本文から1文字だけ
##   消えたら、その文字を戻す。Backspace の意図がある時、
##   変換前に選択があった時 (選択の置き換え)、変換と無関係な
##   時、複数文字の削除では戻さない。
## 実 IME は headless で再現できないため、_ime_test_forced で
## 変換状態を固定し、消失は本文の直接書き換えで模す。
##
## 使い方: godot --headless --path . -s tests/test_stage159.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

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


func _key(keycode: Key, unicode: int = 0) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.unicode = unicode
	return ev


func _make_tab() -> PhiCharacter:
	var cfg := PhiConfig.new()
	cfg.log_auto_save = false
	cfg.ui_style = "old"
	var tab := PhiCharacter.new()
	tab.setup(GameAssets.new(), cfg, PhiFont.make_ui_font(),
		PhiFont.make_bold_font(), PhiLogFilter.new(),
		PhiTagMenu.parse(PhiTagMenu.DEFAULT_XML))
	root.add_child(tab)
	tab.position = Vector2.ZERO
	tab.size = Vector2(1280, 1024)
	return tab


func _set_text(tab: PhiCharacter, text: String) -> void:
	tab.input_box.text = text
	# 直接代入は text_changed を出さないため、ガード側も同期する。
	tab.set("_ime_guard_prev_text", text)
	var last := maxi(tab.input_box.get_line_count() - 1, 0)
	tab.input_box.set_caret_line(last, true, true, 0, false)
	tab.input_box.set_caret_column(tab.input_box.get_line(last).length())


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var tab := _make_tab()
	await process_frame
	tab.input_box.grab_focus()
	await process_frame
	check(tab.input_box.has_focus(), "s159 input focused")

	# (1) 変換中の編集キーは捨てる。キャレットも本文も動かない。
	_set_text(tab, "連続ドラマ")
	tab.set("_ime_test_forced", 1)
	check(tab.handle_key(_key(KEY_LEFT)), "s159 left swallowed while composing")
	check_eq(tab.input_box.get_caret_column(), 5, "s159 caret stays while composing")
	check(tab.handle_key(_key(KEY_BACKSPACE, 8)), "s159 backspace swallowed while composing")
	check(tab.handle_key(_key(KEY_ENTER, 13)), "s159 enter swallowed while composing")
	check(tab.handle_key(_key(KEY_SPACE, 32)), "s159 space swallowed while composing")
	check_eq(tab.input_box.text, "連続ドラマ", "s159 text untouched by compose keys")
	check(tab.session.get("_send_queue").is_empty(), "s159 nothing sent while composing")
	# 確定文字を運ぶイベントは通す (TextEdit が挿入する)。
	check(not tab.ime_swallow_key(_key(KEY_NONE, 0x7D9A)), "s159 commit kanji passes")
	check(not tab.ime_swallow_key(_key(KEY_PAUSE, 0x3000)), "s159 commit fullwidth space passes")
	check(not tab.handle_key(_key(KEY_NONE, 0x7D9A)), "s159 commit key not handled by tab")
	# Tab の脱出路は残る (第145段)。
	check(tab.handle_key(_key(KEY_TAB)), "s159 tab still toggles while composing")
	check(not tab.input_box.has_focus(), "s159 tab releases focus while composing")
	# 地図側フォーカス時の矢印は変換中でも移動になる。
	check(tab.handle_key(_key(KEY_UP)), "s159 arrow moves on map side while composing")
	tab.release_held_move(_key(KEY_UP))
	tab.session.get("_send_queue").clear()
	tab.input_box.grab_focus()
	await process_frame

	# (2) 変換の切れ目で最後の1文字が消えたら戻す。
	_set_text(tab, "連続ドラマ")
	tab.set("_ime_pre_selection", false)
	tab.set("_ime_delete_intent_msec", -100000)
	tab.input_box.backspace()
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "連続ドラマ", "s159 deleted last char restored")
	check_eq(tab.input_box.get_caret_column(), 5, "s159 caret after restored char")

	# (3) Backspace の意図がある削除は戻さない。
	tab.set("_ime_test_forced", 0)
	tab.note_input_key(_key(KEY_BACKSPACE, 8))
	tab.set("_ime_test_forced", 1)
	tab.input_box.backspace()
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "連続ドラ", "s159 intended backspace deletion kept")

	# (4) 変換前に選択があった場合 (選択の置き換え) は戻さない。
	_set_text(tab, "連続ドラマ")
	tab.set("_ime_delete_intent_msec", -100000)
	tab.set("_ime_pre_selection", true)
	tab.input_box.backspace()
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "連続ドラ", "s159 selection replacement kept")
	tab.set("_ime_pre_selection", false)

	# (5) 複数文字の削除は戻さない。
	_set_text(tab, "連続ドラマ")
	tab.input_box.select(0, 2, 0, 5)
	tab.input_box.delete_selection()
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "連続", "s159 multi char deletion kept")

	# (6) 変換と無関係な1文字削除は戻さない。
	_set_text(tab, "連続ドラマ")
	tab.set("_ime_test_forced", 0)
	tab.set("_ime_guard_last_change_msec", -100000)
	tab.input_box.backspace()
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "連続ドラ", "s159 unrelated deletion kept")

	# (7) 変換終了直後 (確定の切れ目) の消失も戻す。
	_set_text(tab, "連続ドラマ")
	tab.call("_ime_guard_note_change", "どらま", Time.get_ticks_msec())
	tab.call("_ime_guard_note_change", "", Time.get_ticks_msec())
	tab.input_box.backspace()
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "連続ドラマ", "s159 deletion right after commit restored")

	print("test_stage159: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
