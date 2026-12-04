extends SceneTree
## 第147段: 鑑定リスト。Detect (アイテム鑑定) と Analyze
## (魔法鑑定) の結果ブロックを受信行から取り込み、キャラ
## ごとにカタログ形式 (名前ごとに1件、再鑑定で上書き、
## 日時つき) で保存する。アイテムと魔法は別ストア・別窓。
##
## 使い方: godot --headless --path . -s tests/test_stage147.gd
## 終了コード 0 = 全一致、1 = 不一致あり。
##
## (1) 取り込み: サーバ (detect_item / detect_magic) の
## 出力どおりの行を与え、アイテムは "  Name  : " 始まりの
## ブロック、魔法は「を分析した」見出し + 4行 (または
## Spell 行始まり) で1件になることを固定する。魔石
## (Spell jewel) の Spell 行が魔法側へ漏れないこと
## (PhiCharacter と同じ仲裁) も固定する。
## (2) 否定ケース: 店のリスト、Identify のブロック、
## 鑑定失敗 (「分かりません.」) では記録されない。
## (3) ストア: 上書き・分離・削除・保存と読み直し、
## ファイル名の無害化。
## (4) 登録: アクション定義、ツールメニュー、コマンド
## パレット (ツールバー)、アイコンと Index.txt。

var _checks := 0
var _failures := 0

const TEST_DIR := "user://stage147_test"
## Mine スキンの Buttons の置き場候補 (作業ツリーとリポジトリで
## philly-source の相対位置が違うため、実在する方を使う)。
const BUTTONS_CANDIDATES := [
	"res://../philly-source/PhillySrc/Philly/Skins/Mine/Buttons",
	"res://../../philly-source/PhillySrc/Philly/Skins/Mine/Buttons",
]


class FakeTab:
	extends RefCounted
	var item_store: PhiAppraisal = null
	var magic_store: PhiAppraisal = null

	func entries(kind: String) -> Array:
		var store := magic_store if kind == PhiAppraisal.KIND_MAGIC else item_store
		return store.entries_sorted()

	func remove_entry(kind: String, name: String) -> void:
		var store := magic_store if kind == PhiAppraisal.KIND_MAGIC else item_store
		store.remove(name)


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	_run.call_deferred()


func _pad31(name: String) -> String:
	## サーバの %-31s と同じ左詰め空白埋め。
	return name + " ".repeat(maxi(0, 31 - name.length()))


func _weapon_block(wp: int) -> Array:
	return [
		"  Name  : " + _pad31("Steel Sword") + "   Wp  : %2d " % wp,
		"  Type  : Sword         ",
		"        :               ",
		"   Fn   : Steel",
		"   ATP  : 25 FORE",
		"   ER   : 10%",
		" Effect : None           ",
	]


func _armor_block() -> Array:
	return [
		"  Name  : " + _pad31("Iron Armor") + "   Wp  : 20 ",
		"  Type  : Armor         ",
		"        :               ",
		"   Fn   : Iron",
		"   ATP  : ?? ",
		"          not weapon",
		"   DFP  : 40% MRP:  5% ",
	]


func _food_block() -> Array:
	return [
		"  Name  : " + _pad31("Apple") + "   Wp  :  1 ",
		"  Type  : Food          ",
		"        :               ",
		"   Fn   : ???",
		"  Value :  5 ",
		"Food Lv :  3 ",
		"          flesh food. ",
	]


func _jewel_block() -> Array:
	return [
		"  Name  : " + _pad31("Fire Jewel") + "   Wp  :  5 ",
		"  Type  : Spell jewel   ",
		"        :               ",
		"   Fn   : Ruby",
		"   ATP  : ?? ",
		"          not weapon",
		"  Spell : " + _pad31("Fire ball") + " ",
		"  Power :  30",
		"  Fn    : ???",
		" Effect : burn           ",
	]


func _magic_lines(spell: String) -> Array:
	return [
		"  Spell : " + _pad31(spell) + " ",
		"  Power :  30",
		"  Fn    : ???",
		" Effect : burn           ",
	]


func _feed_both(item: PhiAppraisal, magic: PhiAppraisal, lines: Array) -> void:
	## PhiCharacter._feed_appraisal と同じ仲裁で両ストアへ流す。
	for line in lines:
		var was := item.is_capturing()
		item.feed_line(line)
		if not was and not item.is_capturing():
			magic.feed_line(line)


func _feed(item: PhiAppraisal, lines: Array) -> void:
	for line in lines:
		item.feed_line(line)


