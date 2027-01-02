extends SceneTree
## 第177段: Philly 差分項目。
## 1 鑑定リストのソートボタン (安定ソート重ねがけ・履歴・リセット)
## 2 タブフラッシュ / FlashRegexp.ini
## 3 NotFlashRegexp.ini (Flash より優先)
## 4 ログ削除フィルタ (LogDeleteRegexp.ini、実装済みの確認)
## 5 ログ保存場所 (ログフォルダ / キャラフォルダ)
## 6 SoundRegexp / SoundFile (実装済みの確認、URL 値)
## 7 音声 URL 再生 (/*snd=URL*/ タグ、キャッシュ、上限)

const Main := preload("res://scripts/main.gd")

var _checks := 0
var _failures := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("FAIL: ", label)


func _names(entries: Array) -> Array:
	var out: Array = []
	for e in entries:
		out.append(str(e["name"]))
	return out


func _magic(name: String, fn: String, effect: String, world: String,
		area: String, date: String) -> Dictionary:
	return {"id": name, "name": name,
			"text": "  Spell : %s \n  Power : 10 \n  Fn    : %s \n Effect : %s " % [name, fn, effect],
			"date": date, "world": world, "area": area, "note": ""}


func _wav_bytes() -> PackedByteArray:
	## 最小の PCM16 モノラル WAV (8000Hz、無音16サンプル)。
	var data := PackedByteArray()
	data.resize(44 + 32)
	data.encode_u32(0, 0x46464952) # RIFF
	data.encode_u32(4, 36 + 32)
	data.encode_u32(8, 0x45564157) # WAVE
	data.encode_u32(12, 0x20746d66) # "fmt "
	data.encode_u32(16, 16)
	data.encode_u16(20, 1) # PCM
	data.encode_u16(22, 1) # mono
	data.encode_u32(24, 8000)
	data.encode_u32(28, 16000)
	data.encode_u16(32, 2)
	data.encode_u16(34, 16)
	data.encode_u32(36, 0x61746164) # data
	data.encode_u32(40, 32)
	return data


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# -- 1. 鑑定ソート -------------------------------------------------
	var base: Array = [
		_magic("a", "water", "a-effect", "W1", "town", "2026-01-03"),
		_magic("bb", "fire", "z-effect", "W2", "cave", "2026-01-02"),
		_magic("ccc", "fire", "m-effect", "W1", "cave", "2026-01-01"),
		_magic("dd", "", "", "", "", ""),
	]
	var by_world := PhiAppraisal.sort_entries(base, PhiAppraisal.KIND_MAGIC, "world")
	check(_names(by_world) == ["a", "ccc", "bb", "dd"],
			"sort by world, empty last, stable")
	# 重ねがけ: 世界順の結果へ属性順を重ねると、同属性 (fire)
	# の中は世界順の並び (ccc が bb より先) が残る。
	var stacked := PhiAppraisal.sort_entries(by_world, PhiAppraisal.KIND_MAGIC, "attribute")
	check(_names(stacked) == ["ccc", "bb", "a", "dd"],
			"stacked sort keeps previous order on ties")
	check(_names(PhiAppraisal.sort_entries(base, PhiAppraisal.KIND_MAGIC, "length"))
			== ["a", "bb", "dd", "ccc"], "sort by name length")
	check(_names(PhiAppraisal.sort_entries(base, PhiAppraisal.KIND_MAGIC, "effect"))
			== ["a", "ccc", "bb", "dd"], "sort by effect")
	check(_names(PhiAppraisal.sort_entries(base, PhiAppraisal.KIND_MAGIC, "area"))
			== ["bb", "ccc", "a", "dd"], "sort by area")
	check(_names(PhiAppraisal.sort_entries(base, PhiAppraisal.KIND_MAGIC, "date"))
			== ["ccc", "bb", "a", "dd"], "sort by date, empty last")
	check(_names(PhiAppraisal.sort_entries(base, PhiAppraisal.KIND_MAGIC, "name"))
			== ["a", "bb", "ccc", "dd"], "sort by name")
	check(_names(base) == ["a", "bb", "ccc", "dd"], "sort does not mutate input")
	# 世界ソートは世界名だけを見る。同世界でエリア名が逆順でも
	# エリアで並び替えず、元の並び (安定ソート) が残る。
	var same_world: Array = [
		_magic("m1", "fire", "e", "SameWorld", "zzz-area", "2026-01-01"),
		_magic("m2", "fire", "e", "SameWorld", "aaa-area", "2026-01-02"),
		_magic("m3", "fire", "e", "AWorld", "zzz-area", "2026-01-03"),
	]
	check(_names(PhiAppraisal.sort_entries(same_world,
			PhiAppraisal.KIND_MAGIC, "world")) == ["m3", "m1", "m2"],
			"magic world sort ignores area name")
	check(_names(PhiAppraisal.sort_entries(same_world,
			PhiAppraisal.KIND_ITEM, "world")) == ["m3", "m1", "m2"],
			"item world sort ignores area name")
	# アイテム側も属性 (Fn) / 効果 (Effect) で並ぶ。
	var items: Array = [
		{"id": "1", "name": "sword", "date": "", "world": "", "area": "", "note": "",
				"text": "  Name  : sword   Wp  : 10 \n  Type  : weapon \n        : steel \n        : sword \n   Fn   : fire \n   ATP  : 5 \n Effect : burn"},
		{"id": "2", "name": "axe", "date": "", "world": "", "area": "", "note": "",
				"text": "  Name  : axe   Wp  : 10 \n  Type  : weapon \n        : iron \n        : axe \n   Fn   : ice \n   ATP  : 5 \n Effect : freeze"},
	]
	check(_names(PhiAppraisal.sort_entries(items, PhiAppraisal.KIND_ITEM, "attribute"))
			== ["sword", "axe"], "item sort by attribute (Fn)")
	check(_names(PhiAppraisal.sort_entries(items, PhiAppraisal.KIND_ITEM, "effect"))
			== ["sword", "axe"], "item sort by effect (Effect)")

	# 窓のボタン経路 (履歴・リセット)。
	var window := PhiAppraisalWindow.new()
	root.add_child(window)
	window.setup_kind(PhiAppraisal.KIND_MAGIC)
	window.bind("Tester", func(_kind: String) -> Array: return base.duplicate(),
			func(_kind: String, _id: String) -> void: pass)
	check(window.shown_names() == ["a", "bb", "ccc", "dd"],
			"window default name order")
	check(window.sort_history_text() == "並び: 名前順", "window history default")
	window.apply_sort("world")
	window.apply_sort("attribute")
	check(window.shown_names() == ["ccc", "bb", "a", "dd"],
			"window stacked sort")
	check(window.sort_history_text() == "並び: 世界→属性", "window history text")
	window.reset_sort()
	check(window.shown_names() == ["a", "bb", "ccc", "dd"],
			"window reset to name order")
	check(window.sort_history().is_empty(), "window history cleared")
	window.queue_free()

	# -- 2/3. フラッシュ判定 -------------------------------------------
	var rules := PhiFlashRules.new()
	rules.load_texts("説明文\n/合図ワード/\n",
			"説明文\n/^(?:\\/\\*.*?\\*\\/)?DM >/\n")
	check(rules.flash_pattern_count() == 1, "flash pattern loaded")
	check(rules.not_flash_pattern_count() == 1, "not-flash pattern loaded")
	check(rules.matches_not_flash("DM > 攻撃した"), "not-flash DM line")
	check(rules.matches_not_flash("/*c*/DM > 攻撃した"),
			"not-flash DM line with tag prefix")
	check(not rules.matches_not_flash("x DM > 攻撃した"),
			"not-flash anchored")
	# FlashRegexp 合致は前面でも点滅。NotFlash が優先。
	check(rules.should_flash("合図ワードです", true, false, false),
			"flash word flashes even when focused")
	check(not rules.should_flash("DM > 合図ワード", false, true, true),
			"not-flash beats flash word")
	# 既定: 窓が前面でない時はタブ・種類で絞らず全部点滅
	# (2027-01-02「ベースで全部フラッシュ」)。
	check(rules.should_flash("通常行", false, true, false),
			"background tab line flashes when unfocused")
	check(rules.should_flash("発言", false, false, true),
			"important line flashes when unfocused")
	check(rules.should_flash("通常行", false, false, false),
			"active tab normal line flashes when unfocused")
	check(rules.should_flash("Bot > こんにちは", false, false, false),
			"bot line flashes when unfocused")
	check(not rules.should_flash("通常行", true, false, false),
			"active tab normal line does not flash when focused")
	check(not rules.should_flash("発言", true, true, true),
			"focused window normal rule does not flash")
	check(not rules.should_flash("", false, false, false),
			"empty line does not flash")
	check(not rules.should_flash("DM > 攻撃した", false, true, false),
			"not-flash suppresses background flash")
	check(not rules.should_flash("DM > 攻撃した", false, false, false),
			"not-flash suppresses base flash")
	# 設定ファイル無しでも前面でない時は全部点滅する。
	var bare_rules := PhiFlashRules.new()
	bare_rules.load_texts("", "")
	check(bare_rules.should_flash("DM > アイテムがありません",
			false, false, false),
			"no config files still flashes when unfocused")
	check(not bare_rules.should_flash("DM > アイテムがありません",
			true, false, false),
			"no config files no flash when focused")
	# priv 既存判定 (前面でない時だけ) + NotFlash 除外。
	check(rules.should_flash_priv("[A] > hi", false), "priv flashes unfocused")
	check(not rules.should_flash_priv("[A] > hi", true),
			"priv does not flash focused")
	check(not rules.should_flash_priv("DM > x", false),
			"not-flash suppresses priv form")
	check(rules.should_flash_sound_rule("何か"), "sound rule flash")
	check(not rules.should_flash_sound_rule("DM > 何か"),
			"not-flash suppresses sound rule")
	# スロットル。
	check(rules.try_flash(true, 10000), "throttle first passes")
	check(not rules.try_flash(true, 10000 + PhiFlashRules.THROTTLE_MSEC - 1),
			"throttle suppresses rapid repeat")
	check(rules.try_flash(true, 10000 + PhiFlashRules.THROTTLE_MSEC),
			"throttle passes after interval")
	check(not rules.try_flash(false, 99999), "throttle false decision")

	# 同梱見本 (samples/Config/、配布 zip では Config/ へ入る)。
	# 見本のままでは通常の行に合わず、既定の点滅を変えない。
	# 設定フォルダ側が優先される案内が1行目にある。
	for sample_name in ["FlashRegexp.ini", "NotFlashRegexp.ini"]:
		var sample_text := FileAccess.get_file_as_string(
				"res://samples/Config/" + sample_name)
		check(not sample_text.is_empty(), "sample exists " + sample_name)
		check(sample_text.split("\n")[0].contains("設定フォルダ"),
				"sample guidance " + sample_name)
		var sample_rules := PhiFlashRules.new()
		sample_rules.load_texts(sample_text, sample_text)
		check(sample_rules.flash_pattern_count() == 1
				and sample_rules.not_flash_pattern_count() == 1,
				"sample one pattern " + sample_name)
		check(not sample_rules.matches_flash("DM > 攻撃した")
				and not sample_rules.matches_flash("誰かの発言")
				and not sample_rules.matches_not_flash("DM > 攻撃した"),
				"sample inert " + sample_name)

	# -- 4. ログ削除フィルタ (実装済み確認) ------------------------------
	var filter := PhiLogFilter.new()
	filter.load_text("説明文\n/消す行/\n")
	check(filter.matches("これは消す行です"), "delete filter matches")
	check(not filter.matches("残す行"), "delete filter keeps others")
	check(PhiLogFilter.default_filter().pattern_count() > 0,
			"delete filter defaults exist")

	# -- 5. 設定の往復 ---------------------------------------------------
	var cfg := PhiConfig.new()
	check(cfg.log_save_place == "log", "log place default is log folder")
	check(cfg.sound_url_play, "sound url default on")
	cfg.log_save_place = "chara"
	cfg.sound_url_play = false
	check(cfg.save_file("user://stage177_cfg.ini"), "config save")
	var cfg2 := PhiConfig.new()
	check(cfg2.load_file("user://stage177_cfg.ini"), "config load")
	check(cfg2.log_save_place == "chara", "log place roundtrip")
	check(not cfg2.sound_url_play, "sound url roundtrip")
	cfg2.reset()
	check(cfg2.log_save_place == "log" and cfg2.sound_url_play,
			"config reset defaults")
	# メニュー項目。
	check(PhiActions.kind_of("LogSavePlaceChara") == "log-save-place",
			"menu log place chara")
	check(PhiActions.kind_of("PlaySoundUrl") == "sound-url-toggle",
			"menu sound url toggle")
	var display_items: Array = PhiActions.MENUS[4]["items"]
	check(display_items.has("LogSavePlaceLog")
			and display_items.has("LogSavePlaceChara")
			and display_items.has("PlaySoundUrl"), "display menu entries")

	# -- 6/7. 音声 URL ---------------------------------------------------
	check(PhiWav.extract_snd_urls("声 /*snd=http://h.example/a.wav*/ です")
			== ["http://h.example/a.wav"], "snd tag extracted")
	check(PhiWav.extract_snd_urls("裸 http://h.example/a.wav です").is_empty(),
			"bare url not auto-played")
	check(PhiWav.extract_snd_urls(
			"/*snd=https://h.example/a.mp3*/ /*snd=http://h.example/b.ogg*/").size() == 2,
			"multiple snd tags")
	check(PhiWav.extract_snd_urls("/*snd=ftp://h.example/a.wav*/").is_empty(),
			"non-http snd tag ignored")
	check(PhiWav.is_http_url("https://h.example/a.wav"), "is_http_url https")
	check(not PhiWav.is_http_url("sound\\se\\a.wav"), "is_http_url local")
	check(PhiWav.url_audio_ext("http://h.example/a.WAV?x=1") == "wav",
			"url ext wav")
	check(PhiWav.url_audio_ext("http://h.example/sol_forest001.mid") == "mid",
			"url ext mid")
	check(PhiWav.is_midi_data(PackedByteArray([0x4d, 0x54, 0x68, 0x64, 0, 0])),
			"midi magic MThd")
	check(not PhiWav.is_midi_data(_wav_bytes()), "wav is not midi")
	check(PhiTags.plain_text("声 /*snd=http://h.example/a.wav*/ です")
			== "声 [音声: http://h.example/a.wav] です",
			"snd tag shown as sound label")
	# SoundRegexp の sound/s.e/職員1.wav 登録: 置き場所が
	# sound/se 側でも、表記どおり s.e 側でも解決できる。
	var se_root := "user://stage177_se"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(
			se_root + "/sound/se"))
	var se_file := FileAccess.open(se_root + "/sound/se/職員1.wav",
			FileAccess.WRITE)
	se_file.store_buffer(_wav_bytes())
	se_file.close()
	check(PhiSoundPaths.resolve_se("sound/s.e/職員1.wav", [se_root])
			== se_root + "/sound/se/職員1.wav",
			"s.e entry resolves to sound/se file")
	check(PhiSoundPaths.resolve_se("sound\\s.e\\職員1.wav", [se_root])
			== se_root + "/sound/se/職員1.wav",
			"s.e entry with backslashes resolves")
	check(PhiWav.decode_audio_buffer(_wav_bytes(), "wav") != null,
			"decode wav buffer")
	check(PhiWav.decode_audio_buffer(_wav_bytes()) != null,
			"decode wav by magic")
	check(PhiWav.decode_audio_buffer(PackedByteArray([1, 2, 3]), "wav") == null,
			"decode garbage wav null")
	check(PhiWav.decode_audio_buffer(PackedByteArray([1, 2, 3])) == null,
			"decode garbage null")
	check(PhiSoundEngine.SOUND_URL_MAX_BYTES == 5 * 1024 * 1024,
			"sound url size limit 5MiB")
	check(PhiSoundEngine.SOUND_URL_TIMEOUT_SEC == 15.0, "sound url timeout")
	check(PhiSoundEngine.SOUND_URL_MAX_CONCURRENT >= 1,
			"sound url concurrency limit")

	var engine := PhiSoundEngine.new()
	root.add_child(engine)
	var ecfg := PhiConfig.new()
	engine.setup(ecfg, [])
	engine.sound_cache_dir = "user://stage177_soundcache"
	var url := "http://example.invalid/voice.wav"
	DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path(engine.sound_cache_dir))
	var cache_file := FileAccess.open(engine.call("_cache_path", url),
			FileAccess.WRITE)
	cache_file.store_buffer(_wav_bytes())
	cache_file.close()
	check(engine.sound_url_state(url) == "cached", "sound url cached state")
	var started: Array = []
	engine.sound_url_started.connect(func(u: String) -> void: started.append(u))
	engine.play_sound_url(url)
	check(started == [url], "cached sound url plays")
	engine.play_sound_urls_for_line("裸 " + url)
	check(started.size() == 1, "bare url line does not play")
	engine.play_sound_urls_for_line("声 /*snd=" + url + "*/")
	check(started.size() == 2, "snd tag line plays")
	# SoundFile.ini の URL 値。
	engine.set_se_texts("説明\n/合図/\n", "説明\n" + url + "\n")
	engine.play_se_for_line("合図です")
	check(started.size() == 3, "SoundFile url plays")
	# 設定 off では鳴らない。
	ecfg.sound_url_play = false
	engine.play_sound_url(url)
	check(started.size() == 3, "sound url off does not play")
	ecfg.sound_url_play = true
	# 空ファイル名ルールは行つきでフラッシュ要求になる。
	var flash_lines: Array = []
	engine.flash_line_requested.connect(
			func(line: String) -> void: flash_lines.append(line))
	engine.set_se_texts("説明\n/危険/\n", "説明\n\n")
	engine.play_se_for_line("危険です")
	check(flash_lines == ["危険です"], "empty SoundFile requests flash with line")
	# 失敗直後の再試行は抑える (ネットワークへ行かない)。
	var bad_url := "http://example.invalid/bad.wav"
	engine.call("_mark_url_failed", bad_url)
	engine.play_sound_url(bad_url)
	check(engine.sound_url_state(bad_url) == "failed",
			"failed sound url in cooldown")
	engine.queue_free()

	# -- メイン画面との配線 ----------------------------------------------
	var main: Node = Main.new()
	for p in ["user://stage177_tabs.ini", "user://stage177_main_cfg.ini"]:
		OS.execute("rm", ["-f", ProjectSettings.globalize_path(p)])
	main.set("_tab_session_path", "user://stage177_tabs.ini")
	main.set("_config_path", "user://stage177_main_cfg.ini")
	root.add_child(main)
	await process_frame
	await process_frame
	var tab: Variant = main.call("_active_tab")
	var config: Variant = main.get("_config")
	# フラッシュ配線: FlashRegexp 合致で点滅し、連打は抑える。
	var main_rules: Variant = main.get("_flash_rules")
	main_rules.load_texts("説明\n/合図ワード/\n",
			"説明\n/^(?:\\/\\*.*?\\*\\/)?DM >/\n")
	main_rules.reset_throttle()
	main.call("_on_tab_attention_line", "合図ワード", false, tab)
	check(int(main_rules.get("_last_flash_msec")) >= 0,
			"main flash word requests attention")
	var last_flash := int(main_rules.get("_last_flash_msec"))
	main.call("_on_tab_attention_line", "合図ワード", false, tab)
	check(int(main_rules.get("_last_flash_msec")) == last_flash,
			"main flash throttled")
	main_rules.reset_throttle()
	main.call("_on_tab_attention_line", "DM > 合図ワード", false, tab)
	check(int(main_rules.get("_last_flash_msec")) == -1,
			"main not-flash suppresses")
	# 前面判定は実窓 (DisplayServer) で、GUI フォーカスではない。
	# 窓が裏なら通常行でも点滅し (ベースで全部)、前面なら
	# 通常判定では点滅しない
	# (2027-01-01 実機報告: has_focus で常時前面扱いだった)。
	main.set("_flash_focus_override", 0)
	main_rules.reset_throttle()
	main.call("_on_tab_attention_line", "他人の発言", true, tab)
	check(int(main_rules.get("_last_flash_msec")) >= 0,
			"main important line flashes when window unfocused")
	main_rules.reset_throttle()
	main.call("_on_tab_attention_line", "Bot > 通常の行", false, tab)
	check(int(main_rules.get("_last_flash_msec")) >= 0,
			"main normal line flashes when window unfocused")
	main_rules.reset_throttle()
	main.call("_on_tab_attention_line", "DM > 通常の行", false, tab)
	check(int(main_rules.get("_last_flash_msec")) == -1,
			"main not-flash suppresses base flash")
	main.set("_flash_focus_override", 1)
	main_rules.reset_throttle()
	main.call("_on_tab_attention_line", "他人の発言", true, tab)
	check(int(main_rules.get("_last_flash_msec")) == -1,
			"main important line no flash when window focused")
	main.call("_on_tab_attention_line", "Bot > 通常の行", false, tab)
	check(int(main_rules.get("_last_flash_msec")) == -1,
			"main normal line no flash when window focused")
	main.call("_on_tab_attention_line", "合図ワード", false, tab)
	check(int(main_rules.get("_last_flash_msec")) >= 0,
			"main flash word flashes even when focused")
	main.set("_flash_focus_override", -1)
	# ログ保存場所: キャラフォルダ / フォールバック。
	config.log_save_html = false
	config.log_save_dir = "user://stage177_logs"
	tab.chara_folder = "user://stage177_chara"
	config.log_save_place = "log"
	check(tab.effective_log_dir() == "user://stage177_logs",
			"effective dir log folder")
	config.log_save_place = "chara"
	check(tab.effective_log_dir() == "user://stage177_chara/logs",
			"effective dir chara folder logs")
	tab.chara_folder = ""
	check(tab.effective_log_dir() == "user://stage177_logs",
			"effective dir fallback")
	# 手動保存がキャラフォルダの logs へ入る (logs は自動作成)。
	tab.chara_folder = "user://stage177_chara"
	tab.log_message("log", "stage177 manual line")
	var saved_path: String = tab.save_log_buffer()
	check(saved_path.begins_with("user://stage177_chara/logs/"),
			"manual save into chara folder logs")
	check(FileAccess.file_exists(saved_path), "manual save file exists")
	# 同名キャラ対策: ファイル名の頭はキャラフォルダ名になる。
	check(PhiLogFile.file_base_name("Test",
			"user://chara/01_Test.chara") == "01_Test",
			"log file base from folder 01")
	check(PhiLogFile.file_base_name("Test",
			"user://chara/02_Test.chara/") == "02_Test",
			"log file base from folder 02")
	check(PhiLogFile.file_base_name("Test", "") == "Test",
			"log file base fallback char name")
	check(saved_path.get_file().begins_with("stage177_chara_"),
			"manual save named by folder")
	# 自動保存もキャラフォルダの logs へ入る。
	config.log_auto_save = true
	tab.log_message("log", "stage177 autosave line")
	tab.call("_flush_log_save")
	var found_autosave := false
	var chara_dir := DirAccess.open("user://stage177_chara/logs")
	if chara_dir != null:
		for name in chara_dir.get_files():
			var text := FileAccess.get_file_as_string(
					"user://stage177_chara/logs".path_join(name))
			if text.contains("stage177 autosave line"):
				found_autosave = true
	check(found_autosave, "autosave into chara folder logs")
	config.log_auto_save = false
	# 削除フィルタに合う行は記録にも保存にも残らない。
	var main_filter := PhiLogFilter.new()
	main_filter.load_text("説明\n/消す行177/\n")
	tab.set_log_filter(main_filter)
	config.log_delete_filter = true
	var lines_before: int = tab.get("_log_lines").size()
	tab.log_message("log", "消す行177 です")
	check(tab.get("_log_lines").size() == lines_before,
			"delete filter drops log line")
	# キャラフォルダの照合 (.phirc のある場所)。
	var chara_root := "user://01_Stage177.chara"
	DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path(chara_root))
	var phirc := FileAccess.open(chara_root.path_join(".phirc"), FileAccess.WRITE)
	phirc.store_string("stage177id\r\n127.0.0.1:20017\r\n")
	phirc.close()
	tab.host = "127.0.0.1"
	tab.port = 20017
	tab.session.char_id = "stage177id"
	tab.chara_folder = ""
	main.call("_sync_chara_folder", tab)
	check(tab.chara_folder == chara_root, "chara folder resolved from phirc")
	# 後片付け (共有 user:// を汚さない)。
	for p in ["user://stage177_soundcache", "user://stage177_chara",
			"user://stage177_logs", chara_root]:
		OS.execute("rm", ["-rf", ProjectSettings.globalize_path(p)])
	for p in ["user://stage177_cfg.ini", "user://stage177_tabs.ini",
			"user://stage177_main_cfg.ini"]:
		OS.execute("rm", ["-f", ProjectSettings.globalize_path(p)])

	print("stage177: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
