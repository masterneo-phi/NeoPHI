extends SceneTree
## 新規タブのフォントが小さくなる問題の再現・回帰テスト。
##
## 症状 (ユーザー実機報告、2026-11-29): 新しくタブを開くと
## (＋ボタン / キャラクターメニュー / 新規作成のいずれでも)
## タブ行のフォントが小さくなる。再起動で復元されたタブは
## 正常。名前の長さは無関係。
##
## 機構の読み: Main._apply_chrome_size() の早期リターンガード
## (size == _applied_font_size and chrome_size ==
## _applied_chrome_size) が、実行時生成されたタブのボタンへの
## MenuFontSize 適用を丸ごと飛ばす。起動時は _restore_tabs の
## 間 _active_tab() が null で _applied_* が立たないため、後の
## _activate_tab の一括適用が全ボタンに届く。実行時生成では、
## 生成時 (旧タブがアクティブ) も切替時 (新タブがアクティブ)
## も、倍率由来 size と chrome_size が適用済みの値と一致すると
## 両方とも飛び、新しいボタンはテーマ既定 (15) のまま残る。
##
## 再現条件: 固定倍率 (ZoomMode=1, ZoomFixed=4) にして、タブ
## 生成の前後で倍率由来 size が一切変わらない状態にする
## (窓が安定している通常利用でも、倍率が変わらなければ同じ)。
##
## 使い方: godot --headless --path . -s tests/test_tab_font.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

var _failures := 0
var _checks := 0
var _main: Node = null
var _phase := 0
var _frames := 0
var _restored: PhiCharacter = null
var _new_tab: PhiCharacter = null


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
	# 復元対象のタブを 1 つだけ置いたセッションと、固定倍率・
	# MenuFontSize=20 の設定を用意する (パスは必ず隔離する)。
	var fa := FileAccess.open("user://tabfont_tabs.ini", FileAccess.WRITE)
	fa.store_string("example.invalid\t20000\tRestored Hero\trestored01\n")
	fa.close()
	var cfg := ConfigFile.new()
	cfg.set_value("Disp", "MenuFontSize", 20)
	cfg.set_value("Disp", "WindowWidth", 1600)
	cfg.set_value("Disp", "WindowHeight", 1200)
	cfg.set_value("Map", "ZoomMode", 1)
	cfg.set_value("Map", "ZoomFixed", 4)
	cfg.save("user://tabfont_config.ini")
	var ps := load("res://main.tscn") as PackedScene
	_main = ps.instantiate()
	_main.set("_tab_session_path", "user://tabfont_tabs.ini")
	_main.set("_config_path", "user://tabfont_config.ini")
	root.add_child(_main)
	process_frame.connect(_on_frame)


func _menu_size() -> int:
	var config: PhiConfig = _main.get("_config")
	return config.menu_font_size


func _entry_for(tab: PhiCharacter) -> Dictionary:
	for entry in _main.get("_tab_buttons"):
		if entry["tab"] == tab:
			return entry
	return {}


func _check_button(tab: PhiCharacter, label: String) -> void:
	var entry := _entry_for(tab)
	_check(not entry.is_empty(), label + ": tab row entry exists")
	if entry.is_empty():
		return
	var button := entry["button"] as Button
	var close := entry["close"] as Button
	print(label, ": button override=", button.has_theme_font_size_override("font_size"),
		" effective=", button.get_theme_font_size("font_size"),
		" close override=", close.has_theme_font_size_override("font_size"),
		" effective=", close.get_theme_font_size("font_size"))
	_check(button.has_theme_font_size_override("font_size"),
		label + ": tab button has font_size override")
	_check_eq(button.get_theme_font_size("font_size"), _menu_size(),
		label + ": tab button font size is MenuFontSize")
	_check(close.has_theme_font_size_override("font_size"),
		label + ": close button has font_size override")
	_check_eq(close.get_theme_font_size("font_size"), _menu_size(),
		label + ": close button font size is MenuFontSize")


func _check_content(tab: PhiCharacter, other: PhiCharacter, label: String) -> void:
	# 中身の文字は、同じ倍率・同じ設定のタブ同士で一致するのが
	# 不変条件 (復元タブが正常な基準)。
	_check_eq(tab.get("_applied_size"), other.get("_applied_size"),
		label + ": content applied size matches restored tab")
	_check_eq(tab.log_view.get_theme_font_size("normal_font_size"),
		other.log_view.get_theme_font_size("normal_font_size"),
		label + ": log font size matches restored tab")
	_check_eq(tab.input_box.get_theme_font_size("font_size"),
		other.input_box.get_theme_font_size("font_size"),
		label + ": input font size matches restored tab")
	_check_eq(tab.map_view.zoom, other.map_view.zoom,
		label + ": map zoom matches restored tab")


func _on_frame() -> void:
	_frames += 1
	match _phase:
		0:
			if _frames >= 10:
				var tabs: Array = _main.get("_tabs")
				if tabs.size() >= 1:
					_restored = tabs[0]
				_check(_restored != null, "restored tab exists")
				print("restored zoom=", _restored.map_view.zoom,
					" applied=", _main.get("_applied_font_size"),
					"/", _main.get("_applied_chrome_size"),
					" menu=", _menu_size())
				_check_button(_restored, "restored tab")
				# 実行時のタブ生成 (キャラクター接続と同じ順序:
				# 生成 → アクティブ化 → 名前付け)。
				_new_tab = _main.call("_create_tab")
				_new_tab.host = "example.invalid"
				_new_tab.port = 20000
				_main.call("_activate_tab", _new_tab)
				_new_tab.set_restored_name("Brand New Tab")
				_phase = 1
				_frames = 0
		1:
			if _frames >= 6:
				_check_button(_new_tab, "new tab")
				_check_content(_new_tab, _restored, "new tab")
				# タブを行き来しても直らないこと (恒常性) も見る。
				_main.call("_activate_tab", _restored)
				_main.call("_activate_tab", _new_tab)
				_phase = 2
				_frames = 0
		2:
			if _frames >= 3:
				_check_button(_new_tab, "new tab after re-switch")
				# 設定で MenuFontSize を変えたら、生成済みのタブも
				# 含めて全ボタンに新しい大きさが行き渡ること。
				var config: PhiConfig = _main.get("_config")
				config.menu_font_size = 24
				_main.call("_apply_chrome_size")
				_phase = 3
				_frames = 0
		3:
			if _frames >= 3:
				_check_button(_restored, "restored tab after MenuFontSize change")
				_check_button(_new_tab, "new tab after MenuFontSize change")
				print("test_tab_font: ", _checks, " checks, ", _failures, " failures")
				quit(1 if _failures > 0 else 0)
