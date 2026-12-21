class_name PhiSession
extends RefCounted
## 1キャラ分のレガシーサーバへの接続。仕様書 §1・§2。
##
## Python 版 neophi/session.py の移植。`poll()` を毎フレーム呼ぶ
## 方式で、StreamPeerTCP の非同期接続・送受信を行う。自動応答
## (`#lag` / `#remap`) とキープアライブ (`#code-sjis`) を含む。
## 世界移動 (`#ch-srv`、仕様書 §8.4) も Python 版と同じ手順で行う:
## 違うホストへは確認 (transfer_confirm_requested) を挟み、
## `#reserve` → `#trans` → `#ch-srv-ok` の順に進め、失敗したら
## 移動元に留まる。自動装備外しは未移植。

signal event_received(event: Dictionary)
signal session_error(message: String)
signal session_closed
## 違うホストへの世界移動の確認。UI が利用者に確かめて
## answer_transfer() で答える。
signal transfer_confirm_requested(host: String, port: int)
## 世界移動の追随が完了し、接続が移動先へ差し替わった。
## connect_to を通らないため、移動元の世界の表示状態を落とす
## 合図として PhiCharacter が受ける。
signal transfer_completed

## 無受信がこの時間続いたら `#code-sjis` を送る
const KEEPALIVE_AFTER := 120.0
## 無受信がこの時間続いたら警告を出す
const WARN_AFTER := 180.0
## 1 回の poll で処理する受信行の上限。看板検索の結果など
## 数千行が一度に届いた時、処理に専念するとソケットを読みに
## 行けず、サーバ側の送信バッファ (16KB) があふれて切断される。
## サーバ (tcp.cpp の write_line) はあふれる瞬間に一度だけ
## 送出を試し (待ち時間 0)、その間に受け側が読み続けていないと
## CONNECT_BUFFULL で切る。残りは次の poll で処理し、その間も
## 受信は続ける。1 回の処理を短く保ち、poll_burst で受信と
## 処理を細かく交互に回すのが効く。
const MAX_LINES_PER_POLL := 120
## 未処理行キューの上限 (行数、第146段)。消費は先頭インデックス
## 方式で償却 O(1) にしてあるが、メインスレッドが長く止まる事態
## でも滞留が際限なく膨らまないよう、ここまで溜まったら取り込み
## を止めてソケット側に背圧を掛ける (行は捨てない。処理が進んで
## 上限を下回れば次の poll で取り込む)。洪水表示の閾値 (300 行)
## や通常のバースト (数千行) より十分大きな値。
const MAX_PENDING_LINES := 20000
## 受信スレッドが運ぶ塊の滞留上限 (バイト数、第146段)。達したら
## スレッドはソケットを読まずに待ち、送信側へ背圧を掛ける
## (塊は捨てない)。
const MAX_INBOX_BYTES := 16 * 1024 * 1024
## 未処理行の消費済み先頭がこの行数を超えたら、残りを切り詰めて
## 先頭を 0 に戻す (償却 O(1) を保つための間引き間隔、第146段)。
const PENDING_COMPACT_AT := 1024
## 接続の制限時間 (秒)
const CONNECT_TIMEOUT := 10.0
## 正常ログアウト (`exit`) を送ってから、サーバが `#close` で
## 閉じてくるのを待つ上限 (秒)。過ぎたら従来どおり閉じる。
const LOGOUT_TIMEOUT := 2.5
## 世界移動の確認と各待ちの制限時間 (秒)
const TRANSFER_TIMEOUT := 300.0

var host := ""
var port := 0
var char_id := ""
## 今この接続で要求している地図の大きさ
## (57=7x7, 121=11x11, 315=新マップ21x15)。
var map_size := 121
## 接続先に最終的に頼みたい地図の大きさ (希望)。接続・登録後・
## 世界移動ではまず 57 (7x7) で入り、落ち着いてから希望
## (121 か 315) へ昇格を試す (第68段改・第164段)。未対応の
## 世界でこの接続だけ 121 / 57 へ落としても希望は保持し、
## 次の世界で再試行する。
var desired_map_size := 0
var map_style := "solid"
## ログイン時に送る `#ex-switch ex-disp-magic=` の値。
var disp_magic := true
# -- phidm-v6 拡張の状態 -------------------------------------------------
## サーバが `#ex-map view=` を受理し、v6 フレームを送っているか。
## ログインのたびにプローブし直す (世界移動でも持ち越さない)。
var v6_mode := false
## 受理された視界 (サーバが答えた実寸)。v6_mode の時だけ有効。
var v6_view := Vector2i.ZERO
## サーバが `#ex-switch move=diag` を受理したか (斜め移動可)。
var v6_diag := false
## deflate 圧縮の受信側 (PhiInflate)。プローブで申し込み、
## 返事行の後ろからバイト列を解凍して行へ分ける。
var _inflate := PhiInflate.new()
## 圧縮の返事を待つ期限 (msec)。過ぎたら平文のまま続ける。
var _inflate_deadline := 0
var _inflate_error_noted := false
## 解読済みの受信行を、パーサ処理の前に通知する任意のフック。
## 新規キャラクター作成(PhiRegister)がプロンプト応答に使う。
## 既定は無効で、その場合は従来どおりの振る舞いになる。
var line_observer := Callable()
## ログイン行の差し替え。新規キャラクター作成のセッションが使う。
## `has_login_override` が true の間は `login_lines()` の代わりに
## `login_override` を送る。
var login_override: Array[String] = []
var has_login_override := false

