class_name PhiAutomapView
extends Control
## オートマッピング一覧の全体図 (第150段)。区画全体を
## 枠に収まる倍率で描く。現在地の区画では自位置に印を出す。

var _segment: PhiAutomap.Segment = null
var _self_pos := Vector2i.ZERO
var _show_self := false


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(240, 240)


func set_segment(seg: PhiAutomap.Segment, self_pos: Vector2i, show_self: bool) -> void:
	_segment = seg
	_self_pos = self_pos
	_show_self = show_self
	# 第170段: テクスチャ生成・更新は描画の外で済ませる。
	if seg != null and seg.has_bounds:
		seg.texture()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.05, 0.07, 0.92))
	if _segment == null or not _segment.has_bounds:
		return
	var tex := _segment.texture()
	if tex == null:
		return
	var bounds := _segment.bounds
	var scale := minf(size.x / float(bounds.size.x), size.y / float(bounds.size.y))
	scale = maxf(scale, 0.05)
	var drawn := Vector2(bounds.size) * scale
	var origin := (size - drawn) * 0.5
	draw_texture_rect(tex, Rect2(origin, drawn), false)
	# 境界通行の記録を線で描く (東境界・南境界)。
	var edge_w := clampf(scale * 0.25, 1.0, 3.0)
	for pos_v in _segment.edges.keys():
		var pos: Vector2i = pos_v
		var packed := int(_segment.edges[pos])
		var cell_left := origin + Vector2(pos - bounds.position) * scale
		var east := packed & 0xFF
		var south := (packed >> 8) & 0xFF
		if east != 0:
			draw_line(Vector2(cell_left.x + scale, cell_left.y),
				Vector2(cell_left.x + scale, cell_left.y + scale),
				MapView.edge_color(east), edge_w)
		if south != 0:
			draw_line(Vector2(cell_left.x, cell_left.y + scale),
				Vector2(cell_left.x + scale, cell_left.y + scale),
				MapView.edge_color(south), edge_w)
	draw_rect(Rect2(origin, drawn), Color(1, 1, 1, 0.35), false, 1.0)
	if _show_self:
		var p := origin + Vector2(_self_pos - bounds.position) * scale \
			+ Vector2(scale, scale) * 0.5
		var r := clampf(scale * 0.9, 3.0, 9.0)
		draw_circle(p, r, Color(1.0, 0.25, 0.25))
		draw_arc(p, r + 2.0, 0.0, TAU, 24, Color.WHITE, 1.5)
