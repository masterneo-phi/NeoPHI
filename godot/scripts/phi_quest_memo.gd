class_name PhiQuestMemo
extends RefCounted
## クエストメモのコア (データ・保存・候補検出)。
##
## サーバはクエスト状態を送ってこない (古い DM 前提) ので、
## 「受注中 / 完了」を断定しない。プレイヤー所有の手帳として、
## 手動で取り込んだ行と手書きを active メモにし、依頼らしい
## 受信行は candidate (候補) として集めて、採用 / 却下は
## プレイヤーの操作に任せる。サーバへは何も送らない。
##
## 保存単位はキャラ × 世界。ファイルはキャラキーごとに1つ
## (既定 user://QuestMemo/<キャラキー>.json) で、中に世界
## ごとの束を持つ。キャラキーはキャラフォルダ名
## (01_Test.chara の 01_Test) を優先し、特定できなければ
## キャラ名にする (同名キャラを混ぜないため。ログファイル名
## と同じ考え方)。世界キーはオートマッピングと同じ
## 「host:port|土地名」。
##
## このファイルは PHIA 側にも同じ内容で置く前提なので、
## 他のスクリプト (PhiTags / PhiLogFilter / PhiLogFile 等) に
## 依存しない自己完結の実装にする。窓と配線だけ各
## クライアントの流儀に合わせる。保存先を変えたい側は
## _init(dir) で渡す (PHIA はアプリ隣の QuestMemo 等)。

const STATUS_ACTIVE := "active"
const STATUS_CANDIDATE := "candidate"
const STATUS_DONE := "done"

## メモの出所。manual = ログ右クリックで取り込んだ行、
## hand = 窓で手書き、auto = 候補から採用、
## candidate = 候補のまま (未採用)。
const SOURCE_MANUAL := "manual"
const SOURCE_HAND := "hand"
const SOURCE_AUTO := "auto"
const SOURCE_CANDIDATE := "candidate"
const SOURCE_SELF := "self"

## 候補の検出種別。
const DETECT_RED := "red"
const DETECT_ITEM := "item"
const DETECT_REQUEST := "request"
const DETECT_DICTIONARY := "dictionary"
const DETECT_LEARNED := "learned"

const DEFAULT_DIR := "user://QuestMemo"

## 上限。候補は世界ごとに古いものから落とし、active / done
## は落とさない (手で消すまで残る)。総件数と本文長にも
## 緩い上限を置いてファイル肥大を防ぐ。
const MAX_CANDIDATES_PER_WORLD := 50
const MAX_ENTRIES_PER_WORLD := 1000
const MAX_REJECTED := 500
const MAX_BODY_CHARS := 4000
const MAX_TITLE_CHARS := 120
const AUTO_TITLE_CHARS := 48
const MAX_DICTIONARY_PHRASES := 200
const MAX_DICTIONARY_PHRASE_CHARS := 60
const MAX_LEARN_FEATURES := 500
const LEARN_SUPPRESS_SCORE := -6
const LEARN_DETECT_SCORE := 6
## 学習の特徴に使う言い回し。採用 / 却下で話し手・種別と
## 合わせて重みを増減し、似た行の候補化を強めたり弱めたりする。
const LEARN_PHRASES: Array[String] = [
	"頼みたい", "頼みがある", "お願い", "持ってきて", "持って来て",
	"届けてほしい", "探してほしい", "見つけてほしい",
	"倒してほしい", "退治して", "話を聞いて", "聞いてほしい",
	"助けてほしい", "集めてほしい", "調べてほしい",
	"直してほしい", "守ってほしい", "取り返して", "取り戻して",
	"てほしい", "依頼", "クエスト", "合言葉", "が現れました",
	"please help", "bring me", "find me", "quest",
]

## 依頼らしい言い回しの既定辞書 (正規表現)。QuestMemoRegexp.ini
## のパターンはこの既定辞書へ加算される
## (set_request_patterns_text)。NPC の台詞も
## 地の文も log チャンネルで区別できないため、辞書はあくまで
## 補助で、結果は必ず候補止まりにする。
const DEFAULT_REQUEST_PATTERNS: Array[String] = [
	"頼みたい|頼みがある|頼まれて|お願い",
	"持ってきて|持って来て|届けてほしい|届けてください|届けてくれ",
	"探してほしい|探してください|探してくれ|見つけてほしい|見つけてください",
	"倒してほしい|倒してください|倒してくれ|退治してほしい|退治してください",
	"話を聞いて|聞いてほしい|聞いてください",
	"助けてほしい|助けてください|助けてくれ",
	"集めてほしい|集めてください|集めてくれ",
	"調べてほしい|調べてください|直してほしい|直してください",
	"守ってほしい|護ってほしい|取り返して|取り戻して",
	"依頼|クエスト",
	"(?i)please (help|bring|find|defeat|kill|save)|i need you to|quest",
]

