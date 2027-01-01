class_name PhiAppraisal
extends RefCounted
## 鑑定リスト (第147段)。サーバの鑑定 (Detect = アイテム鑑定、
## Analyze = 魔法鑑定) の結果ブロックを受信行から取り込み、
## キャラクターごとにカタログ形式 (名前ごとに1件、再鑑定で
## 最新に上書き) で保存する。アイテムと魔法は別インスタンス・
## 別ファイルで分け、混ざらないようにする。
##
## 取り込み形式はサーバ (phi_magic.cpp の detect_item /
## detect_magic) の実出力に合わせる:
##   アイテム: "  Name  : <名前>   Wp  : <n> " の行で始まり、
##     Type / Fn / ATP などの空白インデント行が続くブロック。
##     明示の終端は無いので、鑑定行に合わない行が来たら終端。
##   魔法: 見出し「DM > 〜 は <呪文> を分析した.」の後に
##     "  Spell : /   Power : /   Fn    : /  Effect : " の
##     4行が続く。見出しだけ来て詳細が来ない場合は失敗
##     (「分かりません.」等) なので記録しない。見出しが無い
##     場合も Spell 行から取り込める (英語サーバ等)。
##
## 保存先は user://Appraisal/<キャラ名>_item.json /
## <キャラ名>_magic.json (JSON、PhiUnew の記録と同じ流儀)。
##
## 第153段: 鑑定時の世界名・エリア名と、1件ごとのメモ
## (Philly の「備考」) を記録する。インポート/エクスポート/
## マージは Philly の CsvDatabase 形式 (cp932 CSV、
## 魔法リスト/武器リスト/防具リスト/アクセリスト、.udt 更新
## ファイル) と互換にし、全文を失わない JSON 形式も扱う。
## Philly 本体は魔法鑑定だけを 魔法リスト.udt へ自動追記し
## (世界名・エリア名・日付・備考つき)、CsvDatabase が
## compare 列で重複を除いてマージする。NeoPHI はアイテム
## 鑑定でも世界名・エリア名を記録する。

const KIND_ITEM := "item"
const KIND_MAGIC := "magic"

const DEFAULT_DIR := "user://Appraisal"

## マージ時の衝突ポリシー。
const MERGE_NEWER := "newer"
const MERGE_KEEP := "keep"
const MERGE_OVERWRITE := "overwrite"

## Philly CsvDatabase の項目名と比較フラグ (実ファイルどおり)。
const PHILLY_SCHEMAS := {
	"magic": {
		"file": "魔法リスト.csv",
		"captions": ["名前", "威力", "属性", "効果", "世界", "地名", "登録日時", "備考"],
		"compare": ["1", "1", "1", "1", "0", "0", "0", "0"],
	},
	"weapon": {
		"file": "武器リスト.csv",
		"captions": ["名前", "Wp", "種別", "材質", "武器種", "属性", "ATP", "攻撃方向", "ER", "Effect", "S.E.", "世界", "地名", "登録日時", "備考"],
		"compare": ["1", "0", "1", "1", "1", "1", "0", "1", "0", "1", "1", "0", "0", "0", "0"],
	},
	"armor": {
		"file": "防具リスト.csv",
		"captions": ["名前", "Wp", "種別", "材質", "武器種", "属性", "ATP", "攻撃方向", "DFP", "MRP", "S.E.", "世界", "地名", "登録日時", "備考"],
		"compare": ["1", "0", "1", "1", "1", "1", "0", "1", "0", "0", "1", "0", "0", "0", "0"],
	},
	"accessory": {
		"file": "アクセリスト.csv",
		"captions": ["名前", "Wp", "種別", "材質", "武器種", "属性", "ATP", "攻撃方向", "Effect", "S.E.", "世界", "地名", "登録日時", "備考"],
		"compare": ["1", "0", "1", "1", "1", "1", "0", "1", "1", "1", "0", "0", "0", "0"],
	},
}

## アイテム鑑定の詳細行の接頭辞 (サーバの出力どおり)。
const ITEM_DETAIL_PREFIXES := [
	"  Type  : ", "        : ", "   Fn   : ", "   ATP  : ",
	"          attack to ", "          not weapon",
	"   DFP  : ", "   ER   : ", " Effect : ", "  Value : ",
	"Food Lv : ", "          spoiled food", "          flesh food",
	"  Spell : ", "  Power : ", "  Fn    : ", " Charge : ",
	"  Curse : ", "   S.E. : ", " ** and ,you detect",
	" Status : ", "  please use ",
]

## 魔法鑑定の詳細行の接頭辞。
const MAGIC_DETAIL_PREFIXES := [
	"  Spell : ", "  Power : ", "  Fn    : ", " Effect : ",
]

