extends SceneTree
## 第175段の置換: 起動時の自動更新確認は常時 on。
## トグルメニュー (AutoUpdateCheck) と [Update] AutoCheck
## 設定は廃止し、旧 ini に AutoCheck=false が残っていても
## 無視して保存し直さない。手動「更新を確認」は残る。
## (ユーザー指示: メニュー不要・絶えず ON。アイコンが
## NOIMG だった項目自体が消える。)
##
## 使い方: godot --headless --path . -s tests/test_stage175.gd

var _failures := 0
var _checks := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func _initialize() -> void:
	# アクションとメニュー項目が無い。手動確認は残る。
	check(PhiActions.get_action("AutoUpdateCheck").is_empty(),
		"s175 toggle action removed")
	var in_any_menu := false
	var manual_in_tools := false
	for menu in PhiActions.MENUS:
		if "AutoUpdateCheck" in menu["items"]:
			in_any_menu = true
		if str(menu["name"]) == "ツール" \
				and "CheckUpdate" in menu["items"]:
			manual_in_tools = true
	check(not in_any_menu, "s175 toggle not in menus")
	check(not PhiActions.get_action("CheckUpdate").is_empty(),
		"s175 manual check remains")
	check(manual_in_tools, "s175 manual check in tools menu")
	for name in PhiActions.ACTIONS:
		check(str(PhiActions.get_action(name).get("kind", "")) \
			!= "auto-update-toggle", "s175 no toggle kind: " + name)
	# 設定にトグルが無く、保存しても AutoCheck を書かない。
	var cfg := PhiConfig.new()
	check(cfg.get("auto_update_check") == null,
		"s175 config toggle removed")
	var path := "user://stage175_test.ini"
	var old := ConfigFile.new()
	old.set_value("Update", "AutoCheck", false)
	check(old.save(path) == OK, "s175 write old ini")
	var cfg2 := PhiConfig.new()
	check(cfg2.load_file(path), "s175 load old ini")
	check(cfg2.save_file(path), "s175 save")
	var saved := ConfigFile.new()
	check(saved.load(path) == OK, "s175 reload saved ini")
	check(not saved.has_section_key("Update", "AutoCheck"),
		"s175 AutoCheck not written back")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	# 起動時の自動確認が設定で止まらない (main の配線)。
	var main_src := FileAccess.get_file_as_string(
		"res://scripts/main.gd")
	check("_start_auto_update_check()" in main_src,
		"s175 auto check started")
	check(not ("_config.auto_update_check" in main_src),
		"s175 auto check not gated by config")
	check(not ("auto-update-toggle" in main_src),
		"s175 toggle dispatch removed")
	print("stage175: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
