class_name PhiQuestMemoWindow
extends Window
## クエストメモの窓。左に一覧 (進行中 → 候補 → 完了、検索と
## 世界フィルタ付き)、右に見出し・本文・自由メモと文脈
## (世界 / エリア / 日時) を出し、編集・新規作成・複製・
## 削除・完了 / 再開・候補の採用 / 却下・「今の目的」の
## ピン留め・JSON 書き出し / 読み込みができる。
##
## データは bind() で渡された PhiQuestMemo (アクティブなタブ
## のもの) を直接読み書きし、変化は notify Callable で
## 呼び出し側へ知らせる ("entries" = メモの変化、
## "settings" = 検出・表示設定の変化)。設定は PhiConfig の
## quest_memo_* を読み書きする。テーマと transparent は
## 生成側 (main) が当てる (鑑定リスト窓と同じ作り)。

var title_font: Font = null
var title_size := 20

var _store: PhiQuestMemo = null
var _owner_name := ""
var _hostport := ""
var _world := ""
var _config: Variant = null
var _notify := Callable()
var _title_label: Label = null
var _owner_label: Label = null
var _search_edit: LineEdit = null
var _other_worlds_check: CheckBox = null
var _list: ItemList = null
var _count_label: Label = null
var _title_edit: LineEdit = null
var _meta_label: Label = null
var _body_edit: TextEdit = null
var _note_edit: TextEdit = null
var _save_button: Button = null
var _new_button: Button = null
var _dup_button: Button = null
var _delete_button: Button = null
var _adopt_button: Button = null
var _reject_button: Button = null
var _done_button: Button = null
var _pin_button: Button = null
var _export_button: Button = null
var _import_button: Button = null
var _status_label: Label = null
var _detect_check: CheckBox = null
var _detect_red_check: CheckBox = null
var _detect_item_check: CheckBox = null
var _detect_request_check: CheckBox = null
var _popup_check: CheckBox = null
var _objective_check: CheckBox = null
var _self_speech_edit: LineEdit = null
var _dictionary_edit: LineEdit = null
var _dictionary_list: ItemList = null
var _learning_label: Label = null
var _import_dialog: FileDialog = null
var _export_dialog: FileDialog = null
## 一覧に出しているメモ (絞り込み後、ItemList と同じ並び)。
var _shown: Array = []
var _current_id := ""
var _edit_dirty := false
var _loading := false
var _syncing_checks := false


func _init() -> void:
	title = ""
	visible = false
	_build()
	close_requested.connect(func() -> void:
		_save_edit_if_dirty()
		hide())


func bind(store: PhiQuestMemo, owner_name: String, hostport: String,
		world: String, config: Variant,
		notify: Callable = Callable()) -> void:
	## アクティブなタブのクエストメモへ結び付ける。
	_save_edit_if_dirty()
	_store = store
	_owner_name = owner_name
	_hostport = hostport
	_world = world
	_config = config
	_notify = notify
	_sync_checks_from_config()
	refresh()


func set_context(hostport: String, world: String) -> void:
	## 世界移動などで今の世界が変わった時の追随。
	_hostport = hostport
	_world = world
	if visible:
		refresh_external()


func shown_count() -> int:
	return _list.item_count


func shown_titles() -> Array:
	var out: Array = []
	for i in range(_list.item_count):
		out.append(_list.get_item_text(i))
	return out


func current_id() -> String:
	return _current_id


func status_text() -> String:
	return _status_label.text


