class_name PhiAutomap
extends RefCounted
## オートマッピング (第150段)。クライアント側だけの機能で、
## サーバ対応は使わない (ユーザーの指定 2026-12-15)。
##
## 仕様:
## - 世界ごとに記録する。世界のキーは「接続先 host:port +
##   土地名 (#ex-notice land=)」。ゲート移動で接続先が変われば
##   別の世界として記録が分かれる。
## - 絶対座標は来ない前提。自分の移動は、前フレームとの
##   重なり照合 (ずらし探索) で推定する。移動コマンドの方向
##   ヒントがあれば、一面同じ地形でも向きを取り違えない。
##   `#ex-pos` が来るサーバではその絶対座標を正とする。
## - 階段・転送・再ログインで連続性が切れたら、記録済みの
##   地形と今の視界を照合して位置を再特定する。照合でき
##   なければ新しい「区画」(segment) として記録を始める。
##   階層の違うフロアは自然に別区画になる。歩いて区画同士が
##   つながった事が照合で分かったら、区画を統合する。
## - 記録するのは見えた地形チップだけ。見えないセル ('?') は
##   記録せず、既存の記録も消さない。自分が立ったセルは
##   「踏破」として明るく描く。踏破率は出さない (分母が
##   分からず 100% にならないため)。代わりに記録セル数を出す。
## - 保存は user://automap/ 配下に世界ごと1ファイル。
##   歩行中は数秒おきに、切断時に必ず書き出す。
## - 表示は MapView 右上の縮小マップ (北固定・自分中心) と、
##   一覧ウィンドウ (世界の一覧・全体図・削除)。

const DIR_PATH := "user://automap"
const FILE_EXT := ".nam"
const MAGIC := "NAM1"
## ずらし探索の範囲 (1フレームで進める最大マス数)。
const SHIFT_RANGE := 3
## 連続性とみなす重なり一致率の下限。
const CONTINUITY_RATIO := 0.88
## 記録との照合で位置を確定する一致率の下限。
const ALIGN_RATIO := 0.92
## 照合の候補がこれを超えたら曖昧として諦める。
const ALIGN_CANDIDATE_MAX := 4000
## 区画統合の照合を試みる間隔 (フレーム数)。
const MERGE_CHECK_EVERY := 60
## 保存の間隔 (ms)。
const SAVE_INTERVAL_MS := 5000
## 見えないセルのチップ ('?')。記録しない。
const INVISIBLE_CHIP := 0x3F


static func chip_color(chip_byte: int, visited: bool) -> Color:
	## チップバイト → 縮小マップの色。絵が無い時の代用色
	## (MapView.FALLBACK_CHIP_COLORS) をそのまま使う。
	var indices := MapView.chip_indices(chip_byte)
	var index := int(indices[indices.size() - 1]) if not indices.is_empty() else 0
	var col: Color = MapView.FALLBACK_CHIP_COLORS.get(index, MapView.FALLBACK_CHIP_DEFAULT)
	if visited:
		col = col.lightened(0.35)
	return col


static func world_key(hostport: String, land: String) -> String:
	return hostport + "|" + land


