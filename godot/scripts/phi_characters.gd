class_name PhiCharacters
extends RefCounted
## キャラクターの保存形式と検証(Philly 互換)。
##
## キャラクターは Philly ルート直下の `<表示名>.chara/` フォルダに置き、
## 中の `.phirc` が ID ファイル。`.phirc` は cp932 テキストで、
## 1行目=ID、2行目=`IP:ポート`(読み取りは `:`/空白/タブ区切り両対応、
## WPHI の read_philly 準拠)。3行目は第2アドレスで、Philly が世界移動の
## 時に移動元を退避する帰還先 (ChangeServer で第1アドレスを複写)。
## Philly は保存のたびに常時3行書くので、NeoPHI の書き換えでも
## 3行目を落とさないこと。ドメイン名は `.phirc` に書かず、同じ
## フォルダの NeoPHI 専用ファイル `.phidomain` に分けて持つ
## (`.phirc` の2行目は常に IP。詳細はドメイン記録の節)。
##
## 表示名は `NN_<名前>`(NN は 01〜99 の空き番号)。管理上限は
## Philly の MAX_CHARACTER_COUNT = 32。
## 名前・メール・IP の検証とパスワード生成は PhillyNewCharacter の
## CheckName / CheckMail / SplitIpPort / MakePassword の移植。

## 管理できるキャラクターの上限(Philly MAX_CHARACTER_COUNT)。
const MAX_CHARACTER_COUNT := 32
## ID フォルダの拡張子(Philly ID_FOLDER_EXT)。
const ID_FOLDER_EXT := ".chara"
## ID ファイル名(Philly ID_FILE)。
const ID_FILE := ".phirc"
## アドレス指定の世界の既定ポート(Philly SplitIpPort)。
const DEFAULT_PORT := 20017

# -- 文字の検証 --------------------------------------------------------------

static func is_single_byte_only(s: String) -> bool:
	## Philly の CheckSingleByteOnly。cp932 で1バイトになる文字だけか。
	## ASCII と半角カタカナ(U+FF61〜U+FF9F)を1バイトとする。
	for i in s.length():
		var c := s.unicode_at(i)
		if c < 0x80:
			continue
		if c >= 0xFF61 and c <= 0xFF9F:
			continue
		return false
	return true


static func check_name(p_name: String) -> String:
	## PhillyNewCharacter の CheckName。問題が無ければ ""、
	## あれば Philly の警告文(そのまま表示できる形)を返す。
	## 文字数は cp932 のバイト数で数える(Philly の AnsiString.Length)。
	var byte_len := Cp932.encode(p_name).size()
	if byte_len < 2:
		return "名前が短すぎます。\n名前は半角英数で2文字以上にして下さい。"
	if byte_len > 31:
		return "名前が長すぎます。\n名前は半角英数で31文字以内にして下さい。"
	if not is_single_byte_only(p_name):
		return "名前に全角文字が含まれています。\n名前には半角の英数のみを使うことができます"
	if p_name.begins_with(" "):
		return "名前の最初の文字がスペースだと不具合が起こることがあります。\n入力しなおして下さい。"
	if p_name.ends_with(" "):
		return "名前の最後の文字がスペースだと不具合が起こることがあります。\n入力しなおして下さい。"
	if p_name.begins_with("#"):
		return "「#」から始まる名前は登録できません。\n入力しなおして下さい。"
	if p_name.contains("/*"):
		return "「/*」が入る名前は登録できません。\n入力しなおして下さい。"
	if p_name.contains("*/"):
		return "「*/」が入る名前は登録できません。\n入力しなおして下さい。"
	return ""


static func check_mail(mail: String) -> Dictionary:
	## PhillyNewCharacter の CheckMail。`@` が無ければ末尾に補う。
	## `{ok: bool, mail: 補正後のメール, error: 警告文}` を返す。
	if not is_single_byte_only(mail):
		return {"ok": false, "mail": mail, "error": "メールアドレスに全角文字が含まれています。\nメールアドレスは半角の英数のみを使うことができます"}
	var out := mail
	if not out.contains("@"):
		out += "@"
	return {"ok": true, "mail": out, "error": ""}