## アイテム出現行。サーバの実文面は
## 「DM > ○○ が現れました. 」/「DM > ○○ appeared. 」
## (dm_msg_jp.h / dm_msg_en.h の DMM_APPEAR_SOMETHING)。
const ITEM_PATTERN := "が現れました|が現れた| appeared\\."
## 赤文字タグ。/*color=red*/ のほか /*cl=red*/ /*c=#ff0000*/
## /*size=large color=red*/ のような複合指定と、素の /*red*/
## も受ける。-hp / -mp (戦闘の色) は赤文字扱いにしない。
const RED_PATTERN := "/\\*[^*]*\\b(color|cl|c)\\s*=\\s*(red|darkred|maroon|crimson|firebrick|#f00|#ff0000)\\b[^*]*\\*/|/\\*\\s*red\\s*\\*/"
## 赤文字でも候補にしない戦闘・システム系の文面。武器を
## 落とした / 壊れた / カウンター等はサーバが赤で出す
## (dm_msg_jp.h) ので、ここで落とす。依頼辞書に合う行は
## この除外より優先する (「壊れた○○を直してほしい」等)。
const RED_NOISE_PATTERN := "カウンター|落とした|壊れた|殺された|ダメージ|倒した|倒れた|経験値|レベルが上が|選択して下さい|番号を選択|メモリエラー|\\[Wpn\\]"

var _dir := DEFAULT_DIR
var _chara_key := ""
## メモ一覧。1件は {id, title, body, status, pinned, world,
## area, hostport, world_key, created, updated, source,
## detect_kind, note, count, hash}。
var _entries: Array = []
## 却下した候補の記憶 [{hash, world_key, at}]。同じ文面を
## 同じ世界で再候補にしない (NPC の繰り返し台詞対策)。
var _rejected: Array = []
var _seq := 0
## テスト用: 日時の上書き ("" なら現在時刻)。
var stamp_override := ""
var _request_res: Array = []
var _item_re: RegEx = null
var _red_re: RegEx = null
var _noise_re: RegEx = null
## QuestMemoRegexp.ini で辞書へ加算しているか。
var custom_patterns := false
## 加算辞書でコンパイルできなかった行数。
var bad_pattern_count := 0
## 窓から追加したユーザー辞書 (語句の部分一致)。ini 辞書とは
## 別にキャラごとに保存し、ini 加算時も追加として効く。
var _dictionary: Array = []
## 採用 / 却下の学習 {weights: {特徴: 重み}, adopted, rejected}。
var _learning: Dictionary = {"weights": {}, "adopted": 0, "rejected": 0}


func _init(dir: String = DEFAULT_DIR) -> void:
	_dir = dir
	_item_re = _compile(ITEM_PATTERN)
	_red_re = _compile(RED_PATTERN)
	_noise_re = _compile(RED_NOISE_PATTERN)
	_set_request_patterns(DEFAULT_REQUEST_PATTERNS)


static func _compile(pattern: String) -> RegEx:
	var re := RegEx.new()
	if re.compile(pattern) != OK:
		return null
	return re


func _set_request_patterns(patterns: Array) -> void:
	_request_res.clear()
	bad_pattern_count = 0
	for pattern in patterns:
		var re := _compile(str(pattern))
		if re != null:
			_request_res.append(re)
		else:
			bad_pattern_count += 1


func set_request_patterns_text(text: String) -> int:
	## QuestMemoRegexp.ini の中身を依頼辞書へ加算する。
	## 既定辞書は常に有効で、ini のパターンはその上に足す
	## (丸ごと置換はしない。既定と重複する行は二重に足さない)。
	## 形式は FlashRegexp.ini と同じ (1行目は説明文、2行目
	## 以降が /パターン/ を1行に1つ)。# で始まる行は説明
	## として読み飛ばす。パターンが1つも無ければ (ファイル
	## 無し・空) 既定辞書だけになる。既定分を含めた有効な
	## パターン総数を返す。
	var patterns: Array = []
	var lines := text.split("\n")
	for i in range(1, lines.size()):
		var line := lines[i].strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		if line.begins_with("/"):
			line = line.substr(1)
			if line.ends_with("/"):
				line = line.substr(0, line.length() - 1)
		if not line.is_empty():
			patterns.append(line)
	custom_patterns = not patterns.is_empty()
	var merged: Array = []
	for pattern in DEFAULT_REQUEST_PATTERNS:
		merged.append(pattern)
	for pattern in patterns:
		if pattern not in merged:
			merged.append(pattern)
	_set_request_patterns(merged)
	return _request_res.size()


func request_pattern_count() -> int:
	return _request_res.size()


# -- キーと正規化 -----------------------------------------------------------

static func sanitize_key(name: String) -> String:
	## ファイル名に使える形にする (PhiLogFile.sanitize_name と
	## 同じ規則を、自己完結のためここにも持つ)。
	var out := ""
	for i in name.length():
		var ch := name[i]
		if ch == "/" or ch == "\\" or ch == ":" or ch == "*" \
				or ch == "?" or ch == "\"" or ch == "<" \
				or ch == ">" or ch == "|" or ch.unicode_at(0) < 32:
			out += "_"
		else:
			out += ch
	out = out.strip_edges()
	if out.is_empty() or out == "." or out == "..":
		return ""
	return out


static func chara_key_for(chara_folder: String, player_name: String,
		restored_name: String = "") -> String:
	## 保存単位のキャラキー。キャラフォルダ名 (.chara を除く)
	## を優先し、無ければキャラ名、それも無ければ復元名。
	## どれも無ければ "" (未特定。保存しない)。
	var folder := chara_folder.strip_edges() \
			.trim_suffix("/").trim_suffix("\\")
	if not folder.is_empty():
		var base := folder.get_file()
		if base.to_lower().ends_with(".chara"):
			base = base.left(base.length() - ".chara".length())
		var key := sanitize_key(base)
		if not key.is_empty():
			return key
	var by_name := sanitize_key(player_name)
	if not by_name.is_empty():
		return by_name
	return sanitize_key(restored_name)