class Segment:
	extends RefCounted
	## 1区画分の記録。座標は区画内の相対座標 (原点は最初に
	## 記録を始めた位置付近)。cells は Vector2i → chip|(attr<<8)。
	var cells: Dictionary = {}
	var visited: Dictionary = {}
	## 境界通行の記録。持ち主セル → 東境界コード | (南境界コード<<8)。
	## コードは MapView.EDGE_* と同じ値。境界が無い事も記録して
	## 消去を反映する (put_edge_axis)。
	var edges: Dictionary = {}
	var bounds := Rect2i()
	var has_bounds := false
	## チップバイト → そのチップのセル位置一覧 (照合候補用)。
	## チップが変わった古い登録は残るが、使う時に照合する。
	var _chip_index: Dictionary = {}
	var _image: Image = null
	var _texture: ImageTexture = null
	var _image_origin := Vector2i.ZERO
	var _changed: Array = []
	var _image_stale := true
	## 第170段: 作り直しで外した旧テクスチャの保持 bin。
	## 描画キューに残った RID を即解放しない。
	var _retired: Array = []  # [Texture2D, 解放してよいフレーム]

	func _replace_texture(tex: ImageTexture) -> void:
		if _texture != null and _texture != tex:
			_retired.append([_texture,
				Engine.get_process_frames() + 180])
		_texture = tex
		_prune_retired()

	func _prune_retired(now_frame: int = -1) -> void:
		if _retired.is_empty():
			return
		var now := now_frame if now_frame >= 0 \
			else Engine.get_process_frames()
		_retired = _retired.filter(
			func(entry: Array) -> bool: return int(entry[1]) > now)

	## テスト用: 保持 bin のテクスチャ数。
	func debug_retired_count() -> int:
		return _retired.size()

	func cell_count() -> int:
		return cells.size()

	func put(pos: Vector2i, packed: int) -> bool:
		var old: Variant = cells.get(pos, -1)
		if int(old) == packed:
			return false
		cells[pos] = packed
		var chip := packed & 0xFF
		if not _chip_index.has(chip):
			_chip_index[chip] = []
		(_chip_index[chip] as Array).append(pos)
		if not has_bounds:
			bounds = Rect2i(pos, Vector2i.ONE)
			has_bounds = true
		else:
			bounds = bounds.expand(pos)
		_changed.append(pos)
		return true

	func put_edge_axis(pos: Vector2i, axis: int, code: int) -> bool:
		## axis 0 = 東境界、1 = 南境界。code 0 は消去。
		var packed := int(edges.get(pos, 0))
		var old := (packed & 0xFF) if axis == 0 else ((packed >> 8) & 0xFF)
		if old == code:
			return false
		if axis == 0:
			packed = (packed & 0xFF00) | code
		else:
			packed = (packed & 0x00FF) | (code << 8)
		if packed == 0:
			edges.erase(pos)
		else:
			edges[pos] = packed
		if code != 0:
			if not has_bounds:
				bounds = Rect2i(pos, Vector2i.ONE)
				has_bounds = true
			else:
				bounds = bounds.expand(pos)
		return true

	func mark_visited(pos: Vector2i) -> bool:
		if visited.has(pos):
			return false
		visited[pos] = true
		_changed.append(pos)
		return true

	func chip_at(pos: Vector2i) -> int:
		var packed: Variant = cells.get(pos, -1)
		return int(packed) & 0xFF if int(packed) >= 0 else -1

	func positions_of_chip(chip: int) -> Array:
		return _chip_index.get(chip, [])

	## テクスチャ化する区画の上限 (第170段)。照合のずれ等で
	## bounds が異常に広がった記録では、巨大画像の確保自体が
	## 描画側を落としかねないため、テクスチャを作らない
	## (記録自体は残り、縮小マップだけ出なくなる)。
	const MAX_TEXTURE_AXIS := 8192
	const MAX_TEXTURE_AREA := 64 * 1024 * 1024

	func texture() -> Texture2D:
		## 1セル=1px の画像を返す。変更分だけ描き直す。
		if not has_bounds or bounds.size.x <= 0 or bounds.size.y <= 0:
			return null
		if bounds.size.x > MAX_TEXTURE_AXIS \
				or bounds.size.y > MAX_TEXTURE_AXIS \
				or bounds.size.x * bounds.size.y > MAX_TEXTURE_AREA:
			return null
		if _image == null or _image_stale \
				or _image.get_width() != bounds.size.x \
				or _image.get_height() != bounds.size.y \
				or _image_origin != bounds.position:
			var img := Image.create(bounds.size.x, bounds.size.y, false, Image.FORMAT_RGBA8)
			img.fill(Color(0, 0, 0, 0))
			if _image != null and not _image_stale:
				# 範囲が広がっただけなら旧画像を貼って差分を描く。
				var off := _image_origin - bounds.position
				img.blit_rect(_image, Rect2i(Vector2i.ZERO, _image.get_size()), off)
				_image = img
				_image_origin = bounds.position
				_apply_changed()
			else:
				_image = img
				_image_origin = bounds.position
				for pos_v in cells.keys():
					var pos: Vector2i = pos_v
					_paint(pos)
				_changed.clear()
			_image_stale = false
			_replace_texture(ImageTexture.create_from_image(_image))
		elif not _changed.is_empty():
			_apply_changed()
			# 第170段: 既存テクスチャのその場更新
			# (ImageTexture.update) は、描画キューに残った
			# 同じ RID を描画側が読んでいる最中に書き換える
			# 形になるため、新規テクスチャへ差し替えて旧を
			# 保持 bin へ移す。
			_replace_texture(ImageTexture.create_from_image(_image))
		return _texture

	func _apply_changed() -> void:
		for pos_v in _changed:
			_paint(pos_v)
		_changed.clear()

	func _paint(pos: Vector2i) -> void:
		var local := pos - _image_origin
		if local.x < 0 or local.y < 0 \
				or local.x >= _image.get_width() or local.y >= _image.get_height():
			return
		var packed: Variant = cells.get(pos, -1)
		if int(packed) < 0:
			_image.set_pixel(local.x, local.y, Color(0, 0, 0, 0))
			return
		_image.set_pixel(local.x, local.y,
			PhiAutomap.chip_color(int(packed) & 0xFF, visited.has(pos)))