var _tcp := StreamPeerTCP.new()
# -- 受信スレッド (第75段) -----------------------------------------
## ソケットの読み取りを専用スレッドで常時回し、メインスレッドが
## 描画や保存で一瞬止まっても読みが滞らないようにする。サーバの
## 送信バッファ (16KB) は、検索結果のような一括送信では「読み
## 続けているか」だけで溢れが決まるため。スレッドはバイトの
## 塊を _inbox_chunks へ運ぶだけで、行分割・解釈は従来どおり
## メインスレッドが行う。送信もスレッド側の outbox 経由にし、
## _tcp へ触るのは原則スレッドだけにする (世界移動の手順中は
## スレッドを止め、従来どおりメインスレッドが直接読み書きする)。
## false にすると従来のメインスレッド受信になる (テスト用)。
var threaded_reader := true
var _reader_thread: Thread = null
var _reader_stop := false
var _inbox_mutex := Mutex.new()
var _inbox_chunks: Array[PackedByteArray] = []
## _inbox_chunks の合計バイト数 (_inbox_mutex で守る、第146段)。
var _inbox_bytes := 0
var _outbox_mutex := Mutex.new()
var _outbox_bytes := PackedByteArray()
## スレッドが観測した接続状態 (StreamPeerTCP.STATUS_*)。
var _status_cache := 0
var _lines := LineBuffer.new()
var _parser := PhiParser.new()
var _send_queue: Array[String] = []
var _out_buffer := PackedByteArray()
## 受信したが未処理の行。世界移動が始まると残りは保留され、
## 留まった時に続きから処理し、移動したら捨てる (Python 版の
## pending_lines と同じ)。
var _pending_lines: Array[PackedByteArray] = []
## _pending_lines の消費済み先頭位置 (第146段)。pop_front() は
## 残り要素の転記が毎回掛かり、溜まるほど処理が重くなってさらに
## 溜まる悪循環の元だったため、先頭インデックスで消費し、
## 消費済み分は PENDING_COMPACT_AT ごとにまとめて落とす。
var _pending_head := 0
## 系統魔法の前に武器を外す (Philly の AutoUnequipSystemMagic)。
## 既定 on、装備し直し (AutoEquipSystemMagic) は既定 off。
var auto_unequip_enabled := true
var auto_equip := false
var _auto_unequip := PhiAutoUnequip.new()
var _state := "idle" # idle | connecting | open | closed
var _logged_in := false
var _logout_pending := false
var _logout_deadline := 0.0
var _logout_close_seen := false
var _last_recv_msec := 0
var _keepalive_sent := false
var _warned := false

# -- 世界移動の状態 -------------------------------------------------
## "" = 移動していない。"confirm" = 確認待ち、"connecting" = 移動先へ
## 接続中、"reserve" = `#rsv-ok` 待ち、"trans" = `#trs-ok` 待ち。
## 第170段: 受信スレッドへは String を直接読ませず、setter で
## 同期する bool フラグ (_reader_paused) だけを見せる
## (参照カウント付き String の並行読み書きを避ける)。
var _transfer_stage := "":
	set(value):
		_transfer_stage = value
		_reader_paused = value != ""
var _reader_paused := false
var _transfer_host := ""
var _transfer_port := 0
var _transfer_deadline := 0
var _dst_tcp: StreamPeerTCP = null
var _dst_lines := LineBuffer.new()
var _dst_out := PackedByteArray()
## `#trs-ok` を待つ間に届いた移動元の行。失敗したら処理し直す。
var _skipped_lines: Array[PackedByteArray] = []


static func login_lines(p_char_id: Variant, p_map_size: int = 121, p_map_style: String = "solid", p_disp_magic: bool = true) -> Array[String]:
	## Philly のログイン時の送信。値は Philly の既定値。
	## 世界移動の後は `#open` を送らないので、その時は p_char_id=null で呼ぶ。
	## 地図の大きさとスタイルは設定から渡す。接続時はまず
	## 7x7 (57) で入り、希望の大きさは後から要求する。
	## `#ex-disp-magic` は Philly.ini の DispMagicClientSide 既定(on)に従う。
	var lines: Array[String] = []
	if p_char_id != null:
		lines.append("#open " + str(p_char_id))
	lines.append_array([
		"#version-cli 05107100",
		"#map-iv 2",
		"#status-iv 2",
		"#ex-switch eagleeye=form",
		"#ex-map size=%d" % p_map_size,
		"#ex-map style=%s" % p_map_style,
		"#ex-switch ex-move-recv=true",
		"#ex-switch ex-list-mode-end=true",
		"#ex-switch ex-disp-magic=" + ("true" if p_disp_magic else "false"),
		"#ex-switch ex-abspos=true",
		"#ex-switch fx=1",
		"#ex-switch height=1",
		"#ex-switch fastmove=1",
		"#ex-switch pet=1",
		"#ex-switch job=1",
		"#ex-switch big=1",
		"#ex-switch edge=1",
		"#ex-switch scene=1",
		"#ex-switch tod=1",
	])
	return lines


static func post_register_lines(p_map_size: int = 121, p_map_style: String = "solid", p_disp_magic: bool = true) -> Array[String]:
	## 新規キャラクター作成の成功後に送る、通常セッション用の残りの
	## 設定。`login_lines()` の後半(地図と ex-switch 群)と同じ並びで、
	## `#open` や間隔指定は作成時のものを送り済みなので含まない。
	var lines: Array[String] = [
		"#ex-map size=%d" % p_map_size,
		"#ex-map style=%s" % p_map_style,
		"#ex-switch ex-move-recv=true",
		"#ex-switch ex-list-mode-end=true",
		"#ex-switch ex-disp-magic=" + ("true" if p_disp_magic else "false"),
		"#ex-switch ex-abspos=true",
		"#ex-switch fx=1",
		"#ex-switch height=1",
		"#ex-switch fastmove=1",
		"#ex-switch pet=1",
		"#ex-switch job=1",
		"#ex-switch big=1",
		"#ex-switch edge=1",
		"#ex-switch scene=1",
		"#ex-switch tod=1",
	]
	return lines


func is_transferring() -> bool:
	## 世界移動の手続き中か (第74段: BGM ゲート用)。
	return _transfer_stage != ""


