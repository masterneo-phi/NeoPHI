extends SceneTree
## 第171段のテスト: Mac クラッシュ (MessageQueue 溢れ) 修正。
## - ログ欄リサイズ後の描き直し待ちと Eagle リサイズ待ちは
##   call_deferred の自己再投入ではなく process_frame の
##   await で待つ。deferred flush 中は process frame が
##   進まないため、自己再投入型は同一 flush 内で回り続けて
##   MessageQueue (32MB) を埋め、Godot の statistics()
##   診断側のバグで落ち得た。
## - resized 連発でも保留は1件だけに合体し、起床は
##   フレームごとに1回だけ。静定後に rebuild/redraw は
##   1回だけ走る。
## - 入力欄高さ合わせの予約も resized 連発で
##   1件だけに合体する。
##
## 使い方: godot --headless --path . -s tests/test_stage171.gd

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


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


func _test_static_no_self_requeue() -> void:
	var character := _read("res://scripts/phi_character.gd")
	var eagle := _read("res://scripts/phi_eagle_view.gd")
	check(not character.is_empty(), "s171 phi_character.gd readable")
	check(not eagle.is_empty(), "s171 phi_eagle_view.gd readable")
	# 自己再投入型の deferred が残っていないこと。
	check(not character.contains("call_deferred(\"_log_resize_rebuild_tick\")"),
		"s171 no call_deferred self-requeue for log resize")
	check(not eagle.contains("call_deferred(\"_resize_tick\")"),
		"s171 no call_deferred self-requeue for eagle resize")
	check(character.contains("await get_tree().process_frame"),
		"s171 log resize waits on process_frame")
	check(eagle.contains("await get_tree().process_frame"),
		"s171 eagle resize waits on process_frame")
	# 入力欄高さ合わせは合体フラグ付きの予約だけ。
	check(character.contains("_apply_input_height_queued"),
		"s171 input height deferred is coalesced")
	check(not character.contains("call_deferred(\"_apply_input_height"),
		"s171 no input height call_deferred")
	# ログ描き直し自体も合体フラグ経由のまま。
	check(character.contains("_img_rebuild_queued"),
		"s171 log rebuild queue stays coalesced")


func _make_tab(container: Control) -> PhiCharacter:
	var tab := PhiCharacter.new()
	tab.setup(GameAssets.new(), PhiConfig.new(),
		PhiFont.make_ui_font(), PhiFont.make_bold_font(),
		PhiLogFilter.new(), {})
	tab.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.add_child(tab)
	return tab


func _test_log_resize() -> void:
	var container := Control.new()
	container.size = Vector2(1280, 1024)
	root.add_child(container)
	var tab := _make_tab(container)
	await process_frame
	await process_frame
	# 画像入りログ行がある状態で resized を連発させる
	# (裏タブ初回表示で幅が跳ねる形)。
	tab._log_lines = [{"imgs": ["https://example.invalid/x.png"]}]
	tab._img_fit_width = 0.0
	if tab.log_view != null:
		tab.log_view.size = Vector2(600, 400)
	var wakes0: int = tab._log_resize_wait_wakes
	var rebuilds0: int = tab._log_resize_rebuilds
	for i in range(200):
		tab._on_log_view_resized()
	# 同一 flush/フレーム内では回り続けない: 保留は1件、
	# 起床も rebuild もまだ起きていない。
	check(tab.debug_log_resize_pending(),
		"s171 log resize pending after resized burst")
	check_eq(tab._log_resize_wait_wakes, wakes0,
		"s171 log resize does not spin in same frame")
	check_eq(tab._log_resize_rebuilds, rebuilds0,
		"s171 log resize rebuild not run during burst")
	# 静定しない間 (印が未来) はフレームごとに1回だけ起きる。
	tab._log_resize_frame = Engine.get_process_frames() + 100000
	tab._log_resize_msec = Time.get_ticks_msec() + 100000
	var frames := 0
	for i in range(4):
		await process_frame
		frames += 1
	check(tab.debug_log_resize_pending(),
		"s171 log resize stays pending while not settled")
	check(tab._log_resize_wait_wakes - wakes0 <= frames + 1,
		"s171 log resize wakes at most once per frame")
	check_eq(tab._log_resize_rebuilds, rebuilds0,
		"s171 log resize no rebuild while not settled")
	# 静定したら rebuild は1回だけ。
	tab._log_resize_frame = Engine.get_process_frames() - 10
	tab._log_resize_msec = Time.get_ticks_msec() - 10000
	for i in range(4):
		await process_frame
	check(not tab.debug_log_resize_pending(),
		"s171 log resize pending cleared after settle")
	check_eq(tab._log_resize_rebuilds, rebuilds0 + 1,
		"s171 log resize rebuild exactly once after settle")
	# 保留中にタブを閉じても (解放しても) 落ちない。
	tab._log_resize_frame = Engine.get_process_frames()
	tab._log_resize_msec = Time.get_ticks_msec()
	tab._queue_log_rebuild_after_resize()
	check(tab.debug_log_resize_pending(),
		"s171 log resize pending again before free")
	tab.queue_free()
	container.queue_free()
	await process_frame
	await process_frame
	check(true, "s171 freeing tab with pending log resize survives")