class Record:
	extends RefCounted
	## 世界1つ分の記録。
	var key := ""
	var name := ""
	var hostport := ""
	var updated := 0
	var segments: Array = []  # Array[Segment]
	var dirty := false

	func total_cells() -> int:
		var n := 0
		for seg in segments:
			n += (seg as Segment).cell_count()
		return n

	func total_visited() -> int:
		var n := 0
		for seg in segments:
			n += (seg as Segment).visited.size()
		return n


class Store:
	extends RefCounted
	## 記録の保存先。全タブで共有する (同じ世界に複数タブで
	## 入っても記録が競合しないよう、実体は1つ)。
	var dir_path := DIR_PATH
	var records: Dictionary = {}  # key -> Record
	var _loaded_all := false

	static var _shared: Store = null

	static func shared() -> Store:
		if _shared == null:
			_shared = Store.new()
		return _shared

	func _init(p_dir: String = DIR_PATH) -> void:
		dir_path = p_dir

	func file_path_for(key: String) -> String:
		return dir_path + "/" + key.md5_text() + FILE_EXT

	func record_for(key: String, name: String, hostport: String) -> Record:
		if records.has(key):
			var rec: Record = records[key]
			if not name.is_empty():
				rec.name = name
			if not hostport.is_empty():
				rec.hostport = hostport
			return rec
		var loaded := _load_file(file_path_for(key))
		if loaded != null and loaded.key == key:
			records[key] = loaded
			if not name.is_empty():
				loaded.name = name
			return loaded
		var rec := Record.new()
		rec.key = key
		rec.name = name
		rec.hostport = hostport
		records[key] = rec
		return rec

	func load_all() -> Array:
		## 保存済みの全世界を読み込む (一覧表示用)。
		if not _loaded_all:
			_loaded_all = true
			var dir := DirAccess.open(dir_path)
			if dir != null:
				for file_name in dir.get_files():
					if not file_name.ends_with(FILE_EXT):
						continue
					var rec := _load_file(dir_path + "/" + file_name)
					if rec != null and not records.has(rec.key):
						records[rec.key] = rec
		var out: Array = records.values()
		out.sort_custom(func(a: Record, b: Record) -> bool:
			return a.updated > b.updated)
		return out

	func save_record(rec: Record) -> bool:
		if rec == null or rec.total_cells() == 0:
			return false
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
		rec.updated = int(Time.get_unix_time_from_system())
		var header := {
			"key": rec.key, "name": rec.name, "hostport": rec.hostport,
			"updated": rec.updated,
			"segments": rec.segments.size(),
			"edges": 1,
		}
		var header_bytes := JSON.stringify(header).to_utf8_buffer()
		var path := file_path_for(rec.key)
		var tmp_path := path + ".tmp"
		var f := FileAccess.open(tmp_path, FileAccess.WRITE)
		if f == null:
			return false
		f.store_buffer(MAGIC.to_ascii_buffer())
		f.store_32(header_bytes.size())
		f.store_buffer(header_bytes)
		for seg_v in rec.segments:
			var seg: Segment = seg_v
			f.store_32(seg.cells.size())
			for pos_v in seg.cells.keys():
				var pos: Vector2i = pos_v
				f.store_32(pos.x)
				f.store_32(pos.y)
				f.store_16(int(seg.cells[pos]))
			f.store_32(seg.visited.size())
			for pos_v in seg.visited.keys():
				var pos: Vector2i = pos_v
				f.store_32(pos.x)
				f.store_32(pos.y)
			f.store_32(seg.edges.size())
			for pos_v in seg.edges.keys():
				var pos: Vector2i = pos_v
				f.store_32(pos.x)
				f.store_32(pos.y)
				f.store_16(int(seg.edges[pos]))
		f.close()
		var err := DirAccess.rename_absolute(
			ProjectSettings.globalize_path(tmp_path),
			ProjectSettings.globalize_path(path))
		if err != OK:
			# rename が上書きできない環境向けに、消してから移す。
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
			err = DirAccess.rename_absolute(
				ProjectSettings.globalize_path(tmp_path),
				ProjectSettings.globalize_path(path))
		if err == OK:
			rec.dirty = false
		return err == OK

	func delete_record(key: String) -> bool:
		records.erase(key)
		var path := ProjectSettings.globalize_path(file_path_for(key))
		if FileAccess.file_exists(file_path_for(key)):
			return DirAccess.remove_absolute(path) == OK
		return true

	func _load_file(path: String) -> Record:
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			return null
		if f.get_buffer(4).get_string_from_ascii() != MAGIC:
			return null
		var header_len := f.get_32()
		if header_len <= 0 or header_len > 65536:
			return null
		var header: Variant = JSON.parse_string(f.get_buffer(header_len).get_string_from_utf8())
		if not (header is Dictionary):
			return null
		var rec := Record.new()
		rec.key = str(header.get("key", ""))
		rec.name = str(header.get("name", ""))
		rec.hostport = str(header.get("hostport", ""))
		rec.updated = int(header.get("updated", 0))
		if rec.key.is_empty():
			return null
		var seg_count := clampi(int(header.get("segments", 0)), 0, 4096)
		for i in range(seg_count):
			var seg := Segment.new()
			var cell_count := f.get_32()
			if cell_count < 0 or cell_count > 4000000:
				return null
			for j in range(cell_count):
				var x := f.get_32()
				var y := f.get_32()
				var packed := f.get_16()
				seg.put(Vector2i(x, y), packed)
			var visited_count := f.get_32()
			if visited_count < 0 or visited_count > 4000000:
				return null
			for j in range(visited_count):
				var x := f.get_32()
				var y := f.get_32()
				seg.mark_visited(Vector2i(x, y))
			if int(header.get("edges", 0)) != 0:
				var edge_count := f.get_32()
				if edge_count < 0 or edge_count > 4000000:
					return null
				for j in range(edge_count):
					var x := f.get_32()
					var y := f.get_32()
					var packed := f.get_16()
					seg.put_edge_axis(Vector2i(x, y), 0, packed & 0xFF)
					seg.put_edge_axis(Vector2i(x, y), 1, (packed >> 8) & 0xFF)
			if seg.cell_count() > 0:
				rec.segments.append(seg)
		return rec