func v6_probe_lines() -> Array[String]:
	## phidm-v6 の検出プローブ。ログイン行の後ろに足して送る。
	## 従来サーバ・PHIDM NEO は未知の項目を読み捨てるので無害。
	## 視界は希望する地図の大きさから決める (どちらも奇数)。
	## サーバがクランプした実寸は返事 (`#ex-map view=`) で知る。
	var want := desired_map_size if desired_map_size > 0 else map_size
	var view := Vector2i(25, 19)
	if want >= 121:
		view = Vector2i(33, 25)
	return [
		"#ex-map mapsets=16 view=%d %d" % [view.x, view.y],
		"#ex-switch move=diag",
		"#ex-switch compress=deflate",
	]


func _arm_inflate() -> void:
	## 圧縮を申し込んだので、返事行の探索を始める。返事が来ない
	## サーバ (従来・NEO) では期限が来たら平文のまま続ける。
	_inflate.arm()
	_inflate_deadline = Time.get_ticks_msec() + 20000
	_inflate_error_noted = false


func v6_compress_on() -> bool:
	## deflate 圧縮が効いているか (テスト・確認用)。
	return _inflate.is_on()


func _reset_v6() -> void:
	## v6 の状態を落とす。接続・世界移動のたびに呼ぶ (サーバ側も
	## ログイン/転送の受け付けで v6 の状態を作り直すため)。
	v6_mode = false
	v6_view = Vector2i.ZERO
	v6_diag = false
	_inflate.reset()


func is_open() -> bool:
	return _state == "open"


func connect_to(p_host: String, p_port: int, p_char_id: String) -> void:
	host = p_host
	port = p_port
	char_id = p_char_id
	_stop_reader()
	_cancel_transfer_for_close()
	_lines.reset()
	_reset_pending_lines()
	_clear_inbox()
	_reset_v6()
	_parser = PhiParser.new()
	_send_queue.clear()
	_out_buffer = PackedByteArray()
	_keepalive_sent = false
	_warned = false
	_logged_in = false
	_logout_pending = false
	_logout_close_seen = false
	var err := _tcp.connect_to_host(host, port)
	if err != OK:
		_state = "closed"
		session_error.emit("接続出来ません: %s" % error_string(err))
		session_closed.emit()
		return
	_state = "connecting"
	_status_cache = StreamPeerTCP.STATUS_CONNECTING
	_last_recv_msec = Time.get_ticks_msec()
	_start_reader()


## 1行を送る。`\r` や `\n` を含む行は送らない。
## 世界移動の手順の間は、Python 版と同じく打った行を捨てる。
func send_line(line: String) -> void:
	if _transfer_stage != "":
		return
	# 系統魔法の唱える行はセッション内部の接頭辞。サーバへは送らず、
	# `unequip` だけを先に送って唱える行を覚える。
	if line.begins_with(PhiAutoUnequip.CAST_PREFIX):
		var first := _auto_unequip.start(line, _now_sec())
		if not first.is_empty():
			_send_queue.append(first)
		return
	if line.begins_with("#wphi-"):
		# セッション内部の接頭辞。サーバへは送らない。
		return
	if line.contains("\r") or line.contains("\n"):
		push_error("送る1行に改行を含める事はできません")
		return
	if line == "#ex-switch compress=deflate":
		# 登録直後のプローブなど、send_line 経由の申込みでも
		# 受信側の探索を始める (接続直後の申込みは poll 側でも張る)。
		_arm_inflate()
	if line == "#ulist":
		_parser.clear_users()
	if line.begins_with("#ex-map size="):
		# 要求した地図の大きさを覚える (メニュー・キー・手入力の
		# どれで送っても)。11x11 未対応サーバへの落とし直しは
		# この値を見て判断する。
		var v := line.trim_prefix("#ex-map size=").strip_edges()
		if v.is_valid_int():
			map_size = int(v)
		if v6_mode:
			# v6 モード中に size= を送るとサーバ側の v6 が解除され、
			# フレーム形式が黙って切り替わってしまう。大きさの
			# 記録だけ更新して、送信はしない。
			return
	_send_queue.append(line)


## `\n` 区切りの複数行を、行に分けて送る。
func send_text(text: String) -> void:
	var lines := text.split("\n")
	if text.ends_with("\n") and not lines.is_empty() and lines[lines.size() - 1] == "":
		lines.remove_at(lines.size() - 1)
	for line in lines:
		send_line(line)


## 系統魔法を唱える行を送る。自動装備外しが有効なら `#wphi-cast` の
## 1行にまとめて送り、セッションが `unequip` だけを先に送ってから
## 装備のリストを見て唱える。無効なら行をそのまま送る。
func send_system_magic(text: String, reequip: bool) -> void:
	if not auto_unequip_enabled:
		send_text(text)
		return
	var flag := "1" if (reequip and auto_equip) else "0"
	send_line(PhiAutoUnequip.CAST_PREFIX + flag + " " + "\t".join(text.split("\n")))


## リストを閉じた事をパーサへ伝える。サーバへは何も送らない。
func close_list() -> void:
	for event in _parser.end_list():
		event_received.emit(event)


## 切断を頼む。ログイン済みなら、まずサーバの正常ログアウト
## コマンド `exit` を送り、サーバがセーブして `#close` で閉じて
## くるのを待つ (サーバ側で「ログアウトした」と表示される)。
## `#x` を送るだけだとサーバはロストコネクションとして扱う。
## 世界移動の途中や未ログインなら、従来どおり `#x` で閉じる。
func disconnect_graceful() -> void:
	var was_transfer := _transfer_stage != ""
	_cancel_transfer_for_close()
	if _state == "open":
		_flush_queue()
		if _logged_in and not was_transfer and not has_login_override:
			_out_buffer.append_array(Cp932.encode("exit") + PackedByteArray([10]))
			_try_flush()
			_logout_pending = true
			_logout_close_seen = false
			_logout_deadline = _now_sec() + LOGOUT_TIMEOUT
			return
		_out_buffer.append_array(Cp932.encode("#x") + PackedByteArray([10]))
		_try_flush()
	# 受信スレッドを止め、outbox に残った分も送ってから閉じる。
	_stop_reader_draining_outbox()
	_try_flush()
	_tcp.disconnect_from_host()
	_state = "closed"