static func world_key(hostport: String, world: String) -> String:
	return hostport + "|" + world


static func normalize_text(text: String) -> String:
	## 重複・却下の照合用に文面をならす (空白の揺れを吸収)。
	var out := ""
	var last_space := true
	for i in text.length():
		var ch := text[i]
		if ch == " " or ch == "\t" or ch == "\n" or ch == "\r" \
				or ch == "　":
			if not last_space:
				out += " "
				last_space = true
		else:
			out += ch
			last_space = false
	return out.strip_edges()


static func hash_for(p_world_key: String, body: String) -> String:
	return (p_world_key + "\n" + normalize_text(body)).sha256_text()


static func make_title(body: String) -> String:
	## 見出しの既定値。本文の最初の空でない行から作る。
	for line in body.split("\n"):
		var t := line.strip_edges()
		if t.is_empty():
			continue
		if t.begins_with("DM > "):
			t = t.substr(5).strip_edges()
		if t.length() > AUTO_TITLE_CHARS:
			t = t.left(AUTO_TITLE_CHARS) + "…"
		return t
	return "(無題)"


func _stamp() -> String:
	if not stamp_override.is_empty():
		return stamp_override
	return Time.get_datetime_string_from_system(false, true)


func _next_id() -> String:
	_seq += 1
	return "%d-%d" % [int(Time.get_unix_time_from_system()), _seq]


# -- 保存と読み込み ---------------------------------------------------------

func chara_key() -> String:
	return _chara_key


func is_bound() -> bool:
	return not _chara_key.is_empty()


func file_path() -> String:
	if _chara_key.is_empty():
		return ""
	return _dir.path_join(_chara_key + ".json")


func bind(p_chara_key: String) -> bool:
	## 保存先のキャラを決めてファイルを読み込む。同じキー
	## なら何もしない。未特定 (キー空) の間に作ったメモは、
	## 結び付けた先へ持ち込む (ログイン前に手書きした分を
	## 失わないため)。
	if p_chara_key == _chara_key:
		return is_bound()
	var carry: Array = []
	var carry_rejected: Array = []
	var carry_dictionary: Array = []
	var carry_learning: Dictionary = {}
	if _chara_key.is_empty():
		carry = _entries.duplicate(true)
		carry_rejected = _rejected.duplicate(true)
		carry_dictionary = _dictionary.duplicate()
		carry_learning = _learning.duplicate(true)
	_chara_key = p_chara_key
	_entries = []
	_rejected = []
	_dictionary = []
	_learning = {"weights": {}, "adopted": 0, "rejected": 0}
	if _chara_key.is_empty():
		_entries = carry
		_rejected = carry_rejected
		_dictionary = carry_dictionary
		_learning = carry_learning
		return false
	_load_file()
	var changed := false
	for e in carry:
		if _find_index(str(e.get("id", ""))) < 0:
			_entries.append(e)
			changed = true
	for r in carry_rejected:
		if not _is_rejected(str(r.get("hash", "")),
				str(r.get("world_key", ""))):
			_rejected.append(r)
			changed = true
	for phrase in carry_dictionary:
		if str(phrase) not in _dictionary:
			_dictionary.append(str(phrase))
			changed = true
	if not carry_learning.is_empty():
		_merge_learning(carry_learning)
		changed = true
	if changed:
		save()
	return true


func _load_file() -> void:
	var path := file_path()
	if path.is_empty() or not FileAccess.file_exists(path):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return
	_seq = int(parsed.get("seq", 0))
	var entries = parsed.get("entries", [])
	if entries is Array:
		for e in entries:
			if e is Dictionary:
				_entries.append(_clean_entry(e))
	var rejected = parsed.get("rejected", [])
	if rejected is Array:
		for r in rejected:
			if r is Dictionary and not str(r.get("hash", "")).is_empty():
				_rejected.append({
					"hash": str(r.get("hash", "")),
					"world_key": str(r.get("world_key", "")),
					"at": str(r.get("at", "")),
				})
	var dictionary = parsed.get("dictionary", [])
	if dictionary is Array:
		for phrase in dictionary:
			var clean := str(phrase).strip_edges() \
					.left(MAX_DICTIONARY_PHRASE_CHARS)
			if clean.length() >= 2 and clean not in _dictionary \
					and _dictionary.size() < MAX_DICTIONARY_PHRASES:
				_dictionary.append(clean)
	if parsed.get("learning") is Dictionary:
		_learning = _clean_learning(parsed["learning"])


func save() -> bool:
	## 未特定キャラ (キー空) の間は保存しない (メモリ上だけ)。
	if _chara_key.is_empty():
		return false
	var err := DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path(_dir))
	if err != OK:
		return false
	var f := FileAccess.open(file_path(), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({
		"version": 1,
		"chara_key": _chara_key,
		"seq": _seq,
		"entries": _entries,
		"rejected": _rejected,
		"dictionary": _dictionary,
		"learning": _learning,
	}, "\t"))
	f.close()
	return true


