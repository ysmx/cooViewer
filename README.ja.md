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

オリジナル版にはない、2 か所を行き来する機能です。人物紹介や地図のページと本編のように、離れたページを見比べながら読めます。

- `⌥B`（**ここを覚える**）で今の見開きを覚え、`B`（**スイッチバック**）でそこへ移動する。もう一度 `B` を押すと元の場所に戻る
- `⇧B` を押している間だけ、別の巻で覚えたページや見開きも確認できる。離すと元の倍率とスクロール位置に戻る
- 覚えた見開きは、次に `⌥B` を押すまで変わらない。前後の本に移った後でも覚えた本に戻れる
- 1 ページずらした見開きや `S` で組んだ見開きも、その組み合わせのまま戻る

使い方は[操作ガイド](docs/usage.md#スイッチバックで-2-か所を行き来する)を参照してください。

### macOS への対応

- macOS Sequoia 以降でのフルスクリーン表示と複数ディスプレイでの表示を改善
- 画像を含むアーカイブを Finder のサムネイルと Quick Look で表示

### 閲覧操作

- ファイル名に含まれる数字を考慮した並べ替えと降順表示に対応
- シャッフル表示の偏りを軽減
- 閲覧画面からアーカイブを開き、元のページに戻る操作を追加
- 「移動」メニューからページ、ブックマーク、前後のフォルダに移動
- キー設定、読み方向、表示倍率に合わせてメニューのショートカット表示を更新
- 「スライドショウ」メニューで再生間隔を変更し、「デフォルト」で環境設定の値に戻せるように改善
- ページ数表示とページバーの位置・配色の設定を拡充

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