## 正常ログアウトの完了待ちかどうか。
func is_logout_pending() -> bool:
	return _logout_pending


## ログアウト待ちを終えて、接続を閉じる。
func _finish_logout() -> void:
	_drain_and_process_final()
	_logout_pending = false
	_logout_close_seen = false
	_stop_reader_draining_outbox()
	_try_flush()
	_tcp.disconnect_from_host()
	_state = "closed"
	session_closed.emit()


## 強制切断。`#x` を送らず、送受信の残りも捨てて、その場で閉じる。
func disconnect_force() -> void:
	_logout_pending = false
	_logout_close_seen = false
	_cancel_transfer_for_close()
	_send_queue.clear()
	_out_buffer = PackedByteArray()
	_stop_reader()
	_tcp.disconnect_from_host()
	_state = "closed"


## 毎フレーム呼ぶ。接続の確立・受信・送信・キープアライブを行う。
func poll() -> void:
	if _state == "closed" or _state == "idle":
		return
	# 受信スレッドが回している間は、状態はスレッドの観測を使う
	# (第75段)。世界移動の手順中はスレッドが止まるので従来どおり
	# ここで poll する。
	var status: int
	if _reader_active():
		status = _status_cache
	else:
		_tcp.poll()
		status = _tcp.get_status()
	if _state == "connecting":
		if status == StreamPeerTCP.STATUS_CONNECTED:
			_state = "open"
			_last_recv_msec = Time.get_ticks_msec()
			var lines := login_lines(char_id, map_size, map_style, disp_magic)
			if has_login_override:
				lines = login_override
			else:
				# phidm-v6 の検出プローブ (従来サーバでは読み捨て)。
				lines.append_array(v6_probe_lines())
				_arm_inflate()
			for line in lines:
				_send_queue.append(line)
			_flush_queue()
			_try_flush()
		elif status == StreamPeerTCP.STATUS_ERROR:
			_state = "closed"
			_stop_reader()
			session_error.emit("接続出来ません")
			session_closed.emit()
		return
	if status != StreamPeerTCP.STATUS_CONNECTED:
		# 閉じる前に、届いている行を全部処理する (第117段)。
		# サーバは切断直前に別れの行 (「セーブ中...」「また会い
		# ましょう」) や死亡メッセージを送ってから閉じるが、
		# 状態変化の検出が先に立つと未処理のまま捨てられ、
		# 正常終了が強制切断のように見えていた。
		_drain_and_process_final()
		_state = "closed"
		_stop_reader()
		if _logout_pending:
			# 正常ログアウトの完了としてサーバが閉じた。異常ではない。
			_logout_pending = false
			_logout_close_seen = false
		else:
			session_error.emit("切断されました")
		session_closed.emit()
		return
	# 世界移動の手順の間は、移動元の行を処理しない (手順側が読む)。
	if _transfer_stage != "":
		_poll_transfer()
		_flush_queue()
		_try_flush()
		return
	# 受信
	_drain_available()
	# 圧縮の返事が期限までに来なければ、探索用に残した平文を
	# 放出して従来どおり続ける (従来サーバ・NEO は返事をしない)。
	if _inflate.is_armed() and Time.get_ticks_msec() > _inflate_deadline:
		var held := _inflate.flush_armed()
		if not held.is_empty():
			_feed_lines(held)
	# 溜まった行を処理する (上限付き。世界移動が始まったら
	# 残りは保留する)。
	_process_pending_lines()
	# 正常ログアウトの後始末: `#close` が来たら閉じ、期限を過ぎたら
	# 従来どおり `#x` で閉じる (仲間を連れている等でサーバが
	# ログアウトを断った場合)。
	if _logout_pending:
		if _logout_close_seen:
			_finish_logout()
			return
		if _now_sec() > _logout_deadline:
			_out_buffer.append_array(Cp932.encode("#x") + PackedByteArray([10]))
			_try_flush()
			_finish_logout()
			return
	# 送信
	_flush_queue()
	_try_flush()
	# キープアライブ
	var quiet_sec := float(Time.get_ticks_msec() - _last_recv_msec) / 1000.0
	if not _keepalive_sent and quiet_sec >= KEEPALIVE_AFTER:
		_keepalive_sent = true
		_send_queue.append("#code-sjis")
		_flush_queue()
		_try_flush()
	elif _keepalive_sent and not _warned and quiet_sec >= WARN_AFTER:
		_warned = true
		session_error.emit("サーバから3分間応答がありません")


func _drain_and_process_final() -> void:
	## 切断を確定する前に、受信済みの行を残らず処理する。
	## 読み取りスレッドが最後の塊を運んでくる猶予として、
	## 空になるまで数回取り込む。世界移動の手順中は手順側が
	## 読むので何もしない。
	if _transfer_stage != "":
		return
	for i in 6:
		_drain_available()
		_process_pending_lines()
		_inbox_mutex.lock()
		var left := not _inbox_chunks.is_empty()
		_inbox_mutex.unlock()
		if not has_pending_lines() and not left:
			break
		OS.delay_msec(1)


