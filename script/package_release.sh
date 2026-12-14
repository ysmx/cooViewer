#!/usr/bin/env bash
set -euo pipefail

# Release packaging only. See docs/release.md for PR, signature and tagging steps.
#
# Do not use this for normal development builds, even when checking the
# Release configuration. Development build/run checks should use:
#
#   ./script/build_and_run.sh
#
# This script creates dist artifacts, generates a Homebrew cask file, and can
# upload a zip to GitHub Releases when --upload is passed.

APP_NAME="cooViewer"
PROJECT="cooViewer.xcodeproj"
SCHEME="cooViewer"
CONFIGURATION="Release"
GITHUB_REPO="ysmx/cooViewer"
CASK_TOKEN="cooviewer"
CASK_FILE_NAME="cooviewer.rb"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED_DATA_PATH="/tmp/cooViewer-release-derived"
# Signed bundles must stay outside iCloud, which can attach Finder metadata.
BUILD_ROOT="${COOVIEWER_BUILD_ROOT:-/tmp/cooViewer-release-products}"
BUILD_APP="$BUILD_ROOT/$CONFIGURATION/$APP_NAME.app"
INFO_PLIST="$ROOT_DIR/Info.plist"

FORCE=0
SKIP_BUILD=0
UPLOAD=0
CASK_OUT=""
VERSION=""

usage() {
  cat <<EOF
usage: $0 [--force] [--skip-build] [--upload] [--cask-out PATH] [VERSION]

Builds a Release app bundle, verifies it does not contain personal signing
or local-user traces, creates dist/vVERSION/$APP_NAME.zip, generates a
Homebrew cask file, and verifies the cask sha256 matches the zip.

With --upload, authenticated gh is required to verify the GitHub-signed PR merge commit.
If the GitHub Release does not exist yet, it is created from the existing
remote tag and the matching section in update-notes.md.

If VERSION is omitted, CFBundleShortVersionString is read from Info.plist.
COOVIEWER_BUILD_ROOT overrides /tmp/cooViewer-release-products.
COOVIEWER_DIST_ROOT overrides the project dist directory.
EOF
}

while (($#)); do
  case "$1" in
    --force)
      FORCE=1
      ;;
    --skip-build)
      SKIP_BUILD=1
      ;;
    --upload)
      UPLOAD=1
      ;;
    --cask-out)
      if [[ $# -lt 2 ]]; then
        echo "--cask-out requires a path" >&2
        exit 2
      fi
      CASK_OUT="$2"
      shift
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    -*)
      echo "unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
    *)
      if [[ -n "$VERSION" ]]; then
        echo "version specified more than once" >&2
        usage >&2
        exit 2
      fi
      VERSION="${1#v}"
      ;;
  esac
  shift
done

if [[ -z "$VERSION" ]]; then
  VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
fi

DIST_DIR_REL="${COOVIEWER_DIST_ROOT:-$ROOT_DIR/dist}/v$VERSION"
STAGING_APP_REL="$DIST_DIR_REL/$APP_NAME.app"
ZIP_PATH_REL="$DIST_DIR_REL/$APP_NAME.zip"
CASK_PATH_REL="$DIST_DIR_REL/$CASK_FILE_NAME"
DEFAULT_CASK_OUT="$ROOT_DIR/../homebrew-cooviewer/Casks/$CASK_FILE_NAME"
if [[ -z "$CASK_OUT" ]]; then
  # Prefer the sibling Homebrew tap checkout when it exists. This keeps the
  # normal release flow ready for committing the cask update, while still
  # falling back to dist/ on machines that only have this repository.
  if [[ -d "$(dirname "$DEFAULT_CASK_OUT")" ]]; then
    CASK_OUT="$DEFAULT_CASK_OUT"
  else
    CASK_OUT="$CASK_PATH_REL"
  fi
fi

build_app() {
  xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -derivedDataPath "$DERIVED_DATA_PATH" \
    SYMROOT="$BUILD_ROOT" \
    ARCHS="arm64 x86_64" \
    ENABLE_CODE_COVERAGE=NO \
    ONLY_ACTIVE_ARCH=NO \
    build
}

