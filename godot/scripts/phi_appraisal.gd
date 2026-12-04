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

const KIND_ITEM := "item"
const KIND_MAGIC := "magic"

const DEFAULT_DIR := "user://Appraisal"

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
## カタログ: 名前 -> {"text": 全文, "date": 日時}。
var _entries: Dictionary = {}
## 取り込み中の行 (空 = 取り込み中でない)。
var _lines: Array[String] = []
## 魔法: 見出しは来たが詳細がまだの時の呪文名。
var _heading_name := ""
var _heading_pending := false
## テスト用: 日時の上書き ("" なら現在時刻)。
var stamp_override := ""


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


func entries_sorted() -> Array:
	## [{name, text, date}] を名前順で返す。
	var names := _entries.keys()
	names.sort()
	var out: Array = []
	for name in names:
		var e: Dictionary = _entries[name]
		out.append({"name": str(name), "text": str(e.get("text", "")),
				"date": str(e.get("date", ""))})
	return out


func entry(name: String) -> Dictionary:
	if not _entries.has(name):
		return {}
	var e: Dictionary = _entries[name]
	return {"name": name, "text": str(e.get("text", "")),
			"date": str(e.get("date", ""))}


func remove(name: String) -> bool:
	if not _entries.has(name):
		return false
	_entries.erase(name)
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
	var rec := {"name": name, "text": "\n".join(lines), "date": _stamp()}
	_entries[name] = {"text": rec["text"], "date": rec["date"]}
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
			out[str(key)] = {"text": str(e.get("text", "")),
					"date": str(e.get("date", ""))}
	return out


func _save_file() -> bool:
	var err := DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path(_dir))
	if err != OK:
		return false
	var f := FileAccess.open(file_path(), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({"version": 1, "entries": _entries}))
	f.close()
	return true
