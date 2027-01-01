class_name PhiTags
extends RefCounted
## PHI の発言タグ(`/*...*/`)を、表示できる素の文字にする。仕様書 §4。
##
## Python 版 neophi/tags.py の移植。画像の URL は文字として出すだけで、
## 取得はしない(取得すると、受けた人の環境から LAN の機器へ要求を出させてしまう)。

## タグを除いた表示用の文字を返す。`/*br*/` は改行になる。
static func plain_text(text: String) -> String:
	# 高速路: タグ (/*...*/) も「はーと」も無ければ素通り。
	# 以下の置換はすべてタグ相手なので結果は同じ (第73段)。
	if not text.contains("/*") and not text.contains("はーと"):
		return text
	var out := _replace_br(text)
	out = _strip_img_wnd(out)
	out = _replace_img(out)
	out = _replace_snd(out)
	out = _strip_all_tags(out)
	out = out.replace("はーと", "♥")
	return out


## plain_text と同じ置換 (改行・画像・はーと) をしつつ、色や
## 書式のタグは残した文字を返す。表示側で to_bbcode へ渡す前段。
static func tagged_text(text: String) -> String:
	var out := _replace_br(text)
	out = _strip_img_wnd(out)
	out = _replace_img(out)
	out = _replace_snd(out)
	out = out.replace("はーと", "♥")
	return out


## Philly の特殊カラー (`/*color=+hp*/` など) の既定色。スキンの
## Log.css に `.color__hp` 等の定義があればそちらが優先する
## (呼び出し側が colors で渡す)。
const DEFAULT_SPECIAL_COLORS := {
	"+hp": "#008000", "-hp": "#ff0000",
	"+mp": "#0000ff", "-mp": "#ff0000",
}


## 暗いフロートログ (新スタイル) の地と文字色。2027-01-01 に
## ユーザーが選んだ D 案: 地は真っ黒でなく #171b23、青・赤など
## 暗い色だけ明るい側へ寄せ、白・水色・黄色など既に明るい色は
## そのままにする。白地の旧スタイルと看板プレビューには掛けない。
const DARK_LOG_BG := "#171b23"
const DARK_LOG_COLORS := {
	"+hp": "#3fbf5f", "-hp": "#ff7a6b",
	"+mp": "#7aa8ff", "-mp": "#ff7a6b",
	"black": "#c9d1dd", "#000000": "#c9d1dd",
	"red": "#ff7a6b", "#ff0000": "#ff7a6b",
	"darkred": "#e08a76", "maroon": "#d98c74", "#800000": "#d98c74",
	"firebrick": "#e08a76", "crimson": "#ff7f92",
	"brown": "#e09a7a", "#a52a2a": "#e09a7a",
	"saddlebrown": "#d99a68", "sienna": "#e09a72", "chocolate": "#eda06a",
	"green": "#3fbf5f", "#008000": "#3fbf5f",
	"darkgreen": "#35b85a", "forestgreen": "#4cc46a", "seagreen": "#45c48d",
	"olive": "#b8c25e", "#808000": "#b8c25e", "darkolivegreen": "#a9bd6a",
	"blue": "#7aa8ff", "#0000ff": "#7aa8ff",
	"darkblue": "#8b9dff", "navy": "#8b9dff", "#000080": "#8b9dff",
	"mediumblue": "#8b9dff", "royalblue": "#82a6ff",
	"steelblue": "#7db3e8", "cornflowerblue": "#8fb0ff",
	"slateblue": "#a99cff", "darkslateblue": "#a99cff",
	"indigo": "#a58cff", "#4b0082": "#a58cff",
	"purple": "#c792ea", "#800080": "#c792ea", "darkviolet": "#c792ea",
	"darkmagenta": "#e58ad6",
	"teal": "#2fbfae", "#008080": "#2fbfae", "darkcyan": "#2fbfae",
	"gray": "#b8bec9", "grey": "#b8bec9", "#808080": "#b8bec9",
	"#888888": "#aeb6c2", "darkgray": "#aeb6c2", "darkgrey": "#aeb6c2",
	"dimgray": "#a7b0bd", "dimgrey": "#a7b0bd",
	"slategray": "#a9b8c6", "slategrey": "#a9b8c6",
	"darkslategray": "#7fb3ad", "darkslategrey": "#7fb3ad",
}


static func _relative_luminance(color: Color) -> float:
	var parts := [color.r, color.g, color.b]
	var weights := [0.2126, 0.7152, 0.0722]
	var total := 0.0
	for i in 3:
		var c := clampf(float(parts[i]), 0.0, 1.0)
		c = c / 12.92 if c <= 0.04045 else pow((c + 0.055) / 1.055, 2.4)
		total += float(weights[i]) * c
	return total


