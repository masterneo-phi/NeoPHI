class_name PhiAppraisalWindow
extends Window
## 鑑定リストの窓 (第147段)。アイテム鑑定 (Detect) と魔法鑑定
## (Analyze) で別々の窓を開く (同じクラスを kind 違いで使う)。
## 左に名前の一覧 (既定は名前順。ソートボタンで現在の並びへ
## 安定ソートを重ねがけでき、履歴表示とリセットがある。
## 検索で絞り込み)、右に選んだ1件の
## 全文と鑑定日時・世界名・エリア名を出す。1件ごとにメモ
## (Philly の備考) を書き込め、他の人のデータの取り込み
## (マージ) と書き出し (JSON / Philly CsvDatabase 形式) が
## できる (第153段)。削除・メモ保存は PhiAppraisal 側で
## 即時に行われる。
##
## データは bind() で渡された Callable 経由で読み書きする
## (呼び出し側 = アクティブなタブの PhiCharacter)。
## テーマと transparent は生成側 (main) が当てる。

var title_font: Font = null
var title_size := 20

var _kind := PhiAppraisal.KIND_ITEM
var _title_label: Label = null
var _owner_label: Label = null
var _search_edit: LineEdit = null
var _sort_buttons: Dictionary = {}
var _sort_history_label: Label = null
var _sort_reset_button: Button = null
## 押したソートキーの履歴 (押した順)。refresh のたびに
## 名前順の取得結果へこの順で安定ソートを重ねるので、
## 「世界→属性→文字数」の重ねがけがそのまま再現される。
var _sort_history: Array[String] = []
var _list: ItemList = null
var _detail: TextEdit = null
var _count_label: Label = null
var _delete_button: Button = null
var _memo_edit: TextEdit = null
var _memo_save_button: Button = null
var _policy_option: OptionButton = null
var _import_button: Button = null
var _export_button: Button = null
var _philly_button: Button = null
var _status_label: Label = null
var _import_dialog: FileDialog = null
var _export_dialog: FileDialog = null
var _philly_dialog: FileDialog = null
var _memo_name := ""
var _memo_id := ""
var _memo_dirty := false
var _loading_memo := false
## bind された取得・削除の窓口と、表示中のキャラクター名。
var _entries_fn := Callable()
var _delete_fn := Callable()
var _note_fn := Callable()
var _import_fn := Callable()
var _export_fn := Callable()
var _export_philly_fn := Callable()
var _owner_name := ""
## 一覧に出しているエントリ (絞り込み後、ItemList と同じ並び)。
var _shown: Array = []


func _init() -> void:
	title = ""
	visible = false
	_build()


func setup_kind(kind: String) -> void:
	_kind = kind
	_title_label.text = list_title()
	_update_sort_history_label()


func kind() -> String:
	return _kind


func shown_count() -> int:
	## 一覧に出ている件数 (検索で絞り込んだ後)。
	return _list.item_count


func apply_sort(key: String) -> void:
	## ソートボタンを1回押した扱い。現在の並びへ安定ソートを
	## 重ね、履歴へ足す。同じキーを続けて押しても並びは
	## 変わらないが、履歴にはそのまま残す (押した記録として)。
	if not PhiAppraisal.SORT_KEYS.has(key):
		return
	_sort_history.append(key)
	refresh()


func reset_sort() -> void:
	## 履歴を消して名前順へ戻す。
	_sort_history.clear()
	refresh()


func sort_history() -> Array[String]:
	return _sort_history.duplicate()


func sort_history_text() -> String:
	## 履歴表示の文面。履歴が無ければ名前順であることを出す。
	if _sort_history.is_empty():
		return "並び: 名前順"
	var labels: Array[String] = []
	for key in _sort_history:
		labels.append(PhiAppraisal.sort_label(key))
	return "並び: " + "→".join(labels)


func shown_names() -> Array[String]:
	## 一覧に出ている名前の並び (検索で絞り込んだ後)。
	var out: Array[String] = []
	for i in range(_list.item_count):
		out.append(_list.get_item_text(i))
	return out


func _update_sort_history_label() -> void:
	if _sort_history_label != null:
		_sort_history_label.text = sort_history_text()


func detail_text() -> String:
	## 詳細欄の表示内容。
	return _detail.text


func list_title() -> String:
	return "アイテム鑑定リスト" if _kind == PhiAppraisal.KIND_ITEM \
		else "魔法鑑定リスト"


func bind(owner_name: String, entries_fn: Callable, delete_fn: Callable,
		note_fn: Callable = Callable(), import_fn: Callable = Callable(),
		export_fn: Callable = Callable(),
		export_philly_fn: Callable = Callable()) -> void:
	_save_memo_if_dirty()
	_owner_name = owner_name
	_entries_fn = entries_fn
	_delete_fn = delete_fn
	_note_fn = note_fn
	_import_fn = import_fn
	_export_fn = export_fn
	_export_philly_fn = export_philly_fn
	refresh()