func show_viewer() -> void:
	if title_font != null:
		_title_label.add_theme_font_override("font", title_font)
		_title_label.add_theme_font_size_override("font_size",
				title_size)
		var body := maxi(13, title_size - 5)
		for label in [_owner_label, _count_label, _status_label,
				_meta_label, _learning_label]:
			label.add_theme_font_override("font", title_font)
			label.add_theme_font_size_override("font_size", body)
		_list.add_theme_font_override("font", title_font)
		_list.add_theme_font_size_override("font_size", body)
		for edit in [_title_edit, _search_edit, _self_speech_edit,
				_dictionary_edit]:
			edit.add_theme_font_override("font", title_font)
			edit.add_theme_font_size_override("font_size", body)
		for edit in [_body_edit, _note_edit]:
			edit.add_theme_font_override("font", title_font)
			edit.add_theme_font_size_override("font_size", body)
	_sync_checks_from_config()
	refresh()
	if visible:
		grab_focus()
		return
	popup_centered(UiStyle.fit_popup_size(Vector2i(920, 780),
			get_tree().root.size))


func refresh() -> void:
	_rebuild_list(true)


func refresh_external() -> void:
	## 外部 (候補の到着など) からの更新。編集中の欄は
	## そのままにして、一覧だけ作り直す。
	_rebuild_list(false)


func _rebuild_list(reload_fields: bool) -> void:
	var keep := _current_id
	_shown = []
	if _store != null:
		_shown = _store.entries_sorted(_hostport, _world,
				_other_worlds_check.button_pressed)
	var query := _search_edit.text.strip_edges().to_lower()
	_list.clear()
	var keep_index := -1
	var counts := {PhiQuestMemo.STATUS_ACTIVE: 0,
			PhiQuestMemo.STATUS_CANDIDATE: 0,
			PhiQuestMemo.STATUS_DONE: 0}
	for i in range(_shown.size()):
		var e: Dictionary = _shown[i]
		counts[str(e.get("status", ""))] = int(
				counts.get(str(e.get("status", "")), 0)) + 1
		if not query.is_empty() and not _matches(e, query):
			continue
		var idx := _list.add_item(_list_text(e))
		_list.set_item_metadata(idx, i)
		if str(e.get("id", "")) == keep:
			keep_index = idx
	_count_label.text = "進行中 %d / 候補 %d / 完了 %d" % [
		int(counts[PhiQuestMemo.STATUS_ACTIVE]),
		int(counts[PhiQuestMemo.STATUS_CANDIDATE]),
		int(counts[PhiQuestMemo.STATUS_DONE])]
	if keep_index >= 0:
		_list.select(keep_index)
		var e: Dictionary = _shown[
				int(_list.get_item_metadata(keep_index))]
		_current_id = str(e.get("id", ""))
		if reload_fields:
			_load_fields(e)
		else:
			_update_buttons(e)
	elif _list.item_count > 0:
		_list.select(0)
		_show_at(0)
	else:
		_current_id = ""
		_load_fields({})
	_update_owner_label()
	_refresh_dictionary_ui()


func _list_text(e: Dictionary) -> String:
	var head := "【%s】" % PhiQuestMemo.status_label(
			str(e.get("status", "")))
	if bool(e.get("pinned", false)):
		head += "★"
	var text := head + " " + str(e.get("title", ""))
	var n := int(e.get("count", 1))
	if str(e.get("status", "")) == PhiQuestMemo.STATUS_CANDIDATE \
			and n > 1:
		text += " (×%d)" % n
	return text


func _matches(e: Dictionary, query: String) -> bool:
	for key in ["title", "body", "note", "world", "area"]:
		if str(e.get(key, "")).to_lower().contains(query):
			return true
	return false


func _update_owner_label() -> void:
	if _owner_name.is_empty():
		_owner_label.text = "キャラクター: (未接続)"
	else:
		_owner_label.text = "キャラクター: %s" % _owner_name
	if not _world.is_empty():
		_owner_label.text += " / 世界: %s" % _world


func _show_at(list_index: int) -> void:
	_save_edit_if_dirty()
	if list_index < 0 or list_index >= _list.item_count:
		_current_id = ""
		_load_fields({})
		return
	var e: Dictionary = _shown[
			int(_list.get_item_metadata(list_index))]
	_current_id = str(e.get("id", ""))
	_load_fields(e)


