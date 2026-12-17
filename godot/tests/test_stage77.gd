extends SceneTree
## 第77段のテスト: (1) 同時押し (斜め) の送信。第163段で
## Philly 式に変え、最初の方向キーも相方も押した瞬間に
## 成分の1歩だけを送る。(2) リスト表示中のテンキー:
## 入力欄にフォーカスがある時は入力欄へ譲り、無い時は直接選べる
## (v0.5.25 の仕様。旧仕様「フォーカスがあっても直接選べる」は廃止)。
##
## 使い方: godot --headless --path . -s tests/test_stage77.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

var _failures := 0
var _checks := 0
var _tab: PhiCharacter = null
var _frames := 0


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


func _key(keycode: Key) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	return ev


func _queue() -> Array:
	return _tab.session.get("_send_queue")


func _reset_keys() -> void:
	_tab.clear_held_input()
	_queue().clear()


func _initialize() -> void:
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
	if _frames == 2:
		_test_chord()
		_tab.input_box.grab_focus()
	elif _frames == 4:
		_test_list_focus()
		print("test_stage77: ", _checks, " checks, ", _failures, " failures")
		quit(1 if _failures > 0 else 0)


func _test_chord() -> void:
	var tab := _tab
	if tab.input_box.has_focus():
		tab.input_box.release_focus()
	# (1) 第163段: 最初の方向キーは保留されず、押した瞬間に1歩。
	_reset_keys()
	_check(tab.handle_key(_key(KEY_UP)), "s77 up handled")
	_check_eq(_queue(), ["go N"], "s77 first key sends at once")
	# (2) 相方は追加分の1歩だけ (成分が二重にならない)。
	_check(tab.handle_key(_key(KEY_RIGHT)), "s77 right handled")
	_check_eq(_queue(), ["go N", "go E"], "s77 chord is two component steps")
	# (3) 短いタップは押した時点で1歩、離しても増えない。
	_reset_keys()
	_check(tab.handle_key(_key(KEY_UP)), "s77 tap up handled")
	_check_eq(_queue(), ["go N"], "s77 tap sends on press")
	tab.release_held_move(_key(KEY_UP))
	_check_eq(_queue(), ["go N"], "s77 tap release sends nothing")
	# (4) 保持が流れた後の追加キーも追加分の1歩だけ。
	_reset_keys()
	_check(tab.handle_key(_key(KEY_UP)), "s77 hold up handled")
	_check(tab.handle_key(_key(KEY_RIGHT)), "s77 late right handled")
	_check_eq(_queue(), ["go N", "go E"], "s77 late chord adds one step")
	# (5) 回転キーのタップも押した時点で送る。
	_reset_keys()
	_check(tab.handle_key(_key(KEY_9)), "s77 nine handled")
	_check_eq(_queue(), ["turn r"], "s77 turn tap sends on press")
	tab.release_held_move(_key(KEY_9))
	_check_eq(_queue(), ["turn r"], "s77 turn release sends nothing")
	_reset_keys()

func _test_list_focus() -> void:
	var tab := _tab
	_check(tab.input_box.has_focus(), "s77 input focused")
	var lines: Array[String] = ["[ 1] wizard eye", "[ 2] cure", "[ 3] harm"]
	tab.set("_list_lines", lines)
	tab.set("_list_active", true)
	tab._show_list_overlay()
	_queue().clear()
	# (7) フォーカスが入力欄にある時のテンキーは入力欄へ譲る
	# (数字を打って Enter で答える操作の妨げにしないため)。
	_check(not tab.handle_key(_key(KEY_KP_3)), "s77 kp3 goes to input when focused")
	_check_eq(_queue(), [], "s77 kp3 sends nothing when focused")
	# (7b) フォーカスが入力欄に無ければ、テンキーで直接選べる。
	root.gui_release_focus()
	_check(tab.handle_key(_key(KEY_KP_3)), "s77 kp3 handled in list")
	_check_eq(_queue(), ["3"], "s77 kp3 sends row 3")
	_check_eq(tab.input_box.text, "", "s77 kp3 not typed")
	# (8) リストを出し直し、↓ はリストの選択移動になる。
	tab.set("_list_active", true)
	tab._show_list_overlay()
	var box: ItemList = tab.get("_list_box")
	box.select(0)
	_check(tab.handle_key(_key(KEY_DOWN)), "s77 down handled in list")
	_check_eq(Array(box.get_selected_items()), [1], "s77 down moves list selection")
	# (9) リストが扱わない文字キーは入力欄へ流れる (消費しない)。
	# 第86段で「選択後は入力欄のフォーカスも外れる」ようになった
	# ので、この場面の前提としてフォーカスを入れ直す。
	tab.input_box.grab_focus()
	_check(not tab.handle_key(_key(KEY_H)), "s77 letter passes to input")
	tab.set("_list_active", false)
	tab._hide_list_overlay()