var _kind := KIND_ITEM
var _dir := DEFAULT_DIR
var _char_name := ""
## カタログ: 同定キー -> {"name", "text", "date", "world",
## "area", "note"}。同定キーは Philly の compare 列
## (名前・種別・材質・武器種・属性・攻撃方向・Effect・S.E.、
## 魔法は名前・威力・属性・効果) で作るので、同名でも性能の
## 違う行は別件として残る (Philly のマージと同じ)。
## Wp や ATP の変化だけでは別件にならず再鑑定で上書きされる。
var _entries: Dictionary = {}
## 取り込み中の行 (空 = 取り込み中でない)。
var _lines: Array[String] = []
## 魔法: 見出しは来たが詳細がまだの時の呪文名。
var _heading_name := ""
var _heading_pending := false
## テスト用: 日時の上書き ("" なら現在時刻)。
var stamp_override := ""
## 現在の鑑定場所 (PhiCharacter が受信のたびに渡す)。
var _context_world := ""
var _context_area := ""
## 取り込み開始時点の場所 (確定までに移動してもずれない)。
var _capture_world := ""
var _capture_area := ""


func _init(kind: String = KIND_ITEM, dir: String = DEFAULT_DIR) -> void:
	_kind = kind
	_dir = dir


func kind() -> String:
	return _kind


func is_capturing() -> bool:
	## ブロックの取り込み中か (アイテム側の判定に使う)。
	return not _lines.is_empty() or _heading_pending


func char_name() -> String:
	return _char_name


func bind(p_char_name: String) -> void:
	## 保存先のキャラクターを決めてファイルを読み込む。
	## セッション中に取り込んだ分 (未保存分) があれば優先し、
	## ファイル側の残りと合わせて保存し直す。
	_char_name = p_char_name
	if _char_name.is_empty():
		return
	var loaded := _load_file()
	for key in loaded:
		if not _entries.has(key):
			_entries[key] = loaded[key]
	_save_file()


func file_path() -> String:
	var suffix := "_item.json" if _kind == KIND_ITEM else "_magic.json"
	return _dir.path_join(PhiLogFile.sanitize_name(_char_name) + suffix)


func count() -> int:
	return _entries.size()


func set_context(world: String, area: String) -> void:
	## 鑑定した場所。Philly の世界名・エリア名にあたる。
	_context_world = world
	_context_area = area


func entries_sorted() -> Array:
	## [{id, name, text, date, world, area, note}] を名前順で返す。
	var out: Array = []
	for id in _entries:
		out.append(_public_entry(str(id), _entries[id]))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if str(a["name"]) != str(b["name"]):
			return str(a["name"]) < str(b["name"])
		return str(a["date"]) < str(b["date"]))
	return out


## 一覧のソートキー (第177段)。窓のソートボタンと対応する。
## アイテム側は属性=Fn、効果=Effect として同じキーで並ぶ。
const SORT_KEYS := ["name", "length", "attribute", "effect",
		"world", "area", "date"]
const SORT_LABELS := {
	"name": "名前", "length": "文字数", "attribute": "属性",
	"effect": "効果", "world": "世界", "area": "エリア",
	"date": "登録日時",
}


static func sort_label(key: String) -> String:
	return str(SORT_LABELS.get(key, key))


static func sort_entries(entries: Array, kind: String, key: String) -> Array:
	## 現在の並びへ安定ソートを1回重ねる。GDScript の
	## sort_custom の安定性に頼らず、同点は現在の添字で
	## 決める。属性・効果・世界・エリア・登録日時は、値の
	## 無いものを後ろへ回す (記録の無い行が先頭を占めない
	## ように)。元の配列は変えない。
	var decorated: Array = []
	for i in range(entries.size()):
		var e: Dictionary = entries[i]
		decorated.append({"entry": e, "index": i,
				"value": _sort_value(e, kind, key)})
	decorated.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var va: Variant = a["value"]
		var vb: Variant = b["value"]
		if va is int and vb is int:
			if int(va) != int(vb):
				return int(va) < int(vb)
		else:
			var sa := str(va)
			var sb := str(vb)
			if sa.is_empty() != sb.is_empty():
				return sb.is_empty()
			if sa != sb:
				return sa < sb
		return int(a["index"]) < int(b["index"]))
	var out: Array = []
	for item in decorated:
		out.append(item["entry"])
	return out


static func _sort_value(e: Dictionary, kind: String, key: String) -> Variant:
	match key:
		"length":
			return str(e.get("name", "")).length()
		"attribute", "effect":
			var fields := _magic_fields(e) if kind == KIND_MAGIC \
					else _item_fields(e)
			if key == "attribute":
				return str(fields.get("属性", "")).strip_edges()
			return str(fields.get("効果",
					fields.get("Effect", ""))).strip_edges()
		"world":
			return str(e.get("world", "")).strip_edges()
		"area":
			return str(e.get("area", "")).strip_edges()
		"date":
			return str(e.get("date", "")).strip_edges()
		_:
			return str(e.get("name", ""))