func _clean_entry(e: Dictionary) -> Dictionary:
	## 読み込み・取り込み時の項目の正規化 (欠け・型違いを吸収)。
	var body := str(e.get("body", "")).left(MAX_BODY_CHARS)
	var status := str(e.get("status", STATUS_ACTIVE))
	if status not in [STATUS_ACTIVE, STATUS_CANDIDATE, STATUS_DONE]:
		status = STATUS_ACTIVE
	var hostport := str(e.get("hostport", ""))
	var world := str(e.get("world", ""))
	var wk := str(e.get("world_key", ""))
	if wk.is_empty():
		wk = world_key(hostport, world)
	var title := str(e.get("title", "")).strip_edges() \
			.left(MAX_TITLE_CHARS)
	if title.is_empty():
		title = make_title(body)
	return {
		"id": str(e.get("id", "")),
		"title": title,
		"body": body,
		"status": status,
		"pinned": bool(e.get("pinned", false))
				and status == STATUS_ACTIVE,
		"world": world,
		"area": str(e.get("area", "")),
		"hostport": hostport,
		"world_key": wk,
		"created": str(e.get("created", "")),
		"updated": str(e.get("updated", "")),
		"source": str(e.get("source", SOURCE_MANUAL)),
		"detect_kind": str(e.get("detect_kind", "")),
		"note": str(e.get("note", "")).left(MAX_BODY_CHARS),
		"count": maxi(1, int(e.get("count", 1))),
		"hash": str(e.get("hash", "")) if not str(
				e.get("hash", "")).is_empty() else hash_for(wk, body),
		"features": _clean_features(e.get("features", [])),
	}


# -- 一覧と検索 -------------------------------------------------------------

func count() -> int:
	return _entries.size()


func _find_index(id: String) -> int:
	if id.is_empty():
		return -1
	for i in range(_entries.size()):
		if str(_entries[i].get("id", "")) == id:
			return i
	return -1


func get_entry(id: String) -> Dictionary:
	var i := _find_index(id)
	if i < 0:
		return {}
	return (_entries[i] as Dictionary).duplicate(true)


static func entry_matches_world(e: Dictionary, hostport: String,
		world: String) -> bool:
	## メモが「今の世界」のものか。接続先が未記録のメモ
	## (未接続で手書きした分) はどの世界でも見える。世界名が
	## まだ分からない間 (ログイン直後) は接続先だけで見る。
	## 世界名未記録のメモ (世界名が届く前に取り込んだ分) は
	## 同じ接続先なら今の世界のものとして扱う。
	var e_host := str(e.get("hostport", ""))
	if e_host.is_empty():
		return true
	if hostport.is_empty():
		return world.is_empty() or str(e.get("world", "")) == world \
				or str(e.get("world", "")).is_empty()
	if e_host != hostport:
		return false
	if world.is_empty():
		return true
	var e_world := str(e.get("world", ""))
	return e_world == world or e_world.is_empty()


func entries_sorted(hostport: String, world: String,
		include_other_worlds: bool = false) -> Array:
	## 窓の一覧用。active → candidate → done の順で、
	## active の中ではピン留め (今の目的) が先、後は更新の
	## 新しい順。include_other_worlds が false なら今の
	## 世界の分だけ。
	var out: Array = []
	for e in _entries:
		if include_other_worlds \
				or entry_matches_world(e, hostport, world):
			out.append((e as Dictionary).duplicate(true))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := _status_order(str(a.get("status", "")))
		var sb := _status_order(str(b.get("status", "")))
		if sa != sb:
			return sa < sb
		var pa := bool(a.get("pinned", false))
		var pb := bool(b.get("pinned", false))
		if pa != pb:
			return pa
		if str(a.get("updated", "")) != str(b.get("updated", "")):
			return str(a.get("updated", "")) > str(b.get("updated", ""))
		return str(a.get("created", "")) > str(b.get("created", "")))
	return out


static func _status_order(status: String) -> int:
	match status:
		STATUS_ACTIVE:
			return 0
		STATUS_CANDIDATE:
			return 1
		STATUS_DONE:
			return 2
	return 3


func candidate_count(hostport: String, world: String) -> int:
	var n := 0
	for e in _entries:
		if str(e.get("status", "")) == STATUS_CANDIDATE \
				and entry_matches_world(e, hostport, world):
			n += 1
	return n


func pinned_entry(hostport: String, world: String) -> Dictionary:
	## 「今の目的」。今の世界のピン留め active を返す。
	## 世界名が未確定の間は同じ接続先のピン留めで代用する。
	var best: Dictionary = {}
	var best_exact := false
	for e in _entries:
		if str(e.get("status", "")) != STATUS_ACTIVE \
				or not bool(e.get("pinned", false)):
			continue
		if not entry_matches_world(e, hostport, world):
			continue
		var exact := not world.is_empty() \
				and str(e.get("world", "")) == world
		if best.is_empty() or (exact and not best_exact) \
				or (exact == best_exact and str(
						e.get("updated", "")) > str(
						best.get("updated", ""))):
			best = e
			best_exact = exact
	return best.duplicate(true) if not best.is_empty() else {}


# -- 追加と編集 -------------------------------------------------------------

func _context_fields(ctx: Dictionary) -> Dictionary:
	var hostport := str(ctx.get("hostport", ""))
	var world := str(ctx.get("world", ""))
	return {
		"world": world,
		"area": str(ctx.get("area", "")),
		"hostport": hostport,
		"world_key": world_key(hostport, world),
	}


func _world_entry_count(p_world_key: String) -> int:
	var n := 0
	for e in _entries:
		if str(e.get("world_key", "")) == p_world_key:
			n += 1
	return n


