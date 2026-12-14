# cooViewer リリース手順

配布タグは、GitHub が署名した `master` 宛て PR のマージコミットに付ける。GitHub の Verified 表示はコミット署名に対するもの。アプリと Quick Look 拡張の Ad Hoc 署名は別途検証する。

## 1. リリース準備

- 最新の `origin/master` からリリース用ブランチを作り、本体・両拡張のバージョン、更新履歴、必要なドキュメントを更新する。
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
2. タグの実行から `cooViewer-universal` をダウンロードし、配布 ZIP を展開して本体・両拡張の Ad Hoc 署名と最低動作 OS を確認する。検査には `script/check_release_compatibility.py` と `script/quicklook-tests/CheckBundle.py --release` を使う。
3. GitHub Release の下書きに承認済みの本文と `cooViewer.zip` を登録し、タグ、本文、ZIP の SHA-256 を照合してから公開する。
4. 最新リリース、配布リンク、Homebrew Cask のバージョン・SHA-256・最低 OS、関連 Issue の状態を確認する。

ローカルの `script/package_release.sh --upload` は直接公開するため、上記の下書き経由の手順では使用しない。実行時には認証済みの `gh` が必要で、リモートタグの参照先と HEAD の一致およびコミット署名を検査する。