class Tracker:
	extends RefCounted
	## タブ1つ分の追跡状態。今どの世界のどの区画のどこに
	## いるかを、フレームの連続性と記録照合で保つ。
	var store: Store
	var record: Record = null
	var segment: Segment = null
	var self_pos := Vector2i.ZERO
	var dir_num := 0
	var anchored := false
	var _key := ""
	var _prev_cells: Dictionary = {}
	var _prev_self_cell := Vector2i(-1, -1)
	var _prev_dims := Vector2i.ZERO
	var _hint := Vector2i(999, 999)
	var _hint_at := -100000
	var _frames := 0
	var _last_save_at := 0

	func _init(p_store: Store = null) -> void:
		store = p_store if p_store != null else Store.shared()

	func note_move(dir: Vector2i) -> void:
		## 移動コマンドを送った時に呼ぶ (MapView.note_move と同じ印)。
		_hint = dir
		_hint_at = Time.get_ticks_msec()

	func reset() -> void:
		## 切断時。記録は保存して、追跡だけ落とす。
		save_now()
		record = null
		segment = null
		anchored = false
		_key = ""
		_prev_cells = {}
		_prev_self_cell = Vector2i(-1, -1)
		_prev_dims = Vector2i.ZERO

	func save_now() -> void:
		if record != null and record.dirty:
			store.save_record(record)
			_last_save_at = Time.get_ticks_msec()

	func feed(event: Dictionary, key: String, name: String, hostport: String) -> bool:
		## 地図フレーム1つを取り込む。位置が定まって記録できたら true。
		var frame := PhiAutomap.normalize_frame(event)
		var cells: Dictionary = frame["cells"]
		if cells.is_empty():
			return false
		dir_num = int(frame["dir"])
		if key != _key or record == null:
			save_now()
			_key = key
			record = store.record_for(key, name, hostport)
			segment = null
			anchored = false
			_prev_cells = {}
			_prev_self_cell = Vector2i(-1, -1)
			_prev_dims = Vector2i.ZERO
		elif not name.is_empty():
			record.name = name
		_frames += 1
		var hint := Vector2i(999, 999)
		if Time.get_ticks_msec() - _hint_at <= 2000:
			hint = _hint
		_hint = Vector2i(999, 999)
		var placed := false
		if frame.has("pos"):
			# 絶対座標が来るサーバではそれを正とする。区画は
			# その座標で照合できるもの、無ければ新規区画。
			var pos: Vector2i = frame["pos"]
			placed = _place_absolute(cells, pos)
		elif anchored and not _prev_cells.is_empty():
			# 新マップ (第166段): サーバがカメラ移動量と自画面位置を
			# 明示する時は、実移動 = カメラ移動 + 自画面位置の変化で
			# 一意に決まる。49通りの重なり照合を省く。snap (昇格・
			# 転送・階段) と盤面寸法の変化では前画面位置が別座標系
			# なので使わず、照合へ落とす。
			var exact: Variant = null
			if frame.has("cam_delta") and not bool(frame.get("cam_snap", false)) \
					and _prev_self_cell.x >= 0 \
					and (frame.get("dims", Vector2i.ZERO) as Vector2i) == _prev_dims:
				var cand: Vector2i = (frame["cam_delta"] as Vector2i) \
					+ (frame["self_cell"] as Vector2i) - _prev_self_cell
				if absi(cand.x) <= SHIFT_RANGE and absi(cand.y) <= SHIFT_RANGE:
					exact = cand
			var shift: Variant = exact if exact != null \
				else PhiAutomap.find_shift(_prev_cells, cells, hint)
			if shift != null:
				self_pos += shift
				placed = true
		if not placed:
			placed = _place_by_alignment(cells)
		if not placed:
			# 照合できない場所は新しい区画として記録を始める。
			segment = Segment.new()
			record.segments.append(segment)
			self_pos = Vector2i.ZERO
			anchored = true
			placed = true
		_prev_cells = cells
		_prev_self_cell = frame.get("self_cell", Vector2i(-1, -1))
		_prev_dims = frame.get("dims", Vector2i.ZERO)
		_record_frame(cells, frame.get("edges", {}))
		if _frames % MERGE_CHECK_EVERY == 0:
			_try_merge(cells)
		if record.dirty and Time.get_ticks_msec() - _last_save_at >= SAVE_INTERVAL_MS:
			save_now()
		return placed

	func _record_frame(cells: Dictionary, edges: Dictionary = {}) -> void:
		var changed := false
		for off_v in cells.keys():
			var off: Vector2i = off_v
			if segment.put(self_pos + off, int(cells[off])):
				changed = true
		for off_v in edges.keys():
			var off: Vector2i = off_v
			var packed := int(edges[off])
			if segment.put_edge_axis(self_pos + off, 0, packed & 0xFF):
				changed = true
			if segment.put_edge_axis(self_pos + off, 1, (packed >> 8) & 0xFF):
				changed = true
		if segment.mark_visited(self_pos):
			changed = true
		if changed:
			record.dirty = true

	func _place_absolute(cells: Dictionary, pos: Vector2i) -> bool:
		# 同じ座標系の区画が既にあればそこへ。照合は座標一致で見る。
		for seg_v in record.segments:
			var seg: Segment = seg_v
			var score := PhiAutomap.score_at(seg, cells, pos)
			if score[1] >= 10 and float(score[0]) >= float(score[1]) * ALIGN_RATIO:
				segment = seg
				self_pos = pos
				anchored = true
				return true
		segment = Segment.new()
		record.segments.append(segment)
		self_pos = pos
		anchored = true
		return true

	func _place_by_alignment(cells: Dictionary) -> bool:
		var best_seg: Segment = null
		var best_pos := Vector2i.ZERO
		var best_matches := -1
		var second_matches := -1
		for seg_v in record.segments:
			var seg: Segment = seg_v
			var found := PhiAutomap.find_alignment(seg, cells)
			if found.is_empty():
				continue
			var matches := int(found["matches"])
			if matches > best_matches:
				second_matches = best_matches
				best_matches = matches
				best_seg = seg
				best_pos = found["pos"]
			elif matches > second_matches:
				second_matches = matches
			second_matches = maxi(second_matches, int(found.get("second", -1)))
		if best_seg == null:
			return false
		# 曖昧な照合 (次点と僅差) では位置を決めない。
		if second_matches >= 0 and best_matches - second_matches < 5:
			return false
		segment = best_seg
		self_pos = best_pos
		anchored = true
		return true

	func _try_merge(cells: Dictionary) -> void:
		## 歩いて別の区画の記録範囲へ入ったら区画を統合する。
		if record == null or record.segments.size() < 2 or segment == null:
			return
		for seg_v in record.segments:
			var other: Segment = seg_v
			if other == segment:
				continue
			var found := PhiAutomap.find_alignment(other, cells)
			if found.is_empty():
				continue
			var other_pos: Vector2i = found["pos"]
			if other_pos == self_pos and other == segment:
				continue
			# other 座標系での自位置が other_pos。今の区画の
			# 全セルを other へ平行移動して取り込む。
			var delta := other_pos - self_pos
			for pos_v in segment.cells.keys():
				var pos: Vector2i = pos_v
				other.put(pos + delta, int(segment.cells[pos]))
			for pos_v in segment.visited.keys():
				other.mark_visited((pos_v as Vector2i) + delta)
			for pos_v in segment.edges.keys():
				var pos: Vector2i = pos_v
				var packed := int(segment.edges[pos])
				other.put_edge_axis(pos + delta, 0, packed & 0xFF)
				other.put_edge_axis(pos + delta, 1, (packed >> 8) & 0xFF)
			record.segments.erase(segment)
			segment = other
			self_pos = other_pos
			record.dirty = true
			return