func refresh() -> void:
	## 取得し直して一覧と詳細を作り直す。選択は名前で引き継ぐ。
	var keep := _selected_name()
	if keep.is_empty():
		keep = _memo_name
	_shown = []
	if _entries_fn.is_valid():
		var got = _entries_fn.call(_kind)
		if got is Array:
			_shown = got
	for sort_key in _sort_history:
		_shown = PhiAppraisal.sort_entries(_shown, _kind, sort_key)
	_update_sort_history_label()
	var query := _search_edit.text.strip_edges().to_lower()
	_list.clear()
	var keep_index := -1
	for i in range(_shown.size()):
		var e: Dictionary = _shown[i]
		var name := str(e.get("name", ""))
		if not query.is_empty() and not _matches(e, query):
			continue
		var idx := _list.add_item(name)
		_list.set_item_metadata(idx, i)
		if name == keep:
			keep_index = idx
	_count_label.text = "%d 件" % _list.item_count
	if keep_index >= 0:
		_list.select(keep_index)
		_show_detail(int(_list.get_item_metadata(keep_index)))
	elif _list.item_count > 0:
		_list.select(0)
		_show_detail(int(_list.get_item_metadata(0)))
	else:
		_detail.text = ""
		_delete_button.disabled = true
		_set_memo("", "", "")
	_update_owner_label()
	_update_io_buttons()


func _matches(e: Dictionary, query: String) -> bool:
	for key in ["name", "world", "area", "note"]:
		if str(e.get(key, "")).to_lower().contains(query):
			return true
	return false


func _update_io_buttons() -> void:
	var has_owner := not _owner_name.is_empty()
	_import_button.disabled = not has_owner or not _import_fn.is_valid()
	_export_button.disabled = not has_owner or not _export_fn.is_valid()
	_philly_button.disabled = not has_owner or not _export_philly_fn.is_valid()


func show_viewer() -> void:
	if title_font != null:
		_title_label.add_theme_font_override("font", title_font)
		_title_label.add_theme_font_size_override("font_size", title_size)
		var body := maxi(13, title_size - 5)
		for label in [_owner_label, _count_label, _status_label]:
			label.add_theme_font_override("font", title_font)
			label.add_theme_font_size_override("font_size", body)
		for list in [_list]:
			list.add_theme_font_override("font", title_font)
			list.add_theme_font_size_override("font_size", body)
		_detail.add_theme_font_override("font", title_font)
		_detail.add_theme_font_size_override("font_size", body)
		_memo_edit.add_theme_font_override("font", title_font)
		_memo_edit.add_theme_font_size_override("font_size", body)
		_search_edit.add_theme_font_override("font", title_font)
		_search_edit.add_theme_font_size_override("font_size", body)
		_sort_history_label.add_theme_font_override("font", title_font)
		_sort_history_label.add_theme_font_size_override("font_size", body)
		for sort_key in _sort_buttons:
			var sort_button: Button = _sort_buttons[sort_key]
			sort_button.add_theme_font_override("font", title_font)
			sort_button.add_theme_font_size_override("font_size", body)
		_sort_reset_button.add_theme_font_override("font", title_font)
		_sort_reset_button.add_theme_font_size_override("font_size", body)
	refresh()
	if visible:
		grab_focus()
		return
	popup_centered(UiStyle.fit_popup_size(Vector2i(900, 640), get_tree().root.size))


func _selected_name() -> String:
	var sel := _list.get_selected_items()
	if sel.is_empty():
		return ""
	var i := int(_list.get_item_metadata(sel[0]))
	if i < 0 or i >= _shown.size():
		return ""
	return str((_shown[i] as Dictionary).get("name", ""))


func _show_detail(shown_index: int) -> void:
	_save_memo_if_dirty()
	if shown_index < 0 or shown_index >= _shown.size():
		_detail.text = ""
		_delete_button.disabled = true
		_set_memo("", "", "")
		return
	var e: Dictionary = _shown[shown_index]
	var place := PhiCharacter.place_text(str(e.get("world", "")),
			str(e.get("area", "")))
	_detail.text = "鑑定日時: %s\n場所: %s\n\n%s" % [
			str(e.get("date", "")),
			place if not place.is_empty() else "(記録なし)",
			str(e.get("text", ""))]
	_delete_button.disabled = false
	_set_memo(str(e.get("id", "")), str(e.get("name", "")),
			str(e.get("note", "")))


func _set_memo(id: String, name: String, note: String) -> void:
	_loading_memo = true
	_memo_id = id
	_memo_name = name
	_memo_edit.text = note
	_memo_edit.editable = not name.is_empty()
	_memo_save_button.disabled = name.is_empty()
	_memo_dirty = false
	_loading_memo = false