func _drain_available() -> void:
	## ソケットに届いているバイトを未処理行へ移す。
	## 未処理行が上限 (MAX_PENDING_LINES) まで溜まっている時は
	## 取り込まず、届いたバイトはソケット/inbox 側に残して背圧に
	## する (行は捨てない。第146段)。
	if pending_line_count() >= MAX_PENDING_LINES:
		return
	if _reader_active():
		# スレッドが運んできた塊を行へ分ける (第75段)。
		var chunks: Array[PackedByteArray] = []
		_inbox_mutex.lock()
		chunks = _inbox_chunks
		_inbox_chunks = []
		_inbox_bytes = 0
		_inbox_mutex.unlock()
		var fed := 0
		for chunk in chunks:
			if chunk.is_empty():
				fed += 1
				continue
			if pending_line_count() >= MAX_PENDING_LINES:
				break
			_last_recv_msec = Time.get_ticks_msec()
			_keepalive_sent = false
			_warned = false
			_feed_lines(chunk)
			fed += 1
		if fed < chunks.size():
			# 上限で止めた残りは inbox の先頭へ戻す (その間に
			# スレッドが運んできた新しい塊より前。第146段)。
			var rest := chunks.slice(fed)
			var rest_bytes := 0
			for c in rest:
				rest_bytes += c.size()
			_inbox_mutex.lock()
			var merged: Array[PackedByteArray] = []
			merged.append_array(rest)
			merged.append_array(_inbox_chunks)
			_inbox_chunks = merged
			_inbox_bytes += rest_bytes
			_inbox_mutex.unlock()
		return
	var guard := 0
	while _tcp.get_available_bytes() > 0 and guard < 64:
		guard += 1
		var result := _tcp.get_data(_tcp.get_available_bytes())
		if result[0] != OK:
			break
		var chunk: PackedByteArray = result[1]
		if chunk.is_empty():
			break
		_last_recv_msec = Time.get_ticks_msec()
		_keepalive_sent = false
		_warned = false
		_feed_lines(chunk)


func _feed_lines(chunk: PackedByteArray) -> void:
	## 届いた塊を行へ分け、未処理行へ足す。トレース有効時は
	## 分けた行の生バイトも残す (第82段)。
	## v6 の圧縮を申し込んである時は、先に PhiInflate を通す
	## (返事行の境界の検出と、その後ろの解凍)。
	var plain := _inflate.feed(chunk)
	if _inflate.failed and not _inflate_error_noted:
		_inflate_error_noted = true
		session_error.emit("通信の圧縮 (deflate) の解読に失敗しました")
	if plain.is_empty():
		return
	var got := _lines.feed(plain)
	if wire_trace:
		for ln in got:
			_trace_wire("RECV", ln)
	_pending_lines.append_array(got)


func drain_socket() -> void:
	## バイトの取り込みだけ行う (行の処理はしない)。表示など
	## 重い処理の直後にもう一度ソケットを空けておくために使う
	## (第62段)。接続が開いていて世界移動中でない時だけ。
	if _state != "open" or _transfer_stage != "":
		return
	if not _reader_active():
		_tcp.poll()
	_drain_available()


# -- 受信スレッドの本体 (第75段) -----------------------------------

func _reader_active() -> bool:
	## 受信スレッドが今ソケットを担当しているか。世界移動の
	## 手順中はスレッドを止めるので、その間は false。
	return _reader_thread != null and _transfer_stage == ""


func _start_reader() -> void:
	if not threaded_reader or _reader_thread != null:
		return
	_reader_stop = false
	_reader_thread = Thread.new()
	if _reader_thread.start(Callable(self, "_reader_loop")) != OK:
		_reader_thread = null


func _stop_reader() -> void:
	if _reader_thread == null:
		return
	_reader_stop = true
	_reader_thread.wait_to_finish()
	_reader_thread = null


func _stop_reader_draining_outbox() -> void:
	## スレッドを止める前に、outbox に残った送信分を
	## _out_buffer の先頭へ戻す (呼び出し側が直接送る)。
	_outbox_mutex.lock()
	var rest := _outbox_bytes
	_outbox_bytes = PackedByteArray()
	_outbox_mutex.unlock()
	_stop_reader()
	if not rest.is_empty():
		_out_buffer = rest + _out_buffer


func _clear_inbox() -> void:
	_inbox_mutex.lock()
	_inbox_chunks = []
	_inbox_bytes = 0
	_inbox_mutex.unlock()
	_outbox_mutex.lock()
	_outbox_bytes = PackedByteArray()
	_outbox_mutex.unlock()


func _reader_loop() -> void:
	## ソケットの読み取りと outbox の送出だけを行う。
	## 行への分割や解釈はメインスレッド (従来どおり)。
	var out_rest := PackedByteArray()
	var was_connected := false
	while not _reader_stop:
		if _reader_paused:
			# 世界移動の手順中はメインスレッドが直接読む。
			OS.delay_msec(2)
			continue
		var peer := _tcp
		if peer == null:
			OS.delay_msec(2)
			continue
		peer.poll()
		_status_cache = peer.get_status()
		if _status_cache == StreamPeerTCP.STATUS_CONNECTED:
			was_connected = true
		elif not was_connected:
			# 第170段: 接続が確立する前のソケットへ読み書き
			# しない (未接続ソケットへの get_available_bytes は
			# エラーを出し続け、ネイティブ側の状態も不定)。
			# 状態の観測だけ続けて、メイン側の処理を待つ。
			# 一度つながった後は、切断直前の残りバイトを
			# 拾えるよう従来どおり読みを試みる。
			OS.delay_msec(2)
			continue
		_outbox_mutex.lock()
		if not _outbox_bytes.is_empty():
			out_rest.append_array(_outbox_bytes)
			_outbox_bytes = PackedByteArray()
		_outbox_mutex.unlock()
		if not out_rest.is_empty() \
				and _status_cache == StreamPeerTCP.STATUS_CONNECTED:
			var r := peer.put_partial_data(out_rest)
			if r[0] == OK:
				var sent: int = r[1]
				if sent >= out_rest.size():
					out_rest = PackedByteArray()
				elif sent > 0:
					out_rest = out_rest.slice(sent)
			# 送れなかった時 (0 バイト・エラーを含む) は残りを
			# 捨てずに次回へ持ち越す (第82段)。以前はエラーの時に
			# 丸ごと捨てており、一時的な送信不可で 行が欠ける
			# 恐れがあった。恒常的なエラーなら接続状態の監視が
			# 切断として処理する。
		var avail := peer.get_available_bytes()
		if avail > 0:
			# 滞留が上限に達していたら読まずに待つ (背圧。
			# 第146段)。outbox の送出は上の処理で続いている。
			_inbox_mutex.lock()
			var inbox_full := _inbox_bytes >= MAX_INBOX_BYTES
			_inbox_mutex.unlock()
			if inbox_full:
				OS.delay_msec(1)
				continue
			var res := peer.get_data(avail)
			if res[0] == OK:
				var chunk: PackedByteArray = res[1]
				if not chunk.is_empty():
					_inbox_mutex.lock()
					_inbox_chunks.append(chunk)
					_inbox_bytes += chunk.size()
					_inbox_mutex.unlock()
			continue
		OS.delay_msec(1)
	# 止まる前に、拾った送信分だけは出し切る。
	if not out_rest.is_empty() and _tcp != null:
		_tcp.put_partial_data(out_rest)


