class_name PhiSoundEngine
extends Node
## 音の司令塔(第5段)。全タブ共有でメイン画面が1つ持つ。
##
## 効果音: 各タブから受けたログ行を PhiSeRules に照合し、
## 合った .wav を小さなプールで鳴らす(Philly は1音だけだが、
## ここでは同時に鳴っても破綻しないよう数チャンネル用意し、
## 空きが無ければ一番古いものを止めて使う)。ファイルが
## 見つからなければ無音。ファイル名が空のルールは、Philly と
## 同じく注意を促す合図(タスクバーフラッシュ相当)にする。
##
## BGM: PhiBgmPlayer への橋渡し。どのタブの曲を鳴らすかの
## 判断はメイン画面が行う。
##
## 音声 URL (第177段): ログ行の `/*snd=URL*/` タグと、
## SoundFile.ini に書かれた URL を、ダウンロードしてから
## 再生する (Godot に届きながらの再生は無いので、短い音声
## 前提で取得完了後に鳴らす)。取得したバイト列は
## user://SoundCache へ残し、2回目以降は即時再生する。
## 上限は1件 5MiB・15秒・同時取得2件 (待ち行列は8件まで、
## 超えた分は無音で捨てる)。失敗は無音で、ログは汚さない。
## 裸の URL は自動再生しない (タグ形式だけ)。

signal se_requested(path: String)
## 効果音が鳴り始めた / 鳴り終わった (サウンドテストの
## ハイライト用)。path は解決済みのファイルパス。
signal se_started(path: String)
signal se_finished(path: String)
signal flash_requested
## 空ファイル名ルールに合った行 (NotFlashRegexp の判定用)。
## 点滅そのものはメイン画面が PhiFlashRules で決める。
signal flash_line_requested(line: String)
## 音声 URL の再生開始 / 失敗 (確認・テスト用)。
signal sound_url_started(url: String)
signal sound_url_failed(url: String)

## 同時に鳴らせる効果音の数。
const SE_CHANNELS := 4
## 効果音の音量 (dB)。合成波形の効果音は BGM (MIDI) より大きく
## 聞こえるので、振幅で 1/4 程度に落とす (ユーザーの指定)。
const SE_VOLUME_DB := -12.0
## 音声 URL の上限 (第177段)。画像 (2MiB) より音声は
## 大きくなりがちなので 5MiB、待ちは画像と同じ15秒。
const SOUND_URL_MAX_BYTES := 5 * 1024 * 1024
const SOUND_URL_TIMEOUT_SEC := 15.0
const SOUND_URL_MAX_CONCURRENT := 2
const SOUND_URL_MAX_QUEUE := 8
## ディスクキャッシュ全体の上限。超えたら古い順に消す。
const SOUND_CACHE_MAX_BYTES := 64 * 1024 * 1024
const SOUND_CACHE_DIR := "user://SoundCache"
## 取得に失敗した URL を再試行しない間隔 (ms)。
const SOUND_URL_FAIL_COOLDOWN_MSEC := 60000

var _config: PhiConfig = null
var _roots: Array = []
var _rules := PhiSeRules.new()
var _bgm := PhiBgmPlayer.new()
var _se_players: Array[AudioStreamPlayer] = []
var _se_streams: Dictionary = {} # path -> AudioStream(読めなかったら null)
var _se_next := 0
var _se_playing_paths: Array[String] = [] # チャンネルごとの再生中パス
## 音声 URL のキャッシュ置き場 (テストで差し替えられる)。
var sound_cache_dir := SOUND_CACHE_DIR
var _url_streams: Dictionary = {} # url -> AudioStream
var _url_requests: Dictionary = {} # url -> HTTPRequest
var _url_queue: Array[String] = []
var _url_failed_at: Dictionary = {} # url -> 失敗時刻 (msec)
var _url_midi: MidiPlayer = null # 音声URLの .mid 用 (BGMとは別)


func _init() -> void:
	add_child(_bgm)
	for i in range(SE_CHANNELS):
		var player := AudioStreamPlayer.new()
		player.bus = "Master"
		player.volume_db = SE_VOLUME_DB
		add_child(player)
		_se_players.append(player)
		_se_playing_paths.append("")
		var ch := i
		player.finished.connect(func() -> void:
			var done := _se_playing_paths[ch]
			_se_playing_paths[ch] = ""
			if not done.is_empty():
				se_finished.emit(done))


func setup(p_config: PhiConfig, roots: Array) -> void:
	_config = p_config
	_roots = roots.duplicate()
	_bgm.soundfont_path = PhiSoundPaths.resolve_soundfont(_roots)


func set_se_texts(regexp_text: String, file_text: String) -> void:
	## SoundRegexp.ini / SoundFile.ini の中身を読み直す。
	_rules.load_texts(regexp_text, file_text)


func se_rule_count() -> int:
	return _rules.rule_count()


func soundfont_path() -> String:
	return _bgm.soundfont_path


