extends SceneTree
## 第153段: 鑑定データベースのインポート/エクスポート/マージ。
## - 鑑定時に世界名・エリア名を記録する (Philly は魔法鑑定で
##   世界名・エリア名・日付・備考を 魔法リスト.udt へ追記する)。
## - 1件ごとにメモ (備考) を書き込め、再鑑定でも消えない。
## - Philly CsvDatabase 形式 (cp932 CSV、魔法/武器/防具/アクセ
##   リスト、.udt) と互換に読み書きでき、JSON でも交換できる。
## - マージは新しい方/既存/上書きのポリシーで衝突を解決する。
##
## 使い方: godot --headless --path . -s tests/test_stage153.gd

var _checks := 0
var _failures := 0
const TEST_DIR := "user://stage153_test"


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func _pad31(s: String) -> String:
	return s + " ".repeat(maxi(0, 31 - s.length()))


func _weapon(name: String, atp: int) -> Array:
	return [
		"  Name  : " + _pad31(name) + "   Wp  : 10 ",
		"  Type  : Weapon         ",
		"        : Mithril        ",
		"        : Blade          ",
		"   Fn   : Fire",
		"   ATP  : %d " % atp,
		"          attack to FORE LEFT ",
		"   ER   : 25%",
		" Effect : burn           ",
		"   S.E. : Power          ",
	]


func _armor(name: String) -> Array:
	return [
		"  Name  : " + _pad31(name) + "   Wp  : 20 ",
		"  Type  : Armor          ",
		"        : Steel          ",
		"        : Plate          ",
		"   Fn   : Earth",
		"   ATP  :  0 ",
		"          not weapon",
		"   DFP  : 40%  MRP  : 10% ",
	]


