#!/usr/bin/env bash
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
XDG_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"

HOME_PACKAGES=(
  zsh
)

XDG_PACKAGES=(
  atuin
  bat
  fastfetch
  fd
  ghostty
  git
  lazydocker
  lazygit
  mise
  ripgrep
  starship
  tealdeer
  yazi
  zsh-abbr
)

CUSTOM_PACKAGES=(
  rime
)

ALL_PACKAGES=("${XDG_PACKAGES[@]}" "${HOME_PACKAGES[@]}" "${CUSTOM_PACKAGES[@]}")

usage() {
  cat <<'EOF'
Usage: ./install.sh [options] [package ...]

Symlink dotfiles packages into $HOME, $XDG_CONFIG_HOME/<package>, or custom paths using GNU Stow.

Options:
  -b, --backup    Back up conflicting non-symlink target files before linking
  -n, --dry-run   Simulate stow operations without modifying target directories
  -D, --delete    Unlink (unstow) packages instead of linking
  -l, --list      List all managed packages and their targets
  -h, --help      Show this help message

Examples:
  ./install.sh                # Link all packages
  ./install.sh --backup       # Back up existing conflicts, then link all packages
  ./install.sh -n             # Dry-run all packages
  ./install.sh git zsh        # Link only git and zsh
  ./install.sh -D ghostty     # Unlink ghostty
EOF
}

in_list() {
  local needle="$1"; shift
  local item
  for item in "$@"; do
    [[ "$item" == "$needle" ]] && return 0
  done
  return 1
}

target_for() {
  local pkg="$1"
  [[ "$pkg" == "rime" ]] && { printf '%s/Library/Rime\n' "$HOME"; return 0; }
  if in_list "$pkg" "${HOME_PACKAGES[@]}"; then
    printf '%s\n' "$HOME"
  elif in_list "$pkg" "${XDG_PACKAGES[@]}"; then
    printf '%s/%s\n' "$XDG_CONFIG_DIR" "$pkg"
  else
    return 1
  fi
}

real_path() {
  perl -MCwd=realpath -e 'my $p = realpath($ARGV[0]); exit 1 unless defined $p; print "$p\n";' "$1"
}

is_inside_repo() {
  [[ "$1" == "$REPO_REAL" || "$1" == "$REPO_REAL/"* ]]
}

ensure_stow() {
  if ! command -v stow >/dev/null 2>&1; then
    local brew_bin
    for brew_bin in /opt/homebrew/bin /usr/local/bin; do
      [[ -x "$brew_bin/stow" ]] && { export PATH="$brew_bin:$PATH"; break; }
    done
  fi
  if ! command -v stow >/dev/null 2>&1; then
    echo "Error: GNU Stow is not installed. Install it via: brew install stow" >&2
    exit 1
  fi
}

EMPTY_STOW_TARGET=""
BACKUP_ROOT=""
ROLLBACK_ACTIVE=0
MOVED_COUNT=0
BACKUP_SRCS=()
BACKUP_RELS=()
PKG_HAS_BACKUPS=()
PKG_STOW_PREVIEW=()
PLAN_ERRORS=()

rollback_backups() {
  trap '' INT TERM HUP
  set +e
  local i orig bak link_real
  if (( MOVED_COUNT > 0 )); then
    echo "Rolling back moved backup files..." >&2
    for (( i = MOVED_COUNT - 1; i >= 0; i-- )); do
      orig="${BACKUP_SRCS[$i]}"
      bak="$BACKUP_ROOT/${BACKUP_RELS[$i]}"
      [[ -e "$bak" || -L "$bak" ]] || continue
      if [[ -L "$orig" ]]; then
        link_real="$(real_path "$orig" 2>/dev/null || true)"
        if [[ -n "$link_real" ]] && is_inside_repo "$link_real"; then
          rm -f "$orig"
        fi
      fi
      if [[ ! -e "$orig" && ! -L "$orig" ]]; then
        mkdir -p "$(dirname "$orig")" && mv "$bak" "$orig" && echo "RESTORE: $bak -> $orig" >&2
      else
        echo "WARN: cannot restore $bak -> $orig (destination already exists)" >&2
      fi
    done
  fi
  if [[ -n "$BACKUP_ROOT" && -d "$BACKUP_ROOT" ]]; then
    find "$BACKUP_ROOT" -depth -type d -empty -delete 2>/dev/null || true
    rmdir "$(dirname "$BACKUP_ROOT")" 2>/dev/null || true
  fi
}

on_exit() {
  local status=$?
  if (( ROLLBACK_ACTIVE )); then
    ROLLBACK_ACTIVE=0
    rollback_backups
  fi
  if [[ -n "$EMPTY_STOW_TARGET" && -d "$EMPTY_STOW_TARGET" ]]; then
    rm -rf "$EMPTY_STOW_TARGET"
  fi
  return "$status"
}

trap on_exit EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