func shutdown_for_quit() -> void:
	## アプリ終了専用の停止 (第170段)。正常ログアウトの完了
	## 待ち (disconnect_graceful) のまま終了すると受信
	## スレッドが残り、エンジン終了時の Thread 破棄で
	## 落ちる事がある。送出済みの exit を直接送り切ってから
	## スレッドを止めて wait し、ソケットを閉じる。
	_logout_pending = false
	_logout_close_seen = false
	_cancel_transfer_for_close()
	_stop_reader_draining_outbox()
	_try_flush()
	if _tcp != null:
		_tcp.disconnect_from_host()
	_state = "closed"


# 注: NOTIFICATION_PREDELETE ではスクリプト実体が既に無効で
# メソッドもメンバも触れないため、解放時の後始末には使えない
# (第170段で実測)。受信スレッドは切断・タブ終了・アプリ終了の
# 各経路で明示的に止める (disconnect_* / shutdown_for_quit)。


func has_pending_lines() -> bool:
	## 受信したのに未処理の行が残っているか。
	return _pending_head < _pending_lines.size()


func pending_line_count() -> int:
	## 未処理行の数 (描き直しの後回し判定などに使う)。
	return _pending_lines.size() - _pending_head


func poll_burst() -> void:
	## poll() に加え、未処理行が残っている間は poll() を追加で
	## 回す (1 フレーム最大 5 回)。大量行のバースト中もソケットを
	## 空け続け、サーバ側の送信バッファ溢れ切断を避ける。
	## 全体の時間も絞る (1 回の処理自体が時間で区切られている)。
	poll()
	var start := Time.get_ticks_msec()
	var guard := 0
	while has_pending_lines() and _state == "open" and guard < 4:
		if Time.get_ticks_msec() - start >= 20:
			break
		guard += 1
		poll()


## 1 回の行処理にかけてよい時間 (ミリ秒)。行数上限に加えて
## 時間でも区切る: ログ表示が重いと 120 行でもフレームが
## 秒単位に伸び、その間ソケットを読めずサーバ側が溢れて
## 切断されるため。テストから差し替えられるよう変数にする。
var process_budget_msec := 8


func _reset_pending_lines() -> void:
	## 未処理行を丸ごと捨てる (接続し直し・世界移動の確定時)。
	_pending_lines.clear()
	_pending_head = 0


func _compact_pending_lines() -> void:
	## 消費済みの先頭を落とす (第146段)。空になっていれば丸ごと
	## 捨て、溜まっていれば残りを切り詰める。どちらの頻度も
	## 消費行数に比例するため、消費は償却 O(1) に収まる。
	if _pending_head == 0:
		return
	if _pending_head >= _pending_lines.size():
		_pending_lines.clear()
		_pending_head = 0
	elif _pending_head >= PENDING_COMPACT_AT:
		_pending_lines = _pending_lines.slice(_pending_head)
		_pending_head = 0


func _process_pending_lines() -> void:
	## 溜まった受信行を処理する。1 回で処理する行数は
	## MAX_LINES_PER_POLL まで、時間は process_budget_msec まで
	## (理由は定数のコメント参照)。消費は先頭インデックス方式
	## (第146段。pop_front の転記コストを無くす)。
	var count := 0
	var start := Time.get_ticks_msec()
	while _pending_head < _pending_lines.size() and _transfer_stage == "" and count < MAX_LINES_PER_POLL:
		var line := _pending_lines[_pending_head]
		_pending_head += 1
		_process_line(line)
		count += 1
		if count % 16 == 0 and Time.get_ticks_msec() - start >= process_budget_msec:
			break
	_compact_pending_lines()


func _process_line(line: PackedByteArray) -> void:
	# 行フック(新規キャラクター作成のプロンプト応答)。パーサ処理の前に、
	# 解読済みの行をそのまま渡す。
	if line_observer.is_valid():
		line_observer.call(Cp932.decode(line))
	# 自動装備外し: 地形はバイナリなので判定に掛けない。それ以外の行は
	# パーサの前に横取り判定をし、横取りした行はパーサへ渡さない
	# (Python 版 session.process_line と同じ)。
	if not has_login_override and not _is_terrain_line(line):
		var filtered := _auto_unequip.filter(
			PhiTags.strip_tags(Cp932.decode(line)), _now_sec())
		if bool(filtered["hidden"]):
			for reply_line in filtered["reply"]:
				_send_queue.append(str(reply_line))
			return
	var produced := false
	for event in _parser.feed(line):
		produced = true
		if event.get("type") == "notice" and event.has("name"):
			_logged_in = true
		if event.get("type") == "v6view":
			# v6 モードの入り・抜けはセッションの状態へ反映する
			# (イベント自体は UI へもそのまま流す)。
			if bool(event.get("accepted", false)):
				v6_mode = true
				v6_view = Vector2i(int(event.get("w", 0)), int(event.get("h", 0)))
			else:
				_reset_v6()
		elif event.get("type") == "v6move":
			v6_diag = bool(event.get("diag", false))
		if _logout_pending and event.get("type") == "connection":
			# 自分から頼んだ正常ログアウトへの `#close`。切断の
			# 後始末は poll 側で行うので、イベントとしては出さない。
			_logout_close_seen = true
			continue
		if event.get("type") == "worldTransfer" and not has_login_override:
			# 世界移動はセッションが引き受ける (UI へは出さない)。
			_begin_transfer(str(event.get("server", "")))
		elif event.get("type") == "_internal":
			if event.get("action") == "lag":
				_send_queue.append("#end-lag")
			elif event.get("action") == "remap":
				_send_queue.append("#map")
		else:
			event_received.emit(event)
	# BGM 通知(#bgm / #ex-bgm-speed)はパーサが wphi 互換で無視する
	# ので、イベントにならなかった '#' 行だけをここで拾う(第5段)。
	# #more の中の行はパーサが message イベントにするので対象にならない。
	if not produced and not line.is_empty() and line[0] == 0x23:
		var bgm_event := PhiParser.bgm_event_for_line(Cp932.decode(line))
		if not bgm_event.is_empty():
			event_received.emit(bgm_event)