func entry(name: String) -> Dictionary:
	## 名前で引く (同名複数件なら最初の1件)。
	var id := _find_id(name)
	if id.is_empty():
		return {}
	return _public_entry(id, _entries[id])


func _find_id(id_or_name: String) -> String:
	if _entries.has(id_or_name):
		return id_or_name
	for e in entries_sorted():
		if str(e["name"]) == id_or_name:
			return str(e["id"])
	return ""


func _public_entry(id: String, e: Dictionary) -> Dictionary:
	return {"id": id, "name": str(e.get("name", id)),
			"text": str(e.get("text", "")),
			"date": str(e.get("date", "")),
			"world": str(e.get("world", "")),
			"area": str(e.get("area", "")),
			"note": str(e.get("note", ""))}


func identity_key(name: String, text: String) -> String:
	## Philly の compare 列による同定キー。
	var probe := {"name": name, "text": text}
	var parts: Array[String] = [name]
	if _kind == KIND_MAGIC:
		var f := _magic_fields(probe)
		for cap in ["威力", "属性", "効果"]:
			parts.append(str(f.get(cap, "")))
	else:
		var f := _item_fields(probe)
		for cap in ["種別", "材質", "武器種", "属性", "攻撃方向", "Effect", "S.E."]:
			parts.append(str(f.get(cap, "")))
	return "\u0001".join(parts)


func set_note(id_or_name: String, note: String) -> bool:
	## 1件ごとのメモ (Philly の備考)。即時に保存する。
	var id := _find_id(id_or_name)
	if id.is_empty():
		return false
	(_entries[id] as Dictionary)["note"] = note
	if not _char_name.is_empty():
		_save_file()
	return true


func merge_entries(incoming: Array, policy: String = MERGE_NEWER) -> Dictionary:
	## 他の人のデータを取り込んでマージする。同じ名前で内容が
	## 違う場合は policy (newer=日時が新しい方 / keep=既存 /
	## overwrite=取り込んだ方) で決める。メモだけが違う場合は
	## keep 以外では取り込んだメモを反映する (備考の交換)。
	var stats := {"added": 0, "updated": 0, "duplicates": 0,
			"conflicts": 0, "skipped": 0, "error": ""}
	for raw in incoming:
		if not raw is Dictionary:
			stats["skipped"] = int(stats["skipped"]) + 1
			continue
		var name := str((raw as Dictionary).get("name", "")).strip_edges()
		var text := str((raw as Dictionary).get("text", ""))
		if name.is_empty() or text.strip_edges().is_empty():
			stats["skipped"] = int(stats["skipped"]) + 1
			continue
		var rec := {"name": name, "text": text,
				"date": str((raw as Dictionary).get("date", "")),
				"world": str((raw as Dictionary).get("world", "")),
				"area": str((raw as Dictionary).get("area", "")),
				"note": str((raw as Dictionary).get("note", ""))}
		var id := identity_key(name, text)
		if not _entries.has(id):
			_entries[id] = rec
			stats["added"] = int(stats["added"]) + 1
			continue
		var old: Dictionary = _entries[id]
		if _same_record(old, rec):
			stats["duplicates"] = int(stats["duplicates"]) + 1
			continue
		stats["conflicts"] = int(stats["conflicts"]) + 1
		var take := false
		if policy == MERGE_OVERWRITE:
			take = true
		elif policy == MERGE_NEWER:
			if str(old.get("text", "")) == text and not str(rec["note"]).is_empty() \
					and str(rec["note"]) != str(old.get("note", "")):
				take = true
			elif str(rec["date"]) > str(old.get("date", "")):
				take = true
		if take:
			# 空のメモ・場所で既存を消さない。
			for key in ["note", "world", "area"]:
				if str(rec[key]).is_empty():
					rec[key] = str(old.get(key, ""))
			_entries[id] = rec
			stats["updated"] = int(stats["updated"]) + 1
	if int(stats["added"]) + int(stats["updated"]) > 0 \
			and not _char_name.is_empty():
		_save_file()
	return stats


static func _same_record(a: Dictionary, b: Dictionary) -> bool:
	for key in ["text", "date", "world", "area", "note"]:
		if str(a.get(key, "")) != str(b.get(key, "")):
			return false
	return true


func remove(id_or_name: String) -> bool:
	var id := _find_id(id_or_name)
	if id.is_empty():
		return false
	_entries.erase(id)
	if not _char_name.is_empty():
		_save_file()
	return true


func flush() -> Dictionary:
	## 取り込み中のブロックをここで確定する (リストを開く直前
	## など、最後の鑑定が次の行を待たずに残るのを防ぐ)。
	if _kind == KIND_ITEM:
		if _lines.size() >= 2:
			return _complete()
	else:
		if not _lines.is_empty():
			return _complete()
	_reset_capture()
	return {}


