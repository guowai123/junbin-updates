#!/usr/bin/env bash
# Decode apps/<app>/releases/<asset>.b64, verify sha256 against
# apps/<app>/version.json, then publish it as a GitHub Release asset.
# Idempotent: an existing release that already carries the asset is skipped;
# an existing release missing the asset gets it uploaded; otherwise the
# release (and its tag, when dispatched manually) is created.
#
# Usage: publish-release.sh <app> [version]
#   version defaults to the version in apps/<app>/version.json.
# Requires: python3, base64, sha256sum, gh (authenticated via GH_TOKEN).
set -euo pipefail

APP="${1:?usage: publish-release.sh <app> [version]}"
REQ_VERSION="${2:-}"

if [[ ! "$APP" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
  echo "::error::invalid app name: $APP" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$REPO_ROOT/apps/$APP"
VERSION_JSON="$APP_DIR/version.json"
[ -f "$VERSION_JSON" ] || { echo "::error::missing $VERSION_JSON" >&2; exit 1; }

# Parse and cross-validate version.json; emit shell-safe KEY=VALUE lines.
eval "$(python3 - "$VERSION_JSON" "$APP" "$REQ_VERSION" <<'PY'
import json, re, shlex, sys

path, app, req_version = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, encoding="utf-8") as fh:
    meta = json.load(fh)

def fail(msg):
    print(f"echo {shlex.quote('::error::' + msg)} >&2; exit 1")
    sys.exit(0)

version = str(meta.get("version", ""))
version_code = meta.get("versionCode")
min_version_code = meta.get("minVersionCode")
asset = str(meta.get("asset", ""))
tag = str(meta.get("tag", ""))
sha256 = str(meta.get("sha256", "")).lower()
size = meta.get("sizeBytes")
notes = str(meta.get("releaseNotes", "")).strip()

if meta.get("app") != app:
    fail(f"version.json app={meta.get('app')!r} does not match {app!r}")
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+([-.+][0-9A-Za-z.-]+)?", version):
    fail(f"invalid version: {version!r}")
if req_version and req_version != version:
    fail(f"requested version {req_version} != version.json version {version}")
if not isinstance(version_code, int) or version_code <= 0:
    fail(f"invalid versionCode: {version_code!r}")
if not isinstance(min_version_code, int) or not (0 < min_version_code <= version_code):
    fail(f"invalid minVersionCode: {min_version_code!r}")
if asset != f"{app}-v{version}.apk":
    fail(f"asset {asset!r} must be {app}-v{version}.apk")
# tag 字段必须与期望一致（写错时客户端严格对应校验会拒绝更新，
# 发布侧先拦下，拒绝发布；2026-12-25 独立审查 P1 修正）。
if tag != f"{app}-v{version}":
    fail(f"tag {tag!r} must be {app}-v{version}")
if not re.fullmatch(r"[0-9a-f]{64}", sha256):
    fail("sha256 must be 64 lowercase hex chars")
if size is not None and (not isinstance(size, int) or size <= 0):
    fail(f"invalid sizeBytes: {size!r}")
if not notes:
    fail("releaseNotes must not be empty")

for key, value in [
    ("VERSION", version),
    ("VERSION_CODE", version_code),
    ("ASSET", asset),
    ("EXPECTED_SHA256", sha256),
    ("EXPECTED_SIZE", size if size is not None else ""),
    ("RELEASE_NOTES", notes),
]:
    print(f"{key}={shlex.quote(str(value))}")
PY
)"

TAG="$APP-v$VERSION"
B64_PATH="$APP_DIR/releases/$ASSET.b64"
[ -f "$B64_PATH" ] || { echo "::error::missing $B64_PATH" >&2; exit 1; }

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
APK_PATH="$WORK_DIR/$ASSET"

# Decode (tolerate any line wrapping) and verify integrity before publishing.
tr -d '[:space:]' < "$B64_PATH" | base64 -d > "$APK_PATH"
ACTUAL_SHA256="$(sha256sum "$APK_PATH" | awk '{print $1}')"
ACTUAL_SIZE="$(stat -c %s "$APK_PATH")"
echo "app=$APP version=$VERSION versionCode=$VERSION_CODE tag=$TAG"
echo "asset=$ASSET size=$ACTUAL_SIZE sha256=$ACTUAL_SHA256"
if [ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]; then
  echo "::error::sha256 mismatch: expected $EXPECTED_SHA256, got $ACTUAL_SHA256" >&2
  exit 1
fi
if [ -n "$EXPECTED_SIZE" ] && [ "$ACTUAL_SIZE" != "$EXPECTED_SIZE" ]; then
  echo "::error::size mismatch: expected $EXPECTED_SIZE, got $ACTUAL_SIZE" >&2
  exit 1
fi
echo "sha256 verified OK"

NOTES_FILE="$WORK_DIR/notes.md"
{
  printf '%s\n\n' "$RELEASE_NOTES"
  printf -- '- 版本：%s（versionCode %s）\n' "$VERSION" "$VERSION_CODE"
  printf -- '- 文件：%s（%s 字节）\n' "$ASSET" "$ACTUAL_SIZE"
  printf -- '- SHA-256：`%s`\n' "$ACTUAL_SHA256"
} > "$NOTES_FILE"

# Idempotent publish via gh CLI (GH_TOKEN provided by the workflow).
if gh release view "$TAG" >/dev/null 2>&1; then
  EXISTING_ASSETS="$(gh release view "$TAG" --json assets --jq '.assets[].name')"
  if printf '%s\n' "$EXISTING_ASSETS" | grep -qx "$ASSET"; then
    echo "release $TAG already contains $ASSET; skipping (idempotent)"
    exit 0
  fi
  echo "release $TAG exists without $ASSET; uploading"
  gh release upload "$TAG" "$APK_PATH"
else
  echo "creating release $TAG"
  CREATE_ARGS=(release create "$TAG" "$APK_PATH"
    --title "$APP v$VERSION" --notes-file "$NOTES_FILE")
  # Manual dispatch: pin the new tag to the dispatched commit.
  # Tag push: the tag already exists, gh attaches the release to it.
  if [ -n "${GITHUB_SHA:-}" ]; then
    CREATE_ARGS+=(--target "$GITHUB_SHA")
  fi
  gh "${CREATE_ARGS[@]}"
fi
echo "published $TAG / $ASSET"
