# Torrent展開

.torrentファイルをインポートしてダウンロードし、中身のファイル種別ごとに
開けるiOSアプリ（iPhone/iPad、iOS 17+、日本語UI）。

- .torrentインポート（ファイル選択／URLから追加／Documents・Inbox自動取り込み／他アプリから開く）
- 1.0.1: ゲスト環境で.torrent選択時に「開く」が押せない問題を修正
- HTTP・UDPトラッカー（全件announce・状態表示）、DHT（BEP5）、PEX（BEP10/11。
  privateなtorrentではDHT/PEX無効）、ピアワイヤプロトコル自前実装（外部ライブラリなし）
- 1.1.0: info_hashのパーセントエンコード不良でトラッカー応答が読めなかった問題を修正
- 一時停止／再開（再起動後も進捗保持）、簡易シード
- 完了ファイル: 動画はタップでシェアシート、画像はプレビュー＋シェア、
  音声は再生＋シェア、PDF等はQuickLook、zip/IPAはアプリ内で展開
- マグネットリンクは未対応（メタデータ取得が別途必要なため）

ビルド: `ios/build_ipa.sh`（未署名IPA）。
テスト: `Tests/seed_and_test.py`（ローカルトラッカー＋シーダーで実ダウンロード検証）。
