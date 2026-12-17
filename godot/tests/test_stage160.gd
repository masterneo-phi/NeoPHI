extends SceneTree
## 第160段のテスト: IME 診断ログ。WireTrace 有効時だけ、
## 変換文字列の遷移・本文の差分・フォーカスを wire 記録へ
## 残す。無効時は一切残さない。実 IME は headless で
## 再現できないため、遷移は _ime_guard_note_change の
## 直接呼び出し、本文差分は入力欄の書き換えで模す。
##
## 使い方: godot --headless --path . -s tests/test_stage160.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

var _checks := 0
var _failures := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func _make_tab(wire: bool) -> PhiCharacter:
	var cfg := PhiConfig.new()
	cfg.log_auto_save = false
	cfg.ui_style = "old"
	cfg.wire_trace = wire
	# 記録は _process でファイルへ書き出されて消えるため、
	# テスト専用フォルダへ出してファイル側も読む。
	cfg.log_save_dir = "user://stage160_logs"
	var tab := PhiCharacter.new()
	tab.setup(GameAssets.new(), cfg, PhiFont.make_ui_font(),
		PhiFont.make_bold_font(), PhiLogFilter.new(),
		PhiTagMenu.parse(PhiTagMenu.DEFAULT_XML))
	root.add_child(tab)
	tab.position = Vector2.ZERO
	tab.size = Vector2(1280, 1024)
	tab.set("_ime_test_forced", 1)
	return tab


func _lines(tab: PhiCharacter) -> Array:
	return tab.session.wire_trace_lines


func _has(tab: PhiCharacter, needle: String) -> bool:
	for ln in _lines(tab):
		if needle in str(ln):
			return true
	var dir := DirAccess.open("user://stage160_logs")
	if dir != null:
		for name in dir.get_files():
			var f := FileAccess.open(
				"user://stage160_logs".path_join(name), FileAccess.READ)
			if f != null and needle in f.get_as_text():
				return true
	return false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	OS.execute("rm", ["-rf",
		ProjectSettings.globalize_path("user://stage160_logs")])
	# エスケープとコードポイントの純粋部。
	check(PhiCharacter.ime_trace_escape("a\"b\nc\\d") == "a\\\"b\\nc\\\\d",
		"s160 escape quote/newline/backslash")
	check(PhiCharacter.ime_trace_codepoints("連続") == "9023,7D9A",
		"s160 codepoints")

	# WireTrace 有効時は設定保存でも消えず、次回起動でも有効。
	var saved_cfg := PhiConfig.new()
	saved_cfg.wire_trace = true
	check(saved_cfg.save_file("user://stage160_debug.ini"),
		"s160 wire trace config saved")
	var loaded_cfg := PhiConfig.new()
	check(loaded_cfg.load_file("user://stage160_debug.ini")
		and loaded_cfg.wire_trace,
		"s160 wire trace survives config save")
	DirAccess.remove_absolute(
		ProjectSettings.globalize_path("user://stage160_debug.ini"))

	# WireTrace 無効時は記録しない。
	var off := _make_tab(false)
	await process_frame
	off.call("_ime_guard_note_change", "れんぞく", Time.get_ticks_msec(), "notify")
	check(_lines(off).is_empty(), "s160 no trace when wire off")
	off.free()

	# 有効時: 変換遷移・自動確定の形・本文差分・フォーカス。
	var tab := _make_tab(true)
	await process_frame
	tab.input_box.grab_focus()
	await process_frame
	check(_has(tab, "IME FOCUS in"), "s160 focus in traced")
	var now := Time.get_ticks_msec()
	tab.call("_ime_guard_note_change", "れんぞく", now, "notify")
	tab.call("_ime_guard_note_change", "連続", now + 10, "notify")
	# 自動確定して次の読みが始まる形 (候補が本文へ入る前)。
	tab.call("_ime_guard_note_change", "ど", now + 20, "notify")
	check(_has(tab, "IME UPDATE src=notify"), "s160 ime update traced")
	check(_has(tab, "連続\"->\"ど"), "s160 candidate transition traced")
	check(_has(tab, "9023,7D9A"), "s160 candidate codepoints traced")
	# 同じ文字列の再通知は記録しない。
	tab.call("_ime_guard_note_change", "ど", now + 30, "poll")
	check(not _has(tab, "src=poll"), "s160 unchanged ime not traced")
	# 本文へ候補-1文字だけ入った形が TEXT 行で見える。
	tab.input_box.text = "連"
	tab.set("_ime_guard_prev_text", "")
	tab.call("_on_input_text_changed")
	check(_has(tab, "IME TEXT"), "s160 text diff traced")
	check(_has(tab, "body=\"\"->\"連\""), "s160 text diff body traced")
	check(_has(tab, "len=0->1"), "s160 text diff len traced")
	# キー時点の状態文字列に変換文字列と本文が入る。
	var state := tab.ime_debug_state()
	check("body=\"連\"" in state, "s160 debug state body")
	check("caret=" in state and "focus=true" in state,
		"s160 debug state caret/focus")
	tab.input_box.release_focus()
	await process_frame
	check(_has(tab, "IME FOCUS out"), "s160 focus out traced")
	tab.free()

	print("test_stage160: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
