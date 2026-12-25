# cooViewer

🇯🇵 日本語 | 🇺🇸 [English](README.md)

cooViewer は macOS 向けの超軽量画像ビューアです。

coo 氏による[オリジナル版](https://coo-ona.github.io/cooViewer/)をもとに、Apple Silicon への対応や閲覧機能の改良を行っています。

## 動作環境

Universal Binary（Intel x86_64 / Apple Silicon arm64）

- **Intel Mac**　macOS 10.14 Mojave 以降（Quick Look 拡張は macOS 10.15 Catalina 以降）
- **Apple Silicon Mac**　macOS 11 Big Sur 以降

## 主な改善点

### スイッチバック

オリジナル版にはない、2か所を行き来する機能です。人物紹介や地図のページと本編のように、離れたページを見比べながら読めます。

- `⌥C` で今のページや見開きにチェックポイントを置く。ほかのフォルダ、アーカイブ、PDF に移っても、`C` でチェックポイントにスイッチバックできる
- チェックポイントでもう一度 `C` を押すと元の位置に戻る。チェックポイントは1か所だけで、ウィンドウを閉じるかアプリを終了すると消える
- 1ページずらした見開きや `⇧R` で組んだ見開きも、その組み合わせのまま戻る

使い方は[操作ガイド](docs/usage.md#スイッチバックで2か所を行き来する)を参照してください。

### 矢印キーと WASD による移動

初期設定では、左手の `W`・`A`・`S`・`D` がそれぞれ `↑`・`←`・`↓`・`→` と同じ働きをします。`⇧` と `⌥` も矢印と同様に使えます。`V` で表示方法を切り替えます。

`B` と `⇧B` で本やフォルダをまたいでブックマークを順方向・逆方向にたどれます。ウィンドウがないときは、`B` で最初のブックマーク、`⇧B` で最後のブックマークを直接開きます。`⌥B` でブックマークを追加・削除できます。

フォルダを開くと、直下の本・子フォルダ・画像が横一列に並びます。画像は1枚ずつ鑑賞でき、アーカイブと PDF では見開きで読めます。

**設定 → アピアランス → レイアウト** で、フォルダの表示枠数（初期値は3枠）と `T` のサムネイル一覧（初期値は3列×2段）を別々に選べます。

- `←` / `→` で画像、ページ、項目を移動する。`⌥←` / `⌥→` で送り方向に応じて先頭・末尾へ移る
- `↓` / `↑` で、同じ階層にある隣のフォルダ、アーカイブ、PDF へ移る。`⌥↓` / `⌥↑` で最後・最初へ移る
- `E`、`⌘↓` または `Return` で中央の項目を開く。`Q` または `⌘↑` で1つ上の階層へ戻る
- サブフォルダの画像を続けて表示するときは、`⇧↓` / `⇧↑` で次のサブフォルダの先頭・今のサブフォルダの先頭へ移る。先頭で `⇧↑` を押すと前へ戻る

閲覧中に `?` を押すと、今の画面のショートカットを見ながら操作できます。割り当ては **設定 → 入力** で変更できます。

旧版の標準配列を使っていた場合は新しい配列に切り替わります。カスタマイズした配列はそのまま使えます。[キーの一覧と更新前の配列への戻し方](docs/keybindings.md)

### macOS への対応

- macOS Sequoia 以降でのフルスクリーン表示と複数ディスプレイでの表示を改善
- 画像を含むアーカイブを Finder のサムネイルと Quick Look で表示

### 閲覧操作

- ファイル名に含まれる数字を考慮した並べ替えと降順表示に対応
- **設定 → 一般 → 閲覧の標準** で共通の送り方向と並び順を選択
- **閲覧 → 並べ替え** またはサムネイル一覧上部の **並び順** からシャッフル。閲覧ウィンドウを閉じるまでフォルダごとに同じ順を維持
- 「移動」メニューで画像・ページ・項目や前後のフォルダへ移動。登録した位置は「ブックマーク」から選択
- キー設定、読み方向、表示倍率に合わせてメニューのショートカット表示を更新
- **閲覧 → スライドの間隔** で再生間隔を変更。「標準」で設定の値に戻す
- 番号表示と移動バーの位置・配色の設定を拡充

### 安定性と日本語ファイル名

- 大量のフォルダやアーカイブを扱う際の応答性を改善
- 破損したアーカイブや読み込めない画像がある場合の処理を改善
- 濁点・半濁点を含むファイル名でも、履歴や前回の閲覧位置を復元できるよう改善

## インストール

### GitHub Releases

[最新リリース](https://github.com/ysmx/cooViewer/releases/latest)から `cooViewer.zip` をダウンロードして展開し、`cooViewer.app` を「アプリケーション」フォルダに移動します。

### Homebrew

[Homebrew](https://brew.sh/) の公式 Tap 以外で配布しているため、初回は `brew trust` でこの Cask を信頼してからインストールします。

```bash
brew trust --cask ysmx/cooviewer/cooviewer
brew install --cask ysmx/cooviewer/cooviewer
```

## 対応フォーマット

- **アーカイブ**　ZIP、RAR、CBZ、CBR、7z、TAR、GZ、BZ2、XZ、LZH/LHA、CAB など
- **画像**　JPEG、PNG、GIF、BMP、TIFF、HEIC/HEIF、WebP、AVIF、PSD など
- **カメラ RAW**　DNG、CR2/CR3、NEF/NRW、ARW/SR2、RAF、RW2、ORF、PEF など
- **その他**　PDF、CVBDL、画像フォルダ

一部の画像・RAW 形式への対応は macOS のバージョンによって異なります。

## 関連資料

- [操作ガイド](docs/usage.md)
- [キーバインディングとマウス操作](docs/keybindings.md)
- [更新履歴](update-notes.md)
- [オリジナル版のマニュアル（coo 氏）](https://coo-ona.github.io/cooViewer/manual.html)

## アンインストール

cooViewer を終了し、`cooViewer.app` を削除します。Homebrew でインストールした場合は `brew uninstall --cask cooviewer` を実行します。

設定も削除する場合は `~/Library/Preferences/jp.coo.cooViewer.plist` を削除します。

## 著作権・ライセンス

cooViewer は [MIT ライセンス](LICENSE)で公開しています。

XADMaster、UniversalDetector、Remote Control Wrapper のライセンスは[第三者ライセンス一覧](Licenses/THIRD_PARTY_NOTICES.md)を参照してください。

アプリアイコンは [macOS App Icons](https://macosicons.com/?icon=XsWGbR0OuK) に掲載されている vladlucha 氏の作品です。書類アイコンは macOS がアプリアイコンと拡張子バッジを組み合わせて生成します。
