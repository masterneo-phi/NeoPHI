extends SceneTree
## 第148段のテスト: ドメイン対応 (クライアントとの通信)。
## `.phirc` の2行目は常に IP で書き、ドメインは NeoPHI 専用ファイル
## `.phidomain` に分けて記録する。記録のペア (IP:ポート) が現在の
## 主アドレスと一致する時だけドメインを使う (他クライアントで世界
## 移動されると `.phirc` が書き換わり、古いドメインは自動で無効)。
## 名前解決は localhost (127.0.0.1) で検証する。
##
## 使い方: godot --headless --path . -s tests/test_stage148.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

var _failures := 0
var _checks := 0

## 実行ごとに一意な作業フォルダ(前回の残りで結果が変わらないように)。
var _work := ""


func _check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		failures_add(label)


func _check_eq(a: Variant, b: Variant, label: String) -> void:
	_checks += 1
	if a != b:
		failures_add(label + " (got " + str(a) + ", want " + str(b) + ")")


func failures_add(label: String) -> void:
	_failures += 1
	printerr("FAIL: ", label)


func _initialize() -> void:
	_work = "/tmp/neophi-stage148-" + str(Time.get_ticks_usec())
	_test_literals()
	_test_split()
	_test_domain_record()
	_test_domain_transfer()
	print("test_stage148: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)


func _test_literals() -> void:
	_check(PhiCharacters.is_ip_literal("192.0.2.1"), "literal ipv4")
	_check(PhiCharacters.is_ip_literal("2001:db8::1"), "literal ipv6")
	_check(not PhiCharacters.is_ip_literal("localhost"), "localhost not literal")
	_check(not PhiCharacters.is_ip_literal("example.com"), "domain not literal")
	_check(not PhiCharacters.is_ip_literal("999.1.1.1"), "over range not literal")
	_check(PhiCharacters.is_valid_domain("example.com"), "domain ok")
	_check(PhiCharacters.is_valid_domain("localhost"), "single label ok")
	_check(PhiCharacters.is_valid_domain("a-b.c-d.example.jp"), "hyphen labels ok")
	_check(not PhiCharacters.is_valid_domain(""), "empty domain ng")
	_check(not PhiCharacters.is_valid_domain("-bad.com"), "leading hyphen ng")
	_check(not PhiCharacters.is_valid_domain("bad..com"), "empty label ng")
	_check(not PhiCharacters.is_valid_domain("exa mple.com"), "space ng")
	_check(not PhiCharacters.is_valid_domain("example.com-"), "trailing hyphen ng")
	_check_eq(PhiCharacters.resolve_domain("localhost"), "127.0.0.1", "resolve localhost")
	_check_eq(PhiCharacters.resolve_domain("192.0.2.1"), "", "resolve literal empty")
	_check_eq(PhiCharacters.resolve_domain(""), "", "resolve empty")


func _test_split() -> void:
	var d := PhiCharacters.split_ip_port("example.com:20024")
	_check(bool(d["ok"]), "split domain ok")
	_check_eq(str(d["ip"]), "example.com", "split domain host")
	_check_eq(int(d["port"]), 20024, "split domain port")
	var i := PhiCharacters.split_ip_port("192.0.2.1:20017")
	_check(bool(i["ok"]), "split ip ok")
	_check_eq(str(i["ip"]), "192.0.2.1", "split ip host")
	_check(not bool(PhiCharacters.split_ip_port("bad host:20017")["ok"]), "split bad ng")
	_check(not bool(PhiCharacters.split_ip_port(":20017")["ok"]), "split empty host ng")


func _phirc_of(root: String, display: String) -> Dictionary:
	var data := FileAccess.get_file_as_bytes(root + "/" + display + ".chara/.phirc")
	return PhiCharacters.parse_phirc_text(Cp932.decode(data))


func _test_domain_record() -> void:
	var root := _work + "/chara"
	DirAccess.make_dir_recursive_absolute(root)
	# ドメインで書くと、2行目は解決した IP になり、ドメインは別ファイルへ。
	_check(PhiCharacters.write_phirc(root, "01_Dom", "IDD001", "localhost", 20031), "write domain ok")
	var parsed := _phirc_of(root, "01_Dom")
	_check_eq(str(parsed.get("host", "")), "127.0.0.1", "phirc line2 is resolved ip")
	_check_eq(int(parsed.get("port", 0)), 20031, "phirc line2 port")
	_check(FileAccess.file_exists(root + "/01_Dom.chara/.phidomain"), "domain file exists")
	var rec := PhiCharacters.read_domain_record(root, "01_Dom")
	_check_eq(str(rec.get("domain", "")), "localhost", "record domain")
	_check_eq(str(rec.get("host", "")), "127.0.0.1", "record pair host")
	_check_eq(int(rec.get("port", 0)), 20031, "record pair port")
	# 走査した登録とペアが一致すればドメインが返る。
	var scanned := PhiCharacters.scan_root(root)
	_check_eq(scanned.size(), 1, "scan one")
	if scanned.size() == 1:
		_check_eq(PhiCharacters.domain_for_entry(scanned[0]), "localhost", "domain for entry")
		# 主アドレスが変わった登録 (他クライアントで世界移動された等)
		# では、古いドメインは無効になり記録も消える。
		var moved: Dictionary = scanned[0].duplicate()
		moved["host"] = "192.0.2.99"
		_check_eq(PhiCharacters.domain_for_entry(moved), "", "stale domain invalid")
		_check(not FileAccess.file_exists(root + "/01_Dom.chara/.phidomain"), "stale record cleared")
	# IP で書き直すとドメイン記録は付かない。
	_check(PhiCharacters.write_phirc(root, "02_Ip", "IDI002", "192.0.2.5", 20032), "write ip ok")
	_check(not FileAccess.file_exists(root + "/02_Ip.chara/.phidomain"), "no record for ip")
	_check_eq(str(_phirc_of(root, "02_Ip").get("host", "")), "192.0.2.5", "ip line2 as-is")
	# ドメイン登録の後に IP で上書きすると、記録は消える。
	_check(PhiCharacters.write_phirc(root, "03_Both", "IDB003", "localhost", 20033), "write both domain ok")
	_check(FileAccess.file_exists(root + "/03_Both.chara/.phidomain"), "both record exists")
	_check(PhiCharacters.write_phirc(root, "03_Both", "IDB003", "192.0.2.6", 20033), "write both ip ok")
	_check(not FileAccess.file_exists(root + "/03_Both.chara/.phidomain"), "record cleared by ip write")
	# 明示形 (解決済み IP + ドメイン) でも記録される (接続時の更新経路)。
	_check(PhiCharacters.write_phirc(root, "04_Exp", "IDE004", "127.0.0.1", 20034, "", 0, "localhost"), "write explicit ok")
	var rec4 := PhiCharacters.read_domain_record(root, "04_Exp")
	_check_eq(str(rec4.get("domain", "")), "localhost", "explicit record domain")
	_check_eq(str(rec4.get("host", "")), "127.0.0.1", "explicit record pair")
	# ドメイン + 第2アドレス: 3行目も同時に書ける。
	_check(PhiCharacters.write_phirc(root, "05_Sub", "IDS005", "localhost", 20035, "192.0.2.9", 9010), "write domain+sub ok")
	var parsed5 := _phirc_of(root, "05_Sub")
	_check_eq(str(parsed5.get("host", "")), "127.0.0.1", "domain+sub line2 ip")
	_check_eq(str(parsed5.get("sub_host", "")), "192.0.2.9", "domain+sub line3 host")
	_check_eq(int(parsed5.get("sub_port", 0)), 9010, "domain+sub line3 port")


func _test_domain_transfer() -> void:
	var root := _work + "/transfer"
	DirAccess.make_dir_recursive_absolute(root)
	# 世界A (ドメインあり) から世界B (IP のみ) へ移動: ドメインは
	# 副の枠 (前の世界) へ退避し、主の枠は空になる。
	_check(PhiCharacters.write_phirc(root, "01_Move", "IDM001", "localhost", 20031), "move start at A")
	_check(PhiCharacters.write_phirc(root, "01_Move", "IDM001", "192.0.2.5", 20032, "127.0.0.1", 20031), "move A to B")
	var rec := PhiCharacters.read_domain_record(root, "01_Move")
	_check_eq(str(rec.get("domain", "x")), "", "moved main slot empty")
	_check_eq(str(rec.get("sub_domain", "")), "localhost", "moved sub slot domain")
	_check_eq(str(rec.get("sub_host", "")), "127.0.0.1", "moved sub slot pair host")
	_check_eq(int(rec.get("sub_port", 0)), 20031, "moved sub slot pair port")
	# ファイルの表記: ドメインの無い主の枠はラベル自体が無い。
	var raw := Cp932.decode(FileAccess.get_file_as_bytes(root + "/01_Move.chara/.phidomain"))
	_check(raw.contains("SubDomain=localhost"), "raw sub label")
	var has_main_label := false
	for line in raw.split("\n"):
		if line.strip_edges().begins_with("Domain="):
			has_main_label = true
	_check(not has_main_label, "raw no main label when no domain")
	var scanned := PhiCharacters.scan_root(root)
	_check_eq(scanned.size(), 1, "move scan one")
	if scanned.size() == 1:
		_check_eq(PhiCharacters.domain_for_entry(scanned[0]), "", "moved main no domain")
		_check_eq(PhiCharacters.domain_for_sub(scanned[0]), "localhost", "moved sub domain usable")
	# 世界B から世界A へ戻る: 副のドメインが主へ繰り上がる。
	_check(PhiCharacters.write_phirc(root, "01_Move", "IDM001", "127.0.0.1", 20031, "192.0.2.5", 20032), "move B back to A")
	var rec2 := PhiCharacters.read_domain_record(root, "01_Move")
	_check_eq(str(rec2.get("domain", "")), "localhost", "returned main domain promoted")
	_check_eq(str(rec2.get("sub_domain", "x")), "", "returned sub slot empty")
	# ドメイン同士の移動 (同じドメイン・別ポート): 両枠に残る。
	# まず元の世界で登録して記録を作り、それから移動する。
	_check(PhiCharacters.write_phirc(root, "02_Both", "IDM002", "localhost", 20031), "both start at A")
	_check(PhiCharacters.write_phirc(root, "02_Both", "IDM002", "localhost", 20041, "127.0.0.1", 20031, "localhost"), "move domain to domain")
	var rec3 := PhiCharacters.read_domain_record(root, "02_Both")
	_check_eq(str(rec3.get("domain", "")), "localhost", "both main domain")
	_check_eq(int(rec3.get("port", 0)), 20041, "both main pair port")
	_check_eq(str(rec3.get("sub_domain", "")), "localhost", "both sub domain")
	_check_eq(int(rec3.get("sub_port", 0)), 20031, "both sub pair port")
	# 他クライアント (Philly) で移動された形: `.phirc` だけが
	# 書き換わり、主が副へ退避した時にドメインも副へ付け替わる。
	_check(PhiCharacters.write_phirc(root, "03_Philly", "IDM003", "localhost", 20051), "philly start at A")
	var f := FileAccess.open(root + "/03_Philly.chara/.phirc", FileAccess.WRITE)
	f.store_buffer(Cp932.encode("IDM003\r\n192.0.2.7:20052\r\n127.0.0.1:20051\r\n"))
	f.close()
	var scanned3 := PhiCharacters.scan_root(root)
	var entry3: Dictionary = {}
	for e in scanned3:
		if str(e.get("display_name", "")) == "03_Philly":
			entry3 = e
	_check(not entry3.is_empty(), "philly entry found")
	if not entry3.is_empty():
		_check_eq(PhiCharacters.domain_for_entry(entry3), "", "philly moved main no domain")
		_check_eq(PhiCharacters.domain_for_sub(entry3), "localhost", "philly moved domain demoted to sub")