func _load_fields(e: Dictionary) -> void:
	_loading = true
	_title_edit.text = str(e.get("title", ""))
	_body_edit.text = str(e.get("body", ""))
	_note_edit.text = str(e.get("note", ""))
	_loading = false
	_edit_dirty = false
	if e.is_empty():
		_meta_label.text = "メモがありません。「新規作成」か、ログを右クリックして「クエストメモに追加」で作れます。"
	else:
		var place := str(e.get("world", ""))
		if not str(e.get("area", "")).is_empty():
			place += " / " + str(e.get("area", ""))
		if place.is_empty():
			place = "(記録なし)"
		var source_text := ""
		match str(e.get("source", "")):
			PhiQuestMemo.SOURCE_MANUAL:
				source_text = "ログから追加"
			PhiQuestMemo.SOURCE_HAND:
				source_text = "手書き"
			PhiQuestMemo.SOURCE_SELF:
				source_text = "自分の発言として登録"
			PhiQuestMemo.SOURCE_AUTO:
				source_text = "候補から採用"
			PhiQuestMemo.SOURCE_CANDIDATE:
				source_text = "候補 (" + PhiQuestMemo.detect_label(
						str(e.get("detect_kind", ""))) + ")"
		_meta_label.text = "%s / 場所: %s / 作成: %s / 更新: %s / %s" % [
			PhiQuestMemo.status_label(str(e.get("status", ""))),
			place, str(e.get("created", "")),
			str(e.get("updated", "")), source_text]
	_update_buttons(e)


func _update_buttons(e: Dictionary) -> void:
	var has := not e.is_empty() and _store != null
	var status := str(e.get("status", ""))
	_title_edit.editable = has
	_body_edit.editable = has
	_note_edit.editable = has
	_save_button.disabled = not has
	_dup_button.disabled = not has
	_delete_button.disabled = not has
	_new_button.disabled = _store == null
	_adopt_button.visible = has \
			and status == PhiQuestMemo.STATUS_CANDIDATE
	_reject_button.visible = _adopt_button.visible
	_done_button.visible = has \
			and status != PhiQuestMemo.STATUS_CANDIDATE
	_done_button.text = "再開する" \
			if status == PhiQuestMemo.STATUS_DONE else "完了にする"
	_pin_button.visible = has \
			and status == PhiQuestMemo.STATUS_ACTIVE
	_pin_button.text = "今の目的を外す" \
			if bool(e.get("pinned", false)) else "今の目的に設定"
	_export_button.disabled = _store == null
	_import_button.disabled = _store == null
	_self_speech_edit.editable = _store != null
	_dictionary_edit.editable = _store != null


func _save_edit_if_dirty() -> void:
	if not _edit_dirty or _store == null or _current_id.is_empty():
		return
	if _store.update_entry(_current_id, _title_edit.text,
			_body_edit.text, _note_edit.text):
		_edit_dirty = false
		_status_label.text = "保存しました"
		_emit_notify("entries")


func _emit_notify(what: String) -> void:
	if _notify.is_valid():
		_notify.call(what)


func _after_change(message: String) -> void:
	_status_label.text = message
	_emit_notify("entries")
	refresh()


# -- 操作 -------------------------------------------------------------------

func _on_new_pressed() -> void:
	if _store == null:
		return
	_save_edit_if_dirty()
	var entry := _store.add_manual("", _ctx(),
			PhiQuestMemo.SOURCE_HAND, "新しいメモ")
	if entry.is_empty():
		_status_label.text = "メモを作れませんでした (上限に達している可能性があります)"
		return
	_current_id = str(entry.get("id", ""))
	_after_change("新しいメモを作りました。見出しと本文を書いてください")
	_title_edit.grab_focus()
	_title_edit.select_all()


func _ctx() -> Dictionary:
	return {"hostport": _hostport, "world": _world, "area": ""}