check_target_dir() {
  local pkg="$1" target="$2" probe probe_real
  probe="$target"
  while [[ "$probe" != "/" && "$probe" != "." && ! -e "$probe" && ! -L "$probe" ]]; do
    probe="$(dirname "$probe")"
  done
  if [[ -L "$probe" && ! -e "$probe" ]]; then
    PLAN_ERRORS+=("[$pkg] '$probe' is a broken symlink")
    return 1
  elif [[ ! -d "$probe" ]]; then
    PLAN_ERRORS+=("[$pkg] '$probe' exists and is not a directory")
    return 1
  fi
  probe_real="$(real_path "$probe" 2>/dev/null || true)"
  if [[ -z "$probe_real" ]] || is_inside_repo "$probe_real"; then
    PLAN_ERRORS+=("[$pkg] target '$target' resolves inside dotfiles repository ('$probe_real')")
    return 1
  fi
  return 0
}

# Ask Stow which files a package manages so backup and linking share .stowrc rules.
list_managed_files() {
  local pkg="$1" stow_out line rel
  stow_out="$(stow -n -v -S -t "$EMPTY_STOW_TARGET" "$pkg" 2>&1)" || return 1
  while IFS= read -r line; do
    if [[ "$line" == "LINK: "* && "$line" == *" => "* ]]; then
      rel="${line#LINK: }"
      printf '%s\n' "${rel% => *}"
    fi
  done <<< "$stow_out"
}