func _make_entry(body: String, ctx: Dictionary, status: String,
		source: String, detect_kind: String,
		title: String = "") -> Dictionary:
	var fields := _context_fields(ctx)
	var now := _stamp()
	var clean_body := body.strip_edges().left(MAX_BODY_CHARS)
	var clean_title := title.strip_edges().left(MAX_TITLE_CHARS)
	if clean_title.is_empty():
		clean_title = make_title(clean_body)
	return {
		"id": _next_id(),
		"title": clean_title,
		"body": clean_body,
		"status": status,
		"pinned": false,
		"world": fields["world"],
		"area": fields["area"],
		"hostport": fields["hostport"],
		"world_key": fields["world_key"],
		"created": now,
		"updated": now,
		"source": source,
		"detect_kind": detect_kind,
		"note": "",
		"count": 1,
		"hash": hash_for(str(fields["world_key"]), clean_body),
		"features": [],
	}


func add_manual(body: String, ctx: Dictionary,
		source: String = SOURCE_MANUAL,
		title: String = "") -> Dictionary:
	## 手動ピン留め / 手書きで active メモを作る。空本文や
	## 上限超過では {} を返す (呼び出し側で知らせる)。
	if body.strip_edges().is_empty() and title.strip_edges().is_empty():
		return {}
	var entry := _make_entry(body, ctx, STATUS_ACTIVE, source, "",
			title)
	if _world_entry_count(str(entry["world_key"])) \
			>= MAX_ENTRIES_PER_WORLD:
		return {}
	entry["features"] = extract_features(str(entry["body"]), "")
	_entries.append(entry)
	# ログから取り込んだ行・自分の発言の登録は「これは大事」
	# という弱い正の学習にする (手書きは学習しない)。
	if source in [SOURCE_MANUAL, SOURCE_SELF]:
		_learn(entry, 1)
	save()
	return entry.duplicate(true)


func add_self_speech(text: String, ctx: Dictionary,
		title: String = "") -> Dictionary:
	## 自分で発言文面を追加して登録する。サーバへ発言する
	## ものではなく、言ったこと / 言いたいことをメモに残す。
	return add_manual(text, ctx, SOURCE_SELF, title)


func update_entry(id: String, title: String, body: String,
		note: String) -> bool:
	var i := _find_index(id)
	if i < 0:
		return false
	var e: Dictionary = _entries[i]
	var clean_title := title.strip_edges().left(MAX_TITLE_CHARS)
	e["title"] = clean_title if not clean_title.is_empty() \
			else make_title(body)
	e["body"] = body.strip_edges().left(MAX_BODY_CHARS)
	e["note"] = note.left(MAX_BODY_CHARS)
	e["hash"] = hash_for(str(e.get("world_key", "")),
			str(e["body"]))
	e["updated"] = _stamp()
	save()
	return true


func set_status(id: String, status: String) -> bool:
	## 完了 / 再開。完了にしたらピン留めは外す (目的表示に
	## 済んだものが残らないように)。
	if status not in [STATUS_ACTIVE, STATUS_DONE]:
		return false
	var i := _find_index(id)
	if i < 0:
		return false
	var e: Dictionary = _entries[i]
	if str(e.get("status", "")) == STATUS_CANDIDATE:
		return false
	e["status"] = status
	if status == STATUS_DONE:
		e["pinned"] = false
	e["updated"] = _stamp()
	save()
	return true


func adopt(id: String) -> bool:
	## 候補を採用して active メモにする。
	var i := _find_index(id)
	if i < 0:
		return false
	var e: Dictionary = _entries[i]
	if str(e.get("status", "")) != STATUS_CANDIDATE:
		return false
	e["status"] = STATUS_ACTIVE
	e["source"] = SOURCE_AUTO
	e["updated"] = _stamp()
	_learning["adopted"] = int(_learning.get("adopted", 0)) + 1
	_learn(e, 2)
	save()
	return true


func reject(id: String) -> bool:
	## 候補を却下する。文面を覚えて同じ世界で再候補にしない。
	var i := _find_index(id)
	if i < 0:
		return false
	var e: Dictionary = _entries[i]
	if str(e.get("status", "")) != STATUS_CANDIDATE:
		return false
	_remember_rejected(str(e.get("hash", "")),
			str(e.get("world_key", "")))
	_learning["rejected"] = int(_learning.get("rejected", 0)) + 1
	_learn(e, -2)
	_entries.remove_at(i)
	save()
	return true


func remove(id: String) -> bool:
	var i := _find_index(id)
	if i < 0:
		return false
	_entries.remove_at(i)
	save()
	return true


func duplicate(id: String) -> Dictionary:
	## 複製。完了メモの複製は active になる (周回で同じ依頼を
	## また受ける形)。ピン留めは引き継がない。
	var i := _find_index(id)
	if i < 0:
		return {}
	var src: Dictionary = _entries[i]
	if _world_entry_count(str(src.get("world_key", ""))) \
			>= MAX_ENTRIES_PER_WORLD:
		return {}
	var copy := src.duplicate(true)
	copy["id"] = _next_id()
	copy["pinned"] = false
	copy["count"] = 1
	if str(copy.get("status", "")) == STATUS_DONE:
		copy["status"] = STATUS_ACTIVE
	var now := _stamp()
	copy["created"] = now
	copy["updated"] = now
	_entries.append(copy)
	save()
	return copy.duplicate(true)


func set_pinned(id: String, on: bool) -> bool:
	## 「今の目的」のピン留め。同じ世界では最大1件。
	var i := _find_index(id)
	if i < 0:
		return false
	var e: Dictionary = _entries[i]
	if str(e.get("status", "")) != STATUS_ACTIVE:
		return false
	if on:
		for other in _entries:
			if str(other.get("world_key", "")) \
					== str(e.get("world_key", "")):
				other["pinned"] = false
	e["pinned"] = on
	e["updated"] = _stamp()
	save()
	return true