static func make_password(rng: RandomNumberGenerator = null) -> String:
	## PhillyNewCharacter の MakePassword。`[0-9A-Za-z]` から6文字。
	var r := rng
	if r == null:
		r = RandomNumberGenerator.new()
		r.randomize()
	var out := ""
	for i in 6:
		var code := r.randi_range(0, 61)
		if code < 10:
			out += str(code)
		elif code < 36:
			out += char(code - 10 + 0x41)
		else:
			out += char(code - 36 + 0x61)
	return out


static func split_ip_port(input: String) -> Dictionary:
	## PhillyNewCharacter の SplitIpPort。`IP:ポート` を分ける。
	## `:` が無ければポートは 20017、ポートが数値でなければ 20017。
	## IP はドット4桁形式でなければ不正。
	## NeoPHI の拡張: ドメイン名も受け付ける (PhillyNewCharacter は
	## IP のみ)。ドメインの時は ip キーにドメインがそのまま入る。
	## `{ok: bool, ip: String, port: int, error: 警告文}` を返す。
	var ip := input
	var port := DEFAULT_PORT
	var idx := input.find(":")
	if idx >= 0:
		ip = input.substr(0, idx)
		var port_text := input.substr(idx + 1)
		if port_text.is_valid_int():
			port = int(port_text)
	var re := RegEx.new()
	re.compile("^\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}$")
	if re.search(ip) != null:
		return {"ok": true, "ip": ip, "port": port, "error": ""}
	if is_valid_domain(ip):
		return {"ok": true, "ip": ip, "port": port, "error": ""}
	return {"ok": false, "ip": ip, "port": port, "error": "IP アドレスが不正です。"}


static func is_valid_domain(host: String) -> bool:
	## ドメイン名として受け付けられる形か。半角英数と `-` と `.` のみ、
	## 先頭と末尾は英数、空ラベル不可。全ラベルが数字だけのものは
	## ドメインでなく IP の書き損ないとして扱う (`1.2.3` 等)。
	if host.is_empty() or host.length() > 253:
		return false
	if not is_single_byte_only(host):
		return false
	var has_letter := false
	for label in host.split("."):
		if label.is_empty() or label.length() > 63:
			return false
		if label.begins_with("-") or label.ends_with("-"):
			return false
		for i in label.length():
			var c := label.unicode_at(i)
			var ok := (c >= 0x30 and c <= 0x39) or (c >= 0x41 and c <= 0x5A) or (c >= 0x61 and c <= 0x7A) or c == 0x2D
			if not ok:
				return false
			if (c >= 0x41 and c <= 0x5A) or (c >= 0x61 and c <= 0x7A):
				has_letter = true
	return has_letter

# -- 表示名 ------------------------------------------------------------------

static func sanitize_display_name(p_name: String) -> String:
	## Philly の MakeDisplayName の置換。`[\e\\/:*?"<>|,; ]` → `-`、
	## 改行は除去する。
	var out := ""
	for i in p_name.length():
		var c := p_name.unicode_at(i)
		if c == 0x0D or c == 0x0A:
			continue
		if c == 0x1B or c in [0x5C, 0x2F, 0x3A, 0x2A, 0x3F, 0x22, 0x3C, 0x3E, 0x7C, 0x2C, 0x3B, 0x20]:
			out += "-"
		else:
			out += p_name.substr(i, 1)
	return out


static func empty_no(entries: Array) -> int:
	## 使われていない最小の番号(1〜99)。無ければ -1。
	## Philly の SearchEmptyNo(表示名の先頭2文字を番号と見る)。
	var used := {}
	for entry in entries:
		var display := str(entry.get("display_name", "")) if entry is Dictionary else str(entry)
		if display.length() < 2:
			continue
		var c0 := display.unicode_at(0)
		var c1 := display.unicode_at(1)
		if c0 >= 0x30 and c0 <= 0x39 and c1 >= 0x30 and c1 <= 0x39:
			used[int(display.substr(0, 2))] = true
	for i in range(1, 100):
		if not used.has(i):
			return i
	return -1