func _run() -> void:
	# 後片付け (前回の残りがあれば消す)。
	_wipe_dir()

	# -- (1) アイテム鑑定の取り込み --
	var item := PhiAppraisal.new(PhiAppraisal.KIND_ITEM, TEST_DIR)
	var magic := PhiAppraisal.new(PhiAppraisal.KIND_MAGIC, TEST_DIR)
	item.stamp_override = "2026/12/04 20:00"
	magic.stamp_override = "2026/12/04 20:00"

	_feed_both(item, magic, _weapon_block(10))
	# ブロックの終端は次の無関係な行で確定する。
	_feed_both(item, magic, ["DM > Taro は ゴブリン を攻撃した."])
	check(item.count() == 1, "武器ブロックが1件になる")
	var sword := item.entry("Steel Sword")
	check(not sword.is_empty(), "名前で引ける (Steel Sword)")
	check(str(sword.get("date", "")) == "2026/12/04 20:00", "鑑定日時が記録される")
	check(str(sword.get("text", "")).contains("   ATP  : 25 FORE"), "全文がそのまま残る")
	check(str(sword.get("text", "")).begins_with("  Name  : Steel Sword"), "先頭行から残る")
	check(magic.count() == 0, "アイテム鑑定は魔法側に入らない")

	_feed_both(item, magic, _armor_block())
	item.flush()
	check(item.count() == 2, "防具ブロックで2件になる (flush で確定)")
	check(not item.entry("Iron Armor").is_empty(), "防具も名前で引ける")

	_feed_both(item, magic, _food_block())
	item.flush()
	check(not item.entry("Apple").is_empty(), "食料ブロック (行頭の Food Lv) も取り込める")

	# 魔石: Spell 行を含んでも魔法側へ漏れない。
	_feed_both(item, magic, _jewel_block())
	item.flush()
	check(not item.entry("Fire Jewel").is_empty(), "魔石はアイテム側に入る")
	check(magic.count() == 0, "魔石の Spell 行は魔法側に入らない")

	# 再鑑定は最新で上書き (件数は増えない、日時も更新)。
	item.stamp_override = "2026/12/04 21:30"
	_feed_both(item, magic, _weapon_block(9))
	item.flush()
	check(item.count() == 4, "再鑑定で件数は増えない")
	var sword2 := item.entry("Steel Sword")
	check(str(sword2.get("text", "")).contains("Wp  :  9"), "再鑑定で全文が最新になる")
	check(str(sword2.get("date", "")) == "2026/12/04 21:30", "再鑑定で日時が更新される")

	# 名前順。
	var names: Array = []
	for e in item.entries_sorted():
		names.append(str(e["name"]))
	check(names == ["Apple", "Fire Jewel", "Iron Armor", "Steel Sword"], "一覧は名前順")

	# -- (1) 魔法鑑定の取り込み --
	var heading := ["DM > Taro は Fire ball を分析した."]
	_feed_both(item, magic, heading + _magic_lines("Fire ball"))
	check(magic.count() == 1, "見出し + 4行で魔法が1件になる")
	var fire := magic.entry("Fire ball")
	check(not fire.is_empty(), "魔法は呪文名で引ける")
	check(str(fire.get("text", "")).begins_with("  Spell : Fire ball"), "魔法の全文は詳細行")
	check(str(fire.get("date", "")) == "2026/12/04 20:00", "魔法にも日時が付く")
	check(item.count() == 4, "魔法鑑定はアイテム側に入らない")

	# 見出しなし (Spell 行始まり) でも取り込める。
	_feed_both(item, magic, _magic_lines("Heal"))
	check(not magic.entry("Heal").is_empty(), "見出しなしでも Spell 行から取り込める")

	# -- (2) 否定ケース --
	var before_item := item.count()
	var before_magic := magic.count()
	# 鑑定失敗: 見出しだけ来て「分かりません.」。
	_feed_both(item, magic, ["DM > Taro は Cure を分析した.", "分かりません."])
	_feed_both(item, magic, ["DM > Taro は Steel Sword を鑑定した.", "分かりません."])
	# 店のリスト行。
	_feed_both(item, magic, ["[ 1] Steel Sword             100gp", "[ 2] Iron Armor              250gp"])
	# Identify のブロック (空白1つ、Wp 無し)。
	_feed_both(item, magic, [" Name  : Steel Sword", " Type  : Sword"])
	# 通常の DM 行・会話行。
	_feed_both(item, magic, ["DM > Taro は ゴブリン を Harm で攻撃した.", "Taro > こんにちは"])
	item.flush()
	magic.flush()
	check(item.count() == before_item, "否定ケースでアイテム側は増えない")
	check(magic.count() == before_magic, "否定ケースで魔法側は増えない")

	# -- (3) ストア: 保存・分離・削除・読み直し --
	item.bind("Taro")
	magic.bind("Taro")
	check(FileAccess.file_exists(item.file_path()), "アイテム用ファイルができる")
	check(FileAccess.file_exists(magic.file_path()), "魔法用ファイルができる")
	check(item.file_path() != magic.file_path(), "アイテムと魔法は別ファイル")
	check(item.file_path().ends_with("Taro_item.json"), "ファイル名にキャラ名と item が入る")
	check(magic.file_path().ends_with("Taro_magic.json"), "ファイル名にキャラ名と magic が入る")

	var item2 := PhiAppraisal.new(PhiAppraisal.KIND_ITEM, TEST_DIR)
	item2.bind("Taro")
	check(item2.count() == 4, "新しいインスタンスで保存分が読み直せる")
	check(not item2.entry("Iron Armor").is_empty(), "読み直しでも中身が残る")
	var magic2 := PhiAppraisal.new(PhiAppraisal.KIND_MAGIC, TEST_DIR)
	magic2.bind("Taro")
	check(magic2.count() == 2, "魔法側も読み直せる")

	check(item2.remove("Apple"), "削除できる")
	check(item2.count() == 3, "削除で減る")
	check(not item2.remove("Apple"), "無いものの削除は false")
	var item3 := PhiAppraisal.new(PhiAppraisal.KIND_ITEM, TEST_DIR)
	item3.bind("Taro")
	check(item3.entry("Apple").is_empty(), "削除は保存にも反映される")

	# bind 前の取り込みは bind で保存される。
	var late := PhiAppraisal.new(PhiAppraisal.KIND_ITEM, TEST_DIR)
	late.stamp_override = "2026/12/04 22:00"
	_feed(late, _armor_block())
	late.flush()
	check(late.count() == 1, "bind 前でも取り込める")
	late.bind("Hanako")
	var late2 := PhiAppraisal.new(PhiAppraisal.KIND_ITEM, TEST_DIR)
	late2.bind("Hanako")
	check(not late2.entry("Iron Armor").is_empty(), "bind 前の取り込みが保存される")

	# ファイル名の無害化 (パス区切りを含む名前)。
	var odd := PhiAppraisal.new(PhiAppraisal.KIND_ITEM, TEST_DIR)
	odd.bind("A/B")
	check(odd.file_path().contains("A_B_item.json"), "キャラ名がファイル名用に無害化される")

	# -- (4) 窓: bind して一覧と詳細が出る --
	var fake := FakeTab.new()
	fake.item_store = item3
	fake.magic_store = magic2
	var win := PhiAppraisalWindow.new()
	win.setup_kind(PhiAppraisal.KIND_ITEM)
	check(win.list_title() == "アイテム鑑定リスト", "アイテム窓の題はアイテム鑑定リスト")
	win.bind("Taro", Callable(fake, "entries"), Callable(fake, "remove_entry"))
	check(win.shown_count() == 3, "窓の一覧に保存分が出る")
	check(win.detail_text().contains("鑑定日時:"), "窓の詳細に日時が出る")
	check(win.detail_text().contains("Fire Jewel"), "窓の詳細に全文が出る (名前順の先頭)")
	win.free()
	var mwin := PhiAppraisalWindow.new()
	mwin.setup_kind(PhiAppraisal.KIND_MAGIC)
	check(mwin.list_title() == "魔法鑑定リスト", "魔法窓の題は魔法鑑定リスト")
	mwin.bind("Taro", Callable(fake, "entries"), Callable(fake, "remove_entry"))
	check(mwin.shown_count() == 2, "魔法窓の一覧は魔法だけ")
	mwin.free()

	# -- (4) 登録: アクション・メニュー・パレット・アイコン --
	var detect := PhiActions.get_action("DetectList")
	check(not detect.is_empty(), "DetectList アクションがある")
	check(str(detect.get("caption", "")) == "アイテム鑑定リスト", "DetectList の表示名")
	check(PhiActions.kind_of("DetectList") == "detect-list", "DetectList の kind")
	var analyze := PhiActions.get_action("AnalyzeList")
	check(not analyze.is_empty(), "AnalyzeList アクションがある")
	check(str(analyze.get("caption", "")) == "魔法鑑定リスト", "AnalyzeList の表示名")
	check(PhiActions.kind_of("AnalyzeList") == "analyze-list", "AnalyzeList の kind")

	var tool_items: Array = []
	for menu in PhiActions.MENUS:
		if str(menu.get("name", "")) == "ツール":
			tool_items = menu.get("items", [])
	check(tool_items.has("DetectList"), "ツールメニューにアイテム鑑定リストがある")
	check(tool_items.has("AnalyzeList"), "ツールメニューに魔法鑑定リストがある")
	check(PhiActions.TOOLBAR.has("DetectList"), "コマンドパレットにアイテム鑑定リストがある")
	check(PhiActions.TOOLBAR.has("AnalyzeList"), "コマンドパレットに魔法鑑定リストがある")

	var buttons_dir := ""
	for cand in BUTTONS_CANDIDATES:
		if FileAccess.file_exists(cand.path_join("Index.txt")):
			buttons_dir = cand
			break
	check(not buttons_dir.is_empty(), "Mine スキンの Buttons が見つかる")
	check(FileAccess.file_exists(buttons_dir.path_join("DetectList.bmp")), "アイテム用アイコンがある")
	check(FileAccess.file_exists(buttons_dir.path_join("AnalyzeList.bmp")), "魔法用アイコンがある")
	var index_bytes := FileAccess.get_file_as_bytes(buttons_dir.path_join("Index.txt"))
	var index_text := index_bytes.get_string_from_ascii()
	check(index_text.contains("DetectList"), "Index.txt に DetectList がある")
	check(index_text.contains("AnalyzeList"), "Index.txt に AnalyzeList がある")

	_wipe_dir()
	print("stage147 checks=", _checks, " failures=", _failures)
	quit(1 if _failures > 0 else 0)


func _wipe_dir() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while not name.is_empty():
		if not dir.current_is_dir():
			dir.remove(name)
		name = dir.get_next()
	dir.list_dir_end()
