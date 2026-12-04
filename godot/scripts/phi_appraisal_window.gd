class_name PhiAppraisalWindow
extends Window
## 鑑定リストの窓 (第147段)。アイテム鑑定 (Detect) と魔法鑑定
## (Analyze) で別々の窓を開く (同じクラスを kind 違いで使う)。
## 左に名前の一覧 (名前順、検索で絞り込み)、右に選んだ1件の
## 全文と鑑定日時を出す。削除ボタンで1件ずつ消せる (保存は
## PhiAppraisal 側で即時に行われる)。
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
var _list: ItemList = null
var _detail: TextEdit = null
var _count_label: Label = null
var _delete_button: Button = null
## bind された取得・削除の窓口と、表示中のキャラクター名。
var _entries_fn := Callable()
var _delete_fn := Callable()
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


func kind() -> String:
	return _kind


func shown_count() -> int:
	## 一覧に出ている件数 (検索で絞り込んだ後)。
	return _list.item_count


func detail_text() -> String:
	## 詳細欄の表示内容。
	return _detail.text


func list_title() -> String:
	return "アイテム鑑定リスト" if _kind == PhiAppraisal.KIND_ITEM \
		else "魔法鑑定リスト"


func bind(owner_name: String, entries_fn: Callable, delete_fn: Callable) -> void:
	_owner_name = owner_name
	_entries_fn = entries_fn
	_delete_fn = delete_fn
	refresh()


func refresh() -> void:
	## 取得し直して一覧と詳細を作り直す。選択は名前で引き継ぐ。
	var keep := _selected_name()
	_shown = []
	if _entries_fn.is_valid():
		var got = _entries_fn.call(_kind)
		if got is Array:
			_shown = got
	var query := _search_edit.text.strip_edges().to_lower()
	_list.clear()
	var keep_index := -1
	for i in range(_shown.size()):
		var e: Dictionary = _shown[i]
		var name := str(e.get("name", ""))
		if not query.is_empty() and not name.to_lower().contains(query):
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
	_update_owner_label()


func show_viewer() -> void:
	if title_font != null:
		_title_label.add_theme_font_override("font", title_font)
		_title_label.add_theme_font_size_override("font_size", title_size)
		var body := maxi(13, title_size - 5)
		for label in [_owner_label, _count_label]:
			label.add_theme_font_override("font", title_font)
			label.add_theme_font_size_override("font_size", body)
		for list in [_list]:
			list.add_theme_font_override("font", title_font)
			list.add_theme_font_size_override("font_size", body)
		_detail.add_theme_font_override("font", title_font)
		_detail.add_theme_font_size_override("font_size", body)
		_search_edit.add_theme_font_override("font", title_font)
		_search_edit.add_theme_font_size_override("font_size", body)
	refresh()
	if visible:
		grab_focus()
		return
	popup_centered(UiStyle.fit_popup_size(Vector2i(780, 520), get_tree().root.size))


func _selected_name() -> String:
	var sel := _list.get_selected_items()
	if sel.is_empty():
		return ""
	var i := int(_list.get_item_metadata(sel[0]))
	if i < 0 or i >= _shown.size():
		return ""
	return str((_shown[i] as Dictionary).get("name", ""))


func _show_detail(shown_index: int) -> void:
	if shown_index < 0 or shown_index >= _shown.size():
		_detail.text = ""
		_delete_button.disabled = true
		return
	var e: Dictionary = _shown[shown_index]
	_detail.text = "鑑定日時: %s\n\n%s" % [str(e.get("date", "")), str(e.get("text", ""))]
	_delete_button.disabled = false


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
	_detail = TextEdit.new()
	_detail.editable = false
	_detail.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_child(_detail)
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


func _on_delete_pressed() -> void:
	var name := _selected_name()
	if name.is_empty() or not _delete_fn.is_valid():
		return
	_delete_fn.call(_kind, name)
	refresh()