func feed_line(line: String) -> Dictionary:
	## 受信行を1行取り込む。ブロックが確定したらそのレコード
	## {name, text, date} を返し、無ければ {} を返す。
	if _kind == KIND_ITEM:
		return _feed_item(line)
	return _feed_magic(line)


# -- アイテム鑑定の取り込み ---------------------------------------------

static func is_item_header(line: String) -> bool:
	## Detect の結果の先頭行か。"  Name  : " (空白2つ) で始まり
	## " Wp  : " を含む。Identify の " Name  : " (空白1つ、
	## Wp 無し) とはここで区別する。
	return line.begins_with("  Name  : ") and line.contains("   Wp  : ")


static func item_name_of(header_line: String) -> String:
	var wp_at := header_line.find("   Wp  : ")
	if wp_at < 0:
		return header_line.substr(10).strip_edges()
	return header_line.substr(10, wp_at - 10).strip_edges()


static func is_item_detail(line: String) -> bool:
	for prefix in ITEM_DETAIL_PREFIXES:
		if line.begins_with(prefix):
			return true
	return false


func _feed_item(line: String) -> Dictionary:
	if is_item_header(line):
		_capture_world = _context_world
		_capture_area = _context_area
		var done := {}
		if not _lines.is_empty():
			done = flush()
		_lines = [line]
		return done
	if not _lines.is_empty():
		if is_item_detail(line):
			_lines.append(line)
			return {}
		return flush()
	return {}


# -- 魔法鑑定の取り込み -------------------------------------------------

static func is_analyze_heading(line: String) -> bool:
	return line.contains(" を分析した")


static func analyze_heading_name(line: String) -> String:
	## 「DM > 〜 は <呪文> を分析した.」から呪文名を取り出す。
	var wa := line.find(" は ")
	var wo := line.find(" を分析した")
	if wa < 0 or wo < 0 or wo <= wa:
		return ""
	return line.substr(wa + 3, wo - (wa + 3)).strip_edges()


static func spell_name_of(spell_line: String) -> String:
	## "  Spell : %-31s " から呪文名を取り出す。
	if not spell_line.begins_with("  Spell : "):
		return ""
	return spell_line.substr(10).strip_edges()


static func is_magic_detail(line: String) -> bool:
	for prefix in MAGIC_DETAIL_PREFIXES:
		if line.begins_with(prefix):
			return true
	return false


func _feed_magic(line: String) -> Dictionary:
	if is_analyze_heading(line):
		_capture_world = _context_world
		_capture_area = _context_area
		var done := {}
		if not _lines.is_empty():
			done = flush()
		_heading_pending = true
		_heading_name = analyze_heading_name(line)
		return done
	if _heading_pending or not _lines.is_empty():
		if is_magic_detail(line):
			_heading_pending = false
			_lines.append(line)
			if line.begins_with(" Effect : "):
				# detect_magic の最終行。次の行を待たず確定する。
				return _complete()
			return {}
		# 詳細でない行: 見出しだけなら失敗として捨て、
		# 取り込み中ならそこまでで確定する。
		_heading_pending = false
		_heading_name = ""
		if not _lines.is_empty():
			return _complete()
		return {}
	if line.begins_with("  Spell : "):
		_capture_world = _context_world
		_capture_area = _context_area
		_lines = [line]
		return {}
	return {}


# -- 確定と保存 -----------------------------------------------------------

func _reset_capture() -> void:
	_lines = []
	_heading_pending = false
	_heading_name = ""


func _complete() -> Dictionary:
	var lines := _lines
	var heading_name := _heading_name
	_reset_capture()
	var name := ""
	if _kind == KIND_ITEM:
		if lines.size() < 2:
			return {}
		name = item_name_of(lines[0])
	else:
		if lines.is_empty():
			return {}
		for l in lines:
			var n := spell_name_of(l)
			if not n.is_empty():
				name = n
				break
		if name.is_empty():
			name = heading_name
	if name.is_empty():
		return {}
	var text := "\n".join(lines)
	var id := identity_key(name, text)
	var old_note := ""
	if _entries.has(id):
		old_note = str((_entries[id] as Dictionary).get("note", ""))
	var rec := {"id": id, "name": name, "text": text, "date": _stamp(),
			"world": _capture_world, "area": _capture_area,
			"note": old_note}
	_entries[id] = {"name": name, "text": text, "date": rec["date"],
			"world": rec["world"], "area": rec["area"],
			"note": rec["note"]}
	if not _char_name.is_empty():
		_save_file()
	return rec


func _stamp() -> String:
	if not stamp_override.is_empty():
		return stamp_override
	var now := Time.get_datetime_dict_from_system()
	return "%04d/%02d/%02d %02d:%02d" % [
		int(now["year"]), int(now["month"]), int(now["day"]),
		int(now["hour"]), int(now["minute"])]


