# YouTubePro

iOS向けYouTubeアプリの拡張版（日本語向け）です。設定・ダウンロード・拡張機能は日本語表示で、無料で利用できます（ライセンス認証はありません）。

## 機能

- 広告の非表示、SponsorBlockによるスポンサー区間のスキップ
- バックグラウンド再生、ピクチャ・イン・ピクチャ（PiP）
- ダウンロード（動画・音声・ショート・プレイリストの保存、写真アプリへの保存、バックアップと復元）
- 画質・字幕・再生速度・共有・低評価数の復活・音量ブーストなどのカスタマイズ
- A/Bテスト設定、追加調整、コンテンツ保持、ブロックフィルターなどの拡張機能
- Safari拡張「YouTubeProで開く」
- 設定ファイルの書き出し／読み込み（設定画面上部の「書き出し」「読み込み」ボタン、ファイル名は `YouTubePro.plist`）

## 利用について

- 無料です。ライセンスキーや認証は不要です。
- 最新版は [Releases](https://github.com/d51youkun/YouTubePro/releases) からダウンロードできます。
- 上流の更新に合わせて自動で新しい版がビルドされ、リリースされます。

## ライセンス

土台のtweakはMITライセンスのオープンソースで、日本語向けに作ることについて作者の許可を得ています。著作権表示とライセンス文は [LICENSE](LICENSE)、第三者表記は [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) に保持しています。

## ビルド

パッケージ処理は `tools/build_youtubepro.py`、上流の版チェックは `tools/check_upstream.py`、自前アドオンのソースは `src/YouTubeProAddOn.c` です。自動更新は `.github/workflows/auto-update.yml`（6時間ごと）で回ります。