# -- 候補の自動検出 ---------------------------------------------------------

# -- ユーザー辞書と学習 -----------------------------------------------------

static func _clean_features(value: Variant) -> Array:
	var out: Array = []
	if value is Array:
		for f in value:
			var s := str(f).left(120)
			if not s.is_empty() and s not in out:
				out.append(s)
	return out


static func _clean_learning(value: Dictionary) -> Dictionary:
	var weights: Dictionary = {}
	var raw_weights = value.get("weights", {})
	if raw_weights is Dictionary:
		for key in raw_weights.keys():
			var w := clampi(int(raw_weights[key]), -10, 10)
			if w != 0 and weights.size() < MAX_LEARN_FEATURES:
				weights[str(key).left(120)] = w
	return {"weights": weights,
			"adopted": maxi(0, int(value.get("adopted", 0))),
			"rejected": maxi(0, int(value.get("rejected", 0)))}


func _merge_learning(other: Dictionary) -> void:
	var clean := _clean_learning(other)
	var weights: Dictionary = _learning.get("weights", {})
	for key in (clean["weights"] as Dictionary).keys():
		weights[key] = clampi(int(weights.get(key, 0))
				+ int(clean["weights"][key]), -10, 10)
		if int(weights[key]) == 0:
			weights.erase(key)
	_learning["weights"] = weights
	_learning["adopted"] = int(_learning.get("adopted", 0)) \
			+ int(clean["adopted"])
	_learning["rejected"] = int(_learning.get("rejected", 0)) \
			+ int(clean["rejected"])
	_trim_learning()


func _trim_learning() -> void:
	var weights: Dictionary = _learning.get("weights", {})
	while weights.size() > MAX_LEARN_FEATURES:
		var weakest := ""
		var weakest_abs := 999
		for key in weights.keys():
			if absi(int(weights[key])) < weakest_abs:
				weakest_abs = absi(int(weights[key]))
				weakest = str(key)
		weights.erase(weakest)
	_learning["weights"] = weights


func dictionary_phrases() -> Array:
	return _dictionary.duplicate()


func add_dictionary_phrase(phrase: String) -> bool:
	## 語句をユーザー辞書へ追加する (部分一致)。2文字未満・
	## 重複・上限超過は false。正規表現は QuestMemoRegexp.ini 側。
	var clean := phrase.strip_edges().left(MAX_DICTIONARY_PHRASE_CHARS)
	if clean.length() < 2 or clean in _dictionary \
			or _dictionary.size() >= MAX_DICTIONARY_PHRASES:
		return false
	_dictionary.append(clean)
	save()
	return true


func remove_dictionary_phrase(phrase: String) -> bool:
	var clean := phrase.strip_edges()
	if clean not in _dictionary:
		return false
	_dictionary.erase(clean)
	save()
	return true


func learning_summary() -> Dictionary:
	return {"adopted": int(_learning.get("adopted", 0)),
			"rejected": int(_learning.get("rejected", 0)),
			"features": (_learning.get("weights", {}) as Dictionary).size(),
			"dictionary": _dictionary.size()}


func reset_learning() -> bool:
	## 学習の重みと件数だけ消す。却下した文面そのものの記憶
	## (同じ文面を再候補にしない) とユーザー辞書は残す。
	_learning = {"weights": {}, "adopted": 0, "rejected": 0}
	save()
	return true


static func speaker_of(text: String) -> String:
	## 「村長「…」」「名前 > …」の話し手。DM と長すぎる前置きは除く。
	var t := text.strip_edges()
	if t.begins_with("["):
		var close := t.find("]")
		if close > 0 and close < 12:
			t = t.substr(close + 1).strip_edges()
	var quote := t.find("「")
	if quote > 0 and quote <= 24:
		var name := t.left(quote).strip_edges()
		return name if name != "DM" else ""
	var gt := t.find(" > ")
	if gt > 0 and gt <= 24:
		var name2 := t.left(gt).strip_edges()
		return name2 if name2 != "DM" else ""
	return ""


func extract_features(text: String, kind: String) -> Array:
	var out: Array = []
	var speaker := speaker_of(text)
	if not speaker.is_empty():
		out.append("speaker:" + speaker)
	if not kind.is_empty():
		out.append("kind:" + kind)
	var lower := text.to_lower()
	# 「探してほしい」と「てほしい」のような包含関係は長い方
	# だけ数える (1回の採用/却下で重みが二重に効かないため)。
	var matched: Array = []
	var phrases: Array = LEARN_PHRASES.duplicate()
	phrases.sort_custom(func(a: Variant, b: Variant) -> bool:
		return str(a).length() > str(b).length())
	for phrase in phrases:
		if not lower.contains(str(phrase).to_lower()):
			continue
		var contained := false
		for m in matched:
			if str(m).contains(str(phrase)):
				contained = true
				break
		if not contained:
			matched.append(str(phrase))
	for phrase in matched:
		out.append("phrase:" + str(phrase))
		if not speaker.is_empty():
			out.append("speaker_phrase:" + speaker
					+ "|" + str(phrase))
	for phrase in _dictionary:
		if lower.contains(str(phrase).to_lower()):
			out.append("dictionary:" + str(phrase))
	return out