func _on_save_pressed() -> void:
	_edit_dirty = true
	_save_edit_if_dirty()
	refresh()


func _on_delete_pressed() -> void:
	if _store == null or _current_id.is_empty():
		return
	_edit_dirty = false
	var title := _title_edit.text
	_store.remove(_current_id)
	_current_id = ""
	_after_change("削除しました: " + title)


func _on_dup_pressed() -> void:
	if _store == null or _current_id.is_empty():
		return
	_save_edit_if_dirty()
	var copy := _store.duplicate(_current_id)
	if copy.is_empty():
		_status_label.text = "複製できませんでした (上限に達している可能性があります)"
		return
	_current_id = str(copy.get("id", ""))
	_after_change("複製しました")


func _on_adopt_pressed() -> void:
	if _store == null or _current_id.is_empty():
		return
	_save_edit_if_dirty()
	if _store.adopt(_current_id):
		_after_change("候補をクエストメモに入れました")


func _on_reject_pressed() -> void:
	if _store == null or _current_id.is_empty():
		return
	_edit_dirty = false
	if _store.reject(_current_id):
		_current_id = ""
		_after_change("候補を却下しました (同じ文面はこの世界で再び候補にしません)")


func _on_done_pressed() -> void:
	if _store == null or _current_id.is_empty():
		return
	_save_edit_if_dirty()
	var e := _store.get_entry(_current_id)
	var to_done := str(e.get("status", "")) \
			!= PhiQuestMemo.STATUS_DONE
	if _store.set_status(_current_id,
			PhiQuestMemo.STATUS_DONE if to_done
			else PhiQuestMemo.STATUS_ACTIVE):
		_after_change("完了にしました" if to_done else "再開しました")


func _on_pin_pressed() -> void:
	if _store == null or _current_id.is_empty():
		return
	_save_edit_if_dirty()
	var e := _store.get_entry(_current_id)
	var on := not bool(e.get("pinned", false))
	if _store.set_pinned(_current_id, on):
		_after_change("「今の目的」に設定しました" if on
				else "「今の目的」を外しました")


func _refresh_dictionary_ui() -> void:
	if _dictionary_list == null:
		return
	_dictionary_list.clear()
	if _store == null:
		_learning_label.text = "学習: (未接続)"
		return
	for phrase in _store.dictionary_phrases():
		_dictionary_list.add_item(str(phrase))
	var s := _store.learning_summary()
	_learning_label.text = "学習: 採用 %d / 却下 %d / 特徴 %d / ユーザー辞書 %d 語" % [
		int(s["adopted"]), int(s["rejected"]),
		int(s["features"]), int(s["dictionary"])]


func _on_add_self_speech_pressed() -> void:
	if _store == null:
		return
	var text := _self_speech_edit.text.strip_edges()
	if text.is_empty():
		_status_label.text = "登録する発言文面を入力してください"
		return
	_save_edit_if_dirty()
	var entry := _store.add_self_speech(text, _ctx())
	if entry.is_empty():
		_status_label.text = "発言を登録できませんでした (上限の可能性があります)"
		return
	_self_speech_edit.text = ""
	_current_id = str(entry.get("id", ""))
	_after_change("自分の発言としてクエストメモに登録しました")


func _on_add_dictionary_pressed() -> void:
	if _store == null:
		return
	var phrase := _dictionary_edit.text.strip_edges()
	if _store.add_dictionary_phrase(phrase):
		_dictionary_edit.text = ""
		_status_label.text = "ユーザー辞書に追加しました: " + phrase
		_emit_notify("entries")
		_refresh_dictionary_ui()
	else:
		_status_label.text = "辞書に追加できませんでした (2文字以上・重複なし・上限200語)"