func play_se_for_line(line: String) -> void:
	## ログ行1行に対して効果音を判定し、鳴らす。
	if _config == null or not _config.sound_play:
		return
	var entry := _rules.match_entry(line)
	if entry.is_empty():
		return
	if bool(entry["flash"]):
		flash_requested.emit()
		flash_line_requested.emit(line)
		return
	if PhiWav.is_http_url(str(entry["file"])):
		# SoundFile.ini の値が URL ならダウンロードして再生。
		play_sound_url(str(entry["file"]).strip_edges())
		return
	var path := PhiSoundPaths.resolve_se(str(entry["file"]), _roots)
	if path.is_empty():
		return # ファイルが無ければ無音で何もしない
	se_requested.emit(path)
	_play_se(path)


func play_se_entry(entry: String) -> void:
	## ログ行を介さない直接の効果音 (壁ぶつかり・選択・priv 受信
	## など、クライアント側の出来事用)。表記は SoundFile.ini と
	## 同じ (ルートからの相対か絶対)。
	if _config == null or not _config.sound_play:
		return
	if PhiWav.is_http_url(entry):
		play_sound_url(entry.strip_edges())
		return
	var path := PhiSoundPaths.resolve_se(entry, _roots)
	if path.is_empty():
		return
	se_requested.emit(path)
	_play_se(path)


func _play_se(path: String) -> void:
	var stream: Variant = _se_streams.get(path, false)
	if stream is bool:
		stream = PhiWav.load_audio_file(path)
		_se_streams[path] = stream
	if stream == null:
		return
	_play_stream(stream, path)


func _play_stream(stream: AudioStream, label: String) -> void:
	var ch := _se_next
	_se_next = (_se_next + 1) % _se_players.size()
	var player := _se_players[ch]
	# 使い回すチャンネルで前の音がまだ鳴っていたら、そちらの
	# 終了として先に知らせる (finished は来ないため)。
	var prev := _se_playing_paths[ch]
	if player.playing and not prev.is_empty():
		se_finished.emit(prev)
	player.stream = stream
	player.play()
	_se_playing_paths[ch] = label
	se_started.emit(label)


# -- 音声 URL (第177段) ------------------------------------------------------

func play_sound_urls_for_line(raw_line: String) -> void:
	## ログ行の `/*snd=URL*/` タグを全部再生する。
	## 裸の URL は対象にしない (PhiWav.extract_snd_urls)。
	for url in PhiWav.extract_snd_urls(raw_line):
		play_sound_url(url)


func play_sound_url(url: String) -> void:
	## 音声 URL を1件再生する。キャッシュ (メモリ→ディスク)
	## にあれば即時、無ければダウンロードしてから鳴らす。
	## 失敗・上限超過・設定 off はすべて無音。
	if _config == null or not _config.sound_play \
			or not _config.sound_url_play:
		return
	if not PhiWav.is_http_url(url):
		return
	se_requested.emit(url)
	if PhiWav.url_audio_ext(url) in ["mid", "midi"]:
		# MIDI は AudioStream にならないので、キャッシュ
		# ファイルをそのまま MIDI プレイヤーで鳴らす。
		if FileAccess.file_exists(_cache_path(url)):
			if _play_url_midi(_cache_path(url)):
				sound_url_started.emit(url)
			else:
				_mark_url_failed(url)
			return
	elif _url_streams.has(url):
		_play_stream(_url_streams[url], url)
		sound_url_started.emit(url)
		return
	var cached := _load_cached_url(url)
	if cached != null:
		_url_streams[url] = cached
		_play_stream(cached, url)
		sound_url_started.emit(url)
		return
	if _url_requests.has(url) or _url_queue.has(url):
		return # 取得中・待ち行列にある分で1回鳴る
	var failed_at := int(_url_failed_at.get(url, -1))
	if failed_at >= 0 and Time.get_ticks_msec() - failed_at \
			< SOUND_URL_FAIL_COOLDOWN_MSEC:
		return
	if _url_requests.size() >= SOUND_URL_MAX_CONCURRENT:
		if _url_queue.size() < SOUND_URL_MAX_QUEUE:
			_url_queue.append(url)
		return
	_start_url_download(url)


func sound_url_state(url: String) -> String:
	## 音声 URL の状態 (テスト・確認用):
	## cached/loading/queued/failed/""。
	if _url_streams.has(url) or FileAccess.file_exists(_cache_path(url)):
		return "cached"
	if _url_requests.has(url):
		return "loading"
	if _url_queue.has(url):
		return "queued"
	if _url_failed_at.has(url):
		return "failed"
	return ""


func _cache_path(url: String) -> String:
	var ext := PhiWav.url_audio_ext(url)
	var name := url.sha256_text() + ("." + ext if not ext.is_empty() else ".bin")
	return sound_cache_dir.path_join(name)


func _load_cached_url(url: String) -> AudioStream:
	if PhiWav.url_audio_ext(url) in ["mid", "midi"]:
		return null # MIDI はファイルのまま鳴らす側で扱う
	var path := _cache_path(url)
	if not FileAccess.file_exists(path):
		return null
	var data := FileAccess.get_file_as_bytes(path)
	if data == null or data.is_empty() or data.size() > SOUND_URL_MAX_BYTES:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		return null
	var stream := PhiWav.decode_audio_buffer(data, PhiWav.url_audio_ext(url))
	if stream == null:
		# 読めないキャッシュは消して取り直させる。
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return stream


