extends SceneTree
## 第175段: 起動時の自動更新確認の無効化 (SignPath 申請準備)。
## 既定 on、[Update] AutoCheck で保存・読み込みでき、ツール
## メニューにトグルがある。手動「更新を確認」は残る。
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
	var cfg := PhiConfig.new()
	check(cfg.auto_update_check, "s175 default on")
	cfg.auto_update_check = false
	var path := "user://stage175_test.ini"
	check(cfg.save_file(path), "s175 save")
	var cfg2 := PhiConfig.new()
	check(cfg2.load_file(path), "s175 load")
	check(not cfg2.auto_update_check, "s175 off persists")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var action := PhiActions.get_action("AutoUpdateCheck")
	check(not action.is_empty(), "s175 action exists")
	check(str(action.get("kind", "")) == "auto-update-toggle", "s175 action kind")
	check(not PhiActions.get_action("CheckUpdate").is_empty(), "s175 manual check remains")
	var in_tools := false
	for menu in PhiActions.MENUS:
		if str(menu["name"]) == "ツール" and "AutoUpdateCheck" in menu["items"]:
			in_tools = true
	check(in_tools, "s175 in tools menu")
	print("stage175: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