func _on_remove_dictionary_pressed() -> void:
	if _store == null:
		return
	var phrase := _dictionary_edit.text.strip_edges()
	var selected := _dictionary_list.get_selected_items()
	if phrase.is_empty() and not selected.is_empty():
		phrase = _dictionary_list.get_item_text(selected[0])
	if _store.remove_dictionary_phrase(phrase):
		_dictionary_edit.text = ""
		_status_label.text = "ユーザー辞書から削除しました: " + phrase
		_emit_notify("entries")
		_refresh_dictionary_ui()
	else:
		_status_label.text = "削除する辞書の語句を選んでください"


func _on_reset_learning_pressed() -> void:
	if _store == null:
		return
	_store.reset_learning()
	_status_label.text = "学習をリセットしました (辞書と却下文面の記憶は残ります)"
	_emit_notify("entries")
	_refresh_dictionary_ui()


func _on_export_pressed() -> void:
	if _export_dialog == null:
		_export_dialog = _make_dialog(FileDialog.FILE_MODE_SAVE_FILE,
				"クエストメモを書き出し (ログ原文を含みます)")
		_export_dialog.filters = PackedStringArray(
				["*.json ; クエストメモ (JSON)"])
		_export_dialog.file_selected.connect(_on_export_file)
	_export_dialog.current_file = "quest_memo.json"
	_export_dialog.popup_centered(Vector2i(760, 520))


func _on_export_file(path: String) -> void:
	if _store == null:
		return
	_save_edit_if_dirty()
	var r := _store.export_to_file(path)
	_status_label.text = "書き出しました: %d 件" % int(
			r.get("written", 0)) if bool(r.get("ok", false)) \
			else "書き出し失敗: " + str(r.get("error", ""))


func _on_import_pressed() -> void:
	if _import_dialog == null:
		_import_dialog = _make_dialog(FileDialog.FILE_MODE_OPEN_FILE,
				"クエストメモを読み込み (マージ)")
		_import_dialog.filters = PackedStringArray(
				["*.json ; クエストメモ (JSON)"])
		_import_dialog.file_selected.connect(_on_import_file)
	_import_dialog.popup_centered(Vector2i(760, 520))


func _on_import_file(path: String) -> void:
	if _store == null:
		return
	_save_edit_if_dirty()
	var r := _store.import_from_file(path)
	if bool(r.get("ok", false)):
		_after_change("読み込みました: 追加 %d / 重複などで除外 %d" % [
			int(r.get("added", 0)), int(r.get("skipped", 0))])
	else:
		_status_label.text = "読み込み失敗: " + str(r.get("error", ""))


func _make_dialog(mode: FileDialog.FileMode,
		dialog_title: String) -> FileDialog:
	var d := FileDialog.new()
	d.file_mode = mode
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.title = dialog_title
	d.transparent = true
	add_child(d)
	return d


# -- 設定チェック -----------------------------------------------------------

func _sync_checks_from_config() -> void:
	if _config == null:
		return
	_syncing_checks = true
	_detect_check.button_pressed = bool(
			_config.get("quest_memo_detect"))
	_detect_red_check.button_pressed = bool(
			_config.get("quest_memo_detect_red"))
	_detect_item_check.button_pressed = bool(
			_config.get("quest_memo_detect_item"))
	_detect_request_check.button_pressed = bool(
			_config.get("quest_memo_detect_request"))
	_popup_check.button_pressed = bool(
			_config.get("quest_memo_popup"))
	_objective_check.button_pressed = bool(
			_config.get("quest_memo_objective"))
	_syncing_checks = false


func _on_check_toggled(_on: bool) -> void:
	if _syncing_checks or _config == null:
		return
	_config.set("quest_memo_detect", _detect_check.button_pressed)
	_config.set("quest_memo_detect_red",
			_detect_red_check.button_pressed)
	_config.set("quest_memo_detect_item",
			_detect_item_check.button_pressed)
	_config.set("quest_memo_detect_request",
			_detect_request_check.button_pressed)
	_config.set("quest_memo_popup", _popup_check.button_pressed)
	_config.set("quest_memo_objective",
			_objective_check.button_pressed)
	_emit_notify("settings")