static func dark_log_contrast(color: Color) -> float:
	## D 案の地 #171b23 に対するコントラスト比。
	var bg := Color.html(DARK_LOG_BG)
	return (_relative_luminance(color) + 0.05) / (_relative_luminance(bg) + 0.05)


static func dark_log_color(value: String) -> String:
	## 暗いフロートログで読める色へ寄せる。既知の暗い色名・
	## 特殊カラーは D 案の対応表、任意の 16 進とスキン色は
	## コントラスト比 4.5 未満のものだけ白へ寄せて底上げする。
	## 既に明るい色と未知の色名はそのまま返す。
	var v := value.strip_edges().to_lower()
	if DARK_LOG_COLORS.has(v):
		return str(DARK_LOG_COLORS[v])
	var hex := v.trim_prefix("#")
	if hex.length() == 3:
		hex = hex[0] + hex[0] + hex[1] + hex[1] + hex[2] + hex[2]
	if hex.length() != 6:
		return v
	for i in hex.length():
		var c := hex.unicode_at(i)
		if not ((c >= 0x30 and c <= 0x39) or (c >= 0x61 and c <= 0x66)):
			return v
	if DARK_LOG_COLORS.has("#" + hex):
		return str(DARK_LOG_COLORS["#" + hex])
	var color := Color.html("#" + hex)
	if dark_log_contrast(color) >= 4.5:
		return "#" + hex
	# 色相を保ったまま白へ寄せる。最小の寄せ幅を二分探索する。
	var lo := 0.0
	var hi := 1.0
	for i in 24:
		var mid := (lo + hi) * 0.5
		if dark_log_contrast(color.lerp(Color.WHITE, mid)) >= 4.5:
			hi = mid
		else:
			lo = mid
	return "#" + color.lerp(Color.WHITE, hi).to_html(false)


static func dark_log_color_value(color: Color) -> Color:
	return Color.html(dark_log_color("#" + color.to_html(false)))


static func to_bbcode(text: String, base_size: int, colors: Dictionary = {}, dark_log: bool = false) -> String:
	## プレビュー用に `/*...*/` タグを BBCode へ変換する。
	## 対応するのは色・サイズ・スタイルで、フォント名や画像など
	## 描けないものは落とす。閉じタグ `/*.*/` は開いているものを
	## 全部閉じる (Philly の意味どおり)。
	## colors は色名 → "#rrggbb" の対応表 (スキンの Log.css 由来)。
	## 特殊カラーと、スキンが色名に独自の色を割り当てている場合に使う。
	var out := ""
	var stack: Array = []
	var i := 0
	var n := text.length()
	while i < n:
		if text.substr(i, 2) == "/*":
			var close := text.find("*/", i + 2)
			if close < 0:
				out += _escape_bb(text.substr(i))
				break
			var lower := text.substr(i + 2, close - (i + 2)).strip_edges().to_lower()
			i = close + 2
			if lower == ".":
				while not stack.is_empty():
					out += str(stack.pop_back())
				continue
			if lower == "br":
				out += "\n"
				continue
			out += _bbcode_for_tag(lower, base_size, stack, colors, dark_log)
			continue
		var next := text.find("/*", i)
		if next < 0:
			next = n
		out += _escape_bb(text.substr(i, next - i))
		i = next
	while not stack.is_empty():
		out += str(stack.pop_back())
	return out


static func _escape_bb(text: String) -> String:
	## 1文字ずつ置く (置換で入れた "[lb]" 自身を再置換しないため)。
	var out := ""
	for i in text.length():
		var c := text[i]
		if c == "[":
			out += "[lb]"
		elif c == "]":
			out += "[rb]"
		else:
			out += c
	return out