func _load_file() -> Dictionary:
	var path := file_path()
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return {}
	var entries = (parsed as Dictionary).get("entries", {})
	if not entries is Dictionary:
		return {}
	var out: Dictionary = {}
	for key in entries:
		var e = entries[key]
		if e is Dictionary:
			# 旧形式 (名前がキー、name 無し) も読める。
			var rec := {"name": str(e.get("name", key)),
					"text": str(e.get("text", "")),
					"date": str(e.get("date", "")),
					"world": str(e.get("world", "")),
					"area": str(e.get("area", "")),
					"note": str(e.get("note", ""))}
			out[identity_key(str(rec["name"]), str(rec["text"]))] = rec
	return out


func _save_file() -> bool:
	var err := DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path(_dir))
	if err != OK:
		return false
	var f := FileAccess.open(file_path(), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({"version": 2, "kind": _kind,
			"entries": _entries}))
	f.close()
	return true


# -- インポート / エクスポート / Philly 互換 (第153段) -------------------
#
# Philly のデータベースは CsvDatabase 形式の cp932 CSV:
#   1行目 CsvDatabase,項目名,compare / 2行目 項目名 / 3行目
#   compare フラグ / 以後データ行。改行は \n の2文字で入る。
# 魔法は 魔法リスト.csv、アイテムは 武器/防具/アクセ の
# 3ファイルに分かれる。魔法鑑定の自動追記先 .udt は
# ヘッダ無しのデータ行だけのファイルで、CsvDatabase が
# compare 列で重複を除いて取り込む (MergeUpdate)。
# NeoPHI の JSON は鑑定全文・世界・エリア・メモを失わない
# 交換形式。CSV 取り込み時は項目から全文を組み立て直す。

func export_json_text() -> String:
	return JSON.stringify({"version": 2, "kind": _kind,
			"exported_at": _stamp(), "entries": entries_sorted()}, "\t")


func philly_category_of(e: Dictionary) -> String:
	## Philly のどのリストに入るか。入らない種別は ""。
	if _kind == KIND_MAGIC:
		return "magic"
	var type_name := str(_item_fields(e).get("種別", ""))
	if type_name == "Weapon":
		return "weapon"
	if type_name == "Armor":
		return "armor"
	if type_name == "Accessories":
		return "accessory"
	return ""


func export_philly_csv(category: String) -> String:
	## 指定カテゴリの Philly CsvDatabase 形式テキスト。
	var schema: Dictionary = PHILLY_SCHEMAS.get(category, {})
	if schema.is_empty():
		return ""
	var lines: Array[String] = ["CsvDatabase,項目名,compare",
			_csv_row(schema["captions"]), _csv_row(schema["compare"])]
	for e in entries_sorted():
		if philly_category_of(e) == category:
			lines.append(_csv_row(_philly_row(category, e)))
	return "\r\n".join(lines) + "\r\n"


func export_philly_udt(category: String) -> String:
	## ヘッダ無しの更新行だけ (Philly の .udt と同じ)。
	var lines: Array[String] = []
	for e in entries_sorted():
		if philly_category_of(e) == category:
			lines.append(_csv_row(_philly_row(category, e)))
	return ("\r\n".join(lines) + "\r\n") if not lines.is_empty() else ""


func export_to_file(path: String) -> Dictionary:
	## 拡張子で形式を決める: .json / .csv / .udt。
	## アイテムの .csv/.udt は単一カテゴリの時だけ書ける
	## (Philly のリストが種別ごとに分かれているため)。
	## 混ざっている場合は Philly 形式フォルダ書き出しを使う。
	var ext := path.get_extension().to_lower()
	if ext == "json":
		return _write_bytes(path, export_json_text().to_utf8_buffer(),
				count(), 0)
	if ext == "csv" or ext == "udt":
		var cats := {}
		var skipped := 0
		for e in entries_sorted():
			var cat := philly_category_of(e)
			if cat.is_empty():
				skipped += 1
			else:
				cats[cat] = true
		if cats.size() > 1:
			return {"ok": false, "written": 0, "skipped": skipped,
					"error": "武器・防具・アクセが混ざっているため1つのCSVには書けません。「Philly形式で書き出し」でフォルダへ出してください。"}
		if cats.is_empty():
			return {"ok": false, "written": 0, "skipped": skipped,
					"error": "Philly形式で書ける項目がありません。JSONで書き出してください。"}
		var cat := str(cats.keys()[0])
		var text := export_philly_csv(cat) if ext == "csv" \
				else export_philly_udt(cat)
		var n := 0
		for e in entries_sorted():
			if philly_category_of(e) == cat:
				n += 1
		return _write_bytes(path, Cp932.encode(text), n, skipped)
	return {"ok": false, "written": 0, "skipped": 0,
			"error": "拡張子は .json / .csv / .udt のどれかにしてください。"}


