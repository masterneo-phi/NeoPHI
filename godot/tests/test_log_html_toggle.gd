extends SceneTree
## ログ保存形式 (HTML/テキスト) の UI トグルのテスト。
##
## 追加タスク (ユーザー承認、2026-11-29): 保存形式は設定値
## LogSaveHtml (既定 true=HTML) として存在するだけで、画面から
## 切り替える UI がなかった。表示メニューの「ログの保存先...」
## (LogSaveDir) の直後にチェック可能なトグル「ログをHTMLで保存」
## (LogSaveHtml) を置く (保存先の設定と一緒の場所、という
## ユーザー指定。保存先ダイアログは OS のフォルダ選択なので、
## その項目の直近に置くのが最も近い実現)。
##
## 検証すること:
## - メニューに LogSaveHtml 項目があり、LogSaveDir の直後にある。
## - チェック表示が現在の設定値と一致する。
## - メニューから切り替えると _config.log_save_html が反転し、
##   設定ファイルに保存され、読み直しても維持される (再起動相当)。
## - 実効形式: 設定値で PhiLogFile.save_buffer を呼ぶと、HTML の
##   時は .html、テキストの時は .log で保存される。
##
## 使い方: godot --headless --path . -s tests/test_log_html_toggle.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

var _failures := 0
var _checks := 0
var _main: Node = null
var _phase := 0
var _frames := 0
var _popup: PopupMenu = null
var _html_index := -1
var _html_id := -1
var _dir_index := -1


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


func _initialize() -> void:
	# タブは 1 つだけ復元されるセッションと、LogSaveHtml=true の
	# 設定を用意する (パスは必ず隔離する)。
	var fa := FileAccess.open("user://loghtml_tabs.ini", FileAccess.WRITE)
	fa.store_string("example.invalid\t20000\tLog Hero\tloghero01\n")
	fa.close()
	var cfg := ConfigFile.new()
	cfg.set_value("Log", "LogSaveHtml", true)
	cfg.set_value("Disp", "WindowWidth", 1600)
	cfg.set_value("Disp", "WindowHeight", 1200)
	cfg.save("user://loghtml_config.ini")
	var ps := load("res://main.tscn") as PackedScene
	_main = ps.instantiate()
	_main.set("_tab_session_path", "user://loghtml_tabs.ini")
	_main.set("_config_path", "user://loghtml_config.ini")
	root.add_child(_main)
	process_frame.connect(_on_frame)


func _find_items() -> void:
	for popup in _main.get("_menu_popups"):
		for i in popup.item_count:
			var meta: Variant = popup.get_item_metadata(i)
			if meta == null:
				continue
			if str(meta) == "LogSaveHtml":
				_popup = popup
				_html_index = i
				_html_id = popup.get_item_id(i)
			elif str(meta) == "LogSaveDir":
				_dir_index = i


func _config() -> PhiConfig:
	return _main.get("_config")


func _saved_value() -> Variant:
	## 設定ファイルに実際に書かれた LogSaveHtml を読み直す。
	var cfg := ConfigFile.new()
	if cfg.load("user://loghtml_config.ini") != OK:
		return null
	return cfg.get_value("Log", "LogSaveHtml", null)


func _reload_value() -> Variant:
	## 新しい PhiConfig で読み直す (再起動後の維持の確認)。
	var fresh := PhiConfig.new()
	fresh.load_file("user://loghtml_config.ini")
	return fresh.log_save_html


func _press_html_item() -> void:
	_main.call("_on_menu_id_pressed", _html_id, _popup)


func _on_frame() -> void:
	_frames += 1
	match _phase:
		0:
			if _frames >= 10:
				_find_items()
				_check(_popup != null, "表示メニューに LogSaveHtml 項目がある")
				_check(_dir_index >= 0, "LogSaveDir 項目がある")
				if _popup != null:
					_check_eq(_html_index, _dir_index + 1,
						"LogSaveHtml は保存先 (LogSaveDir) の直後にある")
					_check(_popup.is_item_checkable(_html_index),
						"LogSaveHtml 項目はチェック可能")
					_check_eq(_config().log_save_html, true,
						"初期設定は HTML (true)")
					_check(_popup.is_item_checked(_html_index),
						"初期チェック表示が設定値 (true) と一致")
				_phase = 1
				_frames = 0
		1:
			if _frames >= 2:
				# メニューから切り替える: true → false。
				_press_html_item()
				_phase = 2
				_frames = 0
		2:
			if _frames >= 3:
				_check_eq(_config().log_save_html, false,
					"トグルで log_save_html が false になる")
				_check(not _popup.is_item_checked(_html_index),
					"チェック表示が false に追随する")
				_check_eq(_saved_value(), false,
					"設定ファイルに LogSaveHtml=false が保存される")
				_check_eq(_reload_value(), false,
					"読み直しても false が維持される (再起動相当)")
				# 実効形式: テキストなら .log で保存される。
				var path_txt: String = PhiLogFile.save_buffer(
					"user://loghtml_out", "Log Hero",
					_config().log_save_html, ["テスト行"])
				_check(path_txt.ends_with(".log"),
					"テキスト形式では .log で保存される: " + path_txt)
				_phase = 3
				_frames = 0
		3:
			if _frames >= 2:
				# もう一度切り替える: false → true。
				_press_html_item()
				_phase = 4
				_frames = 0
		4:
			if _frames >= 3:
				_check_eq(_config().log_save_html, true,
					"再トグルで log_save_html が true に戻る")
				_check(_popup.is_item_checked(_html_index),
					"チェック表示が true に追随する")
				_check_eq(_saved_value(), true,
					"設定ファイルに LogSaveHtml=true が保存される")
				_check_eq(_reload_value(), true,
					"読み直しても true が維持される")
				var path_html: String = PhiLogFile.save_buffer(
					"user://loghtml_out", "Log Hero",
					_config().log_save_html, ["テスト行"])
				_check(path_html.ends_with(".html"),
					"HTML 形式では .html で保存される: " + path_html)
				print("test_log_html_toggle: ", _checks, " checks, ",
					_failures, " failures")
				quit(1 if _failures > 0 else 0)
