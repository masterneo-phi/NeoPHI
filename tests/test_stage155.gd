extends SceneTree
## 第155段のテスト: グラフィックスフォルダの探索拡大。
## - macOS の App Translocation 等で実行ファイルの隣が見えない
##   場合でも、ダウンロード等の置き場所の1段下 (zip 展開形) から
##   chip_* / chara_* / Skins を見つけられる。
## - 見つからない時の案内文に、直し方と隔離機能の説明が出る。
##
## 使い方: godot --headless --path . -s tests/test_stage155.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

const Main := preload("res://scripts/main.gd")

var _checks := 0
var _failures := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func check_eq(a: Variant, b: Variant, label: String) -> void:
	_checks += 1
	if a != b:
		_failures += 1
		printerr("FAIL: ", label, " (got ", str(a), ", want ", str(b), ")")


func _initialize() -> void:
	_run.call_deferred()


func _mkdir(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(path)


func _copy(src: String, dst: String) -> void:
	var data := FileAccess.get_file_as_bytes(src)
	var f := FileAccess.open(dst, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()


func _run() -> void:
	var base := "/tmp/neophi-stage155"
	OS.execute("rm", ["-rf", base])
	# zip を Downloads へ展開した形を再現する。
	var home := base + "/home"
	var bundle := home + "/Downloads/NeoPHI-v080"
	_mkdir(bundle + "/chip_tofup")
	_mkdir(bundle + "/chara_tofup")
	_mkdir(bundle + "/Skins/Mine/chip")
	_mkdir(home + "/Downloads/aaa-other/chip_tofup")
	var chip_src := OS.get_environment("HOME") \
		+ "/workspace/phi-option-data/chip_tofup/default.bmp"
	_copy(chip_src, bundle + "/chip_tofup/default.bmp")
	_copy(chip_src, bundle + "/Skins/Mine/chip/Default.bmp")
	var chara_src := ""
	var chara_dir := DirAccess.open(OS.get_environment("HOME")
		+ "/workspace/phi-option-data/chara_tofup")
	if chara_dir != null:
		chara_dir.list_dir_begin()
		var entry := chara_dir.get_next()
		while entry != "":
			if entry.to_lower().ends_with(".bmp"):
				chara_src = OS.get_environment("HOME") \
					+ "/workspace/phi-option-data/chara_tofup/" + entry
				break
			entry = chara_dir.get_next()
		chara_dir.list_dir_end()
	check(not chara_src.is_empty(), "sample chara bmp exists")
	_copy(chara_src, bundle + "/chara_tofup/testchara.bmp")

	# 隔離された .app の実行パスでは、隣のフォルダは土台に入らない。
	var exe := "/private/var/folders/xx/AppTranslocation/NeoPHI.app/Contents/MacOS/NeoPHI"
	var primary := Main.primary_asset_bases(exe, home)
	check_eq(Main.find_asset_dir_in("chip_tofup", primary), "",
		"translocated exe cannot see bundle graphics")
	# よくある置き場所の探索では、展開フォルダの中が見つかる。
	var common := Main.expand_asset_bases(Main.common_asset_roots(home))
	check(common.has(bundle), "expanded bases include bundle folder")
	check_eq(Main.find_asset_dir_in("chip_tofup", common),
		bundle + "/chip_tofup",
		"chip pack found under Downloads bundle (NeoPHI folder first)")
	check_eq(Main.find_asset_dir_in("chara_tofup", common),
		bundle + "/chara_tofup", "chara pack found under Downloads bundle")
	check_eq(GameAssets.find_philly_root("Mine", common), bundle,
		"skin root found under Downloads bundle")

	# 見つけたフォルダで実際に絵が読める (色の塊にならない)。
	var assets := GameAssets.new()
	var chip_dirs: Array[String] = [bundle + "/chip_tofup"]
	var chara_dirs: Array[String] = [bundle + "/chara_tofup"]
	var roots: Array[String] = [bundle]
	assets.setup(roots, chip_dirs, chara_dirs, "Mine")
	check(assets.chip("") != null, "default chip sheet loads")
	check(assets.chip("NoSuchMapset") != null,
		"unknown mapset falls back to default chip sheet")
	check(assets.chara("testchara", "testchara", 0x01) != null,
		"chara graphic loads")

	# 案内文: 通常時と隔離起動時。
	var text := Main.assets_warning_text("警告", "/Applications/NeoPHI.app/Contents/MacOS/NeoPHI")
	check(text.contains("色の塊"), "warning explains color blocks")
	check(text.contains("同じフォルダに展開"), "warning explains extraction")
	check(not text.contains("App Translocation"),
		"no translocation note on normal launch")
	text = Main.assets_warning_text("警告", exe)
	check(text.contains("App Translocation"),
		"translocation note on quarantined launch")
	check(text.contains("Finder"), "translocation fix explained")

	print("test_stage155: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