## 送受信トレース (第82段、診断用)。有効な間、送る行と受けた行の
## 生バイト (16進) を wire_trace_lines に溜める。書き出しは
## キャラクター側が Logs/wire_*.log へ行う。
var wire_trace := false
var wire_trace_lines: Array[String] = []
var _wire_trace_count := 0
const WIRE_TRACE_CAP := 20000


func _trace_wire(kind: String, bytes: PackedByteArray) -> void:
	if not wire_trace or _wire_trace_count >= WIRE_TRACE_CAP:
		return
	_wire_trace_count += 1
	wire_trace_lines.append("%d %s %s" % [Time.get_ticks_msec(), kind, bytes.hex_encode()])


func trace_text(text: String) -> void:
	## トレースへ注記行を足す (第85段、キーイベントなどの記録用)。
	if not wire_trace or _wire_trace_count >= WIRE_TRACE_CAP:
		return
	_wire_trace_count += 1
	wire_trace_lines.append("%d %s" % [Time.get_ticks_msec(), text])


func _flush_queue() -> void:
	for line in _send_queue:
		var enc := Cp932.encode(line)
		enc.append(10)
		_trace_wire("SENT", enc)
		_out_buffer.append_array(enc)
	_send_queue.clear()


func _try_flush() -> void:
	if _out_buffer.is_empty():
		return
	if _reader_active():
		# 送信も受信スレッドに任せる (第75段)。スレッドが
		# outbox を拾って put_partial_data する。
		_outbox_mutex.lock()
		_outbox_bytes.append_array(_out_buffer)
		_outbox_mutex.unlock()
		_out_buffer = PackedByteArray()
		return
	var result := _tcp.put_partial_data(_out_buffer)
	if result[0] != OK:
		return
	var sent: int = result[1]
	if sent >= _out_buffer.size():
		_out_buffer = PackedByteArray()
	elif sent > 0:
		_out_buffer = _out_buffer.slice(sent)


# -- 世界移動 ---------------------------------------------------------

static func transfer_target(server: String) -> Variant:
	## `#ch-srv` の移動先。"host:port" を [host, port] にする。
	## ポートが読めない・範囲外なら null (Python 版と同じ)。
	var idx := server.rfind(":")
	if idx <= 0:
		return null
	var h := server.substr(0, idx)
	var p := server.substr(idx + 1)
	if not p.is_valid_int():
		return null
	var port := p.to_int()
	if port < 0 or port > 65535:
		return null
	return [h, port]


func _system_message(text: String) -> void:
	## クライアント内の知らせ。ログに混ぜて出す。
	event_received.emit({"type": "message", "channel": "system", "text": text, "markup": false})


func _begin_transfer(server: String) -> void:
	if _transfer_stage != "":
		return
	var target: Variant = transfer_target(server)
	if target != null and str(target[0]).to_lower() != host.to_lower():
		# 今と違うホストへは、キャラ ID を送る前に確かめる。
		_transfer_host = str(target[0])
		_transfer_port = int(target[1])
		_transfer_stage = "confirm"
		_transfer_deadline = Time.get_ticks_msec() + int(TRANSFER_TIMEOUT * 1000.0)
		transfer_confirm_requested.emit(_transfer_host, _transfer_port)
		return
	_start_gate(target)


## 世界移動の確認への答え。True = 行く、False = やめる。
## 期限切れもやめる扱い (poll 側から False で呼ばれる)。
func answer_transfer(yes: bool) -> void:
	if _transfer_stage != "confirm":
		return
	_transfer_stage = ""
	if not yes:
		_system_message("世界移動をやめました")
		_send_queue.append("#no-srv")
		_last_recv_msec = Time.get_ticks_msec()
		return
	_start_gate([_transfer_host, _transfer_port])


func _start_gate(target: Variant) -> void:
	_system_message("転送先世界へゲート接続開始...")
	if target == null:
		_fail_stay("転送先の世界が見つかりません", "#no-srv")
		return
	_transfer_host = str(target[0])
	_transfer_port = int(target[1])
	_dst_tcp = StreamPeerTCP.new()
	_dst_lines.reset()
	_dst_out = PackedByteArray()
	var err := _dst_tcp.connect_to_host(_transfer_host, _transfer_port)
	if err != OK:
		_fail_stay("転送先の世界が見つかりません", "#no-srv")
		return
	_transfer_stage = "connecting"
	_transfer_deadline = Time.get_ticks_msec() + int(CONNECT_TIMEOUT * 1000.0)


## 移動に失敗して移動元に留まる。src_line は移動元へ送る行。
func _fail_stay(message: String, src_line: String) -> void:
	if not message.is_empty():
		_system_message(message)
	if not src_line.is_empty():
		_send_queue.append(src_line)
	_close_dst()
	_transfer_stage = ""
	_last_recv_msec = Time.get_ticks_msec()
	_keepalive_sent = false
	_warned = false


## `#trs-ok` 待ちの失敗。待つ間に届いた行は処理し直す。
func _fail_trans() -> void:
	_send_queue.append("#ch-srv-no")
	_system_message("転送失敗")
	_close_dst()
	_transfer_stage = ""
	_last_recv_msec = Time.get_ticks_msec()
	_keepalive_sent = false
	_warned = false
	var skipped := _skipped_lines
	_skipped_lines = []
	for line in skipped:
		_process_line(line)