func learning_score_for(text: String, kind: String = "") -> int:
	var weights: Dictionary = _learning.get("weights", {})
	var score := 0
	for f in extract_features(text, kind):
		score += int(weights.get(str(f), 0))
	return score


func _learn(entry: Dictionary, delta: int) -> void:
	var features := _clean_features(entry.get("features", []))
	if features.is_empty():
		features = extract_features(str(entry.get("body", "")),
				str(entry.get("detect_kind", "")))
		entry["features"] = features
	var weights: Dictionary = _learning.get("weights", {})
	for f in features:
		# 話し手+言い回しの組み合わせを一番強く、言い回しだけを
		# 半分、話し手・種別だけでは学習しない (1回の採用/却下で
		# 似た行全部が変わらないよう、2回で効く重みにしている)。
		var amount := 0
		if str(f).begins_with("speaker_phrase:"):
			amount = delta
		elif str(f).begins_with("phrase:") \
				or str(f).begins_with("dictionary:"):
			amount = delta / 2
		if amount == 0:
			continue
		var w := clampi(int(weights.get(str(f), 0)) + amount, -10, 10)
		if w == 0:
			weights.erase(str(f))
		else:
			weights[str(f)] = w
	_learning["weights"] = weights
	_trim_learning()


func classify(plain: String, raw: String, kinds: Dictionary) -> String:
	## 受信行 (plain = タグ無し、raw = タグ付き原文) が候補に
	## なる種別を返す。ならなければ ""。優先順は
	## アイテム出現 → 依頼辞書 → 赤文字。種別が off のものは
	## 飛ばして次の種別を見る (出現行が赤文字でも拾える)。
	var text := plain.strip_edges()
	if text.length() < 3:
		return ""
	if bool(kinds.get(DETECT_ITEM, true)) and _item_re != null \
			and _item_re.search(text) != null:
		return DETECT_ITEM
	if bool(kinds.get(DETECT_REQUEST, true)):
		var lower := text.to_lower()
		for phrase in _dictionary:
			if lower.contains(str(phrase).to_lower()):
				return DETECT_DICTIONARY
		for re in _request_res:
			if (re as RegEx).search(text) != null:
				return DETECT_REQUEST
	if bool(kinds.get(DETECT_RED, true)) and _red_re != null \
			and _red_re.search(raw) != null \
			and (_noise_re == null
					or _noise_re.search(text) == null):
		return DETECT_RED
	return ""


func _is_rejected(hash_value: String, p_world_key: String) -> bool:
	for r in _rejected:
		if str(r.get("hash", "")) == hash_value \
				and str(r.get("world_key", "")) == p_world_key:
			return true
	return false


func _remember_rejected(hash_value: String,
		p_world_key: String) -> void:
	if hash_value.is_empty() or _is_rejected(hash_value, p_world_key):
		return
	_rejected.append({
		"hash": hash_value,
		"world_key": p_world_key,
		"at": _stamp(),
	})
	while _rejected.size() > MAX_REJECTED:
		_rejected.remove_at(0)


func _trim_candidates(p_world_key: String) -> void:
	## 候補の上限を超えたら、その世界の古い候補から落とす。
	var cand: Array = []
	for i in range(_entries.size()):
		var e: Dictionary = _entries[i]
		if str(e.get("status", "")) == STATUS_CANDIDATE \
				and str(e.get("world_key", "")) == p_world_key:
			cand.append(i)
	if cand.size() <= MAX_CANDIDATES_PER_WORLD:
		return
	cand.sort_custom(func(a: int, b: int) -> bool:
		return str(_entries[a].get("updated", "")) \
				< str(_entries[b].get("updated", "")))
	var drop: Array = cand.slice(0,
			cand.size() - MAX_CANDIDATES_PER_WORLD)
	drop.sort()
	drop.reverse()
	for i in drop:
		_entries.remove_at(int(i))