static func normalize_frame(event: Dictionary) -> Dictionary:
	## 地図イベントを「自分からの相対オフセット → packed」の
	## 北固定の形に直す。回転マップは向きで回し戻す。
	var cells_arr: Array = event.get("cells", [])
	var dims: Vector2i
	var self_cell: Vector2i
	if event.has("width"):
		# Eagle Eye。北固定で、自位置は self。
		dims = Vector2i(int(event.get("width", 0)), int(event.get("height", 0)))
		var s: Dictionary = event.get("self", {})
		self_cell = Vector2i(int(s.get("x", 0)), int(s.get("y", 0)))
	else:
		dims = MapView.grid_dims(event)
		self_cell = MapView.self_cell_of(event)
	var dir_num := int(event.get("dir", 0))
	var turn := str(event.get("style", "solid")) == "turn" and not event.has("width")
	# 画面の右方向・下方向が世界座標でどちらを向くか。
	var facing := Vector2i(0, -1)
	match dir_num:
		2: facing = Vector2i(1, 0)
		4: facing = Vector2i(0, 1)
		6: facing = Vector2i(-1, 0)
	var right := Vector2i(-facing.y, facing.x) if turn else Vector2i(1, 0)
	var down := -facing if turn else Vector2i(0, 1)
	var cells: Dictionary = {}
	var edges: Dictionary = {}
	for y in range(dims.y):
		for x in range(dims.x):
			var idx := y * dims.x + x
			if idx >= cells_arr.size():
				break
			var cell: Dictionary = cells_arr[idx]
			var chip := int(cell.get("chip", INVISIBLE_CHIP))
			if chip == INVISIBLE_CHIP:
				continue
			var packed := chip | (int(cell.get("attr", 0)) << 8)
			var off := right * (x - self_cell.x) + down * (y - self_cell.y)
			cells[off] = packed
			# 境界通行: 画面右/下の境界を世界の東/南境界の
			# 持ち主セルへ正規化する。境界行が来ていない
			# フレーム (edge_r キー無し) では記録を触らない。
			if cell.has("edge_r"):
				for axis in range(2):
					var dir_vec := right if axis == 0 else down
					var code := int(cell.get("edge_r" if axis == 0 else "edge_d", 0))
					var owner := off
					var world_axis := -1
					if dir_vec == Vector2i(1, 0):
						world_axis = 0
					elif dir_vec == Vector2i(-1, 0):
						world_axis = 0
						owner = off + dir_vec
						code = flip_edge_oneway(code)
					elif dir_vec == Vector2i(0, 1):
						world_axis = 1
					elif dir_vec == Vector2i(0, -1):
						world_axis = 1
						owner = off + dir_vec
						code = flip_edge_oneway(code)
					if world_axis < 0:
						continue
					var epacked := int(edges.get(owner, 0))
					if world_axis == 0:
						epacked = (epacked & 0xFF00) | code
					else:
						epacked = (epacked & 0x00FF) | (code << 8)
					edges[owner] = epacked
	var out := {"cells": cells, "dir": dir_num, "edges": edges,
		"self_cell": self_cell, "dims": dims}
	if event.has("camDelta"):
		var cd: Dictionary = event["camDelta"]
		out["cam_delta"] = Vector2i(int(cd.get("x", 0)), int(cd.get("y", 0)))
		out["cam_snap"] = bool(event.get("camSnap", false))
	if event.has("pos"):
		var p: Dictionary = event["pos"]
		out["pos"] = Vector2i(int(p.get("x", 0)), int(p.get("y", 0)))
	return out


