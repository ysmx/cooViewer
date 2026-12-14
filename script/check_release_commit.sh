#!/usr/bin/env bash
# Read-only check for the commit behind a release tag. See docs/release.md.
set -euo pipefail

sha=$(git rev-parse --verify --end-of-options "${1:-HEAD}^{commit}")
repo=${GITHUB_REPOSITORY:-ysmx/cooViewer}
result=$(gh api graphql -f owner="${repo%/*}" -f name="${repo#*/}" -f sha="$sha" -f query='
query($owner: String!, $name: String!, $sha: GitObjectID!) {
  repository(owner: $owner, name: $name) {
    object(oid: $sha) {
      ... on Commit {
        signature { isValid wasSignedByGitHub state }
        associatedPullRequests(first: 50) {
          nodes { number merged baseRefName mergeCommit { oid } }
        }
      }
    }
  }
}')
python3 - "$sha" "$result" <<'PY'
import json, sys

sha, response = sys.argv[1:]
commit = json.loads(response)["data"]["repository"]["object"]
signature = (commit or {}).get("signature") or {}
if not (signature.get("wasSignedByGitHub") and signature.get("isValid") and signature.get("state") == "VALID"):
    sys.exit(f"{sha}: expected a verified GitHub signature. See docs/release.md")
for pr in commit["associatedPullRequests"]["nodes"]:
    if pr["merged"] and pr["baseRefName"] == "master" and (pr["mergeCommit"] or {}).get("oid") == sha:
        print(f"{sha}: verified GitHub signature, merged PR #{pr['number']}")
        break
else:
    sys.exit(f"{sha}: expected the merge commit of a PR into master. See docs/release.md")
PY