fail_if_found_fixed() {
  local needle="$1"
  local target="$2"
  if [[ -z "$needle" ]]; then
    return
  fi
  if command -v rg >/dev/null 2>&1; then
    if rg -a -l -F "$needle" "$target"; then
      echo "found forbidden fixed string: $needle" >&2
      exit 1
    fi
  elif grep -R -a -l -F "$needle" "$target"; then
    echo "found forbidden fixed string: $needle" >&2
    exit 1
  fi
}

fail_if_found_regex() {
  local pattern="$1"
  local target="$2"
  if command -v rg >/dev/null 2>&1; then
    if rg -a -l "$pattern" "$target"; then
      echo "found forbidden pattern: $pattern" >&2
      exit 1
    fi
  elif grep -R -a -l -E "$pattern" "$target"; then
    echo "found forbidden pattern: $pattern" >&2
    exit 1
  fi
}

check_codesign_output() {
  local path="$1"
  local output
  local display_output
  output="$(codesign -dvvv "$path" 2>&1)"
  display_output="${output//$ROOT_DIR/.}"
  printf '%s\n' "$display_output"

  if printf '%s\n' "$output" | grep -E 'Developer ID|Apple Development' >/dev/null; then
    echo "personal or certificate-based code signature found in: $path" >&2
    exit 1
  fi

  # Swift's bundled runtime dylibs (e.g. libswiftObjectiveC.dylib) carry
  # Apple's own "Software Signing" certificate, chained to Apple Root CA -
  # that's Apple's identity, not the developer's, so it's fine to ship as-is.
  # Anything NOT chained to Apple Root CA still has to clear the
  # TeamIdentifier check below.
  if printf '%s\n' "$output" | grep -F 'Authority=Apple Root CA' >/dev/null; then
    return
  fi

  if ! printf '%s\n' "$output" | grep -F 'Signature=adhoc' >/dev/null; then
    echo "expected ad hoc signature in: $path" >&2
    exit 1
  fi

  if printf '%s\n' "$output" | grep -F 'TeamIdentifier=' | grep -vF 'TeamIdentifier=not set' >/dev/null; then
    echo "team identifier found in: $path" >&2
    exit 1
  fi
}