static func flip_edge_oneway(code: int) -> int:
	## 一方通行の向きを反転する (境界を反対側から見た時)。
	if code & MapView.EDGE_ONEWAY_FWD:
		return (code & ~0x18) | MapView.EDGE_ONEWAY_BACK
	if code & MapView.EDGE_ONEWAY_BACK:
		return (code & ~0x18) | MapView.EDGE_ONEWAY_FWD
	return code


static func _shift_score(prev_cells: Dictionary, cells: Dictionary,
		shift: Vector2i) -> Array:
	## shift での [一致数, 比較可能数]。
	var matches := 0
	var comparable := 0
	for off_v in cells.keys():
		var off: Vector2i = off_v
		var prev: Variant = prev_cells.get(off + shift, -1)
		if int(prev) < 0:
			continue
		comparable += 1
		if (int(prev) & 0xFF) == (int(cells[off]) & 0xFF):
			matches += 1
	return [matches, comparable]


static func find_shift(prev_cells: Dictionary, cells: Dictionary, hint: Vector2i) -> Variant:
	## 前フレームから自分がどれだけ動いたかを重なり照合で決める。
	## 決まらなければ null (転送・階段など)。
	# 移動コマンドの方向が分かっていて、その方向でも十分に
	# 一致するならそれを採る (一面同じ地形の取り違え防止)。
	# 第166段: この判定は従来も全走査の結果によらず hint を
	# 返していたので、hint だけ先に採点して即決する (挙動同一で
	# 49通り走査を1通りにする)。比較可能数が閾値未満の時は
	# 従来どおり全走査へ落とす。
	if hint != Vector2i(999, 999):
		var hs := _shift_score(prev_cells, cells, hint)
		if int(hs[1]) >= mini(20, cells.size() / 2) and int(hs[1]) > 0 \
				and float(hs[0]) >= float(hs[1]) * CONTINUITY_RATIO:
			return hint
	var best: Variant = null
	var best_matches := -1
	var best_comparable := 0
	for sy in range(-SHIFT_RANGE, SHIFT_RANGE + 1):
		for sx in range(-SHIFT_RANGE, SHIFT_RANGE + 1):
			var shift := Vector2i(sx, sy)
			var sc := _shift_score(prev_cells, cells, shift)
			var matches := int(sc[0])
			var comparable := int(sc[1])
			if comparable < mini(20, cells.size() / 2):
				continue
			# 一致数が同じなら小さい移動を優先する。
			var better := matches > best_matches
			if matches == best_matches and best != null:
				var b: Vector2i = best
				better = absi(sx) + absi(sy) < absi(b.x) + absi(b.y)
			if better:
				best = shift
				best_matches = matches
				best_comparable = comparable
	if best == null or best_comparable == 0:
		return null
	if float(best_matches) < float(best_comparable) * CONTINUITY_RATIO:
		return null
	return best


