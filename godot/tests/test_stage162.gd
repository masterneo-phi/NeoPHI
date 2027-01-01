extends SceneTree
## 第162段のテスト: IME 確定文字列の照合・補完ガード。
## Windows 新 IME の実機ログ (第160段) で確定した形——
## 2文字以上の変換候補が空になり、直後に新しい変換が始まり
## (自動確定)、本文へ候補-末尾1文字だけ入ったら、不足の
## 1文字を補う。Enter 確定 (候補が全部入る)、Esc 取消
## (本文挿入なし)、候補と関係ない挿入、選択の置き換え、
## ガード無効時では補わない。1文字候補 (川・小など) は
## 候補-末尾1文字が空で本文照合が使えないため、候補が
## 空になった直後 (60ms 以内) に新しい変換が始まる /
## 次の文字が本文へ入る / Enter 確定キーが届いた、の
## いずれかを自動確定・確定の証拠とし、Esc・Backspace・
## Delete キーが届いていれば取消として補わない。証拠が
## あっても通常の確定挿入が遅れて届く場合に備え、猶予
## (120ms) 待って本文へ候補が入っていなければ補う。
## 実 IME は headless で再現できないため、変換遷移は
## _ime_guard_note_change の直接呼び出し、本文挿入は
## insert_text_at_caret で模す。Windows 限定ゲートは
## _ime_complete_test_forced で固定する。
##
## 使い方: godot --headless --path . -s tests/test_stage162.gd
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


func _make_tab() -> PhiCharacter:
	var cfg := PhiConfig.new()
	cfg.log_auto_save = false
	cfg.ui_style = "old"
	cfg.wire_trace = true
	cfg.log_save_dir = "user://stage162_logs"
	var tab := PhiCharacter.new()
	tab.setup(GameAssets.new(), cfg, PhiFont.make_ui_font(),
		PhiFont.make_bold_font(), PhiLogFilter.new(),
		PhiTagMenu.parse(PhiTagMenu.DEFAULT_XML))
	root.add_child(tab)
	tab.position = Vector2.ZERO
	tab.size = Vector2(1280, 1024)
	tab.set("_ime_test_forced", 1)
	tab.set("_ime_complete_test_forced", 1)
	return tab


func _reset(tab: PhiCharacter, text: String, caret_col: int = -1) -> void:
	tab.call("_ime_complete_clear")
	if tab.has_method("_ime_single_clear"):
		tab.call("_ime_single_clear")
	tab.set("_ime_cancel_key_msec", -100000)
	tab.set("_ime_enter_key_msec", -100000)
	tab.set("_ime_complete_last_inserted", "")
	tab.set("_ime_guard_last_ime_text", "")
	tab.input_box.text = text
	tab.set("_ime_guard_prev_text", text)
	tab.input_box.set_caret_line(0, true, true, 0, false)
	tab.input_box.set_caret_column(
		text.length() if caret_col < 0 else caret_col)


func _ime(tab: PhiCharacter, texts: Array) -> void:
	for t in texts:
		tab.call("_ime_guard_note_change", t, Time.get_ticks_msec(),
			"notify")