func export_philly_to_dir(dir: String) -> Dictionary:
	## Philly の Data フォルダへそのまま置ける形で書き出す。
	## 魔法は 魔法リスト.csv、アイテムは 武器/防具/アクセ の
	## 3ファイル (空のカテゴリもヘッダつきで書く)。
	var cats: Array = ["magic"] if _kind == KIND_MAGIC \
			else ["weapon", "armor", "accessory"]
	var written := 0
	var files: Array = []
	for cat in cats:
		var schema: Dictionary = PHILLY_SCHEMAS[cat]
		var path := dir.path_join(str(schema["file"]))
		var n := 0
		for e in entries_sorted():
			if philly_category_of(e) == cat:
				n += 1
		var r := _write_bytes(path, Cp932.encode(export_philly_csv(cat)), n, 0)
		if not bool(r.get("ok", false)):
			return r
		written += n
		files.append(str(schema["file"]))
	var skipped := 0
	for e in entries_sorted():
		if philly_category_of(e).is_empty():
			skipped += 1
	return {"ok": true, "written": written, "skipped": skipped,
			"files": files, "error": ""}


func _write_bytes(path: String, bytes: PackedByteArray, written: int,
		skipped: int) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "written": 0, "skipped": skipped,
				"error": "ファイルを開けません: " + path}
	f.store_buffer(bytes)
	f.close()
	return {"ok": true, "written": written, "skipped": skipped, "error": ""}


func import_from_file(path: String,
		policy: String = MERGE_NEWER) -> Dictionary:
	## .json / .csv / .udt を取り込んでマージする。
	## CSV は cp932 (Philly) と UTF-8 の両方を受ける。
	if not FileAccess.file_exists(path):
		return {"added": 0, "updated": 0, "duplicates": 0, "conflicts": 0,
				"skipped": 0, "error": "ファイルがありません: " + path}
	var bytes := FileAccess.get_file_as_bytes(path)
	var text := _decode_text(bytes)
	var ext := path.get_extension().to_lower()
	if ext == "json" or text.strip_edges().begins_with("{"):
		return _import_json_text(text, policy)
	return _import_csv_text(text, policy)


func _import_json_text(text: String, policy: String) -> Dictionary:
	var parsed = JSON.parse_string(text)
	if not parsed is Dictionary:
		return {"added": 0, "updated": 0, "duplicates": 0, "conflicts": 0,
				"skipped": 0, "error": "JSONとして読めません。"}
	var d := parsed as Dictionary
	var kind := str(d.get("kind", ""))
	if not kind.is_empty() and kind != _kind:
		return {"added": 0, "updated": 0, "duplicates": 0, "conflicts": 0,
				"skipped": 0,
				"error": "アイテム用と魔法用が逆のファイルです。"}
	var incoming: Array = []
	var entries = d.get("entries", [])
	if entries is Array:
		incoming = entries
	elif entries is Dictionary:
		for name in entries:
			var e = entries[name]
			if e is Dictionary:
				var rec: Dictionary = (e as Dictionary).duplicate()
				rec["name"] = str(name)
				incoming.append(rec)
	return merge_entries(incoming, policy)


func _import_csv_text(text: String, policy: String) -> Dictionary:
	var rows := parse_csv(text)
	var captions: Array = []
	var start := 0
	if not rows.is_empty() and str((rows[0] as Array)[0]) == "CsvDatabase":
		# Philly 形式: 項目名行と比較行が続く。
		if rows.size() >= 2:
			captions = rows[1]
		start = 3 if rows.size() >= 3 else rows.size()
	var incoming: Array = []
	var skipped := 0
	for i in range(start, rows.size()):
		var row: Array = rows[i]
		if row.is_empty() or (row.size() == 1 and str(row[0]).strip_edges().is_empty()):
			continue
		var rec := _record_from_row(row, captions)
		if rec.is_empty():
			skipped += 1
		else:
			incoming.append(rec)
	var stats := merge_entries(incoming, policy)
	stats["skipped"] = int(stats["skipped"]) + skipped
	if incoming.is_empty() and skipped > 0:
		stats["error"] = "取り込める行がありませんでした (アイテム用と魔法用が逆か、形式が違います)。"
	return stats


func _record_from_row(row: Array, captions: Array) -> Dictionary:
	## CSV 1行 -> 鑑定レコード。項目名があれば名前で引き、
	## 無ければ列数から Philly の並びとみなす (.udt)。
	var fields := {}
	if not captions.is_empty():
		for i in range(mini(captions.size(), row.size())):
			fields[str(captions[i]).strip_edges()] = str(row[i])
	else:
		var cat := _category_from_row_shape(row)
		if cat.is_empty():
			return {}
		var caps: Array = PHILLY_SCHEMAS[cat]["captions"]
		for i in range(mini(caps.size(), row.size())):
			fields[str(caps[i])] = str(row[i])
	var is_magic_row := fields.has("威力")
	if _kind == KIND_MAGIC and not is_magic_row:
		return {}
	if _kind == KIND_ITEM and is_magic_row:
		return {}
	var name := str(fields.get("名前", "")).strip_edges()
	if name.is_empty():
		return {}
	var text := str(fields.get("全文", ""))
	if text.strip_edges().is_empty():
		text = _text_from_fields(fields)
	return {"name": name, "text": text,
			"date": str(fields.get("登録日時", fields.get("日時", ""))),
			"world": str(fields.get("世界", fields.get("世界名", ""))),
			"area": str(fields.get("地名", fields.get("エリア名", ""))),
			"note": str(fields.get("備考", fields.get("メモ", "")))}