verify_artifact() {
  local bundle_version
  bundle_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$STAGING_APP_REL/Contents/Info.plist")"
  if [[ "$bundle_version" != "$VERSION" ]]; then
    echo "bundle version mismatch: expected $VERSION, got $bundle_version" >&2
    exit 1
  fi

  if [[ "$UPLOAD" -eq 1 ]]; then
    local sdk
    sdk="$(plutil -extract DTSDKName raw "$STAGING_APP_REL/Contents/Info.plist")"
    if [[ "$sdk" != macosx26.2 ]]; then
      echo "Upload requires the release SDK macosx26.2, found $sdk" >&2
      exit 1
    fi
  fi
  python3 "$ROOT_DIR/script/quicklook-tests/CheckBundle.py" "$STAGING_APP_REL" --release
  python3 "$ROOT_DIR/script/check_release_compatibility.py" "$STAGING_APP_REL"
  check_codesign_output "$STAGING_APP_REL"

  local framework_binary
  while IFS= read -r framework_binary; do
    check_codesign_output "$framework_binary"
  done < <(find "$STAGING_APP_REL/Contents/Frameworks" -type f -perm +111 -maxdepth 4 -print)

  # Ad hoc app extensions need sealed resources, unlike the old linker-only signature.
  codesign --verify --deep --strict "$STAGING_APP_REL"
  local expected_extension
  for expected_extension in cooViewerThumbnail cooViewerPreview; do
    if [[ ! -d "$STAGING_APP_REL/Contents/PlugIns/$expected_extension.appex" ]]; then
      echo "missing Quick Look extension: $expected_extension" >&2
      exit 1
    fi
  done
  local extension
  for extension in "$STAGING_APP_REL"/Contents/PlugIns/*.appex; do
    [[ -d "$extension" ]] || continue
    check_codesign_output "$extension"
    codesign --verify --strict "$extension"
    local embedded_framework
    for embedded_framework in "$extension"/Contents/Frameworks/*.framework; do
      [[ -d "$embedded_framework" ]] || continue
      check_codesign_output "$embedded_framework"
    done
  done

  if find "$STAGING_APP_REL" -name embedded.provisionprofile -print -quit | grep . >/dev/null; then
    echo "embedded provisioning profile found in app bundle" >&2
    exit 1
  fi

  fail_if_found_fixed "$(id -un)" "$STAGING_APP_REL"
  fail_if_found_fixed "$HOME" "$STAGING_APP_REL"
  fail_if_found_fixed "/Users/" "$STAGING_APP_REL"
  fail_if_found_regex 'Developer ID|Apple Development|TeamIdentifier|CODE_SIGN|PROVISIONING|\.cer|\.p12' "$STAGING_APP_REL"
}

zip_sha256() {
  shasum -a 256 "$ZIP_PATH_REL" | awk '{print $1}'
}

write_cask() {
  local sha="$1"
  local cask_dir minimum_os
  minimum_os="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$STAGING_APP_REL/Contents/Info.plist")"
  cask_dir="$(dirname "$CASK_OUT")"
  mkdir -p "$cask_dir"
  cat > "$CASK_OUT" <<EOF
cask "$CASK_TOKEN" do
  version "$VERSION"
  sha256 "$sha"

  url "https://github.com/$GITHUB_REPO/releases/download/v#{version}/$APP_NAME.zip"
  name "$APP_NAME"
  desc "macOS image viewer for comics/manga. macOS ${minimum_os}+ Universal binary. Supports ZIP, RAR, CBZ, CBR, 7Z, PDF, etc."
  homepage "https://github.com/$GITHUB_REPO"

  depends_on macos: :mojave

  app "$APP_NAME.app"

  postflight_steps do
    run "/usr/bin/xattr",
        args: ["-dr", "com.apple.quarantine", "{{appdir}}/$APP_NAME.app"]
  end
end
EOF
}

verify_cask_sha256() {
  local expected_sha="$1"
  local cask_sha
  cask_sha="$(awk '/^[[:space:]]*sha256 / { gsub(/"/, "", $2); print $2; exit }' "$CASK_OUT")"
  if [[ -z "$cask_sha" ]]; then
    echo "sha256 entry not found in cask: $CASK_OUT" >&2
    exit 1
  fi
  if [[ "$cask_sha" != "$expected_sha" ]]; then
    echo "cask sha256 mismatch: cask=$cask_sha zip=$expected_sha" >&2
    exit 1
  fi
}

github_credentials() {
  local creds
  creds="$(printf 'protocol=https\nhost=github.com\n\n' | git credential fill)"
  GITHUB_USER="$(printf '%s\n' "$creds" | awk -F= '/^username=/{print $2; exit}')"
  GITHUB_PASSWORD="$(printf '%s\n' "$creds" | awk -F= '/^password=/{print $2; exit}')"
  if [[ -z "${GITHUB_USER:-}" || -z "${GITHUB_PASSWORD:-}" ]]; then
    echo "GitHub credentials not found in git credential helper" >&2
    exit 1
  fi
}

ensure_release_json() {
	local release_json="$1"
	local status
	github_credentials
	status="$(curl -sS \
		-u "$GITHUB_USER:$GITHUB_PASSWORD" \
		-H "Accept: application/vnd.github+json" \
		-w "%{http_code}" \
		-o "$release_json" \
		"https://api.github.com/repos/$GITHUB_REPO/releases/tags/v$VERSION")"
	case "$status" in
		200)
			return
			;;
		404)
			create_release_json "$release_json"
			;;
		*)
			echo "failed to fetch GitHub Release for v$VERSION (HTTP $status)" >&2
			cat "$release_json" >&2
			exit 1
			;;
	esac
}

ensure_remote_tag_exists() {
	local tag_json
	local status
	tag_json="$(mktemp)"
	status="$(curl -sS \
		-u "$GITHUB_USER:$GITHUB_PASSWORD" \
		-H "Accept: application/vnd.github+json" \
		-w "%{http_code}" \
		-o "$tag_json" \
		"https://api.github.com/repos/$GITHUB_REPO/git/ref/tags/v$VERSION")"
	if [[ "$status" != "200" ]]; then
		echo "remote tag v$VERSION was not found on GitHub; push the tag before creating the release" >&2
		cat "$tag_json" >&2
		exit 1
	fi
}

release_body() {
  awk -v version="$VERSION" '
    /^## / { if (found) exit; found = ($0 == "## " version); next }
    found { print }
  ' "$ROOT_DIR/update-notes.md"
}

create_release_json() {
	local release_json="$1"
	local body
	local payload
	body="$(release_body)"
	if [[ -z "$body" ]]; then
		echo "Missing release notes for $VERSION in update-notes.md" >&2
		exit 1
	fi
	payload="$(mktemp)"
	ensure_remote_tag_exists
	jq -n \
		--arg tag_name "v$VERSION" \
		--arg name "v$VERSION" \
		--arg body "$body" \
		'{tag_name:$tag_name,name:$name,body:$body,draft:false,prerelease:false}' \
		> "$payload"
	curl -fsSL \
		-u "$GITHUB_USER:$GITHUB_PASSWORD" \
		-H "Accept: application/vnd.github+json" \
		-H "Content-Type: application/json" \
		-d @"$payload" \
		"https://api.github.com/repos/$GITHUB_REPO/releases" \
		-o "$release_json"
	echo "created GitHub Release: v$VERSION"
}

delete_existing_asset() {
  local release_json="$1"
  local asset_id
  asset_id="$(jq -r --arg name "$APP_NAME.zip" '.assets[]? | select(.name == $name) | .id' "$release_json" | head -n 1)"
  if [[ -z "$asset_id" || "$asset_id" == "null" ]]; then
    return
  fi
  curl -fsSL \
    -u "$GITHUB_USER:$GITHUB_PASSWORD" \
    -H "Accept: application/vnd.github+json" \
    -X DELETE \
    "https://api.github.com/repos/$GITHUB_REPO/releases/assets/$asset_id" \
    -o /dev/null
}

upload_zip() {
  local release_json
  local release_id
  local asset_json
  if ! command -v jq >/dev/null 2>&1; then
    echo "jq is required for --upload" >&2
    exit 1
  fi
  release_json="$(mktemp)"
  asset_json="$(mktemp)"

  local remote_sha
  remote_sha="$(gh api "repos/$GITHUB_REPO/commits/v$VERSION" --jq .sha)"
  if [[ "$remote_sha" != "$(git rev-parse HEAD)" ]]; then
    echo "HEAD must match the remote v$VERSION commit. See docs/release.md" >&2
    exit 1
  fi
  "$ROOT_DIR/script/check_release_commit.sh" "$remote_sha"
  ensure_release_json "$release_json"
  delete_existing_asset "$release_json"
  release_id="$(jq -r '.id' "$release_json")"
  if [[ -z "$release_id" || "$release_id" == "null" ]]; then
    echo "release id not found for v$VERSION" >&2
    exit 1
  fi

  curl -fsSL \
    -u "$GITHUB_USER:$GITHUB_PASSWORD" \
    -H "Accept: application/vnd.github+json" \
    -H "Content-Type: application/zip" \
    --data-binary @"$ZIP_PATH_REL" \
    "https://uploads.github.com/repos/$GITHUB_REPO/releases/$release_id/assets?name=$APP_NAME.zip" \
    -o "$asset_json"

  jq -r '.browser_download_url' "$asset_json"
}

if [[ "$FORCE" -eq 0 && ( -e "$STAGING_APP_REL" || -e "$ZIP_PATH_REL" ) ]]; then
  echo "output already exists: $DIST_DIR_REL" >&2
  echo "use --force to overwrite" >&2
  exit 1
fi

cd "$ROOT_DIR"

if [[ "$SKIP_BUILD" -eq 0 ]]; then
  build_app
fi

if [[ ! -d "$BUILD_APP" ]]; then
  echo "build product not found: $BUILD_APP" >&2
  exit 1
fi

mkdir -p "$DIST_DIR_REL"
if [[ "$FORCE" -eq 1 ]]; then
  rm -rf "$STAGING_APP_REL"
  rm -f "$ZIP_PATH_REL"
fi

ditto --norsrc "$BUILD_APP" "$STAGING_APP_REL"
verify_artifact

(
  cd "$DIST_DIR_REL"
  ditto -c -k --norsrc --keepParent "$APP_NAME.app" "$APP_NAME.zip"
)

ZIP_SHA="$(zip_sha256)"
printf '%s  %s\n' "$ZIP_SHA" "$ZIP_PATH_REL"
write_cask "$ZIP_SHA"
verify_cask_sha256 "$ZIP_SHA"
echo "created: $CASK_OUT"

if [[ "$UPLOAD" -eq 1 ]]; then
  echo "uploaded: $(upload_zip)"
fi

echo "created: $ZIP_PATH_REL"
