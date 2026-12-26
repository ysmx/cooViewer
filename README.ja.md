# cooViewer

🇯🇵 日本語 | 🇺🇸 [English](README.md)

cooViewer は macOS 向けの超軽量画像ビューアです。

coo 氏による[オリジナル版](https://coo-ona.github.io/cooViewer/)をもとに、Apple Silicon への対応や閲覧機能の改良を行っています。

## 動作環境

Universal Binary（Intel x86_64 / Apple Silicon arm64）

- **Intel Mac**　macOS 10.14 Mojave 以降（Quick Look 拡張は macOS 10.15 Catalina 以降）
- **Apple Silicon Mac**　macOS 11 Big Sur 以降

## 主な改善点

### キーボード操作系のリニューアル

左手の `W`・`A`・`S`・`D` と周辺キーを中心に初期のキー割り当てをリニューアルし、主要な閲覧動作が左手のみで完結するようになりました。

| キー | 動作 |
| --- | --- |
| `←` / `→`、`A` / `D` | 画像・ページ・項目を移動（`⌥` で先頭・末尾、`⇧` で1ページずらす） |
| `↓` / `↑`、`S` / `W` | 同じ階層の次／前の本・フォルダへ（`⌥` で最後・最初、`⇧` でサブフォルダ先頭） |
| `E` / `⌘↓` / `Return` | 選択項目を開く |
| `Q` / `⌘↑` | 親フォルダへ（`⌘` 長押しで親フォルダ内の現在位置をプレビュー） |
| `H`〜`;` / `Y`〜`/` | 位置で開く（フォルダは最大5枠、サムネイルは最大5列×3段の各枠を直接開く） |
| `V` / `R` / `⇧R` | ビューモードを切り替える / 読み方を切り替える / 見開きを切り替える |
| `⇧Q` / `⇧E` | 左／右の画像を実寸表示ウィンドウで開く |
| `B` / `⇧B` / `⌥B` | 本やフォルダをまたいで次／前のブックマークへ / 追加・削除 |
| `⌥C` / `C` | チェックポイントを置く / チェックポイントと元の位置をスイッチバック |
| `?` | 「ヘルプ → キーボード操作」（何も開いていないときもビューモード別に確認可能） |

キーやマウス操作の割り当ては「設定 → 入力」で直接編集できます。更新後の初回起動時に「この内容で移行」（`Return`）で既存のカスタマイズを引き継いだまま移行でき（重複するキーは使う操作を個別に選択可能）、あとから「設定 → 入力 → キーボード → 更新前に戻す…」で復元できます。詳細は[キーボード操作とマウス操作](docs/keybindings.md)と[移行と復元の方法](docs/usage.md#割り当ての移行と復元)を参照してください。

### フォルダとサムネイル

画像だけのフォルダは初期設定で1冊の本として開きます。アーカイブや PDF と同じように見開きで読め、`T` の一覧でも見開きが1枠になります。画像を横一列に並べて選ぶには「設定 → 一般 → 画像だけのフォルダを本として開く」をオフにします。

親フォルダでは、どちらの設定でも子フォルダの中身を最大6枚まで1枠にまとめます。「設定 → アピアランス → レイアウト」でフォルダの表示枠数（初期値3枠）とサムネイルの列数・段数（初期値3列×2段）を個別に選べます。

### スイッチバック

人物紹介や地図のページと本編のように、離れた2か所を行き来する機能です。`⌥C` でチェックポイントを置くと、ほかの本やフォルダに移っても `C` で往復できます（[操作ガイド](docs/usage.md#スイッチバックで2か所を行き来する)）。

### macOS への対応

- macOS Sequoia 以降でのフルスクリーン表示と複数ディスプレイでの表示を改善
- 画像を含むアーカイブを Finder のサムネイルと Quick Look で表示

### 閲覧操作とプレビュー保存

- 「設定 → 一般 → 閲覧の標準」で共通の送り方向と並び順を設定し、「閲覧」メニューで個別に変更・記憶
- 「閲覧 → 並べ替え → シャッフル」またはサムネイル上部の「並び順 → シャッフル」（ウィンドウを閉じるまで維持）
- 「設定 → 高度な設定 → プレビューをディスクに保存」で表紙とサムネイルを再利用
- キーの割り当て、読み方向、ビューモードに合わせてメニューのショートカット表示を更新
- 「閲覧 → スライドの間隔」で再生間隔を変更。番号表示と移動バーの位置・配色設定を拡充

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
- [キーボード操作とマウス操作](docs/keybindings.md)
- [更新履歴](update-notes.md)
- [オリジナル版のマニュアル（coo 氏）](https://coo-ona.github.io/cooViewer/manual.html)

## アンインストール

cooViewer を終了し、`cooViewer.app` を削除します。Homebrew でインストールした場合は `brew uninstall --cask cooviewer` を実行します。

設定も削除する場合は `~/Library/Preferences/jp.coo.cooViewer.plist` を削除します。

## 著作権・ライセンス

cooViewer は [MIT ライセンス](LICENSE)で公開しています。

XADMaster、UniversalDetector、Remote Control Wrapper のライセンスは[第三者ライセンス一覧](Licenses/THIRD_PARTY_NOTICES.md)を参照してください。

アプリアイコンは [macOS App Icons](https://macosicons.com/?icon=XsWGbR0OuK) に掲載されている vladlucha 氏の作品です。書類アイコンは macOS がアプリアイコンと拡張子バッジを組み合わせて生成します。