static func _bbcode_for_tag(lower: String, base_size: int, stack: Array, colors: Dictionary = {}, dark_log: bool = false) -> String:
	## タグ1つ分の BBCode を返す。stack へ閉じ側を積む。
	for prefix in ["color=", "cl=", "c="]:
		if lower.begins_with(prefix):
			var value := lower.substr(prefix.length())
			if value == "olieve":
				value = "olive"
			# スキンの色定義、無ければ特殊カラーの既定色で引く
			# (`+hp` のような値は通常の色名の規則では通らない)。
			var special := str(colors.get(value, DEFAULT_SPECIAL_COLORS.get(value, "")))
			if not special.is_empty():
				stack.append("[/color]")
				return "[color=%s]" % (dark_log_color(special) if dark_log else special)
			var re := RegEx.new()
			re.compile("^[a-z0-9#]+$")
			if re.search(value) == null:
				return ""
			stack.append("[/color]")
			return "[color=%s]" % (dark_log_color(value) if dark_log else value)
	if lower.begins_with("size="):
		var value := lower.substr(5)
		var size := 0
		if value == "large":
			size = base_size + 8
		elif value == "small":
			size = maxi(6, base_size - 4)
		elif value.is_valid_int():
			size = int(value)
		elif (value.begins_with("+") or value.begins_with("-")) and value.substr(1).is_valid_int():
			size = maxi(6, base_size + int(value))
		if size <= 0:
			return ""
		stack.append("[/font_size]")
		return "[font_size=%d]" % size
	if lower.begins_with("style="):
		match lower.substr(6):
			"bold":
				stack.append("[/b]")
				return "[b]"
			"italic":
				stack.append("[/i]")
				return "[i]"
			"strike":
				stack.append("[/s]")
				return "[s]"
			"under":
				stack.append("[/u]")
				return "[u]"
			"sup", "sub":
				stack.append("[/font_size]")
				return "[font_size=%d]" % maxi(6, base_size - 4)
		return ""
	match lower:
		"b":
			stack.append("[/b]")
			return "[b]"
		"i":
			stack.append("[/i]")
			return "[i]"
		"u":
			stack.append("[/u]")
			return "[u]"
		"s":
			stack.append("[/s]")
			return "[s]"
	return ""


## タグをすべて除く。リストの行の番号読み取りなど、表示しない用途向け。
static func strip_tags(text: String) -> String:
	var out := _replace_br(text, "")
	out = _strip_all_tags(out)
	return out


## `/*to=名前*/` の名前を、現れた順に返す。
static func extract_to_names(text: String) -> Array[String]:
	var names: Array[String] = []
	var pos := 0
	while true:
		var start := _find_tag_open(text, pos, "to=")
		if start < 0:
			break
		var close := text.find("*/", start)
		if close < 0:
			break
		var body := text.substr(start + 4, close - (start + 4))
		names.append(body.strip_edges())
		pos = close + 2
	return names


static func _find_tag_open(text: String, from: int, prefix: String) -> int:
	## `/*<prefix>` の開始位置。大文字小文字を区別しない。無ければ -1。
	var lower := text.to_lower()
	var needle := "/*" + prefix.to_lower()
	return lower.find(needle, from)


static func _replace_br(text: String, replacement: String = "\n") -> String:
	var out := text
	var pos := 0
	while true:
		var start := _find_tag_open(out, pos, "br")
		if start < 0:
			break
		# /*br*/ の形だけを対象にする
		if out.substr(start, 6).to_lower() != "/*br*/":
			pos = start + 2
			continue
		out = out.substr(0, start) + replacement + out.substr(start + 6)
		pos = start + replacement.length()
	return out


static func _strip_img_wnd(text: String) -> String:
	var out := text
	var pos := 0
	while true:
		var start := _find_tag_open(out, pos, "img_wnd=")
		if start < 0:
			break
		var close := out.find("*/", start)
		if close < 0:
			break
		out = out.substr(0, start) + out.substr(close + 2)
		pos = start
	return out


static func _replace_img(text: String) -> String:
	var out := text
	var pos := 0
	while true:
		var start := _find_tag_open(out, pos, "img=")
		if start < 0:
			break
		var close := out.find("*/", start)
		if close < 0:
			break
		var body := out.substr(start + 6, close - (start + 6)).strip_edges()
		var url := ""
		if not body.is_empty():
			url = body.split(" ", false, 1)[0]
		var replacement := "[画像: %s]" % url if not url.is_empty() else "[画像]"
		out = out.substr(0, start) + replacement + out.substr(close + 2)
		pos = start + replacement.length()
	return out


static func _replace_snd(text: String) -> String:
	# /*snd=URL*/ は音声URL再生のタグ。表示は [音声: URL] で
	# 残す (画像タグと同じ形、PHIA と同じ。再生は呼び出し側)。
	var out := text
	var pos := 0
	while true:
		var start := _find_tag_open(out, pos, "snd=")
		if start < 0:
			break
		var close := out.find("*/", start)
		if close < 0:
			break
		var body := out.substr(start + 6, close - (start + 6)).strip_edges()
		var url := ""
		if not body.is_empty():
			url = body.split(" ", false, 1)[0]
		var replacement := "[音声: %s]" % url if not url.is_empty() else "[音声]"
		out = out.substr(0, start) + replacement + out.substr(close + 2)
		pos = start + replacement.length()
	return out


static func _strip_all_tags(text: String) -> String:
	var out := text
	var pos := 0
	while true:
		var start := out.find("/*", pos)
		if start < 0:
			break
		var close := out.find("*/", start + 2)
		if close < 0:
			break
		out = out.substr(0, start) + out.substr(close + 2)
		pos = start
	return out