func _magic(name: String, power: int) -> Array:
	return [
		"  Spell : " + _pad31(name) + " ",
		"  Power : %3d" % power,
		"  Fn    : " + _pad31("Fire") + " ",
		" Effect : " + _pad31("Hp damage") + " ",
	]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var dir := ProjectSettings.globalize_path(TEST_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))

	# -- 世界名・エリア名とメモ --
	var item := PhiAppraisal.new(PhiAppraisal.KIND_ITEM, TEST_DIR)
	item.bind("Taro")
	item.stamp_override = "2026/12/15 10:00"
	item.set_context("CUBE", "第1層")
	for line in _weapon("Flame Sword", 30):
		item.feed_line(line)
	item.flush()
	var e := item.entry("Flame Sword")
	check(str(e.get("world", "")) == "CUBE", "鑑定時に世界名を記録")
	check(str(e.get("area", "")) == "第1層", "鑑定時にエリア名を記録")
	check(item.set_note("Flame Sword", "ボス戦で入手\n要再鑑定"), "メモを書ける")
	# 再鑑定してもメモは消えず、場所と性能は最新になる。
	item.stamp_override = "2026/12/15 11:00"
	item.set_context("Murder Club", "書斎")
	for line in _weapon("Flame Sword", 32):
		item.feed_line(line)
	item.flush()
	e = item.entry("Flame Sword")
	check(str(e.get("note", "")) == "ボス戦で入手\n要再鑑定", "再鑑定でメモが残る")
	check(str(e.get("world", "")) == "Murder Club", "再鑑定で場所が最新になる")
	check(str(e.get("text", "")).contains("ATP  : 32"), "再鑑定で全文が最新になる")

	for line in _armor("Iron Armor"):
		item.feed_line(line)
	item.flush()

	# -- Philly 形式フォルダ書き出し (武器/防具/アクセ) --
	var out_dir := dir.path_join("philly_out")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var r := item.export_philly_to_dir(out_dir)
	check(bool(r.get("ok", false)) and int(r.get("written", 0)) == 2,
			"Philly形式で2件書き出す")
	var weapon_csv := Cp932.decode(FileAccess.get_file_as_bytes(
			out_dir.path_join("武器リスト.csv")))
	check(weapon_csv.begins_with("CsvDatabase,項目名,compare\r\n"),
			"武器リストは CsvDatabase ヘッダ")
	check(weapon_csv.contains("名前,Wp,種別,材質,武器種,属性,ATP,攻撃方向,ER,Effect,S.E.,世界,地名,登録日時,備考"),
			"武器リストの項目名が Philly どおり")
	check(weapon_csv.contains('"Flame Sword",10,Weapon,Mithril,Blade,Fire,32,"FORE LEFT",25,burn,Power,"Murder Club",書斎,2026/12/15'),
			"武器行に性能と世界・地名・日付が入る")
	check(weapon_csv.contains("ボス戦で入手\\n要再鑑定"),
			"メモは備考に \\n 形式で入る")
	check(FileAccess.file_exists(out_dir.path_join("防具リスト.csv")),
			"防具リストも書く")
	check(FileAccess.file_exists(out_dir.path_join("アクセリスト.csv")),
			"アクセリストも書く (空でもヘッダつき)")

	# -- Philly CSV の取り込みとマージ --
	var other := PhiAppraisal.new(PhiAppraisal.KIND_ITEM, TEST_DIR)
	other.bind("Hanako")
	var stats := other.import_from_file(out_dir.path_join("武器リスト.csv"))
	check(int(stats.get("added", 0)) == 1, "Philly武器CSVを取り込める")
	var oe := other.entry("Flame Sword")
	check(str(oe.get("world", "")) == "Murder Club"
			and str(oe.get("area", "")) == "書斎", "取り込みで世界・地名が残る")
	check(str(oe.get("note", "")) == "ボス戦で入手\n要再鑑定",
			"取り込みで備考がメモに戻る")
	check(str(oe.get("text", "")).contains("  Type  : Weapon"),
			"取り込みで鑑定全文を組み立て直す")
	stats = other.import_from_file(out_dir.path_join("武器リスト.csv"))
	check(int(stats.get("duplicates", 0)) == 1
			and int(stats.get("added", 0)) == 0, "同じCSVの再取り込みは重複")

	# 衝突ポリシー: 古いデータは newer では入らず、overwrite では入る。
	var old_json := dir.path_join("old.json")
	var f := FileAccess.open(old_json, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 2, "kind": "item", "entries": [
		{"name": "Flame Sword", "text": "\n".join(_weapon("Flame Sword", 1)),
				"date": "2020/01/01 00:00", "world": "旧世界",
				"area": "旧地名", "note": ""}]}))
	f.close()
	stats = other.import_from_file(old_json, PhiAppraisal.MERGE_NEWER)
	check(int(stats.get("updated", 0)) == 0
			and str(other.entry("Flame Sword").get("world", "")) == "Murder Club",
			"newer では古いデータで上書きしない")
	stats = other.import_from_file(old_json, PhiAppraisal.MERGE_OVERWRITE)
	check(int(stats.get("updated", 0)) == 1, "overwrite では上書きする")
	check(str(other.entry("Flame Sword").get("note", "")) != "",
			"空のメモで既存メモを消さない")

	# -- 魔法: Philly 魔法リストと .udt --
	var magic := PhiAppraisal.new(PhiAppraisal.KIND_MAGIC, TEST_DIR)
	magic.bind("Taro")
	magic.stamp_override = "2026/12/15 12:00"
	magic.set_context("グラン", "王都 Rohan")
	for line in _magic("Fire ball", 30):
		magic.feed_line(line)
	magic.set_note("Fire ball", "主力")
	var magic_csv_path := dir.path_join("魔法リスト.csv")
	r = magic.export_to_file(magic_csv_path)
	check(bool(r.get("ok", false)), "魔法CSVを書き出せる")
	var magic_csv := Cp932.decode(FileAccess.get_file_as_bytes(magic_csv_path))
	check(magic_csv.contains("名前,威力,属性,効果,世界,地名,登録日時,備考"),
			"魔法リストの項目名が Philly どおり")
	check(magic_csv.contains('"Fire ball",30,Fire,"Hp damage",グラン,"王都 Rohan",2026/12/15,主力'),
			"魔法行に世界・地名・日付・備考が入る")
	# Philly 本体が追記する .udt (ヘッダ無し) を取り込める。
	var udt_path := dir.path_join("魔法リスト.udt")
	f = FileAccess.open(udt_path, FileAccess.WRITE)
	f.store_buffer(Cp932.encode(
			"Heal,10,Water,Hp heal,フォーチュン,燦光洞,2026/12/01,回復役\r\n"))
	f.close()
	stats = magic.import_from_file(udt_path)
	check(int(stats.get("added", 0)) == 1, "Philly .udt を取り込める")
	check(str(magic.entry("Heal").get("area", "")) == "燦光洞",
			".udt の地名が残る")
	check(str(magic.entry("Heal").get("note", "")) == "回復役",
			".udt の備考がメモになる")
	# アイテム用ファイルは魔法側に入らない。
	stats = magic.import_from_file(out_dir.path_join("武器リスト.csv"))
	check(int(stats.get("added", 0)) == 0 and str(stats.get("error", "")) != "",
			"アイテムCSVは魔法リストに入らない")

	# -- JSON 交換 (全文・メモつき) --
	var json_path := dir.path_join("items.json")
	r = item.export_to_file(json_path)
	check(bool(r.get("ok", false)) and int(r.get("written", 0)) == 2,
			"JSONで書き出せる")
	var third := PhiAppraisal.new(PhiAppraisal.KIND_ITEM, TEST_DIR)
	third.bind("Jiro")
	stats = third.import_from_file(json_path)
	check(int(stats.get("added", 0)) == 2, "JSONを取り込んでマージできる")
	check(str(third.entry("Flame Sword").get("note", "")) != "",
			"JSONでもメモが残る")

	# -- 窓: メモ欄と詳細の場所表示 --
	var win := PhiAppraisalWindow.new()
	root.add_child(win)
	win.setup_kind(PhiAppraisal.KIND_ITEM)
	var note_saved := {}
	win.bind("Taro",
			func(kind: String) -> Array: return item.entries_sorted(),
			func(kind: String, name: String) -> void: item.remove(name),
			func(kind: String, name: String, note: String) -> bool:
				note_saved[name] = note
				return item.set_note(name, note),
			Callable(), Callable(), Callable())
	check(win.detail_text().contains("場所:"), "窓の詳細に場所が出る")
	win._memo_edit.text = "窓から書いたメモ"
	win._memo_dirty = true
	win._save_memo_if_dirty()
	check(note_saved.values().has("窓から書いたメモ"),
			"窓のメモ欄から保存できる")
	check(str(item.entry("Flame Sword").get("note", "")) == "窓から書いたメモ",
			"メモがストアに残る")
	win.queue_free()

	# 同名でも性能が違う魔法は別件として残る (Philly compare 列)。
	var variants := PhiAppraisal.new(PhiAppraisal.KIND_MAGIC, TEST_DIR)
	variants.bind("Variant")
	for pw in [1, 5, 20]:
		for line in _magic("Life Energy spell up", pw):
			variants.feed_line(line)
	check(variants.count() == 3, "同名・威力違いの魔法は別件で残る")

	print("test_stage153: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
