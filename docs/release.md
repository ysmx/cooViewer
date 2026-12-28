# cooViewer リリース手順

配布タグは、GitHub が署名した `master` 宛て PR のマージコミットに付ける。GitHub の Verified 表示はコミット署名に対するもの。アプリと Quick Look 拡張の Ad Hoc 署名は別途検証する。

## ベータ版のビルド番号

本体と両方の Quick Look 拡張の `Info.plist` で、2つのバージョンをすべて `1.8.3b49` のようにそろえる。`CURRENT_PROJECT_VERSION` は `1.8.3` とする。

Xcode の共通ターゲット `BetaVersion` がビルドごとに1回、3つのバンドルに同じ番号を付ける。テスト用のビルドも対象で、`test-without-building` では進まない。実際の番号はビルドログの `cooViewer v…` または完成したアプリで確認できる。採番後にビルドが失敗しても番号は再利用しない。

番号はワークツリーごと、バージョンごとに `.beta-builds/` に保存する。クリーンビルドでも続きから始まり、新規チェックアウトではテンプレートに指定した番号から始まる。旧試験版で使用した `1.8.3b48` までを避け、今回は `1.8.3b49` を開始番号とする。正式版では3つのテンプレートを `1.8.3` のようにそろえると、自動採番が止まる。`python3 script/test_beta_plists.py` で作業中の番号を進めずに採番処理を検査できる。

## 1. リリース準備

- 通常は最新の `origin/master` から `release/<バージョン>` ブランチを作る。今回は作成済みの `release/1.8.3` と最新の `origin/master` の差分を確認してから、正式版用に次のファイルを更新する。
  - `Info.plist`：`CFBundleShortVersionString` と `CFBundleVersion`
  - `Sources/QuickLook/Preview/Info.plist` と `Sources/QuickLook/Thumbnail/Info.plist`：同じ2項目
  - `cooViewer.xcodeproj/project.pbxproj`：`CURRENT_PROJECT_VERSION`（6か所）
  - `docs/usage.md` と `docs/keybindings.md`：3行目の版表記
  - `update-notes.md`：新しいバージョンの節を先頭に追加する
- リリースノートは英語を先に書き、`---` で区切って日本語を続ける。各言語の末尾に、新しいタグを指す操作ガイドとキーバインディングへのリンク、`master` の README へのリンクを置く。日本語部分は `update-notes.md` の節と同じ内容にする。以前の動作との違いではなく、どう操作するとどう動くかを書く。
- リリースノートの全文を提示し、公開の承認を得る。Issue を開いたままにする場合は、PR 本文やコミットに自動クローズ指定を入れない。
- ブランチを push し、`master` 宛てに PR を作成する。CI の結果を確認する。

## 2. GitHub 上でマージし、署名を確認する

以下はリポジトリのルートで、認証済みの GitHub CLI を使って実行する。`PR` に対象の PR 番号を設定する。

```bash
gh pr checks "$PR" --watch
gh pr merge "$PR" --merge
```

マージ完了後、対象 PR のマージコミットを直接指定する。ローカルでマージしたり、現在のブランチの先頭をそのままタグ付けしたりしない。

```bash
(
  set -eu
  git fetch origin master --tags
  sha=$(gh pr view "$PR" --json mergeCommit --jq '.mergeCommit.oid // empty')
  test -n "$sha"
  git merge-base --is-ancestor "$sha" origin/master
  ./script/check_release_commit.sh "$sha"
  version=$(git show "$sha:Info.plist" | plutil -extract CFBundleShortVersionString raw -)
  test -n "$version"
  git tag "v$version" "$sha"
  git push origin "refs/tags/v$version"
)
```

署名検査では GitHub の署名、検証結果、マージ先、マージコミットの SHA を照合する。失敗した場合はタグを作成せず、PR と署名を確認する。既存のタグは移動しない。

## 3. ビルドと公開

1. タグの push で起動した **Universal release build** と、同じコミットの **CI** が成功したことを確認する。ブランチからの手動ビルドは検証用。
2. タグの実行から `cooViewer-universal` をダウンロードし、配布 ZIP を展開して本体・両拡張の Ad Hoc 署名と最低動作 OS を確認する。検査には `script/check_release_compatibility.py <アプリ>` と `script/quicklook-tests/CheckBundle.py <アプリ> --release` を使う。`CheckBundle.py` にはアプリのパスを `--release` より前に渡す。
3. GitHub Release の下書きに承認済みの本文と `cooViewer.zip` を登録し、タグ、本文、ZIP の SHA-256 を照合してから公開する。
4. 最新リリース、配布リンク、Homebrew Cask のバージョン・SHA-256・最低 OS、関連 Issue の状態を確認する。公開すると `update-homebrew-cask.yml` が `ysmx/homebrew-cooviewer` の Cask を更新するため、tap に手作業でコミットしない。

ローカルの `script/package_release.sh --upload` は直接公開するため、上記の下書き経由の手順では使用しない。実行時には認証済みの `gh` が必要で、リモートタグの参照先と HEAD の一致およびコミット署名を検査する。
