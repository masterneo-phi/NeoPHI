extends SceneTree
## クエストメモ: コア (保存・候補検出・却下記憶・上限)、
## 設定、アクション/メニュー、タブ統合 (専用ボタン・バッジ・
## 目的表示・画面下ポップアップのキュー) のテスト。

const Main := preload("res://scripts/main.gd")
const TEST_DIR := "user://quest_memo_test"

var _checks := 0
var _failures := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("FAIL: ", label)


func _ctx(world: String = "WorldA", area: String = "town",
		hostport: String = "example.jp:20017") -> Dictionary:
	return {"world": world, "area": area, "hostport": hostport}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# -- キャラキー ---------------------------------------------------
	check(PhiQuestMemo.chara_key_for(
			"/data/01_Test.chara", "Test") == "01_Test",
			"chara key prefers folder name")
	check(PhiQuestMemo.chara_key_for(
			"/data/02_Test.chara", "Test") == "02_Test",
			"same name different folder separates")
	check(PhiQuestMemo.chara_key_for("", "Test") == "Test",
			"chara key falls back to player name")
	check(PhiQuestMemo.chara_key_for("", "", "03_Restored")
			== "03_Restored", "chara key falls back to restored")
	check(PhiQuestMemo.chara_key_for("", "", "") == "",
			"chara key empty when unknown")
	check(PhiQuestMemo.world_key("h:1", "W") == "h:1|W",
			"world key is hostport|land")

	# -- 保存と読み込み -----------------------------------------------
	var store := PhiQuestMemo.new(TEST_DIR)
	store.stamp_override = "2027-01-02 20:00:00"
	check(store.bind("01_Test"), "bind ok")
	check(store.file_path() == TEST_DIR + "/01_Test.json",
			"save path is QuestMemo/<chara key>.json")
	var e1 := store.add_manual("村長「薬草を持ってきてほしい」", _ctx())
	check(not e1.is_empty()
			and str(e1["status"]) == PhiQuestMemo.STATUS_ACTIVE
			and str(e1["world"]) == "WorldA"
			and str(e1["area"]) == "town",
			"manual add stamps context")
	var e2 := store.add_manual("", _ctx(),
			PhiQuestMemo.SOURCE_HAND, "次に洞窟へ行く")
	check(str(e2["title"]) == "次に洞窟へ行く"
			and str(e2["source"]) == PhiQuestMemo.SOURCE_HAND,
			"handwritten add")
	check(store.add_manual("   ", _ctx()).is_empty(),
			"empty manual add rejected")
	var reloaded := PhiQuestMemo.new(TEST_DIR)
	reloaded.bind("01_Test")
	check(reloaded.count() == 2, "reload roundtrip count")
	check(str(reloaded.get_entry(str(e1["id"]))["body"])
			.contains("薬草"), "reload roundtrip body")
	var other := PhiQuestMemo.new(TEST_DIR)
	other.bind("02_Test")
	check(other.count() == 0, "other chara folder is separate")

	# -- 編集・完了・再開・複製・削除 ---------------------------------
	check(store.update_entry(str(e2["id"]), "洞窟の奥へ",
			"ロープを持っていく", "松明も"), "update entry")
	var e2b := store.get_entry(str(e2["id"]))
	check(str(e2b["title"]) == "洞窟の奥へ"
			and str(e2b["note"]) == "松明も", "update applied")
	check(store.set_pinned(str(e1["id"]), true), "pin e1")
	check(store.set_pinned(str(e2["id"]), true), "pin e2")
	check(not bool(store.get_entry(str(e1["id"]))["pinned"])
			and bool(store.get_entry(str(e2["id"]))["pinned"]),
			"pin is one per world")
	check(str(store.pinned_entry("example.jp:20017", "WorldA")["id"])
			== str(e2["id"]), "pinned entry for world")
	check(store.pinned_entry("example.jp:20017", "WorldB").is_empty(),
			"pinned does not leak to other world")
	check(store.set_status(str(e2["id"]), PhiQuestMemo.STATUS_DONE),
			"done")
	check(not bool(store.get_entry(str(e2["id"]))["pinned"]),
			"done unpins")
	var dup := store.duplicate(str(e2["id"]))
	check(str(dup["status"]) == PhiQuestMemo.STATUS_ACTIVE
			and str(dup["id"]) != str(e2["id"]),
			"duplicate of done becomes active")
	check(store.set_status(str(e2["id"]), PhiQuestMemo.STATUS_ACTIVE),
			"reopen")
	check(store.remove(str(dup["id"])), "remove duplicate")

	# -- 世界フィルタと並び -------------------------------------------
	var e_other := store.add_manual("別世界のメモ",
			_ctx("WorldB", "port", "example.jp:20018"))
	var sorted := store.entries_sorted("example.jp:20017", "WorldA")
	check(sorted.size() == 2, "world filter hides other world")
	var sorted_all := store.entries_sorted(
			"example.jp:20017", "WorldA", true)
	check(sorted_all.size() == 3, "include other worlds")
	check(store.remove(str(e_other["id"])), "remove other world memo")

	# -- 候補検出 ------------------------------------------------------
	var kinds := {PhiQuestMemo.DETECT_RED: true,
			PhiQuestMemo.DETECT_ITEM: true,
			PhiQuestMemo.DETECT_REQUEST: true}
	check(store.classify("DM > 赤い宝石 が現れました. ",
			"DM > /*.*/赤い宝石 /*color=gray*/が現れました. ",
			kinds) == PhiQuestMemo.DETECT_ITEM, "classify item")
	check(store.classify("DM > Red Gem appeared. ", "",
			kinds) == PhiQuestMemo.DETECT_ITEM, "classify item en")
	check(store.classify("村長「頼みたいことがある」", "",
			kinds) == PhiQuestMemo.DETECT_REQUEST,
			"classify request")
	check(store.classify("合言葉は /*color=red*/ひみつ/*.*/ だ",
			"合言葉は /*color=red*/ひみつ/*.*/ だ", kinds)
			== PhiQuestMemo.DETECT_RED, "classify red")
	check(store.classify("合言葉はひみつだ",
			"/*size=large color=red*/合言葉はひみつだ", kinds)
			== PhiQuestMemo.DETECT_RED, "classify red composite tag")
	check(store.classify("DM > Test は 剣 を落とした! ",
			"DM > Test は /*.*/剣 /*color=gray*/を/*color=red*/落とした!/*.*/",
			kinds) == "", "red fumble noise excluded")
	check(store.classify("DM > カウンター !! ",
			"DM > /*color=red*/カウンター !!/*.*/ ", kinds) == "",
			"red counter noise excluded")
	check(store.classify("壊れた時計を直してほしい", "",
			kinds) == PhiQuestMemo.DETECT_REQUEST,
			"request beats red noise words")
	check(store.classify("ただの地の文です", "", kinds) == "",
			"plain line is not candidate")
	var kinds_no_item := kinds.duplicate()
	kinds_no_item[PhiQuestMemo.DETECT_ITEM] = false
	check(store.classify("DM > 赤い宝石 が現れました. ",
			"DM > /*color=red*/赤い宝石 が現れました. ",
			kinds_no_item) == PhiQuestMemo.DETECT_RED,
			"kind off falls through to red")

	var r1 := store.feed_line("log", "村長「薬草を集めてほしい」",
			"", _ctx())
	check(str(r1["result"]) == "new"
			and str(r1["entry"]["status"])
					== PhiQuestMemo.STATUS_CANDIDATE,
			"feed creates candidate")
	var cand_id := str(r1["entry"]["id"])
	var r2 := store.feed_line("log", "村長「薬草を集めてほしい」",
			"", _ctx())
	check(str(r2["result"]) == "merged"
			and int(r2["entry"]["count"]) == 2,
			"same line merges into one candidate")
	check(store.candidate_count("example.jp:20017", "WorldA") == 1,
			"candidate count")
	# 除外: 自分の発言・priv・system・party・抑制・検出OFF
	check(str(store.feed_line("talk", "薬草を集めてほしい", "",
			_ctx(), {"own_name": "Test",
					"from_name": "Test"})["result"]) == "none",
			"own talk excluded")
	check(str(store.feed_line("priv", "薬草を集めてほしい", "",
			_ctx())["result"]) == "none", "priv excluded")
	check(str(store.feed_line("system", "薬草を集めてほしい", "",
			_ctx())["result"]) == "none", "system excluded")
	check(str(store.feed_line("party", "薬草を集めてほしい", "",
			_ctx())["result"]) == "none", "party excluded")
	check(str(store.feed_line("log", "Test「集めてほしい」", "",
			_ctx(), {"own_name": "Test"})["result"]) == "none",
			"own name log line excluded")
	check(str(store.feed_line("log", "別の依頼を持ってきて", "",
			_ctx(), {"suppress": true})["result"]) == "none",
			"suppress (login burst) stops detection")
	check(str(store.feed_line("log", "別の依頼を持ってきて", "",
			_ctx(), {"enabled": false})["result"]) == "none",
			"detect off stops detection")
	# 採用と既知
	check(store.adopt(cand_id), "adopt candidate")
	check(str(store.get_entry(cand_id)["source"])
			== PhiQuestMemo.SOURCE_AUTO, "adopted source auto")
	check(str(store.feed_line("log", "村長「薬草を集めてほしい」",
			"", _ctx())["result"]) == "known",
			"active memo line is known, not re-candidate")
	# 却下記憶
	var r3 := store.feed_line("log", "商人「宝石を探してほしい」",
			"", _ctx())
	check(str(r3["result"]) == "new", "second candidate")
	check(store.reject(str(r3["entry"]["id"])), "reject candidate")
	check(str(store.feed_line("log", "商人「宝石を探してほしい」",
			"", _ctx())["result"]) == "rejected",
			"rejected line is not re-candidate")
	var reloaded2 := PhiQuestMemo.new(TEST_DIR)
	reloaded2.bind("01_Test")
	check(str(reloaded2.feed_line("log", "商人「宝石を探してほしい」",
			"", _ctx())["result"]) == "rejected",
			"rejection remembered across reload")
	# 完了と同じ文面は次周回として候補に戻る
	check(store.set_status(cand_id, PhiQuestMemo.STATUS_DONE),
			"done adopted")
	check(str(store.feed_line("log", "村長「薬草を集めてほしい」",
			"", _ctx())["result"]) == "new",
			"done line can become candidate again")

	# -- 候補上限 ------------------------------------------------------
	var cap_store := PhiQuestMemo.new(TEST_DIR)
	cap_store.bind("cap_test")
	for i in range(55):
		cap_store.stamp_override = "2027-01-02 20:%02d:00" % i
		cap_store.feed_line("log",
				"依頼その%dを持ってきてほしい" % i, "", _ctx())
	check(cap_store.candidate_count("example.jp:20017", "WorldA")
			== PhiQuestMemo.MAX_CANDIDATES_PER_WORLD,
			"candidate cap per world")
	var cap_titles: Array = []
	for e in cap_store.entries_sorted("example.jp:20017", "WorldA"):
		cap_titles.append(str(e["title"]))
	check(not cap_titles.has("依頼その0を持ってきてほしい")
			and cap_titles.has("依頼その54を持ってきてほしい"),
			"oldest candidates dropped first")
	# 本文上限
	var long_body := ""
	for i in range(5000):
		long_body += "あ"
	var long_entry := cap_store.add_manual(long_body, _ctx())
	check(str(long_entry["body"]).length()
			== PhiQuestMemo.MAX_BODY_CHARS, "body length cap")

	# -- 依頼辞書への加算 ----------------------------------------------
	var dict_store := PhiQuestMemo.new(TEST_DIR)
	dict_store.bind("dict_test")
	var n_builtin := PhiQuestMemo.DEFAULT_REQUEST_PATTERNS.size()
	var n_custom := dict_store.set_request_patterns_text(
			"説明文\n# コメント行\n/合図ワード/\n/[invalid/\n")
	check(dict_store.custom_patterns
			and n_custom == n_builtin + 1
			and dict_store.bad_pattern_count == 1,
			"custom patterns add to builtin dictionary")
	check(dict_store.classify("合図ワードを言って", "", kinds)
			== PhiQuestMemo.DETECT_REQUEST,
			"custom pattern matches")
	check(dict_store.classify("頼みたいことがある", "", kinds)
			== PhiQuestMemo.DETECT_REQUEST,
			"builtin phrase still matches after addition")
	# 既定辞書と同じ行を書いても二重に足さない。
	var n_dup := dict_store.set_request_patterns_text(
			"説明文\n/依頼|クエスト/\n")
	check(n_dup == n_builtin,
			"duplicate of builtin pattern is not added twice")
	var n_empty := dict_store.set_request_patterns_text("")
	check(not dict_store.custom_patterns and n_empty == n_builtin
			and dict_store.classify("頼みたいことがある", "", kinds)
					== PhiQuestMemo.DETECT_REQUEST
			and dict_store.classify("合図ワードを言って", "", kinds)
					== "",
			"empty text leaves builtin dictionary only")
	# 見本 ini がそのまま読める
	var sample := FileAccess.get_file_as_string(
			"res://samples/Config/QuestMemoRegexp.ini")
	check(not sample.is_empty(), "sample ini exists")
	var n_sample := dict_store.set_request_patterns_text(sample)
	# 見本は加算の例 (既定と重複しない4行) なので総数は既定+4。
	check(n_sample == n_builtin + 4
			and dict_store.bad_pattern_count == 0,
			"sample ini adds to builtin dictionary")
	check(dict_store.classify("頼みたいことがある", "", kinds)
			== PhiQuestMemo.DETECT_REQUEST,
			"builtin phrase matches with sample ini")
	check(dict_store.classify("力を貸してほしい", "", kinds)
			== PhiQuestMemo.DETECT_REQUEST,
			"sample ini addition matches request")

	# -- ユーザー辞書・学習・自分の発言登録 ------------------------------
	var learn_store := PhiQuestMemo.new(TEST_DIR)
	learn_store.bind("learn_test")
	check(learn_store.add_dictionary_phrase("合言葉は"),
			"dictionary phrase added")
	check(not learn_store.add_dictionary_phrase("合言葉は"),
			"dictionary duplicate rejected")
	check(not learn_store.add_dictionary_phrase("合"),
			"dictionary too short rejected")
	check(learn_store.classify("長老「合言葉は月明かりだ」", "", kinds)
			== PhiQuestMemo.DETECT_DICTIONARY,
			"dictionary phrase classifies")
	var self_entry := learn_store.add_self_speech(
			"次は洞窟の奥へ行く", _ctx())
	check(str(self_entry["source"]) == PhiQuestMemo.SOURCE_SELF
			and str(self_entry["status"])
					== PhiQuestMemo.STATUS_ACTIVE,
			"self speech registered as active memo")
	# 採用を学習: 辞書を消しても話し手+言い回しで認識する。
	for body in ["村長「合言葉は月明かりだ」",
			"村長「合言葉は星空だ」"]:
		var cand := learn_store.feed_line("log", body, "", _ctx())
		check(str(cand["result"]) == "new",
				"dictionary candidate for learning")
		check(learn_store.adopt(str(cand["entry"]["id"])),
				"adopt for learning")
	check(learn_store.remove_dictionary_phrase("合言葉は"),
			"dictionary phrase removed")
	var learned := learn_store.feed_line("log",
			"村長「合言葉を覚えておいて」", "", _ctx())
	check(str(learned["result"]) == "new"
			and str(learned["entry"]["detect_kind"])
					== PhiQuestMemo.DETECT_LEARNED,
			"adopted speaker/phrase learned as candidate")
	check(int(learn_store.learning_summary()["adopted"]) == 2,
			"learning adopted count")
	# 却下を学習: 似た行は候補化を止める。
	for body in ["商人「宝石を探してほしい」",
			"商人「指輪を探してほしい」"]:
		var cand2 := learn_store.feed_line("log", body, "", _ctx())
		check(str(cand2["result"]) == "new",
				"candidate before reject learning")
		check(learn_store.reject(str(cand2["entry"]["id"])),
				"reject for learning")
	check(str(learn_store.feed_line("log",
			"商人「首飾りを探してほしい」", "", _ctx())["result"])
			== "learned_reject",
			"rejected speaker/phrase suppresses similar line")
	# 辞書・学習・自分の発言は再読み込みでも残る。
	check(learn_store.add_dictionary_phrase("秘密の扉"),
			"dictionary phrase for reload")
	var learn_reloaded := PhiQuestMemo.new(TEST_DIR)
	learn_reloaded.bind("learn_test")
	check(learn_reloaded.dictionary_phrases().has("秘密の扉")
			and int(learn_reloaded.learning_summary()["rejected"]) == 2,
			"dictionary and learning persist")
	check(learn_reloaded.reset_learning()
			and int(learn_reloaded.learning_summary()["features"]) == 0
			and learn_reloaded.dictionary_phrases().has("秘密の扉"),
			"reset learning keeps dictionary")
	# 窓の発言登録・辞書追加 UI
	var learn_window := PhiQuestMemoWindow.new()
	root.add_child(learn_window)
	learn_window.bind(learn_store, "Test", "example.jp:20017",
			"WorldA", PhiConfig.new(), Callable())
	learn_window.get("_self_speech_edit").text = "港で船を待つ"
	learn_window.call("_on_add_self_speech_pressed")
	check(learn_window.get("_self_speech_edit").text == "",
			"window self speech clears input")
	learn_window.get("_dictionary_edit").text = "隠し通路"
	learn_window.call("_on_add_dictionary_pressed")
	check(learn_store.dictionary_phrases().has("隠し通路")
			and learn_window.get("_dictionary_list").item_count
					== learn_store.dictionary_phrases().size(),
			"window dictionary add lists phrase")
	learn_window.queue_free()

	# -- 書き出し / 読み込み -------------------------------------------
	var export_path := TEST_DIR + "/export.json"
	var exp := store.export_to_file(export_path)
	check(bool(exp["ok"]) and int(exp["written"]) == store.count(),
			"export json")
	var import_store := PhiQuestMemo.new(TEST_DIR)
	import_store.bind("import_test")
	var imp := import_store.import_from_file(export_path)
	check(bool(imp["ok"]) and int(imp["added"]) == store.count(),
			"import json adds all")
	var imp2 := import_store.import_from_file(export_path)
	check(int(imp2["added"]) == 0
			and int(imp2["skipped"]) == store.count(),
			"import again skips duplicates")

	# -- 設定 ----------------------------------------------------------
	var cfg := PhiConfig.new()
	check(cfg.quest_memo_detect and cfg.quest_memo_detect_red
			and cfg.quest_memo_detect_item
			and cfg.quest_memo_detect_request
			and cfg.quest_memo_popup and cfg.quest_memo_objective,
			"config defaults on")
	cfg.quest_memo_detect = false
	cfg.quest_memo_popup = false
	cfg.quest_memo_objective = false
	var cfg_path := TEST_DIR + "/cfg.ini"
	DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path(TEST_DIR))
	check(cfg.save_file(cfg_path), "config save")
	var cfg2 := PhiConfig.new()
	check(cfg2.load_file(cfg_path)
			and not cfg2.quest_memo_detect
			and not cfg2.quest_memo_popup
			and not cfg2.quest_memo_objective
			and cfg2.quest_memo_detect_red,
			"config quest memo roundtrip")
	cfg2.reset()
	check(cfg2.quest_memo_detect and cfg2.quest_memo_popup,
			"config reset restores quest memo defaults")

	# -- アクションとメニュー ------------------------------------------
	check(PhiActions.kind_of("QuestMemo") == "quest-memo",
			"QuestMemo action kind")
	check(PhiActions.accelerator_for("QuestMemo")
			== (KEY_Q | KEY_MASK_ALT), "QuestMemo Alt+Q")
	var tool_items: Array = []
	var disp_items: Array = []
	for menu in PhiActions.MENUS:
		if str(menu["name"]) == "ツール":
			tool_items = menu["items"]
		if str(menu["name"]) == "表示":
			disp_items = menu["items"]
	check(tool_items.has("QuestMemo"), "tool menu has QuestMemo")
	check(tool_items.find("QuestMemo")
			== tool_items.find("AnalyzeList") + 1,
			"QuestMemo next to appraisal lists")
	check(disp_items.has("QuestMemoDetect")
			and disp_items.has("QuestMemoObjective"),
			"display menu has detect/objective toggles")
	check(PhiActions.enabled_when("QuestMemo", false),
			"QuestMemo enabled while disconnected")

	# -- 窓 ------------------------------------------------------------
	var window := PhiQuestMemoWindow.new()
	root.add_child(window)
	var win_cfg := PhiConfig.new()
	window.bind(store, "Test", "example.jp:20017", "WorldA",
			win_cfg, Callable())
	check(window.shown_count() == store.entries_sorted(
			"example.jp:20017", "WorldA").size(),
			"window lists current world")
	check(window.shown_titles().size() == window.shown_count(),
			"window titles")
	window.queue_free()

	# -- タブ統合 ------------------------------------------------------
	var main: Node = Main.new()
	main.set("_tab_session_path", TEST_DIR + "/tabs.ini")
	main.set("_config_path", TEST_DIR + "/main_cfg.ini")
	root.add_child(main)
	await process_frame
	await process_frame
	var tab: Variant = main.call("_active_tab")
	check(tab != null, "main has active tab")
	var quest_button: Button = tab.get("_quest_button")
	check(quest_button != null
			and quest_button.text == "クエストメモ",
			"dedicated quest memo button exists")
	# 保存先をテスト用へ差し替えてから結び付ける。
	tab.set("_quest", PhiQuestMemo.new(TEST_DIR))
	tab.set("host", "example.jp")
	tab.set("port", 20017)
	tab.set("_world", "WorldA")
	tab.set("_area", "town")
	tab.set("_player_name", "Test")
	tab.set("chara_folder", "/data/09_TabTest.chara")
	tab.call("refresh_quest_binding")
	check(str(tab.call("quest_store").chara_key()) == "09_TabTest",
			"tab binds by folder name")
	# ボタンは Talk の右隣、ポップアップは画面下で中央に被らない。
	var map_view: Control = tab.get("map_view")
	map_view.size = Vector2(1000, 700)
	tab.set("_talk_pos", Vector2(10, 600))
	tab.call("_place_talk_button")
	var talk_button: Button = tab.get("_talk_button")
	check(quest_button.position.x > talk_button.position.x,
			"quest button right of TALK")
	# 候補検出 -> ポップアップ -> 後で
	tab.call("_feed_quest_memo", "log",
			"村長「薬草を持ってきてほしい」", "", "")
	check(int(tab.call("quest_candidate_count")) == 1,
			"tab candidate created")
	check(bool(tab.call("quest_popup_visible")),
			"popup shown on recognition")
	var popup: Control = tab.get("_quest_popup_panel")
	var popup_rect := Rect2(popup.position, popup.size)
	check(popup_rect.position.y > 350.0,
			"popup at bottom of screen")
	check(not popup_rect.has_point(Vector2(500, 350)),
			"popup does not cover character (map center)")
	check(int(tab.call("quest_badge_count")) == 1,
			"badge counts candidates")
	tab.call("_quest_popup_resolve", "later")
	check(not bool(tab.call("quest_popup_visible"))
			and int(tab.call("quest_candidate_count")) == 1,
			"later dismisses popup, candidate remains")
	tab.call("_feed_quest_memo", "log",
			"村長「薬草を持ってきてほしい」", "", "")
	check(not bool(tab.call("quest_popup_visible")),
			"merged repeat does not popup again")
	# キュー: 2件続けて来たら1件ずつ
	tab.call("_feed_quest_memo", "log",
			"商人「宝石を探してほしい」", "", "")
	tab.call("_feed_quest_memo", "log",
			"DM > 赤い宝石 が現れました. ",
			"DM > /*.*/赤い宝石 /*color=gray*/が現れました. ", "")
	check(bool(tab.call("quest_popup_visible"))
			and int(tab.call("quest_popup_queue_size")) == 1,
			"popup queue one at a time")
	tab.call("_quest_popup_resolve", "adopt")
	check(bool(tab.call("quest_popup_visible")),
			"next popup after adopt")
	tab.call("_quest_popup_resolve", "reject")
	check(not bool(tab.call("quest_popup_visible")),
			"popup queue drained")
	check(int(tab.call("quest_candidate_count")) == 1,
			"adopt+reject leave the later candidate")
	tab.call("_feed_quest_memo", "log",
			"DM > 赤い宝石 が現れました. ",
			"DM > /*.*/赤い宝石 /*color=gray*/が現れました. ", "")
	check(int(tab.call("quest_candidate_count")) == 1,
			"rejected appearance not re-candidate")
	# ログイン直後バースト抑制
	tab.set("_quest_suppress_until_msec",
			Time.get_ticks_msec() + 60000)
	tab.call("_feed_quest_memo", "log",
			"長老「手紙を届けてほしい」", "", "")
	check(int(tab.call("quest_candidate_count")) == 1,
			"login burst suppresses detection")
	tab.set("_quest_suppress_until_msec", 0)
	# 手動ピン留めと目的表示
	var manual: Dictionary = tab.call("add_quest_memo_from_log",
			"[12:34] 看板: 洞窟の奥に宝がある")
	check(not manual.is_empty(), "manual pin from log")
	var tab_store: PhiQuestMemo = tab.call("quest_store")
	check(tab_store.set_pinned(str(manual["id"]), true),
			"pin manual memo")
	tab.call("_refresh_quest_ui")
	check(str(tab.call("quest_objective_text")).contains("洞窟"),
			"objective line shows pinned title")
	var main_cfg: PhiConfig = main.get("_config")
	main_cfg.quest_memo_objective = false
	tab.call("apply_quest_settings")
	check(str(tab.call("quest_objective_text")) == "",
			"objective toggle hides line")
	main_cfg.quest_memo_objective = true
	tab.call("apply_quest_settings")
	# 窓を開く経路 (ツールメニュー/ボタン共通)
	main.call("_do_action", "QuestMemo")
	await process_frame
	var memo_window: Variant = main.get("_quest_memo_window")
	check(memo_window != null and memo_window.visible
			and int(memo_window.shown_count()) >= 3,
			"quest memo window opens with entries")
	memo_window.hide()
	main.queue_free()
	await process_frame

	# 後片付け (共有 user:// を汚さない)。
	OS.execute("rm", ["-rf",
			ProjectSettings.globalize_path(TEST_DIR)])
	print("quest_memo: ", _checks, " checks, ", _failures,
			" failures")
	quit(1 if _failures > 0 else 0)