func _category_from_row_shape(row: Array) -> String:
	if _kind == KIND_MAGIC:
		return "magic" if row.size() >= 4 else ""
	if row.size() == 14:
		return "accessory"
	if row.size() >= 15:
		# 防具は DFP,MRP が両方数字、武器は ER の次が Effect 文字列。
		return "armor" if str(row[10]).strip_edges().is_valid_float() \
				else "weapon"
	return ""


func _text_from_fields(fields: Dictionary) -> String:
	if _kind == KIND_MAGIC:
		return "\n".join([
			"  Spell : " + _pad31(str(fields.get("名前", ""))) + " ",
			"  Power : %3s " % str(fields.get("威力", "")),
			"  Fn    : " + _pad31(str(fields.get("属性", ""))) + " ",
			" Effect : " + _pad31(str(fields.get("効果", ""))) + " ",
		])
	var lines: Array[String] = [
		"  Name  : " + _pad31(str(fields.get("名前", ""))) \
				+ "   Wp  : %2s " % str(fields.get("Wp", "")),
		"  Type  : %-15s " % str(fields.get("種別", "")),
		"        : %-15s " % str(fields.get("材質", "")),
		"        : %-15s " % str(fields.get("武器種", "")),
		"   Fn   : %-15s " % str(fields.get("属性", "")),
		"   ATP  : %2s " % str(fields.get("ATP", "")),
	]
	var dir := str(fields.get("攻撃方向", "")).strip_edges()
	lines.append("          attack to " + dir + " " if not dir.is_empty() \
			else "          not weapon")
	if fields.has("DFP") or fields.has("MRP"):
		lines.append("   DFP  : %2s%%  MRP  : %2s%% " % [
				str(fields.get("DFP", "")), str(fields.get("MRP", ""))])
	if fields.has("ER"):
		lines.append("   ER   : %2s%% " % str(fields.get("ER", "")))
	if fields.has("Effect"):
		lines.append(" Effect : %-15s " % str(fields.get("Effect", "")))
	var se := str(fields.get("S.E.", "")).strip_edges()
	if not se.is_empty():
		lines.append("   S.E. : %-15s " % se)
	return "\n".join(lines)


static func _pad31(s: String) -> String:
	return s + " ".repeat(maxi(0, 31 - s.length()))


func _philly_row(category: String, e: Dictionary) -> Array:
	var fields := _magic_fields(e) if category == "magic" \
			else _item_fields(e)
	var caps: Array = PHILLY_SCHEMAS[category]["captions"]
	var row: Array = []
	for cap in caps:
		row.append(str(fields.get(str(cap), "")))
	return row


static func _magic_fields(e: Dictionary) -> Dictionary:
	var text := str(e.get("text", ""))
	return {"名前": str(e.get("name", "")),
			"威力": _value_after(text, "Power"),
			"属性": _value_after(text, "Fn"),
			"効果": _value_after(text, "Effect"),
			"世界": str(e.get("world", "")),
			"地名": str(e.get("area", "")),
			"登録日時": str(e.get("date", "")).substr(0, 10),
			"備考": str(e.get("note", ""))}


static func _item_fields(e: Dictionary) -> Dictionary:
	var text := str(e.get("text", ""))
	var lines := text.split("\n")
	var type_name := ""
	var material := ""
	var weapon_type := ""
	var cont := 0
	for line in lines:
		if line.begins_with("  Type  : "):
			type_name = line.substr(10).strip_edges()
		elif line.begins_with("        : "):
			if cont == 0:
				material = line.substr(10).strip_edges()
			elif cont == 1:
				weapon_type = line.substr(10).strip_edges()
			cont += 1
	var wp := ""
	if not lines.is_empty():
		var at := lines[0].find("Wp  :")
		if at >= 0:
			wp = lines[0].substr(at + 5).strip_edges()
	var dir := ""
	for line in lines:
		var t := line.strip_edges()
		if t.begins_with("attack to "):
			dir = t.substr(10).strip_edges()
	var dfp := ""
	var mrp := ""
	var dfp_line := _line_with(text, "DFP")
	if not dfp_line.is_empty():
		dfp = _number_after(dfp_line, "DFP")
		mrp = _number_after(dfp_line, "MRP")
	var se := _value_after(text, "S.E.")
	var curse := _value_after(text, "Curse")
	if se.is_empty() and not curse.is_empty():
		se = "Curse: " + curse
	return {"名前": str(e.get("name", "")), "Wp": wp,
			"種別": type_name, "材質": material, "武器種": weapon_type,
			"属性": _value_after(text, "Fn"),
			"ATP": _value_after(text, "ATP"),
			"攻撃方向": dir, "DFP": dfp, "MRP": mrp,
			"ER": _value_after(text, "ER").trim_suffix("%"),
			"Effect": _value_after(text, "Effect"), "S.E.": se,
			"世界": str(e.get("world", "")),
			"地名": str(e.get("area", "")),
			"登録日時": str(e.get("date", "")).substr(0, 10),
			"備考": str(e.get("note", ""))}


