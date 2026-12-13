# YouTubePro 固定仕様（2026-12-13 確定）

今後の YouTubePro は以下で固定する。最新版対応はしない。

- ベース: YouTube 21.24.3
- tweak: YTPlus (YTLite) 5.2.2
- Bundle ID: com.google.ios.youtube（表示名 YouTube）
- 内部バージョンは Mod バージョン（例 1.0.5）。アプリ内では実ベース
  バージョン 21.24.3 を申告する（LINE方式）。Info.plist の
  YTPEBaseVersion=21.24.3 / YTPEYTPlusVersion=5.2.2 / YTPEModVersion=<Mod版>

## 常時入れる調整（extras/YouTubeProExtras）

- 開発者・謝辞・サポート系メニューの削除
- YouTubePlus 表記 → YouTubePro 表記（タイトル/フッター/設定名）
- メニュー・設定・ダウンロード画面など全 UI 日本語
- ショート広告無し（設定キー＋広告ビュー非表示のみ。
  自動スキップ等の危ないフックは入れない）
- 公式プレイヤーの再生速度 0.25x〜10x
- YouTube Premium の宣伝・広告無し
- ユーザー提供 plist（com.dvntm.ytlite、36キー）をデフォルト設定に
  （set-if-absent、手動変更を上書きしない）
- ダイナミックアイランド非表示（1.0.6で強化：MPNowPlayingInfoCenterの
  情報＋再生状態、MPNowPlayingSession、MPRemoteCommandCenter無効化、
  AVPlayerItem外部メタデータ、YouTube側now-playing observerを全部遮断、
  Info.plistでLive Activity無効、定期クリア。リモコン操作は無効になる）
- ダウンロードは写真アプリのみ保存（成功後に本体側削除。
  音声は写真に入らないため本体に残る）
- リキッドガラス／タブバー整形は入れない

## 注意

- 1.0.3 のタブバー transform・広告自動スキップ・表示層スイープは
  実機バグのため撤去済み。再導入しない。
- このファイルは extras/ 配下に置き、上流同期（rsync 除外対象）で
  消えないようにする。
- 下のUI（タブバー）は提供ファイル（21.24.3＋YTPlus 5.2.2完成品）の
  まま変えない。extrasにタブバー整形系フックは入れない（完全無効）。

## 1.1.0（2026-12-13）
- YTLite dylib自体を外し、自分専用YouTubePro tweakとして自前実装
  （extras/YouTubeProExtras/Tweak.m + Pro.m、ObjCランタイムのみ、
  CydiaSubstrate/ElleKit依存禁止。旧Logos版は/Library/Frameworks参照で
  AppNextでdlopen失敗し起動クラッシュした）
- 日本語設定画面（YouTube設定右上「YouTubePro」ボタン）、広告除去、
  PiP（YouPiP）、現在動画を写真アプリへダウンロード、ロゴ変更、
  ボタン表示/非表示、速度0.25-10x、バックグラウンド再生、
  ダイナミックアイランド強い非表示
- 設定suiteはcom.dvntm.ytlite互換（plistデフォルト36キー有効）

## 1.2.1（2026-12-13）
- 1.2.0起動クラッシュ修正：YTLiteロードコマンド無効化時に作った
  LC_RPATH '@executable_path/Frameworks' が既存rpathと重複し、
  dyldが duplicate LC_RPATH でdlopenを拒否していた。
- パッケージ処理は extras/package.py を使うこと。ロードコマンドは
  変換でなく除去（後続を詰める）し、全Mach-OのLC_RPATH重複を
  自動で除去する。今後のビルドでも必ずこの処理を通す。

## 1.3.0（2026-12-13）
- 自前tweak再実装（1.1.0〜1.2.1）は撤回。提供IPA（21.24.3＋
  YTPlus 5.2.2完成品）をそのまま使い、YTLiteも他tweakも残す。
- 変更は最小extras（Tweak.m＋Translations.m、substrate依存なし）と
  YTLite.bundle文字列パッチのみ：プレミアム広告非表示、開発元を
  夏村洋平（リンクd51youkun）、設定全日本語、ショート広告非表示、
  YouTubePlus表記→YouTubePro、謝礼・謝辞・サポート・開発者削除。
- パッケージは package130.py 相当（rpath重複除去必須）。