func memo_text() -> String:
	return _memo_edit.text


func _save_memo_if_dirty() -> void:
	if not _memo_dirty or _memo_name.is_empty() or not _note_fn.is_valid():
		return
	_note_fn.call(_kind, _memo_id if not _memo_id.is_empty() else _memo_name,
			_memo_edit.text)
	_memo_dirty = false
	_status_label.text = "メモを保存しました: " + _memo_name


func _update_owner_label() -> void:
	if _owner_name.is_empty():
		_owner_label.text = "キャラクター: (未接続)"
	else:
		_owner_label.text = "キャラクター: %s" % _owner_name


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
	_title_label.text = list_title()
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(_title_label)
	var close_button := Button.new()
	close_button.text = "×"
	close_button.focus_mode = Control.FOCUS_NONE
	UiStyle.apply_metal_button(close_button)
	close_button.pressed.connect(func() -> void: hide())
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
	_search_edit.placeholder_text = "名前の一部を入力"
	_search_edit.text_changed.connect(func(_t: String) -> void: refresh())
	search_row.add_child(_search_edit)
	var sort_row := HBoxContainer.new()
	sort_row.add_theme_constant_override("separation", 4)
	box.add_child(sort_row)
	var sort_label := Label.new()
	sort_label.text = "並び替え"
	sort_row.add_child(sort_label)
	for sort_key in PhiAppraisal.SORT_KEYS:
		var sort_button := Button.new()
		sort_button.text = PhiAppraisal.sort_label(str(sort_key))
		sort_button.focus_mode = Control.FOCUS_NONE
		UiStyle.apply_metal_button(sort_button)
		var pressed_key := str(sort_key)
		sort_button.pressed.connect(func() -> void: apply_sort(pressed_key))
		sort_row.add_child(sort_button)
		_sort_buttons[pressed_key] = sort_button
	_sort_reset_button = Button.new()
	_sort_reset_button.text = "リセット"
	_sort_reset_button.focus_mode = Control.FOCUS_NONE
	UiStyle.apply_metal_button(_sort_reset_button)
	_sort_reset_button.pressed.connect(reset_sort)
	sort_row.add_child(_sort_reset_button)
	_sort_history_label = Label.new()
	_sort_history_label.text = sort_history_text()
	_sort_history_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sort_row.add_child(_sort_history_label)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 8)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(cols)
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(230, 0)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(index: int) -> void:
		_show_detail(int(_list.get_item_metadata(index))))
	cols.add_child(_list)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 6)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	_detail = TextEdit.new()
	_detail.editable = false
	_detail.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_detail)
	var memo_head := HBoxContainer.new()
	memo_head.add_theme_constant_override("separation", 6)
	right.add_child(memo_head)
	var memo_label := Label.new()
	memo_label.text = "メモ (備考)"
	memo_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	memo_head.add_child(memo_label)
	_memo_save_button = Button.new()
	_memo_save_button.text = "メモを保存"
	_memo_save_button.focus_mode = Control.FOCUS_NONE
	UiStyle.apply_metal_button(_memo_save_button)
	_memo_save_button.pressed.connect(func() -> void:
		_memo_dirty = true
		_save_memo_if_dirty()
		refresh())
	memo_head.add_child(_memo_save_button)
	_memo_edit = TextEdit.new()
	_memo_edit.custom_minimum_size = Vector2(0, 72)
	_memo_edit.placeholder_text = "この鑑定についてのメモを書けます"
	_memo_edit.text_changed.connect(func() -> void:
		if not _loading_memo:
			_memo_dirty = true)
	_memo_edit.focus_exited.connect(_save_memo_if_dirty)
	right.add_child(_memo_edit)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	box.add_child(foot)
	_count_label = Label.new()
	_count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(_count_label)
	_delete_button = Button.new()
	_delete_button.text = "選んだ項目を削除"
	_delete_button.focus_mode = Control.FOCUS_NONE
	UiStyle.apply_metal_button(_delete_button)
	_delete_button.pressed.connect(_on_delete_pressed)
	foot.add_child(_delete_button)
	var io_row := HBoxContainer.new()
	io_row.add_theme_constant_override("separation", 6)
	box.add_child(io_row)
	var policy_label := Label.new()
	policy_label.text = "マージ"
	io_row.add_child(policy_label)
	_policy_option = OptionButton.new()
	_policy_option.add_item("新しい方を残す", 0)
	_policy_option.add_item("既存を残す", 1)
	_policy_option.add_item("取り込んだ方で上書き", 2)
	_policy_option.focus_mode = Control.FOCUS_NONE
	io_row.add_child(_policy_option)
	_import_button = _io_button("取り込んでマージ", _on_import_pressed)
	io_row.add_child(_import_button)
	_export_button = _io_button("書き出し", _on_export_pressed)
	io_row.add_child(_export_button)
	_philly_button = _io_button("Philly形式で書き出し", _on_philly_pressed)
	io_row.add_child(_philly_button)
	_status_label = Label.new()
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status_label)