static func _line_with(text: String, label: String) -> String:
	for line in text.split("\n"):
		if line.contains(label):
			return line
	return ""


static func _value_after(text: String, label: String) -> String:
	## "  Label : value" 形式の値を取り出す。
	for line in text.split("\n"):
		var t := line.strip_edges()
		if t.begins_with(label):
			var rest := t.substr(label.length()).strip_edges()
			if rest.begins_with(":"):
				return rest.substr(1).strip_edges()
	return ""


static func _number_after(line: String, label: String) -> String:
	var at := line.find(label)
	if at < 0:
		return ""
	var rest := line.substr(at + label.length())
	var out := ""
	for i in rest.length():
		var c := rest.substr(i, 1)
		if c.is_valid_int() or (c == "-" and out.is_empty()):
			out += c
		elif not out.is_empty():
			break
	return out


# -- CSV の読み書き (Philly CommaText 互換) -------------------------------

static func _csv_row(values: Array) -> String:
	var parts: Array[String] = []
	for v in values:
		parts.append(_csv_cell(str(v)))
	return ",".join(parts)


static func _csv_cell(s: String) -> String:
	# Philly は改行を \n の2文字にしてから CommaText 化する。
	var t := s.replace("\r\n", "\n").replace("\r", "\n") \
			.replace("\n", "\\n")
	if t.contains(",") or t.contains("\"") or t.contains(" "):
		return "\"" + t.replace("\"", "\"\"") + "\""
	return t


static func parse_csv(text: String) -> Array:
	## 引用符つき CSV を行の配列にする。\n の2文字は改行に戻す
	## (Philly YenN2CrLf と同じく、\\n はそのまま)。
	var rows: Array = []
	var row: Array = []
	var cell := ""
	var in_quotes := false
	var i := 0
	var n := text.length()
	while i < n:
		var c := text.substr(i, 1)
		if in_quotes:
			if c == "\"":
				if i + 1 < n and text.substr(i + 1, 1) == "\"":
					cell += "\""
					i += 2
					continue
				in_quotes = false
				i += 1
				continue
			cell += c
			i += 1
			continue
		if c == "\"" and cell.is_empty():
			in_quotes = true
		elif c == ",":
			row.append(_yen_n_to_newline(cell))
			cell = ""
		elif c == "\r":
			pass
		elif c == "\n":
			row.append(_yen_n_to_newline(cell))
			cell = ""
			rows.append(row)
			row = []
		else:
			cell += c
		i += 1
	if not cell.is_empty() or not row.is_empty():
		row.append(_yen_n_to_newline(cell))
		rows.append(row)
	return rows


static func _yen_n_to_newline(s: String) -> String:
	var out := ""
	var i := 0
	while i < s.length():
		if s.substr(i, 2) == "\\n" and (i == 0 or s.substr(i - 1, 1) != "\\"):
			out += "\n"
			i += 2
		else:
			out += s.substr(i, 1)
			i += 1
	return out


static func _decode_text(bytes: PackedByteArray) -> String:
	## UTF-8 として正しければ UTF-8、そうでなければ cp932。
	if bytes.size() >= 3 and bytes[0] == 0xEF and bytes[1] == 0xBB \
			and bytes[2] == 0xBF:
		return bytes.slice(3).get_string_from_utf8()
	if _is_valid_utf8(bytes):
		return bytes.get_string_from_utf8()
	return Cp932.decode(bytes)


static func _is_valid_utf8(bytes: PackedByteArray) -> bool:
	var i := 0
	var has_multibyte := false
	while i < bytes.size():
		var b := bytes[i]
		if b < 0x80:
			i += 1
			continue
		has_multibyte = true
		var need := 0
		if b >= 0xC2 and b <= 0xDF:
			need = 1
		elif b >= 0xE0 and b <= 0xEF:
			need = 2
		elif b >= 0xF0 and b <= 0xF4:
			need = 3
		else:
			return false
		if i + need >= bytes.size():
			return false
		for j in range(1, need + 1):
			if bytes[i + j] < 0x80 or bytes[i + j] > 0xBF:
				return false
		i += need + 1
	return has_multibyte or true
