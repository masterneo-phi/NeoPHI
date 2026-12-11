extends SceneTree
## 第149段のテスト: unew.ini のサーバー取得。
## 取得したバイト列の検証(壊れた内容でローカルを上書きしない)、
## 保存先の決定(既存の場所 / 無ければ Config/unew.ini)、
## CP932 バイトの保持、更新検出(未取得は更新に数えない)を
## ネットワーク無しで検証する。取得自体は main/panel の
## HTTPRequest が担い、ここでは純粋ロジックだけを見る。
##
## 使い方: godot --headless --path . -s tests/test_stage149.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

var _failures := 0
var _checks := 0
var _work := ""


func _check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func _check_eq(a: Variant, b: Variant, label: String) -> void:
	_checks += 1
	if a != b:
		_failures += 1
		printerr("FAIL: ", label, " (got ", str(a), ", want ", str(b), ")")


func _ini_bytes() -> PackedByteArray:
	var text := "[Config]\r\nTitleHead=\"Ra\"\r\n\r\n"
	text += "[Schedule8]\r\nTitle=\"Chara(Tofup)\"\r\nURL=\"http://www.tofup.net/chara_tofup.lzh\"\r\nexOption=\"-m1 chara\\ *.*\"\r\nDate=\"Fri, 11 Dec 2026 06:17:05 GMT\"\r\nMemo=\r\n\r\n"
	text += "[Schedule14]\r\nURL=\"http://www.tofup.net/bgm_tofup.lzh\"\r\ntitle=\"Bgm(Tofup)\"\r\nexOption=\"-m1 sound\\bgm\\ *.*\"\r\nDate=\"Fri, 11 Dec 2026 06:25:30 GMT\"\r\nMemo=\r\n"
	return text.to_utf8_buffer()


func _initialize() -> void:
	_work = "/tmp/neophi-stage149-" + str(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(_work)
	_test_validate()
	_test_save_and_updates()
	_test_reject_keeps_local()
	print("test_stage149: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)


func _test_validate() -> void:
	_check(PhiUnew.is_valid_ini_bytes(_ini_bytes()), "valid ini")
	_check(not PhiUnew.is_valid_ini_bytes(PackedByteArray()), "empty ng")
	_check(not PhiUnew.is_valid_ini_bytes("<html><body>404 Not Found</body></html>".to_utf8_buffer()), "html ng")
	_check(not PhiUnew.is_valid_ini_bytes("[Config]\r\nTitleHead=\"Ra\"\r\n".to_utf8_buffer()), "no schedule ng")
	_check(not PhiUnew.is_valid_ini_bytes("[Schedule1]\r\nTitle=\"x\"\r\n".to_utf8_buffer()), "no url/date ng")
	var big := PackedByteArray()
	big.resize(PhiUnew.INI_MAX_BYTES + 1)
	_check(not PhiUnew.is_valid_ini_bytes(big), "too big ng")
	_check_eq(PhiUnew.UNEW_URL, "https://www.tofup.net/unew.ini", "unew url")


func _test_save_and_updates() -> void:
	var root := _work + "/root1"
	DirAccess.make_dir_recursive_absolute(root)
	var record := {"chara_tofup.lzh": "Sat, 09 Jan 2010 16:44:20 GMT"}
	var applied := PhiUnew.apply_fetched_ini(_ini_bytes(), [root], record)
	_check(bool(applied["ok"]), "apply ok")
	_check_eq(str(applied["path"]), root + "/Config/unew.ini", "default save path")
	_check_eq((applied["items"] as Array).size(), 2, "items count")
	# 記録のある chara だけが更新。未取得の bgm は数えない。
	var updates: Array = applied["updates"]
	_check_eq(updates.size(), 1, "updates count")
	if updates.size() == 1:
		_check_eq(str((updates[0] as Dictionary)["title"]), "Chara(Tofup)", "update title")
	# 保存されたバイト列が取得したものと完全一致(CP932 保持)。
	_check(FileAccess.get_file_as_bytes(root + "/Config/unew.ini") == _ini_bytes(), "bytes preserved")
	# 既存の unew.ini がある場所へ上書きする(ルート直下優先)。
	var root2 := _work + "/root2"
	DirAccess.make_dir_recursive_absolute(root2 + "/Config")
	var f := FileAccess.open(root2 + "/unew.ini", FileAccess.WRITE)
	f.store_string("old")
	f.close()
	var applied2 := PhiUnew.apply_fetched_ini(_ini_bytes(), [root2], {})
	_check(bool(applied2["ok"]), "apply2 ok")
	_check_eq(str(applied2["path"]), root2 + "/unew.ini", "existing path kept")
	_check_eq((applied2["updates"] as Array).size(), 0, "no record no updates")
	# 記録が最新なら更新なし。
	var fresh := {
		"chara_tofup.lzh": "Fri, 11 Dec 2026 06:17:05 GMT",
		"bgm_tofup.lzh": "Fri, 11 Dec 2026 06:25:30 GMT",
	}
	var applied3 := PhiUnew.apply_fetched_ini(_ini_bytes(), [root], fresh)
	_check_eq((applied3["updates"] as Array).size(), 0, "up to date no updates")


func _test_reject_keeps_local() -> void:
	var root := _work + "/root3"
	DirAccess.make_dir_recursive_absolute(root + "/Config")
	var f := FileAccess.open(root + "/Config/unew.ini", FileAccess.WRITE)
	f.store_buffer(_ini_bytes())
	f.close()
	var bad := PhiUnew.apply_fetched_ini("<html>error</html>".to_utf8_buffer(), [root], {})
	_check(not bool(bad["ok"]), "bad apply ng")
	_check(FileAccess.get_file_as_bytes(root + "/Config/unew.ini") == _ini_bytes(), "local untouched")
	var no_root := PhiUnew.apply_fetched_ini(_ini_bytes(), [], {})
	_check(not bool(no_root["ok"]), "no roots ng")
