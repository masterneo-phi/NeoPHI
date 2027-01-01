class_name PhiFlashRules
extends RefCounted
## タスクバー / Dock 点滅 (window_request_attention) の判定
## (第177段)。Philly のフラッシュワード相当を、正規表現
## ファイル2つで受ける。
##
## - `FlashRegexp.ini`: 合った行は、窓が前面でも裏タブでも
##   点滅させる (明示指定なので前面判定をしない)。
## - `NotFlashRegexp.ini`: 合った行は点滅させない。
##   FlashRegexp より優先する。
## どちらも LogDeleteRegexp.ini と同じ形式 (1行目は説明文、
## 2行目以降が `/パターン/`、PCRE2 照合) で、読み込みは
## PhiLogFilter をそのまま使う。ファイルが無ければ空
## (既定パターンは持たない)。
##
## ファイル指定が無くても、窓が前面でない時は、タブや
## 発言の種類で絞らず、受信した行は基本全部点滅する
## (2027-01-02 ユーザー指示「ベースで全部フラッシュ」)。
## 除外したい行は NotFlashRegexp.ini で指定する。窓が
## 前面の時は通常行では点滅しない (FlashRegexp 合致と
## SoundFile 空ファイル名の明示指定だけは前面でも点滅)。
## 空行だけは点滅させない。
## 連続で呼んでも煩くならないよう、実際に点滅させた時刻
## から THROTTLE_MSEC の間は次の点滅を抑える (その間に
## 来た行は、既に点滅している窓への追加なので失われない)。

## 点滅の最小間隔 (ms)。
const THROTTLE_MSEC := 2000

var _flash_filter: PhiLogFilter = null
var _not_flash_filter: PhiLogFilter = null
## 最後に実際に点滅させた時刻 (msec、-1 はまだ無い)。
var _last_flash_msec := -1


func load_texts(flash_text: String, not_flash_text: String) -> void:
	## FlashRegexp.ini / NotFlashRegexp.ini の中身から読む。
	## 空文字は「ファイル無し」で、パターン無しになる。
	_flash_filter = _filter_from_text(flash_text)
	_not_flash_filter = _filter_from_text(not_flash_text)


static func _filter_from_text(text: String) -> PhiLogFilter:
	var filter := PhiLogFilter.new()
	if not text.is_empty():
		filter.load_text(text)
	return filter


func flash_pattern_count() -> int:
	return _flash_filter.pattern_count() if _flash_filter != null else 0


func not_flash_pattern_count() -> int:
	return _not_flash_filter.pattern_count() \
			if _not_flash_filter != null else 0


func matches_flash(line: String) -> bool:
	return _flash_filter != null and _flash_filter.matches(line)


func matches_not_flash(line: String) -> bool:
	return _not_flash_filter != null and _not_flash_filter.matches(line)


func should_flash(line: String, window_focused: bool,
		_background_tab: bool, _important: bool) -> bool:
	## スロットルを除いた判定。NotFlash が最優先で、次に
	## FlashRegexp (前面でも点滅)、それ以外は窓が前面で
	## ない時に全部点滅する。裏タブか重要行かは判定に
	## 使わない (呼び出し側の互換のため引数は残す)。
	if line.strip_edges().is_empty():
		return false
	if matches_not_flash(line):
		return false
	if matches_flash(line):
		return true
	return not window_focused


func should_flash_priv(line: String, window_focused: bool) -> bool:
	## priv 受信の従来判定 (前面でない時だけ点滅) に
	## NotFlash の除外だけを足したもの。
	if window_focused:
		return false
	return not matches_not_flash(line)


func should_flash_sound_rule(line: String) -> bool:
	## SoundFile.ini の空ファイル名ルール (明示のフラッシュ
	## 指定)。前面でも点滅し、NotFlash だけが止める。
	return not matches_not_flash(line)


func try_flash(decision: bool, now_msec: int) -> bool:
	## 判定が真でスロットルを過ぎていれば点滅してよいとし、
	## 時刻を記録する。呼び出し側は真の時だけ
	## window_request_attention() を呼ぶ。
	if not decision:
		return false
	if _last_flash_msec >= 0 \
			and now_msec - _last_flash_msec < THROTTLE_MSEC:
		return false
	_last_flash_msec = now_msec
	return true


func reset_throttle() -> void:
	_last_flash_msec = -1