# -- 組み立て ---------------------------------------------------------------

func _button(text: String, handler: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	UiStyle.apply_metal_button(b)
	b.pressed.connect(handler)
	return b


func _check(text: String, tooltip: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.tooltip_text = tooltip
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(_on_check_toggled)
	return c


func _build() -> void:
	var frame := UiStyle.window_frame()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(frame)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	frame.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	box.add_child(UiStyle.title_band(head))
	_title_label = Label.new()
	_title_label.text = "クエストメモ"
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(_title_label)
	var close_button := Button.new()
	close_button.text = "×"
	close_button.focus_mode = Control.FOCUS_NONE
	UiStyle.apply_metal_button(close_button)
	close_button.pressed.connect(func() -> void:
		_save_edit_if_dirty()
		hide())
	head.add_child(close_button)
	PhiWindowDrag.attach(head, self)
	_owner_label = Label.new()
	box.add_child(_owner_label)
	var search_row := HBoxContainer.new()
	search_row.add_theme_constant_override("separation", 6)
	box.add_child(search_row)
	var search_label := Label.new()
	search_label.text = "検索"
	search_row.add_child(search_label)
	_search_edit = LineEdit.new()
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.placeholder_text = "見出し・本文・メモ・世界・エリアの一部"
	_search_edit.text_changed.connect(
			func(_t: String) -> void: refresh_external())
	search_row.add_child(_search_edit)
	_other_worlds_check = CheckBox.new()
	_other_worlds_check.text = "他の世界のメモも表示"
	_other_worlds_check.focus_mode = Control.FOCUS_NONE
	_other_worlds_check.toggled.connect(
			func(_on: bool) -> void: refresh())
	search_row.add_child(_other_worlds_check)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 8)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(cols)
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(280, 0)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_show_at)
	cols.add_child(_list)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 6)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	_title_edit = LineEdit.new()
	_title_edit.placeholder_text = "見出し"
	_title_edit.text_changed.connect(func(_t: String) -> void:
		if not _loading:
			_edit_dirty = true)
	right.add_child(_title_edit)
	_meta_label = Label.new()
	_meta_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_meta_label)
	_body_edit = TextEdit.new()
	_body_edit.placeholder_text = "本文 (取り込んだログ行や手書き)"
	_body_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_body_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_edit.text_changed.connect(func() -> void:
		if not _loading:
			_edit_dirty = true)
	right.add_child(_body_edit)
	var note_label := Label.new()
	note_label.text = "自由メモ"
	right.add_child(note_label)
	_note_edit = TextEdit.new()
	_note_edit.custom_minimum_size = Vector2(0, 64)
	_note_edit.placeholder_text = "進み具合や次にやることなど"
	_note_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_note_edit.text_changed.connect(func() -> void:
		if not _loading:
			_edit_dirty = true)
	right.add_child(_note_edit)
	var ops_row := HBoxContainer.new()
	ops_row.add_theme_constant_override("separation", 6)
	right.add_child(ops_row)
	_save_button = _button("保存", _on_save_pressed)
	ops_row.add_child(_save_button)
	_new_button = _button("新規作成", _on_new_pressed)
	ops_row.add_child(_new_button)
	_dup_button = _button("複製", _on_dup_pressed)
	ops_row.add_child(_dup_button)
	_delete_button = _button("削除", _on_delete_pressed)
	ops_row.add_child(_delete_button)
	var state_row := HBoxContainer.new()
	state_row.add_theme_constant_override("separation", 6)
	right.add_child(state_row)
	_adopt_button = _button("候補を採用", _on_adopt_pressed)
	state_row.add_child(_adopt_button)
	_reject_button = _button("候補を却下", _on_reject_pressed)
	state_row.add_child(_reject_button)
	_done_button = _button("完了にする", _on_done_pressed)
	state_row.add_child(_done_button)
	_pin_button = _button("今の目的に設定", _on_pin_pressed)
	state_row.add_child(_pin_button)
	var settings_row := HBoxContainer.new()
	settings_row.add_theme_constant_override("separation", 8)
	box.add_child(settings_row)
	_detect_check = _check("候補の自動検出",
			"依頼らしい受信行を候補として集めます")
	settings_row.add_child(_detect_check)
	_detect_red_check = _check("赤文字", "赤文字の行を候補にします")
	settings_row.add_child(_detect_red_check)
	_detect_item_check = _check("アイテム出現",
			"「○○ が現れました」の行を候補にします")
	settings_row.add_child(_detect_item_check)
	_detect_request_check = _check("依頼辞書",
			"依頼らしい言い回し (QuestMemoRegexp.ini で既定辞書に加算可) を候補にします")
	settings_row.add_child(_detect_request_check)
	_popup_check = _check("候補ポップアップ",
			"候補を見つけたら画面下で「クエストメモに入れますか？」と聞きます")
	settings_row.add_child(_popup_check)
	_objective_check = _check("今の目的を表示",
			"ピン留めしたメモの見出しを地図の上に常時表示します")
	settings_row.add_child(_objective_check)
	var self_row := HBoxContainer.new()
	self_row.add_theme_constant_override("separation", 6)
	box.add_child(self_row)
	_self_speech_edit = LineEdit.new()
	_self_speech_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_self_speech_edit.placeholder_text = "自分の発言・追加したい文面 (例: 次は洞窟の奥へ行く)"
	_self_speech_edit.text_submitted.connect(
			func(_t: String) -> void: _on_add_self_speech_pressed())
	self_row.add_child(_self_speech_edit)
	self_row.add_child(_button("発言を追加登録",
			_on_add_self_speech_pressed))
	var dict_row := HBoxContainer.new()
	dict_row.add_theme_constant_override("separation", 6)
	box.add_child(dict_row)
	_dictionary_edit = LineEdit.new()
	_dictionary_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dictionary_edit.placeholder_text = "辞書に追加する語句 (部分一致。例: 合言葉は)"
	_dictionary_edit.tooltip_text = "この語句を含む受信行を候補にします。正規表現は QuestMemoRegexp.ini で追加できます"
	_dictionary_edit.text_submitted.connect(
			func(_t: String) -> void: _on_add_dictionary_pressed())
	dict_row.add_child(_dictionary_edit)
	dict_row.add_child(_button("辞書に追加",
			_on_add_dictionary_pressed))
	dict_row.add_child(_button("辞書から削除",
			_on_remove_dictionary_pressed))
	_dictionary_list = ItemList.new()
	_dictionary_list.custom_minimum_size = Vector2(0, 44)
	_dictionary_list.item_selected.connect(func(index: int) -> void:
		_dictionary_edit.text = _dictionary_list.get_item_text(index))
	box.add_child(_dictionary_list)
	var learn_row := HBoxContainer.new()
	learn_row.add_theme_constant_override("separation", 6)
	box.add_child(learn_row)
	_learning_label = Label.new()
	_learning_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_learning_label.tooltip_text = "候補の採用・却下で話し手と言い回しの重みを学習し、似た行の候補化を強めたり弱めたりします"
	learn_row.add_child(_learning_label)
	learn_row.add_child(_button("学習をリセット",
			_on_reset_learning_pressed))
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	box.add_child(foot)
	_count_label = Label.new()
	_count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(_count_label)
	_export_button = _button("書き出し (JSON)", _on_export_pressed)
	foot.add_child(_export_button)
	_import_button = _button("読み込み (JSON)", _on_import_pressed)
	foot.add_child(_import_button)
	_status_label = Label.new()
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status_label)