static func score_at(seg: Segment, cells: Dictionary, self_pos: Vector2i) -> Array:
	## 区画の self_pos に視界を置いた時の [一致数, 比較可能数]。
	var matches := 0
	var comparable := 0
	for off_v in cells.keys():
		var off: Vector2i = off_v
		var recorded := seg.chip_at(self_pos + off)
		if recorded < 0:
			continue
		comparable += 1
		if recorded == (int(cells[off]) & 0xFF):
			matches += 1
	return [matches, comparable]


static func find_alignment(seg: Segment, cells: Dictionary) -> Dictionary:
	## 記録済み区画の中で視界が一致する位置を探す。
	## 見つからなければ {}。戻り値は {pos, matches, second}。
	if seg.cell_count() == 0 or cells.is_empty():
		return {}
	# 候補は、記録の中で一番珍しいチップのセルから作る。
	var anchor_off := Vector2i.ZERO
	var anchor_positions: Array = []
	var found_anchor := false
	for off_v in cells.keys():
		var off: Vector2i = off_v
		var chip := int(cells[off]) & 0xFF
		var positions := seg.positions_of_chip(chip)
		if positions.is_empty():
			continue
		if not found_anchor or positions.size() < anchor_positions.size():
			found_anchor = true
			anchor_off = off
			anchor_positions = positions
			if positions.size() <= 8:
				break
	if not found_anchor:
		return {}
	if anchor_positions.size() > ALIGN_CANDIDATE_MAX:
		# 同じチップが多い地形 (草原・町中) では、別のマスの
		# チップでも絞り込んでから採点する。
		var offsets: Array = cells.keys()
		offsets.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return a.distance_squared_to(anchor_off) > b.distance_squared_to(anchor_off))
		var filtered: Array = anchor_positions
		for off_v in offsets.slice(0, 4):
			var off: Vector2i = off_v
			if off == anchor_off:
				continue
			var want := int(cells[off]) & 0xFF
			var next: Array = []
			for pos_v in filtered:
				var pos: Vector2i = pos_v
				if seg.chip_at(pos - anchor_off + off) == want:
					next.append(pos)
			filtered = next
			if filtered.size() <= ALIGN_CANDIDATE_MAX:
				break
		anchor_positions = filtered
		if anchor_positions.size() > ALIGN_CANDIDATE_MAX:
			return {}
	var best_pos := Vector2i.ZERO
	var best_matches := -1
	var second_matches := -1
	var seen: Dictionary = {}
	for pos_v in anchor_positions:
		var candidate: Vector2i = (pos_v as Vector2i) - anchor_off
		if seen.has(candidate):
			continue
		seen[candidate] = true
		# アンカーの登録が古い (チップが変わった) 候補は捨てる。
		if seg.chip_at(candidate + anchor_off) != (int(cells[anchor_off]) & 0xFF):
			continue
		var score := score_at(seg, cells, candidate)
		var matches := int(score[0])
		var comparable := int(score[1])
		if comparable < mini(20, cells.size() / 2):
			continue
		if float(matches) < float(comparable) * ALIGN_RATIO:
			continue
		if matches > best_matches:
			second_matches = best_matches
			best_matches = matches
			best_pos = candidate
		elif matches > second_matches:
			second_matches = matches
	if best_matches < 0:
		return {}
	return {"pos": best_pos, "matches": best_matches, "second": second_matches}