static func make_display_name(p_name: String, entries: Array, root: String) -> Dictionary:
	## 表示名 `NN_<名前>` を作る(Philly の MakeDisplayName)。
	## `{ok: bool, display_name: String, is_new: 完全新規か, error: 警告文}`。
	if entries.size() >= MAX_CHARACTER_COUNT:
		return {"ok": false, "error": "管理できるキャラクターの上限をこえています。"}
	var no := empty_no(entries)
	if no < 0:
		return {"ok": false, "error": "キャラクターナンバーに空きがありません。"}
	var display := "%02d_%s" % [no, sanitize_display_name(p_name)]
	for entry in entries:
		if str(entry.get("display_name", "")).to_lower() == display.to_lower():
			return {"ok": false, "error": "すでに存在するキャラクターとIDフォルダが重なってしまいます。"}
	var folder := root.path_join(display + ID_FOLDER_EXT)
	if DirAccess.open(folder) != null or FileAccess.file_exists(folder):
		return {"ok": false, "error": "すでに存在するキャラクターとIDフォルダが重なってしまいます。"}
	return {"ok": true, "display_name": display, "is_new": entries.is_empty(), "error": ""}

# -- .phirc の読み書き ---------------------------------------------------------

static func phirc_text(id: String, host: String, port: int, sub_host: String = "", sub_port: int = 0) -> String:
	## `.phirc` の中身。1行目=ID、2行目=`IP:ポート`、3行目=第2アドレス
	## (あれば `IP:ポート`)。
	var text := "%s\r\n%s:%d\r\n" % [id, host, port]
	if not sub_host.is_empty():
		text += "%s:%d\r\n" % [sub_host, sub_port if sub_port > 0 else DEFAULT_PORT]
	return text


static func _ip_port_parts(line: String) -> Array:
	## `IP:ポート` 行を [ホスト, ポート文字列] に割る。最初の `:`/空白/
	## タブで割り、ポート側の先行区切りは落とす (WPHI read_philly /
	## Philly IpPort.SplitSet 準拠)。区切りが無ければ空の配列。
	var cut := -1
	for i in line.length():
		var c := line.unicode_at(i)
		if c == 0x3A or c == 0x20 or c == 0x09:
			cut = i
			break
	if cut < 0:
		return []
	var rest := line.substr(cut)
	var j := 0
	while j < rest.length():
		var c2 := rest.unicode_at(j)
		if c2 == 0x3A or c2 == 0x20 or c2 == 0x09:
			j += 1
		else:
			break
	return [line.substr(0, cut), rest.substr(j).strip_edges()]


static func parse_phirc_text(text: String) -> Dictionary:
	## `.phirc` の中身を読む。読めなければ空の辞書。
	## 3行目 (第2アドレス) があれば sub_host/sub_port に入れる。第2
	## アドレスは Philly の帰還先で、ポートが読めない・無い場合は
	## Philly の SplitSet と同じく既定ポートにする。
	var lines := text.split("\n")
	if lines.size() < 2:
		return {}
	var id := lines[0].strip_edges()
	if id.is_empty():
		return {}
	var parts := _ip_port_parts(lines[1].strip_edges())
	if parts.size() < 2 or not str(parts[1]).is_valid_int():
		return {}
	var out := {"id": id, "host": str(parts[0]), "port": int(str(parts[1])),
		"sub_host": "", "sub_port": 0}
	if lines.size() >= 3:
		var line3 := lines[2].strip_edges()
		if not line3.is_empty():
			var sub_parts := _ip_port_parts(line3)
			if sub_parts.size() < 2:
				out["sub_host"] = line3
				out["sub_port"] = DEFAULT_PORT
			else:
				out["sub_host"] = str(sub_parts[0])
				out["sub_port"] = int(str(sub_parts[1])) if str(sub_parts[1]).is_valid_int() else DEFAULT_PORT
	return out