func _key(tab: PhiCharacter, keycode: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = true
	tab.note_input_key(ev)


func _insert(tab: PhiCharacter, text: String) -> void:
	if not text.is_empty():
		tab.input_box.insert_text_at_caret(text)


func _has_trace(tab: PhiCharacter, needle: String) -> bool:
	for ln in tab.session.wire_trace_lines:
		if needle in str(ln):
			return true
	var dir := DirAccess.open("user://stage162_logs")
	if dir != null:
		for name in dir.get_files():
			var f := FileAccess.open(
				"user://stage162_logs".path_join(name), FileAccess.READ)
			if f != null and needle in f.get_as_text():
				return true
	return false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	OS.execute("rm", ["-rf",
		ProjectSettings.globalize_path("user://stage162_logs")])
	var tab := _make_tab()
	await process_frame
	tab.input_box.grab_focus()
	await process_frame
	check(tab.input_box.has_focus(), "s162 input focused")

	# (1) 自動確定で末尾1文字が落ちた形: 補完される。
	# 実機ログの「連続」->""->"ｄ"、本文へ「連」だけ、と同じ順序。
	_reset(tab, "abc")
	_ime(tab, ["れんぞく", "連続", "", "ｄ"])
	_insert(tab, "連")
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abc連続", "s162 auto commit last char completed")
	check_eq(tab.input_box.get_caret_column(), 5, "s162 caret after completed char")
	check(_has_trace(tab, "IME COMPLETE"), "s162 complete traced")

	# (2) 本文挿入が新しい変換開始の通知より先でも補完される。
	_reset(tab, "abc")
	_ime(tab, ["れんぞく", "連続", ""])
	_insert(tab, "連")
	await process_frame
	check_eq(tab.input_box.text, "abc連", "s162 not completed before new composition")
	_ime(tab, ["ｄ"])
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abc連続", "s162 completed when new composition starts")

	# (3) Enter 確定 (候補が全部入る) では補わない。
	# 確定後に素早く次の変換が始まっても二重にならない。
	_reset(tab, "abc")
	_ime(tab, ["れんぞく", "連続", ""])
	_insert(tab, "連続")
	_ime(tab, ["ｄ"])
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abc連続", "s162 enter commit not duplicated")

	# (4) 新しい変換が始まった後に候補が全部届いても補わない
	# (遅れて全部届く環境での二重防止)。
	_reset(tab, "abc")
	_ime(tab, ["れんぞく", "連続", "", "ｄ"])
	_insert(tab, "連続")
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abc連続", "s162 full arrival after new start kept")

	# (5) Esc 取消: 本文挿入が無ければ何も起きない。
	# 次の変換の確定が候補と関係なければ補わない。
	_reset(tab, "abc")
	_ime(tab, ["れんぞく", "連続", "", "ｄ", "ど", "ド", ""])
	_insert(tab, "ド")
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abcド", "s162 cancel then unrelated commit kept")

	# (6) 候補-末尾1文字が入っても、新しい変換が始まらない
	# まま猶予を過ぎたら補わない (取消後に偶然同じ文字を
	# 打った場合の誤補完防止)。
	_reset(tab, "abc")
	_ime(tab, ["れんぞく", "連続", ""])
	_insert(tab, "連")
	await create_timer(0.35).timeout
	_ime(tab, ["ｄ"])
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abc連", "s162 expired match not completed")

	# (7) 1文字候補の自動確定: 候補が空になり直後に新しい
	# 変換が始まり、本文へ何も入らなければ候補を補う
	# (Kimiki 報告「小」「川」など一文字変換で消える)。
	_reset(tab, "abc")
	_ime(tab, ["かわ", "川", "", "ｄ"])
	await create_timer(0.3).timeout
	check_eq(tab.input_box.text, "abc川", "s162 single char auto commit completed")
	check_eq(tab.input_box.get_caret_column(), 4, "s162 single caret after completion")

	# (7b) 1文字候補の Esc 取消: Esc キーが届いていれば、
	# 直後に新しい変換が始まっても補わない。
	_reset(tab, "abc")
	_ime(tab, ["かわ", "川"])
	_key(tab, KEY_ESCAPE)
	_ime(tab, ["", "ｄ"])
	await create_timer(0.3).timeout
	check_eq(tab.input_box.text, "abc", "s162 single esc cancel not completed")

	# (7c) Esc キーが届かない環境でも、取消後に間を置いて
	# 打ち直した場合は証拠の窓 (60ms) を過ぎるので補わない。
	_reset(tab, "abc")
	_ime(tab, ["かわ", "川", ""])
	await create_timer(0.15).timeout
	_ime(tab, ["ｄ"])
	await create_timer(0.3).timeout
	check_eq(tab.input_box.text, "abc", "s162 single slow retype not completed")

	# (7d) 1文字候補が通常どおり本文へ入れば二重にしない。
	# 新しい変換開始の後に遅れて入る形でも同じ。
	_reset(tab, "abc")
	_ime(tab, ["かわ", "川", "", "ｄ"])
	_insert(tab, "川")
	await create_timer(0.3).timeout
	check_eq(tab.input_box.text, "abc川", "s162 single normal arrival not duplicated")

	# (7e) 1文字候補の Enter 確定で本文へ入らなかった形:
	# Enter キーが証拠になり、新しい変換が始まらなくても補う。
	_reset(tab, "abc")
	_ime(tab, ["かわ", "川"])
	_key(tab, KEY_ENTER)
	_ime(tab, [""])
	await create_timer(0.3).timeout
	check_eq(tab.input_box.text, "abc川", "s162 single enter commit completed")

	# (7f) Backspace で候補を消した取消では補わない。
	_reset(tab, "abc")
	_ime(tab, ["かわ", "川"])
	_key(tab, KEY_BACKSPACE)
	_ime(tab, ["", "ｄ"])
	await create_timer(0.3).timeout
	check_eq(tab.input_box.text, "abc", "s162 single backspace cancel not completed")

	# (7g) 次が句読点で新しい変換が始まらない自動確定:
	# 句読点の本文挿入が証拠になり、その前へ補う。
	_reset(tab, "abc")
	_ime(tab, ["かわ", "川", ""])
	_insert(tab, "、")
	await create_timer(0.3).timeout
	check_eq(tab.input_box.text, "abc川、", "s162 single punctuation follow completed")

	# (7h) 候補が空になる遷移を見逃し、次の変換 (ローマ字)
	# へ直接移った形でも補う。候補の入替 (川->側) では
	# 補わず、入替後の候補が自動確定したらその候補を補う。
	_reset(tab, "abc")
	_ime(tab, ["かわ", "川", "ｄ"])
	await create_timer(0.3).timeout
	check_eq(tab.input_box.text, "abc川", "s162 single coalesced transition completed")
	_reset(tab, "abc")
	_ime(tab, ["かわ", "川", "側", "", "ｄ"])
	await create_timer(0.3).timeout
	check_eq(tab.input_box.text, "abc側", "s162 single candidate swap then completed")

	# (7i) 1文字候補の取消後に候補と関係ない確定が入っても
	# 補わない (証拠の窓を過ぎた挿入は証拠にしない)。
	_reset(tab, "abc")
	_ime(tab, ["かわ", "川", ""])
	await create_timer(0.15).timeout
	_insert(tab, "ド")
	await create_timer(0.3).timeout
	check_eq(tab.input_box.text, "abcド", "s162 single unrelated late insertion kept")

	# (7j) 猶予が過ぎる前に補完を試みても補わない
	# (遅れて届く通常挿入と二重にしないため)。
	_reset(tab, "abc")
	_ime(tab, ["かわ", "川", "", "ｄ"])
	tab.call("_ime_single_try_complete")
	check_eq(tab.input_box.text, "abc", "s162 single not completed before grace")
	await create_timer(0.3).timeout
	check_eq(tab.input_box.text, "abc川", "s162 single completed after grace")

	# (8) 候補の編集 (魔法->魔) を経た確定が本文へ入れば
	# 二重にしない (1文字候補の猶予内に届いた挿入が優先)。
	_reset(tab, "abc")
	_ime(tab, ["まほう", "魔法", "魔", "", "ｘ"])
	_insert(tab, "魔")
	await create_timer(0.3).timeout
	check_eq(tab.input_box.text, "abc魔", "s162 edited candidate not duplicated")

	# (9) 選択範囲の置き換え (削除を伴う変化) では補わない。
	_reset(tab, "abc")
	_ime(tab, ["れんぞく", "連続", "", "ｄ"])
	tab.input_box.text = "a連c"
	tab.set("_ime_guard_prev_text", "abc")
	tab.call("_on_input_text_changed")
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "a連c", "s162 selection replacement not completed")

	# (10) 文中のキャレット位置でも正しい場所へ補う。
	_reset(tab, "aXb", 1)
	_ime(tab, ["れんぞく", "連続", "", "ｄ"])
	_insert(tab, "連")
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "a連続Xb", "s162 completed in middle of text")
	check_eq(tab.input_box.get_caret_column(), 3, "s162 caret in middle after completion")

	# (11) 3文字候補でも末尾1文字だけ補う。
	_reset(tab, "abc")
	_ime(tab, ["どらま", "ドラマ", "", "ｒ"])
	_insert(tab, "ドラ")
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abcドラマ", "s162 three char candidate completed")

	# (12) ガード無効 (Windows 以外) では補わない。
	tab.set("_ime_complete_test_forced", 0)
	_reset(tab, "abc")
	_ime(tab, ["れんぞく", "連続", "", "ｄ"])
	_insert(tab, "連")
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abc連", "s162 disabled guard does nothing")
	tab.set("_ime_complete_test_forced", 1)

	# (13) 再発経路: 候補が空になる遷移を見逃し、次の変換へ
	# 直接移った形 (フレーム落ち・通知合体) でも補完される。
	_reset(tab, "abc")
	_ime(tab, ["れんぞく", "連続", "ｄ"])
	_insert(tab, "連")
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abc連続", "s162 coalesced empty transition completed")

	# (14) 再発経路: 本文挿入が候補の空通知より先に届いた形。
	_reset(tab, "abc")
	_ime(tab, ["れんぞく", "連続"])
	_insert(tab, "連")
	_ime(tab, ["", "ｄ"])
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abc連続", "s162 insertion before empty notice completed")

	# (15) 再発経路: 次が句読点で新しい変換が始まらない形。
	_reset(tab, "abc")
	_ime(tab, ["れんぞく", "連続", ""])
	_insert(tab, "連")
	_insert(tab, "、")
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abc連続、", "s162 punctuation follow completed")

	# (16) 候補の入替 (連続->連属) を経た確定では補わない。
	_reset(tab, "abc")
	_ime(tab, ["れんぞく", "連続", "連属", ""])
	_insert(tab, "連属")
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abc連属", "s162 candidate swap not completed")

	# (17) 候補形成より前の挿入を後の照合へ持ち越さない。
	_reset(tab, "abc")
	_insert(tab, "連")
	await process_frame
	_ime(tab, ["れ", "れん", "れんぞく", "連続", "", "ｄ"])
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abc連", "s162 stale insertion not completed")

	# (18) 全部届いた挿入が空通知より先でも二重にならない。
	_reset(tab, "abc")
	_ime(tab, ["れんぞく", "連続"])
	_insert(tab, "連続")
	_ime(tab, ["", "ｄ"])
	await process_frame
	await process_frame
	check_eq(tab.input_box.text, "abc連続", "s162 full insertion first not duplicated")

	tab.free()
	print("test_stage162: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
