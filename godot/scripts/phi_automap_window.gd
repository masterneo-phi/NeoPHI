class_name PhiAutomapWindow
extends Window
## オートマッピング一覧の窓 (第150段)。記録のある世界を
## 一覧し、選んだ世界の全体図 (区画ごと) を表示する。
## 記録の削除もここから行う。テーマと transparent は
## 生成側 (main) が当てる。

var title_font: Font = null
var title_size := 20
var body_font: Font = null
var body_size := 16

var _title_label: Label = null
var _list: ItemList = null
var _info_label: Label = null
var _view: PhiAutomapView = null
var _seg_label: Label = null
var _records: Array = []
var _selected: PhiAutomap.Record = null
var _segment_index := 0
## 今いる世界と自位置 (開く時に main が渡す)。全体図に印を出す。
var _current_key := ""
var _current_segment: PhiAutomap.Segment = null
var _current_pos := Vector2i.ZERO
var _has_current := false


func _init() -> void:
	title = ""
	visible = false
	_build()


func show_list(current_key: String, current_segment: PhiAutomap.Segment,
		current_pos: Vector2i) -> void:
	_current_key = current_key
	_current_segment = current_segment
	_current_pos = current_pos
	_has_current = current_segment != null
	_refresh()
	if visible:
		var rs := get_tree().root.size
		position = Vector2i(
			clampi(position.x, 0, maxi(rs.x - size.x, 0)),
			clampi(position.y, 0, maxi(rs.y - size.y, 0)))
	else:
		var root_size := get_tree().root.size
		var need := Vector2i(mini(880, maxi(root_size.x - 16, 320)),
			mini(640, maxi(root_size.y - 16, 240)))
		popup_centered(need)
		size = need


func _refresh() -> void:
	_records = PhiAutomap.Store.shared().load_all()
	_list.clear()
	var select_index := -1
	for i in range(_records.size()):
		var rec: PhiAutomap.Record = _records[i]
		var label := rec.name if not rec.name.is_empty() else rec.hostport
		if rec.key == _current_key:
			label += " (現在地)"
			select_index = i
		_list.add_item("%s  %dマス" % [label, rec.total_cells()])
	if _records.is_empty():
		_selected = null
		_info_label.text = "まだ記録がありません。歩くと自動で記録されます。"
		_view.set_segment(null, Vector2i.ZERO, false)
		_seg_label.text = ""
		return
	if select_index < 0:
		select_index = 0
	_list.select(select_index)
	_select_record(select_index)


func _select_record(index: int) -> void:
	if index < 0 or index >= _records.size():
		return
	_selected = _records[index]
	_segment_index = 0
	# 現在地の区画があれば最初にそれを表示する。
	if _selected.key == _current_key and _current_segment != null:
		var idx := _selected.segments.find(_current_segment)
		if idx >= 0:
			_segment_index = idx
	_show_segment()


func _show_segment() -> void:
	if _selected == null or _selected.segments.is_empty():
		_view.set_segment(null, Vector2i.ZERO, false)
		_info_label.text = ""
		_seg_label.text = ""
		return
	_segment_index = clampi(_segment_index, 0, _selected.segments.size() - 1)
	var seg: PhiAutomap.Segment = _selected.segments[_segment_index]
	var name := _selected.name if not _selected.name.is_empty() else _selected.hostport
	var updated_text := ""
	if _selected.updated > 0:
		updated_text = Time.get_datetime_string_from_unix_time(_selected.updated, true).replace("T", " ")
	_info_label.text = "%s (%s)\n記録 %dマス / 踏破 %dマス / 区画 %d\n最終記録 %s" % [
		name, _selected.hostport, _selected.total_cells(),
		_selected.total_visited(), _selected.segments.size(), updated_text]
	_seg_label.text = "区画 %d / %d (%dマス)" % [
		_segment_index + 1, _selected.segments.size(), seg.cell_count()]
	var is_current := _selected.key == _current_key and seg == _current_segment
	_view.set_segment(seg, _current_pos, is_current and _has_current)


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
	_title_label.text = "オートマッピング"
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

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 8)
	box.add_child(split)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(260, 0)
	left.add_theme_constant_override("separation", 6)
	split.add_child(left)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_select_record)
	left.add_child(_list)
	_info_label = Label.new()
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_info_label)
	var delete_button := Button.new()
	delete_button.text = "この世界の記録を削除"
	delete_button.focus_mode = Control.FOCUS_NONE
	UiStyle.apply_metal_button(delete_button)
	delete_button.pressed.connect(_delete_selected)
	left.add_child(delete_button)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	split.add_child(right)
	var seg_row := HBoxContainer.new()
	seg_row.add_theme_constant_override("separation", 6)
	right.add_child(seg_row)
	var prev_button := Button.new()
	prev_button.text = "◀ 前の区画"
	prev_button.focus_mode = Control.FOCUS_NONE
	UiStyle.apply_metal_button(prev_button)
	prev_button.pressed.connect(func() -> void:
		_segment_index -= 1
		_show_segment())
	seg_row.add_child(prev_button)
	_seg_label = Label.new()
	_seg_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seg_row.add_child(_seg_label)
	var next_button := Button.new()
	next_button.text = "次の区画 ▶"
	next_button.focus_mode = Control.FOCUS_NONE
	UiStyle.apply_metal_button(next_button)
	next_button.pressed.connect(func() -> void:
		_segment_index += 1
		_show_segment())
	seg_row.add_child(next_button)
	_view = PhiAutomapView.new()
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_view)
	min_size = Vector2i(420, 320)
	close_requested.connect(func() -> void: hide())


func _delete_selected() -> void:
	if _selected == null:
		return
	PhiAutomap.Store.shared().delete_record(_selected.key)
	_selected = null
	_refresh()


func apply_fonts() -> void:
	if title_font != null and _title_label != null:
		_title_label.add_theme_font_override("font", title_font)
		_title_label.add_theme_font_size_override("font_size", title_size)
	if body_font != null:
		for ctl in [_list, _info_label, _seg_label]:
			ctl.add_theme_font_override("font", body_font)
			ctl.add_theme_font_size_override("font_size", body_size)