static func scan_root(root: String) -> Array:
	## ルート直下の `*.chara`(大小文字不問)を走査し、`.phirc` が
	## 読めたものを表示名順に返す。上限は MAX_CHARACTER_COUNT。
	## 各要素は {display_name, id, host, port, root}。
	var out: Array = []
	if root.is_empty():
		return out
	var dir := DirAccess.open(root)
	if dir == null:
		return out
	for entry_name in dir.get_directories():
		if not entry_name.to_lower().ends_with(ID_FOLDER_EXT):
			continue
		var display := entry_name.substr(0, entry_name.length() - ID_FOLDER_EXT.length())
		if display.is_empty():
			continue
		var phirc_path := root.path_join(entry_name).path_join(ID_FILE)
		if not FileAccess.file_exists(phirc_path):
			continue
		var data := FileAccess.get_file_as_bytes(phirc_path)
		if data == null or data.is_empty():
			continue
		var parsed := parse_phirc_text(Cp932.decode(data))
		if parsed.is_empty():
			continue
		out.append({
			"display_name": display,
			"id": str(parsed["id"]),
			"host": str(parsed["host"]),
			"port": int(parsed["port"]),
			"sub_host": str(parsed.get("sub_host", "")),
			"sub_port": int(parsed.get("sub_port", 0)),
			"root": root,
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["display_name"]) < str(b["display_name"]))
	while out.size() > MAX_CHARACTER_COUNT:
		out.pop_back()
	return out


static func scan_roots(roots: Array) -> Array:
	## 複数のルートを走査してまとめる。同じ表示名は先のルート優先。
	var out: Array = []
	var seen := {}
	for root_var in roots:
		for entry in scan_root(str(root_var)):
			var key := str(entry["display_name"])
			if seen.has(key):
				continue
			seen[key] = true
			out.append(entry)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["display_name"]) < str(b["display_name"]))
	return out


static func chara_root(philly_roots: Array) -> String:
	## 書き込み先のルート。最初に見つかった Philly ルート。
	## 無ければ `user://` 直下。
	for root_var in philly_roots:
		var root := str(root_var)
		if root.is_empty():
			continue
		if DirAccess.open(root) != null:
			return root
	return "user://"


static func import_from(src_root: String, dest_root: String, existing_entries: Array) -> Dictionary:
	## src_root (Philly のフォルダなど) 直下の `*.chara` を全部
	## dest_root へ取り込む。既に登録済みの表示名 (大小文字不問、
	## existing_entries と dest_root の走査で判定) は上書きしない。
	## `{found: 見つけた数, imported: 取り込んだ数, skipped: 見送った数}`。
	var found := scan_root(src_root)
	var existing := {}
	for entry in existing_entries:
		existing[str(entry.get("display_name", "")).to_lower()] = true
	for entry in scan_root(dest_root):
		existing[str(entry["display_name"]).to_lower()] = true
	var imported := 0
	var skipped := 0
	for entry in found:
		var display := str(entry["display_name"])
		var key := display.to_lower()
		if existing.has(key):
			skipped += 1
			continue
		if write_phirc(dest_root, display, str(entry["id"]), str(entry["host"]), int(entry["port"]), str(entry.get("sub_host", "")), int(entry.get("sub_port", 0))):
			# ドメイン記録も、ペアが対応する行と一致する枠だけ引き継ぐ。
			var rec := read_domain_record(str(entry["root"]), str(entry["display_name"]))
			if not rec.is_empty():
				var d := ""
				if str(rec["domain"]) != "" and str(rec["host"]) == str(entry["host"]) and int(rec["port"]) == int(entry["port"]):
					d = str(rec["domain"])
				var sd := ""
				if str(rec["sub_domain"]) != "" and str(rec["sub_host"]) == str(entry.get("sub_host", "")) and int(rec["sub_port"]) == int(entry.get("sub_port", 0)):
					sd = str(rec["sub_domain"])
				if d != "" or sd != "":
					write_domain_record(dest_root, display, d, str(entry["host"]), int(entry["port"]), sd, str(entry.get("sub_host", "")), int(entry.get("sub_port", 0)))
			imported += 1
			existing[key] = true
		else:
			skipped += 1
	return {"found": found.size(), "imported": imported, "skipped": skipped}


