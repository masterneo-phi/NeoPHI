# NeoPHI

PHI オンラインゲーム用の新しいクライアントです。Godot 版をメインに、Python 版を参照実装として開発しています。

## フォルダ

- `godot/` — Godot 4.7 版クライアント（メイン）。Godot でプロジェクトを開いて実行できます。詳しくは `godot/README.md` を参照してください。
- `python/` — Python 版クライアント（参照実装）。標準ライブラリのみで動きます。詳しくは `python/README.md` を参照してください。

## グラフィックスについて

このリポジトリにはゲームのグラフィックス（BMP・MIDI など）を含みません。クライアントは実行時に、利用者の Philly / wphi フォルダからグラフィックスを読み込みます。

## ライセンス

リポジトリ直下と `godot/`・`python/` に MIT ライセンスの `LICENSE` があります。

## License

NeoPHI is licensed under the MIT License (see LICENSE). Third-party
graphics and sound assets in the full distribution packages are not part
of this repository and are not covered by that license (see NOTICE.md);
they can be obtained through the client's update-download (unew) feature.

## Code signing policy

Free code signing provided by [SignPath.io](https://about.signpath.io),
certificate by [SignPath Foundation](https://signpath.org).

- Authors and reviewers: [Master NEO](https://github.com/masterneo-phi)
- Approvers: [Master NEO](https://github.com/masterneo-phi)

Only the Windows executable built from this repository by GitHub Actions
is code-signed.

## Privacy policy

NeoPHI connects to game servers specified by the user. At startup it
checks GitHub (api.github.com) for the latest release; this automatic
check can be turned off in the Tools menu ("起動時に更新を自動確認"),
and a manual check remains available. When the user runs the
update-download (unew) feature, it fetches asset packs from tofup.net.
Images linked by the game server are fetched from the URLs the server
provides. No other information is transferred to other networked systems.

## Uninstall

NeoPHI is distributed as a zip archive and does not install itself.
To uninstall, delete the extracted folder and the settings folder
(`%APPDATA%\Godot\app_userdata\NeoPHI` on Windows).