plan_package() {
  local pkg="$1" target="$2"
  local pkg_has_backup=0 pkg_has_error=0
  local managed_files rel src src_real dst dst_real
  local link_target dst_rel dir_part seg cur_dir preview=""

  if ! check_target_dir "$pkg" "$target"; then
    PKG_HAS_BACKUPS+=(0); PKG_STOW_PREVIEW+=(""); return 0
  fi

  if ! managed_files="$(list_managed_files "$pkg")"; then
    PLAN_ERRORS+=("[$pkg] failed to enumerate managed files via stow")
    PKG_HAS_BACKUPS+=(0); PKG_STOW_PREVIEW+=(""); return 0
  fi

  while IFS= read -r rel; do
    [[ -n "$rel" ]] || continue
    src="$DOTFILES_DIR/$pkg/$rel"
    src_real="$(real_path "$src")"
    dst="$target/$rel"

    if [[ "$rel" == */* ]]; then
      dir_part="$(dirname "$rel")/"
      cur_dir="$target"
      while [[ -n "$dir_part" ]]; do
        seg="${dir_part%%/*}"
        dir_part="${dir_part#*/}"
        [[ -n "$seg" ]] || continue
        cur_dir="$cur_dir/$seg"
        if [[ -L "$cur_dir" || ( -e "$cur_dir" && ! -d "$cur_dir" ) ]]; then
          PLAN_ERRORS+=("[$pkg] parent path '$cur_dir' is not a real directory")
          pkg_has_error=1; continue 2
        fi
      done
    fi

    if [[ -L "$dst" ]]; then
      link_target="$(readlink "$dst")"
      dst_real="$(real_path "$dst" 2>/dev/null || true)"
      # Stow only owns relative symlinks pointing to the package source
      [[ "$link_target" != /* && -n "$dst_real" && "$dst_real" == "$src_real" ]] && continue
      PLAN_ERRORS+=("[$pkg] conflict at '$dst': symlink points to '$link_target' (not owned by Stow)")
      pkg_has_error=1
    elif [[ -e "$dst" ]]; then
      dst_real="$(real_path "$dst" 2>/dev/null || true)"
      if [[ -z "$dst_real" || "$dst_real" == "$src_real" ]] || is_inside_repo "$dst_real"; then
        PLAN_ERRORS+=("[$pkg] refusing to touch '$dst': resolves inside dotfiles repository ('$dst_real')")
        pkg_has_error=1; continue
      fi
      if (( BACKUP )); then
        if (( ${#BACKUP_SRCS[@]} == 0 )) || ! in_list "$dst" "${BACKUP_SRCS[@]}"; then
          dst_rel="${dst#"$HOME"/}"
          BACKUP_SRCS+=("$dst")
          BACKUP_RELS+=("${dst_rel#/}")
        fi
        pkg_has_backup=1
      else
        PLAN_ERRORS+=("[$pkg] conflict at '$dst': existing target is not a symlink (use --backup)")
        pkg_has_error=1
      fi
    fi
  done <<< "$managed_files"

  if (( ! pkg_has_backup && ! pkg_has_error )) && [[ -d "$target" ]]; then
    if ! preview="$(stow -n -v -R -t "$target" "$pkg" 2>&1)"; then
      PLAN_ERRORS+=("[$pkg] stow conflict check failed:"$'\n'"$preview")
    fi
  fi

  PKG_HAS_BACKUPS+=("$pkg_has_backup")
  PKG_STOW_PREVIEW+=("$preview")
}

ACTION="-R"
DRY_RUN=0
BACKUP=0
TARGETS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    -b|--backup)  BACKUP=1; shift ;;
    -n|--dry-run) DRY_RUN=1; shift ;;
    -D|--delete)  ACTION="-D"; shift ;;
    -l|--list)
      for pkg in "${ALL_PACKAGES[@]}"; do
        printf '%-12s -> %s\n' "$pkg" "$(target_for "$pkg")"
      done | sort
      exit 0
      ;;
    -h|--help)    usage; exit 0 ;;
    -*)           echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
    *)            TARGETS+=("$1"); shift ;;
  esac
done

[[ ${#TARGETS[@]} -eq 0 ]] && TARGETS=("${ALL_PACKAGES[@]}")

for pkg in "${TARGETS[@]}"; do
  if ! target_for "$pkg" >/dev/null; then
    echo "Error: unknown package '$pkg'. Run './install.sh --list' to see valid packages." >&2
    exit 1
  fi
done

ensure_stow

STOW_ARGS=("$ACTION" -v)
(( DRY_RUN )) && STOW_ARGS+=(-n)

cd "$DOTFILES_DIR"
REPO_REAL="$(real_path "$DOTFILES_DIR")"

if [[ "$ACTION" == "-D" ]]; then
  for pkg in "${TARGETS[@]}"; do
    check_target_dir "$pkg" "$(target_for "$pkg")" || true
  done
  if (( ${#PLAN_ERRORS[@]} > 0 )); then
    echo "Error: target validation failed; no links were removed:" >&2
    for err in "${PLAN_ERRORS[@]}"; do
      printf '  * %s\n' "$err" >&2
    done
    exit 1
  fi
  for pkg in "${TARGETS[@]}"; do
    target="$(target_for "$pkg")"
    if [[ ! -d "$target" ]]; then
      echo "SKIP: $pkg ($target does not exist)"
      continue
    fi
    stow "${STOW_ARGS[@]}" -t "$target" "$pkg"
  done
  exit 0
fi

EMPTY_STOW_TARGET="$(mktemp -d)"

for pkg in "${TARGETS[@]}"; do
  plan_package "$pkg" "$(target_for "$pkg")"
done

if (( ${#PLAN_ERRORS[@]} > 0 )); then
  echo "Error: pre-flight conflict check failed; no files were modified:" >&2
  for err in "${PLAN_ERRORS[@]}"; do
    printf '  * %s\n' "$err" >&2
  done
  exit 1
fi

if (( DRY_RUN )); then
  if (( ${#BACKUP_SRCS[@]} > 0 )); then
    backup_base="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
    BACKUP_ROOT="$backup_base"
    n=1
    while [[ -e "$BACKUP_ROOT" ]]; do
      BACKUP_ROOT="${backup_base}-${n}"
      n=$((n + 1))
    done
    for (( i = 0; i < ${#BACKUP_SRCS[@]}; i++ )); do
      echo "BACKUP (dry-run): ${BACKUP_SRCS[$i]} -> $BACKUP_ROOT/${BACKUP_RELS[$i]}"
    done
  fi
  for (( i = 0; i < ${#TARGETS[@]}; i++ )); do
    pkg="${TARGETS[$i]}"
    target="$(target_for "$pkg")"
    if [[ ! -d "$target" ]]; then
      echo "MKDIR (dry-run): $target"
      echo "STOW  (dry-run): $pkg -> $target"
    elif (( PKG_HAS_BACKUPS[i] )); then
      echo "STOW  (dry-run): $pkg -> $target"
    elif [[ -n "${PKG_STOW_PREVIEW[$i]}" ]]; then
      printf '%s\n' "${PKG_STOW_PREVIEW[$i]}"
    fi
  done
  exit 0
fi

ROLLBACK_ACTIVE=1

if (( ${#BACKUP_SRCS[@]} > 0 )); then
  mkdir -p "$HOME/.dotfiles-backup"
  backup_base="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
  backup_candidate="$backup_base"
  n=1
  while ! mkdir "$backup_candidate" 2>/dev/null; do
    [[ -e "$backup_candidate" ]] || { echo "Error: cannot create backup directory '$backup_candidate'" >&2; exit 1; }
    backup_candidate="${backup_base}-${n}"
    n=$((n + 1))
  done
  BACKUP_ROOT="$backup_candidate"

  for (( i = 0; i < ${#BACKUP_SRCS[@]}; i++ )); do
    dst="${BACKUP_SRCS[$i]}"
    backup_dst="$BACKUP_ROOT/${BACKUP_RELS[$i]}"
    mkdir -p "$(dirname "$backup_dst")"
    MOVED_COUNT=$((i + 1))
    mv "$dst" "$backup_dst"
    echo "BACKUP: $dst -> $backup_dst"
  done
fi

for pkg in "${TARGETS[@]}"; do
  target="$(target_for "$pkg")"
  mkdir -p "$target"
  stow "${STOW_ARGS[@]}" -t "$target" "$pkg"
done

ROLLBACK_ACTIVE=0