static func write_phirc(root: String, display_name: String, id: String, host: String, port: int, sub_host: String = "", sub_port: int = 0, domain: String = "") -> bool:
	## `<ルート>/<表示名>.chara/.phirc` を書く。フォルダは作る。
	## 第2アドレス (3行目) が指定されず、既存ファイルに第2アドレスが
	## あれば保持する。Philly は保存のたびに常時3行書き、3行目は世界
	## 移動の帰還先なので、NeoPHI の書き換えで落とすと Philly 側の
	## 帰還が壊れる。世界移動の追随書き換えでは呼び出し側が移動元を
	## 第2アドレスとして明示する (Philly ChangeServer と同じ)。
	## 主アドレスがドメイン名 (domain 引数、または host 自体がドメイン)
	## の時は、解決した IP を2行目に書き、ドメインは専用ファイルに
	## 記録する (ドメイン非対応クライアントでも IP で接続できる)。
	## ドメイン記録は主・副の2枠を `.phirc` の各行とペアで付け替える
	## (_sync_domain_record)。ドメインの無い世界は枠が空のままで、
	## 記録ファイル自体が付かない (従来どおり IP だけの扱い)。
	var dir_path := root.path_join(display_name + ID_FOLDER_EXT)
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path)) != OK:
		return false
	var line2_host := host
	var record_domain := domain
	if record_domain.is_empty() and not is_ip_literal(host):
		record_domain = host
	if not record_domain.is_empty():
		var resolved := resolve_domain(record_domain)
		line2_host = resolved if not resolved.is_empty() else record_domain
	var file_path := dir_path.path_join(ID_FILE)
	if sub_host.is_empty() and FileAccess.file_exists(file_path):
		var old_data := FileAccess.get_file_as_bytes(file_path)
		if not old_data.is_empty():
			var old := parse_phirc_text(Cp932.decode(old_data))
			if not old.is_empty():
				sub_host = str(old.get("sub_host", ""))
				sub_port = int(old.get("sub_port", 0))
	var file := FileAccess.open(file_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(Cp932.encode(phirc_text(id, line2_host, port, sub_host, sub_port)))
	file.close()
	_sync_domain_record(root, display_name, record_domain, line2_host, port, sub_host, sub_port)
	return true


# -- ドメイン記録 --------------------------------------------------------------
## ドメイン名の記録 (NeoPHI 専用ファイル `.phidomain`)。
##
## `.phirc` の2行目は常に IP で書く (ドメイン非対応のクライアントが
## 読んでも IP で接続できるように) ため、ドメイン自体はキャラ
## フォルダの `.phidomain` に分けて持つ。旧クライアントは知らない
## ファイルを無視するので互換は壊れない。
## 記録は `.phirc` の2行に対応する主の枠と、3行目 (第2アドレス)
## に対応する副の枠の2枠持ちで、各枠は (ドメイン, ペア `IP:ポート`)。
## ファイル内の表記はラベル形式 (`Domain=` / `Pair=` / `SubDomain=` /
## `SubPair=`) で、ドメインの無い世界 (IP だけの世界) の枠は行自体を
## 書かない。「ドメインが無い」は行の欠落で表すので、空行で場所を
## 埋めるような紛らわしい形にはならない。両枠とも無ければファイル
## 自体を持たない。知らないラベルは読み飛ばす。
## 使う時はペアが現在の `.phirc` の対応する行と一致することを
## 確認する。他クライアントで世界移動されると `.phirc` が書き換わり
## ペアがずれるので、古いドメインは自動で無効になる。ずれ方に
## よっては主の枠が副の行と一致することがあり、その時は副の枠へ
## 付け替える (他クライアントの世界移動で主が副へ退避した形)。

## ドメイン記録ファイル名 (NeoPHI 専用)。
const DOMAIN_FILE := ".phidomain"


static func is_ip_literal(host: String) -> bool:
	## ドット4分割の IPv4 リテラルか。`:` を含む表記 (IPv6) も
	## リテラルとして名前解決に回さない。
	if host.contains(":"):
		return true
	var parts := host.split(".")
	if parts.size() != 4:
		return false
	for part in parts:
		if part.is_empty() or not part.is_valid_int():
			return false
		var n := int(part)
		if n < 0 or n > 255:
			return false
	return true


static func resolve_domain(host: String) -> String:
	## ドメイン名を IPv4 に解決する。IP リテラル・解決失敗は ""。
	if host.is_empty() or is_ip_literal(host):
		return ""
	var resolved := IP.resolve_hostname(host, IP.TYPE_IPV4)
	return resolved if is_ip_literal(resolved) else ""


static func read_domain_record(root: String, display_name: String) -> Dictionary:
	## `.phidomain` を読む。無ければ・両枠とも読めなければ空の辞書。
	## `{domain, host, port, sub_domain, sub_host, sub_port}`。
	## ラベル形式で、書かれていないラベルは「ドメイン無し」。
	var path := root.path_join(display_name + ID_FOLDER_EXT).path_join(DOMAIN_FILE)
	if not FileAccess.file_exists(path):
		return {}
	var data := FileAccess.get_file_as_bytes(path)
	if data.is_empty():
		return {}
	var values := {}
	for raw in Cp932.decode(data).split("\n"):
		var line := raw.strip_edges()
		var eq := line.find("=")
		if eq <= 0:
			continue
		values[line.substr(0, eq).strip_edges()] = line.substr(eq + 1).strip_edges()
	var out := {"domain": "", "host": "", "port": 0,
		"sub_domain": "", "sub_host": "", "sub_port": 0}
	var domain := str(values.get("Domain", ""))
	var parts := _ip_port_parts(str(values.get("Pair", "")))
	if not domain.is_empty() and parts.size() >= 2 and str(parts[1]).is_valid_int():
		out["domain"] = domain
		out["host"] = str(parts[0])
		out["port"] = int(str(parts[1]))
	var sub_domain := str(values.get("SubDomain", ""))
	var sub_parts := _ip_port_parts(str(values.get("SubPair", "")))
	if not sub_domain.is_empty() and sub_parts.size() >= 2 and str(sub_parts[1]).is_valid_int():
		out["sub_domain"] = sub_domain
		out["sub_host"] = str(sub_parts[0])
		out["sub_port"] = int(str(sub_parts[1]))
	if out["domain"] == "" and out["sub_domain"] == "":
		return {}
	return out


static func write_domain_record(root: String, display_name: String, domain: String, pair_host: String, pair_port: int, sub_domain: String = "", sub_pair_host: String = "", sub_pair_port: int = 0) -> bool:
	## `.phidomain` を書く。フォルダは作る。ドメインの無い枠の
	## ラベルは書かない。
	var dir_path := root.path_join(display_name + ID_FOLDER_EXT)
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path)) != OK:
		return false
	var file := FileAccess.open(dir_path.path_join(DOMAIN_FILE), FileAccess.WRITE)
	if file == null:
		return false
	var text := ""
	if not domain.is_empty():
		text += "Domain=%s\r\nPair=%s:%d\r\n" % [domain, pair_host, pair_port]
	if not sub_domain.is_empty():
		text += "SubDomain=%s\r\nSubPair=%s:%d\r\n" % [sub_domain, sub_pair_host, sub_pair_port]
	file.store_buffer(Cp932.encode(text))
	file.close()
	return true


