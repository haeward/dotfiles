#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RIME="$HOME/Library/Rime"
SQUIRREL="/Library/Input Methods/Squirrel.app/Contents"

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

has_frost() {
  local file
  [[ -d "$1/cn_dicts_cell" ]] || return 1
  for file in default.yaml rime_frost.schema.yaml rime_frost.dict.yaml \
    rime_frost_aux.dict.yaml radical_pinyin.schema.yaml melt_eng.schema.yaml \
    cn_dicts/base.dict.yaml en_dicts/en.dict.yaml \
    lua/aux_lookup_filter.lua lua/calc_translator.lua symbols_v.yaml \
    opencc/emoji.json zh-moqi.gram; do
    [[ -s "$1/$file" ]] || return 1
  done
}

install_frost() (
  local tmp archive dir
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  archive="rime-frost-schemas.zip"
  echo "==> Downloading the latest stable Rime Frost release..."
  if command -v gh >/dev/null && gh auth status --hostname github.com >/dev/null 2>&1; then
    gh release download --repo gaboolic/rime-frost --pattern "$archive" --dir "$tmp"
  else
    # A fresh Mac may not have a GitHub login yet.
    curl -fsSL --retry 3 --connect-timeout 15 -o "$tmp/$archive" \
      "https://github.com/gaboolic/rime-frost/releases/latest/download/$archive"
  fi
  unzip -q "$tmp/$archive" -d "$tmp/frost"
  cd "$tmp/frost"
  has_frost . || die "Incomplete Rime Frost release."

  # rsync can replace directory symlinks even with --ignore-existing.
  local data_dirs=(cn_dicts* en_dicts lua opencc)
  while IFS= read -r -d '' dir; do
    [[ ! -L "$RIME/$dir" ]] || die "Refusing to replace symlink: $RIME/$dir"
  done < <(find "${data_dirs[@]}" -type d -print0)

  rsync -r --ignore-existing --exclude='*.custom.yaml' \
    default.yaml rime_frost*.yaml melt_eng*.yaml radical_pinyin*.yaml \
    stroke.dict.yaml symbols_v.yaml essay.txt zh-moqi.gram \
    "${data_dirs[@]}" "$RIME/"
  has_frost "$RIME" || die "Incomplete Rime Frost installation in $RIME."
)

[[ -x "$SQUIRREL/MacOS/rime_deployer" && -x "$SQUIRREL/MacOS/Squirrel" ]] ||
  die "Install Squirrel with 'brew install --cask squirrel-app' first."

# Bootstrap already linked these patches. Also support running this script alone.
for patch in "$ROOT"/rime/*.custom.yaml; do
  if [[ ! "$patch" -ef "$RIME/${patch##*/}" ]]; then
    "$ROOT/install.sh" --backup rime
    break
  fi
done

if has_frost "$RIME"; then
  echo "==> Using existing Rime Frost installation."
else
  install_frost
fi

# --reload only notifies a running Squirrel. Build on disk for first launch too.
echo "==> Deploying Rime Frost and reloading Squirrel..."
"$SQUIRREL/MacOS/rime_deployer" --build "$RIME" "$SQUIRREL/SharedSupport" "$RIME/build"
[[ -s "$RIME/build/rime_frost.schema.yaml" && -s "$RIME/build/rime_frost.table.bin" ]] ||
  die "Rime did not build the Frost schema and dictionary."
"$SQUIRREL/MacOS/Squirrel" --reload