## 移動の完了。接続を移動先へ差し替える。
func _complete_transfer() -> void:
	var lines: Array[String] = ["#ch-srv-ok"]
	# 世界移動でもまず 7x7 で入り、希望 (desired_map_size) への
	# 昇格は追随完了後に PhiCharacter が試す。未対応で落とした
	# 接続の状態は持ち越さない。
	map_size = 57
	lines.append_array(login_lines(null, map_size, map_style, disp_magic))
	# 転送先でも v6 を検出し直す (サーバは転送の受け付けで
	# v6 の状態を作り直す)。
	lines.append_array(v6_probe_lines())
	for line in lines:
		_dst_out.append_array(Cp932.encode(line))
		_dst_out.append(10)
	_dst_flush()
	_system_message("転送完了")
	var old_tcp := _tcp
	_tcp = _dst_tcp
	_dst_tcp = null
	_lines = _dst_lines
	_dst_lines = LineBuffer.new()
	_reset_v6()
	# 転送先でも圧縮を申し込んである (上のプローブ行)。
	_arm_inflate()
	_parser = PhiParser.new()
	host = _transfer_host
	port = _transfer_port
	_send_queue.clear()
	_reset_pending_lines()
	_clear_inbox()
	_out_buffer = _dst_out
	_dst_out = PackedByteArray()
	_skipped_lines.clear()
	_transfer_stage = ""
	_last_recv_msec = Time.get_ticks_msec()
	_keepalive_sent = false
	_warned = false
	old_tcp.disconnect_from_host()
	transfer_completed.emit()


func _poll_transfer() -> void:
	var now := Time.get_ticks_msec()
	match _transfer_stage:
		"confirm":
			if now > _transfer_deadline:
				answer_transfer(false)
		"connecting":
			_dst_tcp.poll()
			var st := _dst_tcp.get_status()
			if st == StreamPeerTCP.STATUS_CONNECTED:
				_system_message("転送先世界に転送準備要求...")
				_dst_out.append_array(Cp932.encode("#reserve " + char_id))
				_dst_out.append(10)
				_dst_flush()
				_transfer_stage = "reserve"
				_transfer_deadline = now + int(TRANSFER_TIMEOUT * 1000.0)
			elif st == StreamPeerTCP.STATUS_ERROR or now > _transfer_deadline:
				_fail_stay("転送先の世界が見つかりません", "#no-srv")
		"reserve":
			if now > _transfer_deadline:
				_fail_stay("転送準備失敗。転送先の世界で同時接続数をオーバーしている可能性があります。", "#no-srv")
				return
			_dst_tcp.poll()
			if _dst_tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
				_fail_stay("転送準備失敗。転送先の世界で同時接続数をオーバーしている可能性があります。", "#no-srv")
				return
			_dst_flush()
			for line in _dst_read_lines():
				var text := Cp932.decode(line)
				if text == "#rsv-ok":
					_system_message("転送元世界に転送要求...")
					_skipped_lines.clear()
					_send_queue.append("#trans %s %d" % [_transfer_host, _transfer_port])
					_transfer_stage = "trans"
					_transfer_deadline = now + int(TRANSFER_TIMEOUT * 1000.0)
					return
				if text == "#rsv-no" or text == "#x":
					_fail_stay("転送準備失敗。転送先の世界で同時接続数をオーバーしている可能性があります。", "#no-srv")
					return
				# それ以外の行は捨てる
		"trans":
			if now > _transfer_deadline:
				_fail_trans()
				return
			var guard := 0
			while _tcp.get_available_bytes() > 0 and guard < 64:
				guard += 1
				var result := _tcp.get_data(_tcp.get_available_bytes())
				if result[0] != OK:
					break
				var chunk: PackedByteArray = result[1]
				if chunk.is_empty():
					break
				_last_recv_msec = Time.get_ticks_msec()
				# 移動元が v6 で deflate を交渉済みの時は、`#trs-ok` /
				# `#trs-no` も圧縮されて届く。通常受信と同じく
				# PhiInflate を通さないと行として認識できない
				# (平文の移動元では素通しになる)。
				for line in _lines.feed(_inflate.feed(chunk)):
					var text := Cp932.decode(line)
					if text == "#trs-ok":
						_complete_transfer()
						return
					if text == "#trs-no":
						_fail_trans()
						return
					_skipped_lines.append(line)


func _dst_flush() -> void:
	if _dst_tcp == null or _dst_out.is_empty():
		return
	var result := _dst_tcp.put_partial_data(_dst_out)
	if result[0] != OK:
		return
	var sent: int = result[1]
	if sent >= _dst_out.size():
		_dst_out = PackedByteArray()
	elif sent > 0:
		_dst_out = _dst_out.slice(sent)


func _dst_read_lines() -> Array[PackedByteArray]:
	var out: Array[PackedByteArray] = []
	if _dst_tcp == null:
		return out
	var guard := 0
	while _dst_tcp.get_available_bytes() > 0 and guard < 64:
		guard += 1
		var result := _dst_tcp.get_data(_dst_tcp.get_available_bytes())
		if result[0] != OK:
			break
		var chunk: PackedByteArray = result[1]
		if chunk.is_empty():
			break
		out.append_array(_dst_lines.feed(chunk))
	return out


func _close_dst() -> void:
	if _dst_tcp != null:
		_dst_tcp.disconnect_from_host()
		_dst_tcp = null
	_dst_out = PackedByteArray()


func _cancel_transfer_for_close() -> void:
	_close_dst()
	_transfer_stage = ""
	_skipped_lines.clear()


static func _now_sec() -> float:
	## 秒単位の時刻 (Python 版のループ時刻に相当)。
	return float(Time.get_ticks_msec()) / 1000.0


static func _is_terrain_line(line: PackedByteArray) -> bool:
	## 地形のバイナリ行か (`#m57 M` / `#map M` / `#v6 R`)。
	## `#v6 R` は (chip, attr) の生バイト対なので、文字列として
	## フィルタに掛けない。
	if line.size() < 6:
		return false
	var head := Cp932.decode(line.slice(0, 6))
	return head == "#m57 M" or head == "#map M" or head == "#v6 R"