static func clear_domain_record(root: String, display_name: String) -> void:
	## `.phidomain` があれば消す。
	var path := root.path_join(display_name + ID_FOLDER_EXT).path_join(DOMAIN_FILE)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


static func domain_for_entry(entry: Dictionary) -> String:
	## 登録キャラの主アドレスに対応するドメイン。主の枠のペアが
	## 現在の主アドレスと一致する時だけ返す。ペアが第2アドレスと
	## 一致する時は、他クライアントの世界移動で主が副へ退避した形
	## なので、枠を副へ付け替えて主には使わない。どちらとも合わない
	## 枠は古い記録として落とす。
	var root := str(entry.get("root", ""))
	var display := str(entry.get("display_name", ""))
	var rec := read_domain_record(root, display)
	if rec.is_empty():
		return ""
	var host := str(entry.get("host", ""))
	var port := int(entry.get("port", 0))
	var sub_host := str(entry.get("sub_host", ""))
	var sub_port := int(entry.get("sub_port", 0))
	var domain := str(rec["domain"])
	if not domain.is_empty() and str(rec["host"]) == host and int(rec["port"]) == port:
		return domain
	# 主の枠が現在の第2アドレスと一致するなら副へ付け替える。
	var new_sub := ""
	if not domain.is_empty() and not sub_host.is_empty() \
			and str(rec["host"]) == sub_host and int(rec["port"]) == sub_port:
		new_sub = domain
	elif str(rec["sub_domain"]) != "" and str(rec["sub_host"]) == sub_host and int(rec["sub_port"]) == sub_port:
		new_sub = str(rec["sub_domain"])
	if new_sub == "":
		clear_domain_record(root, display)
	else:
		write_domain_record(root, display, "", "", 0, new_sub, sub_host, sub_port)
	return ""


