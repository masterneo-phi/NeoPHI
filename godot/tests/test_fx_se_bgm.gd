extends SceneTree
## FX 拡張 kind (se / bgm) のパーサテスト (PHIDM NEO 動作 69/70)。
##
## 使い方: godot --headless --path . -s tests/test_fx_se_bgm.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

var _failures := 0
var _checks := 0


func _check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func _check_eq(a: Variant, b: Variant, label: String) -> void:
	_checks += 1
	if a != b:
		_failures += 1
		printerr("FAIL: ", label, " (got ", a, ", want ", b, ")")


func _feed(parser: PhiParser, line: String) -> Array:
	var bytes := line.to_utf8_buffer()
	bytes.append(10)
	return parser.feed(bytes)


func _one(parser: PhiParser, line: String, label: String) -> Dictionary:
	var events := _feed(parser, line)
	_check_eq(events.size(), 1, label + " event count")
	if events.size() != 1:
		return {}
	return events[0]


func _none(parser: PhiParser, line: String, label: String) -> void:
	_check_eq(_feed(parser, line).size(), 0, label + " ignored")


func _initialize() -> void:
	var parser := PhiParser.new()
	# 効果音: 単発 (count / interval は既定値)
	var ev := _one(parser, "#fx se bell", "se single")
	_check_eq(ev.get("kind"), "se", "se single kind")
	_check_eq(ev.get("name"), "bell", "se single name")
	_check_eq(ev.get("count"), 1, "se single count")
	_check_eq(ev.get("interval"), 1000, "se single interval")
	# 効果音: 回数と間隔
	ev = _one(parser, "#fx se bell 12 700", "se repeat")
	_check_eq(ev.get("count"), 12, "se repeat count")
	_check_eq(ev.get("interval"), 700, "se repeat interval")
	# 効果音: 範囲外は丸める
	ev = _one(parser, "#fx se get 999 10", "se clamp")
	_check_eq(ev.get("count"), 100, "se clamp count")
	_check_eq(ev.get("interval"), 100, "se clamp interval")
	# 効果音: 読めないものは無視 (前方互換)
	_none(parser, "#fx se", "se empty")
	_none(parser, "#fx se ../bell", "se path")
	_none(parser, "#fx se bell x", "se bad count")
	_none(parser, "#fx se bell 3 x", "se bad interval")
	_none(parser, "#fx se abcdefghijklmnop", "se long name")
	# BGM: 名前 (.mid 補完は #bgm 行と同じ)
	ev = _one(parser, "#fx bgm 04_ruin02", "bgm set")
	_check_eq(ev.get("kind"), "bgm", "bgm set kind")
	_check_eq(ev.get("name"), "04_ruin02.mid", "bgm set name")
	ev = _one(parser, "#fx bgm THERANT.ogg", "bgm ext")
	_check_eq(ev.get("name"), "THERANT.ogg", "bgm ext name")
	# BGM: off は補完しない
	ev = _one(parser, "#fx bgm off", "bgm off")
	_check_eq(ev.get("name"), "off", "bgm off name")
	_none(parser, "#fx bgm", "bgm empty")
	# 既存 kind が壊れていないこと
	ev = _one(parser, "#fx glow 800", "glow still")
	_check_eq(ev.get("kind"), "glow", "glow kind")
	_none(parser, "#fx nosuchkind 1", "unknown kind")
	print("test_fx_se_bgm: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