func _test_eagle_resize() -> void:
	var eagle := PhiEagleView.new()
	eagle.size = Vector2(560, 560)
	root.add_child(eagle)
	await process_frame
	var wakes0: int = eagle._resize_wait_wakes
	var redraws0: int = eagle._resize_redraws
	for i in range(200):
		eagle._on_resized_settle()
	check(eagle.debug_resize_pending(),
		"s171 eagle resize pending after resized burst")
	check_eq(eagle._resize_wait_wakes, wakes0,
		"s171 eagle resize does not spin in same frame")
	check_eq(eagle._resize_redraws, redraws0,
		"s171 eagle redraw not run during burst")
	eagle._resize_frame = Engine.get_process_frames() + 100000
	eagle._resize_msec = Time.get_ticks_msec() + 100000
	var frames := 0
	for i in range(4):
		await process_frame
		frames += 1
	check(eagle.debug_resize_pending(),
		"s171 eagle resize stays pending while not settled")
	check(eagle._resize_wait_wakes - wakes0 <= frames + 1,
		"s171 eagle resize wakes at most once per frame")
	check_eq(eagle._resize_redraws, redraws0,
		"s171 eagle no redraw while not settled")
	eagle._resize_frame = Engine.get_process_frames() - 10
	eagle._resize_msec = Time.get_ticks_msec() - 10000
	for i in range(4):
		await process_frame
	check(not eagle.debug_resize_pending(),
		"s171 eagle resize pending cleared after settle")
	check_eq(eagle._resize_redraws, redraws0 + 1,
		"s171 eagle redraw exactly once after settle")
	# 保留中に窓を閉じても (解放しても) 落ちない。
	eagle._on_resized_settle()
	check(eagle.debug_resize_pending(),
		"s171 eagle resize pending again before free")
	eagle.queue_free()
	await process_frame
	await process_frame
	check(true, "s171 freeing eagle with pending resize survives")


func _test_input_height_coalesce() -> void:
	var container := Control.new()
	container.size = Vector2(1280, 1024)
	root.add_child(container)
	var tab := _make_tab(container)
	await process_frame
	await process_frame
	for i in range(200):
		tab._on_input_split_resized()
	check(tab._apply_input_height_queued,
		"s171 input height queued once during burst")
	await process_frame
	await process_frame
	check(not tab._apply_input_height_queued,
		"s171 input height cleared after frame")
	tab.queue_free()
	container.queue_free()
	await process_frame


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_static_no_self_requeue()
	await _test_log_resize()
	await _test_eagle_resize()
	await _test_input_height_coalesce()
	print("test_stage171: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