static func domain_for_sub(entry: Dictionary) -> String:
	## 登録キャラの第2アドレス (帰還先) に対応するドメイン。副の枠の
	## ペアが現在の第2アドレスと一致する時だけ返す。主の枠が第2
	## アドレスと一致する時は付け替えた上で返す。
	var root := str(entry.get("root", ""))
	var display := str(entry.get("display_name", ""))
	var sub_host := str(entry.get("sub_host", ""))
	if sub_host.is_empty():
		return ""
	var rec := read_domain_record(root, display)
	if rec.is_empty():
		return ""
	var sub_port := int(entry.get("sub_port", 0))
	if str(rec["sub_domain"]) != "" and str(rec["sub_host"]) == sub_host and int(rec["sub_port"]) == sub_port:
		return str(rec["sub_domain"])
	if str(rec["domain"]) != "" and str(rec["host"]) == sub_host and int(rec["port"]) == sub_port:
		var domain := str(rec["domain"])
		write_domain_record(root, display, "", "", 0, domain, sub_host, sub_port)
		return domain
	return ""


static func _sync_domain_record(root: String, display_name: String, explicit_domain: String, line2_host: String, port: int, sub_host: String, sub_port: int) -> void:
	## `.phirc` を書いた後のドメイン記録の付け替え。新しい主・副の
	## アドレスに対して、使えるドメインを枠ごとに決める。
	## 主の枠: 明示ドメイン (今回の書き換えがドメイン由来) を最優先し、
	## 次に旧記録でペアが新しい主と一致する枠 (主→主、副→主の繰り上げ)。
	## 副の枠: 旧記録でペアが新しい副と一致する枠 (主→副の退避、
	## 副→副の保持)。ドメインの無い世界の枠は空になり、両枠とも
	## 空なら記録ファイル自体を消す。
	var old := read_domain_record(root, display_name)
	var new_domain := explicit_domain
	if new_domain.is_empty() and not old.is_empty():
		if str(old["domain"]) != "" and str(old["host"]) == line2_host and int(old["port"]) == port:
			new_domain = str(old["domain"])
		elif str(old["sub_domain"]) != "" and str(old["sub_host"]) == line2_host and int(old["sub_port"]) == port:
			new_domain = str(old["sub_domain"])
	var new_sub := ""
	if not sub_host.is_empty() and not old.is_empty():
		# 旧主のドメインが新しい主の枠に収まっている時は、副へは回さない。
		var main_taken := str(old["domain"]) != "" and str(old["domain"]) == new_domain \
			and str(old["host"]) == line2_host and int(old["port"]) == port
		if str(old["domain"]) != "" and not main_taken \
				and str(old["host"]) == sub_host and int(old["port"]) == sub_port:
			new_sub = str(old["domain"])
		elif str(old["sub_domain"]) != "" and str(old["sub_host"]) == sub_host and int(old["sub_port"]) == sub_port:
			new_sub = str(old["sub_domain"])
	if new_domain.is_empty() and new_sub.is_empty():
		clear_domain_record(root, display_name)
	else:
		write_domain_record(root, display_name, new_domain, line2_host, port, new_sub, sub_host, sub_port)