func _start_url_download(url: String) -> void:
	var req := HTTPRequest.new()
	req.body_size_limit = SOUND_URL_MAX_BYTES
	req.max_redirects = 5
	req.timeout = SOUND_URL_TIMEOUT_SEC
	req.request_completed.connect(_on_url_downloaded.bind(url))
	add_child(req)
	_url_requests[url] = req
	if req.request(url, ["User-Agent: NeoPHI"]) != OK:
		_url_requests.erase(url)
		req.queue_free()
		_mark_url_failed(url)
		_pump_url_queue()


func _on_url_downloaded(result: int, response_code: int,
		_headers: PackedStringArray, body: PackedByteArray,
		url: String) -> void:
	var req: Variant = _url_requests.get(url, null)
	_url_requests.erase(url)
	if req != null and is_instance_valid(req):
		req.queue_free()
	var stream: AudioStream = null
	var midi_ok := false
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200 \
			and not body.is_empty() and body.size() <= SOUND_URL_MAX_BYTES:
		if PhiWav.url_audio_ext(url) in ["mid", "midi"]:
			midi_ok = PhiWav.is_midi_data(body)
		else:
			stream = PhiWav.decode_audio_buffer(body, PhiWav.url_audio_ext(url))
	if midi_ok:
		_url_failed_at.erase(url)
		_store_cached_url(url, body)
		if _config != null and _config.sound_play and _config.sound_url_play:
			if _play_url_midi(_cache_path(url)):
				sound_url_started.emit(url)
			else:
				_mark_url_failed(url)
	elif stream == null:
		_mark_url_failed(url)
	else:
		_url_failed_at.erase(url)
		_store_cached_url(url, body)
		_url_streams[url] = stream
		# 取得の間に設定が切られていたら鳴らさない。
		if _config != null and _config.sound_play and _config.sound_url_play:
			_play_stream(stream, url)
			sound_url_started.emit(url)
	_pump_url_queue()


func _play_url_midi(path: String) -> bool:
	## 音声URLで取得した .mid を1回だけ鳴らす (BGM の
	## 再生・リピートには触らない)。サウンドフォントが
	## 無ければ false。
	if not _bgm.midi_available():
		return false
	if _url_midi == null:
		_url_midi = MidiPlayer.new()
		_url_midi.load_all_voices_from_soundfont = true
		_url_midi.max_polyphony = 64
		add_child(_url_midi)
		_url_midi.volume_db = -10.0
		_url_midi.loop = false
		_url_midi.soundfont = _bgm.soundfont_path
	_url_midi.file = ProjectSettings.globalize_path(path)
	_url_midi.play()
	return _url_midi.playing


func _mark_url_failed(url: String) -> void:
	_url_failed_at[url] = Time.get_ticks_msec()
	sound_url_failed.emit(url)


func _pump_url_queue() -> void:
	while not _url_queue.is_empty() \
			and _url_requests.size() < SOUND_URL_MAX_CONCURRENT:
		var next_url: String = _url_queue.pop_front()
		if _url_streams.has(next_url):
			_play_stream(_url_streams[next_url], next_url)
			sound_url_started.emit(next_url)
			continue
		_start_url_download(next_url)


func _store_cached_url(url: String, body: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path(sound_cache_dir))
	var file := FileAccess.open(_cache_path(url), FileAccess.WRITE)
	if file == null:
		return
	file.store_buffer(body)
	file.close()
	_prune_sound_cache()


func _prune_sound_cache() -> void:
	## キャッシュ全体が上限を超えたら古い順に消す。
	var dir := DirAccess.open(sound_cache_dir)
	if dir == null:
		return
	var files: Array = []
	var total := 0
	for name in dir.get_files():
		var path := sound_cache_dir.path_join(name)
		var size := 0
		var f := FileAccess.open(path, FileAccess.READ)
		if f != null:
			size = int(f.get_length())
			f.close()
		total += size
		files.append({"path": path, "size": size,
				"mtime": int(FileAccess.get_modified_time(path))})
	if total <= SOUND_CACHE_MAX_BYTES:
		return
	files.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["mtime"]) < int(b["mtime"]))
	for item in files:
		if total <= SOUND_CACHE_MAX_BYTES:
			break
		DirAccess.remove_absolute(
				ProjectSettings.globalize_path(str(item["path"])))
		total -= int(item["size"])

# -- BGM の橋渡し ------------------------------------------------------------

func bgm_play(path: String) -> bool:
	if _config != null and not _config.play_bgm:
		return false
	return _bgm.play(path)


func bgm_stop() -> void:
	_bgm.stop()


func bgm_pause() -> void:
	_bgm.pause()


func bgm_resume() -> void:
	_bgm.resume()


func bgm_set_speed(percent: int) -> void:
	_bgm.set_speed(percent)


func bgm_current_path() -> String:
	return _bgm.current_path()


func bgm_state() -> String:
	return _bgm.state()


func bgm_player() -> PhiBgmPlayer:
	return _bgm