func feed_line(channel: String, plain: String, raw: String,
		ctx: Dictionary, opts: Dictionary = {}) -> Dictionary:
	## 受信1件 (複数行あり) を候補検出へ流す。
	## 戻り値は {result, entry}。result は
	##   "new"      新しい候補を作った (entry あり。ポップアップ対象)
	##   "merged"   同じ文面の候補に統合した (回数だけ増える)
	##   "known"    既に active メモにある文面
	##   "rejected" 却下済みの文面
	##   "none"     候補ではない / 検出が止まっている
	## 自分の発言・priv・system 等は log チャンネル以外として
	## ここで落とす。ログイン直後バースト等の停止は呼び出し
	## 側が opts["suppress"] で伝える。
	var none := {"result": "none", "entry": {}}
	if channel != "log":
		return none
	if not bool(opts.get("enabled", true)) \
			or bool(opts.get("suppress", false)):
		return none
	var text := plain.strip_edges()
	if text.is_empty():
		return none
	var own_name := str(opts.get("own_name", ""))
	var from_name := str(opts.get("from_name", ""))
	if not own_name.is_empty() and from_name == own_name:
		return none
	if not own_name.is_empty() and text.begins_with(own_name):
		var rest := text.substr(own_name.length())
		if rest.begins_with("「") or rest.begins_with(":") \
				or rest.begins_with("：") or rest.begins_with(" >") \
				or rest.begins_with("は") or rest.begins_with("が"):
			return none
	var kinds := {
		DETECT_RED: bool(opts.get(DETECT_RED, true)),
		DETECT_ITEM: bool(opts.get(DETECT_ITEM, true)),
		DETECT_REQUEST: bool(opts.get(DETECT_REQUEST, true)),
	}
	var kind := classify(text, raw, kinds)
	var score := learning_score_for(text, kind)
	if not kind.is_empty() and score <= LEARN_SUPPRESS_SCORE:
		return {"result": "learned_reject", "entry": {}}
	if kind.is_empty():
		if bool(kinds.get(DETECT_REQUEST, true)) \
				and score >= LEARN_DETECT_SCORE:
			kind = DETECT_LEARNED
		else:
			return none
	var fields := _context_fields(ctx)
	var wk := str(fields["world_key"])
	var hash_value := hash_for(wk, text)
	if _is_rejected(hash_value, wk):
		return {"result": "rejected", "entry": {}}
	for e in _entries:
		if str(e.get("hash", "")) != hash_value \
				or str(e.get("world_key", "")) != wk:
			continue
		var status := str(e.get("status", ""))
		if status == STATUS_CANDIDATE:
			e["count"] = int(e.get("count", 1)) + 1
			e["updated"] = _stamp()
			save()
			return {"result": "merged",
					"entry": (e as Dictionary).duplicate(true)}
		if status == STATUS_ACTIVE:
			return {"result": "known",
					"entry": (e as Dictionary).duplicate(true)}
		# done と同じ文面は、次の周回でまた受けた依頼かも
		# しれないので候補として出し直す。
	if _world_entry_count(wk) >= MAX_ENTRIES_PER_WORLD:
		return none
	var entry := _make_entry(text, ctx, STATUS_CANDIDATE,
			SOURCE_CANDIDATE, kind)
	entry["features"] = extract_features(text, kind)
	_entries.append(entry)
	_trim_candidates(wk)
	save()
	return {"result": "new", "entry": entry.duplicate(true)}


# -- 書き出し / 読み込み ----------------------------------------------------

func export_text() -> String:
	## JSON 書き出しの本文。ログ原文を含むので、渡す相手には
	## その旨が分かる形にする (kind と注意書きを入れる)。
	return JSON.stringify({
		"version": 1,
		"kind": "quest-memo",
		"note": "NeoPHI クエストメモの書き出しです。ログ原文を含みます。",
		"exported_at": _stamp(),
		"chara_key": _chara_key,
		"entries": _entries,
		"rejected": _rejected,
		"dictionary": _dictionary,
		"learning": _learning,
	}, "\t")


func export_to_file(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "written": 0,
				"error": "ファイルを開けませんでした: " + path}
	f.store_string(export_text())
	f.close()
	return {"ok": true, "written": _entries.size(), "error": ""}


func import_from_file(path: String) -> Dictionary:
	## JSON 書き出しを取り込んでマージする。同じ id・同じ
	## 文面 (hash + 世界 + 状態) は重複として飛ばす。
	if not FileAccess.file_exists(path):
		return {"ok": false, "added": 0, "skipped": 0,
				"error": "ファイルがありません: " + path}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return {"ok": false, "added": 0, "skipped": 0,
				"error": "クエストメモの JSON として読めませんでした"}
	var added := 0
	var skipped := 0
	var entries = parsed.get("entries", [])
	if entries is Array:
		for raw_entry in entries:
			if not raw_entry is Dictionary:
				skipped += 1
				continue
			var e := _clean_entry(raw_entry)
			if str(e["body"]).strip_edges().is_empty() \
					and str(e["title"]).strip_edges().is_empty():
				skipped += 1
				continue
			if _find_index(str(e["id"])) >= 0 \
					or _has_same_memo(e):
				skipped += 1
				continue
			if str(e["id"]).is_empty():
				e["id"] = _next_id()
			e["pinned"] = false
			_entries.append(e)
			added += 1
	var rejected = parsed.get("rejected", [])
	if rejected is Array:
		for r in rejected:
			if r is Dictionary:
				_remember_rejected(str(r.get("hash", "")),
						str(r.get("world_key", "")))
	var dictionary = parsed.get("dictionary", [])
	if dictionary is Array:
		for phrase in dictionary:
			var clean := str(phrase).strip_edges() \
					.left(MAX_DICTIONARY_PHRASE_CHARS)
			if clean.length() >= 2 and clean not in _dictionary \
					and _dictionary.size() < MAX_DICTIONARY_PHRASES:
				_dictionary.append(clean)
	if parsed.get("learning") is Dictionary:
		_merge_learning(parsed["learning"])
	save()
	return {"ok": true, "added": added, "skipped": skipped,
			"error": ""}


func _has_same_memo(e: Dictionary) -> bool:
	for other in _entries:
		if str(other.get("hash", "")) == str(e.get("hash", "")) \
				and str(other.get("world_key", "")) \
						== str(e.get("world_key", "")) \
				and str(other.get("status", "")) \
						== str(e.get("status", "")):
			return true
	return false


static func status_label(status: String) -> String:
	match status:
		STATUS_ACTIVE:
			return "進行中"
		STATUS_CANDIDATE:
			return "候補"
		STATUS_DONE:
			return "完了"
	return status


static func detect_label(kind: String) -> String:
	match kind:
		DETECT_RED:
			return "赤文字"
		DETECT_ITEM:
			return "アイテム出現"
		DETECT_REQUEST:
			return "依頼らしい文面"
		DETECT_DICTIONARY:
			return "ユーザー辞書"
		DETECT_LEARNED:
			return "学習で認識"
	return ""