func _io_button(text: String, handler: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	UiStyle.apply_metal_button(b)
	b.pressed.connect(handler)
	return b


func _policy() -> String:
	match _policy_option.selected:
		1:
			return PhiAppraisal.MERGE_KEEP
		2:
			return PhiAppraisal.MERGE_OVERWRITE
	return PhiAppraisal.MERGE_NEWER


func _make_dialog(mode: FileDialog.FileMode, title: String) -> FileDialog:
	var d := FileDialog.new()
	d.file_mode = mode
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.title = title
	d.transparent = true
	add_child(d)
	return d


func _on_import_pressed() -> void:
	_save_memo_if_dirty()
	if _import_dialog == null:
		_import_dialog = _make_dialog(FileDialog.FILE_MODE_OPEN_FILE,
				"鑑定データを取り込んでマージ")
		_import_dialog.filters = PackedStringArray([
				"*.json ; NeoPHI 鑑定データ (JSON)",
				"*.csv ; Philly データベース (CSV)",
				"*.udt ; Philly 更新ファイル"])
		_import_dialog.file_selected.connect(_on_import_file)
	_import_dialog.popup_centered(Vector2i(760, 520))


func _on_import_file(path: String) -> void:
	if not _import_fn.is_valid():
		return
	var stats: Dictionary = _import_fn.call(_kind, path, _policy())
	_status_label.text = _stats_text("取り込み", stats)
	refresh()


func _on_export_pressed() -> void:
	_save_memo_if_dirty()
	if _export_dialog == null:
		_export_dialog = _make_dialog(FileDialog.FILE_MODE_SAVE_FILE,
				"鑑定データを書き出し")
		_export_dialog.filters = PackedStringArray([
				"*.json ; NeoPHI 鑑定データ (JSON、全文つき)",
				"*.csv ; Philly データベース (CSV)",
				"*.udt ; Philly 更新ファイル"])
		_export_dialog.file_selected.connect(_on_export_file)
	_export_dialog.current_file = ("魔法鑑定リスト.json" \
			if _kind == PhiAppraisal.KIND_MAGIC else "アイテム鑑定リスト.json")
	_export_dialog.popup_centered(Vector2i(760, 520))


func _on_export_file(path: String) -> void:
	if not _export_fn.is_valid():
		return
	var r: Dictionary = _export_fn.call(_kind, path)
	_status_label.text = _result_text("書き出し", r)


func _on_philly_pressed() -> void:
	_save_memo_if_dirty()
	if _philly_dialog == null:
		_philly_dialog = _make_dialog(FileDialog.FILE_MODE_OPEN_DIR,
				"Philly形式の書き出し先フォルダ (Data フォルダ等)")
		_philly_dialog.dir_selected.connect(_on_philly_dir)
	_philly_dialog.popup_centered(Vector2i(760, 520))


func _on_philly_dir(dir: String) -> void:
	if not _export_philly_fn.is_valid():
		return
	var r: Dictionary = _export_philly_fn.call(_kind, dir)
	_status_label.text = _result_text("Philly形式で書き出し", r)


func _stats_text(head: String, stats: Dictionary) -> String:
	var err := str(stats.get("error", ""))
	var text := "%s: 追加 %d / 更新 %d / 重複 %d / 衝突 %d / 除外 %d" % [
			head, int(stats.get("added", 0)), int(stats.get("updated", 0)),
			int(stats.get("duplicates", 0)), int(stats.get("conflicts", 0)),
			int(stats.get("skipped", 0))]
	return text + ("\n" + err if not err.is_empty() else "")


func _result_text(head: String, r: Dictionary) -> String:
	if not bool(r.get("ok", false)):
		return head + "失敗: " + str(r.get("error", ""))
	var text := "%s: %d 件" % [head, int(r.get("written", 0))]
	var files: Array = r.get("files", [])
	if not files.is_empty():
		text += " (" + ", ".join(files) + ")"
	if int(r.get("skipped", 0)) > 0:
		text += " / Philly形式に入らない種別 %d 件は除外" % int(r["skipped"])
	return text


func _on_delete_pressed() -> void:
	_memo_dirty = false
	var sel := _list.get_selected_items()
	if sel.is_empty() or not _delete_fn.is_valid():
		return
	var i := int(_list.get_item_metadata(sel[0]))
	if i < 0 or i >= _shown.size():
		return
	var e: Dictionary = _shown[i]
	_delete_fn.call(_kind, str(e.get("id", e.get("name", ""))))
	refresh()
