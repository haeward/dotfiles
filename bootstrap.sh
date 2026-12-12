#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BREWFILE_PATH="$REPO_ROOT/Brewfile"
INSTALL_SCRIPT="$REPO_ROOT/install.sh"
DARWIN_DEFAULTS="$REPO_ROOT/os/darwin/defaults.sh"

SKIP_BREW=0
SKIP_RIME=0
SKIP_MISE=0
SKIP_YAZI=0
SKIP_DEFAULTS=0
PROXY_URL=""
FAILED_STEPS=()

log()  { printf '==> %s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Usage: ./bootstrap.sh [options]

Cold-start a fresh macOS machine:
  1. Check GitHub connectivity (supports VPN TUN or --proxy)
  2. Install Xcode Command Line Tools
  3. Install Homebrew and packages from Brewfile
  4. Install mise (standalone)
  5. Back up conflicts and symlink dotfiles via ./install.sh --backup
  6. Install Rime Frost if missing and deploy Squirrel
  7. Install global runtimes via mise
  8. Install Yazi plugins & flavors via ya
  9. Apply macOS defaults via os/darwin/defaults.sh

Options:
  --proxy URL      Use HTTP/SOCKS5 proxy for CLI downloads (e.g. http://127.0.0.1:<port>)
  --skip-brew      Skip Homebrew & Brewfile installation
  --skip-rime      Skip Frost installation and Squirrel deployment
  --skip-mise      Skip mise installation and runtime setup
  --skip-yazi      Skip Yazi plugin/flavor installation
  --skip-defaults  Skip os/darwin/defaults.sh
  -h, --help       Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --proxy)
      [[ $# -ge 2 ]] || die "--proxy requires a URL argument (e.g. http://127.0.0.1:<port>)"
      PROXY_URL="$2"
      shift 2
      ;;
    --proxy=*)
      PROXY_URL="${1#*=}"
      shift
      ;;
    --skip-brew)     SKIP_BREW=1; shift ;;
    --skip-rime)     SKIP_RIME=1; shift ;;
    --skip-mise)     SKIP_MISE=1; shift ;;
    --skip-yazi)     SKIP_YAZI=1; shift ;;
    --skip-defaults) SKIP_DEFAULTS=1; shift ;;
    -h|--help)       usage; exit 0 ;;
    *)               die "Unknown option: $1 (run './bootstrap.sh --help')" ;;
  esac
done

configure_proxy() {
  if [[ -n "$PROXY_URL" ]]; then
    export http_proxy="$PROXY_URL"
    export https_proxy="$PROXY_URL"
    export all_proxy="$PROXY_URL"
    export HTTP_PROXY="$PROXY_URL"
    export HTTPS_PROXY="$PROXY_URL"
    export ALL_PROXY="$PROXY_URL"
    log "Using proxy: $PROXY_URL"
  fi
}

retry() {
  local max_attempts="$1"
  local delay="$2"
  shift 2
  local attempt=1
  while true; do
    if "$@"; then
      return 0
    fi
    if (( attempt >= max_attempts )); then
      return 1
    fi
    warn "Attempt $attempt/$max_attempts failed; retrying in ${delay}s..."
    sleep "$delay"
    attempt=$((attempt + 1))
  done
}

check_network() {
  # Rime handles its own download and can redeploy an existing setup offline.
  if (( SKIP_BREW && SKIP_MISE && SKIP_YAZI )); then
    return 0
  fi

  log "Checking GitHub connectivity..."
  while ! curl -fsSI --connect-timeout 5 --max-time 8 https://github.com >/dev/null 2>&1; do
    warn "Cannot reach https://github.com from this terminal."
    cat >&2 <<'EOF'
  - If using a VPN/proxy, either enable TUN mode or pass:
      ./bootstrap.sh --proxy http://127.0.0.1:<port>
EOF
    if [[ -t 0 ]]; then
      printf 'Turn on VPN/proxy and press Enter to re-check (or Ctrl+C to abort)... ' >&2
      read -r _
    else
      die "Network check failed in non-interactive mode."
    fi
  done
  log "GitHub connectivity OK."
}

ensure_paths() {
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
  export PATH="$HOME/.local/bin:$PATH"
}

install_xcode_clt() {
  if xcode-select -p >/dev/null 2>&1; then
    log "Xcode Command Line Tools already installed."
    return 0
  fi

  log "Triggering Xcode Command Line Tools installer..."
  local install_output=""
  if ! install_output="$(xcode-select --install 2>&1)"; then
    if xcode-select -p >/dev/null 2>&1; then
      log "Xcode Command Line Tools already installed."
      return 0
    fi
    [[ -n "$install_output" ]] && printf '%s\n' "$install_output" >&2
    die "Failed to launch Xcode Command Line Tools installer. Complete installation manually with 'xcode-select --install' (or Software Update), then re-run ./bootstrap.sh."
  fi

  local timeout="${XCODE_CLT_TIMEOUT:-1800}"
  local poll_interval="${XCODE_CLT_POLL_INTERVAL:-5}"
  local elapsed=0
  local step

  log "Waiting for installation to finish (timeout: ${timeout}s; press Ctrl+C to cancel)..."
  while ! xcode-select -p >/dev/null 2>&1; do
    if (( elapsed >= timeout )); then
      die "Timed out after ${timeout}s waiting for Xcode Command Line Tools installation. Finish installation manually with 'xcode-select --install' (verify with 'xcode-select -p'), then re-run ./bootstrap.sh."
    fi
    step="$poll_interval"
    if (( elapsed + step > timeout )); then
      step=$((timeout - elapsed))
    fi
    sleep "$step"
    elapsed=$((elapsed + step))
  done
  log "Xcode Command Line Tools installed."
}

install_homebrew() {
  ensure_paths
  if command -v brew >/dev/null 2>&1; then
    log "Homebrew detected: $(command -v brew)"
  else
    log "Installing Homebrew..."
    local brew_installer
    brew_installer="$(curl -fsSL --connect-timeout 15 --retry 3 --retry-delay 2 https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    /bin/bash -c "$brew_installer"
    ensure_paths
    command -v brew >/dev/null 2>&1 || die "Homebrew install finished but 'brew' is still not on PATH."
  fi

  brew analytics off >/dev/null 2>&1 || true
}

run_brew_bundle() {
  if [[ ! -f "$BREWFILE_PATH" ]]; then
    warn "Brewfile not found at $BREWFILE_PATH; skipping."
    return 0
  fi

  log "Installing packages from Brewfile..."
  if ! retry 2 3 brew bundle install --no-upgrade --file="$BREWFILE_PATH"; then
    warn "Some Brewfile entries failed (network issue or App Store not signed in for mas apps)."
    FAILED_STEPS+=("brew bundle install --no-upgrade --file=\"$BREWFILE_PATH\"")
  fi
}

install_mise() {
  ensure_paths
  if command -v mise >/dev/null 2>&1; then
    log "mise detected: $(command -v mise)"
    return 0
  fi

  log "Installing mise (standalone)..."
  local mise_installer
  if ! mise_installer="$(curl -fsSL --connect-timeout 15 --retry 3 --retry-delay 2 https://mise.run)"; then
    warn "Failed to download mise installer."
    FAILED_STEPS+=("curl -fsSL https://mise.run | sh && mise install")
    return 0
  fi
  sh -c "$mise_installer"
  ensure_paths
  if ! command -v mise >/dev/null 2>&1; then
    warn "mise install finished but 'mise' is not on PATH."
    FAILED_STEPS+=("mise install")
  fi
}

link_dotfiles() {
  log "Linking dotfiles via install.sh --backup..."
  "$INSTALL_SCRIPT" --backup
}

run_mise_install() {
  if ! command -v mise >/dev/null 2>&1; then
    warn "mise not found; skipping 'mise install'."
    return 0
  fi

  log "Installing global runtimes with mise..."
  if ! retry 2 3 mise install; then
    warn "Some mise runtimes failed to install."
    FAILED_STEPS+=("mise install")
  fi
}

run_yazi_packages() {
  if ! command -v ya >/dev/null 2>&1; then
    warn "ya (Yazi package manager) not found; skipping 'ya pkg install'."
    FAILED_STEPS+=("ya pkg install")
    return 0
  fi

  log "Installing Yazi plugins and flavors..."
  if ! retry 2 3 ya pkg install; then
    warn "Some Yazi packages failed to install."
    FAILED_STEPS+=("ya pkg install")
  fi
}

run_os_defaults() {
  if [[ -x "$DARWIN_DEFAULTS" ]]; then
    log "Applying macOS defaults..."
    "$DARWIN_DEFAULTS"
  else
    warn "Defaults script not found or not executable: $DARWIN_DEFAULTS"
  fi
}

main() {
  [[ "$(uname -s)" == "Darwin" ]] || die "bootstrap.sh currently supports macOS (Darwin) only."
  [[ "${EUID:-$(id -u)}" -ne 0 ]] || die "Do not run bootstrap.sh as root."

  configure_proxy
  ensure_paths
  check_network
  install_xcode_clt

  if (( ! SKIP_BREW )); then
    install_homebrew
    run_brew_bundle
  fi

  if (( ! SKIP_MISE )); then
    install_mise
  fi

  link_dotfiles

  if (( ! SKIP_RIME )); then
    if ! "$REPO_ROOT/os/darwin/rime.sh"; then
      warn "Rime setup failed."
      FAILED_STEPS+=("./os/darwin/rime.sh")
    fi
  fi

  if (( ! SKIP_MISE )); then
    run_mise_install
  fi

  if (( ! SKIP_YAZI )); then
    run_yazi_packages
  fi

  if (( ! SKIP_DEFAULTS )); then
    run_os_defaults
  fi

  if (( ${#FAILED_STEPS[@]} > 0 )); then
    echo "" >&2
    warn "Bootstrap finished with partial failures. Resolve the errors above and re-run:"
    for cmd in "${FAILED_STEPS[@]}"; do
      printf '  %s\n' "$cmd" >&2
    done
    exit 1
  fi

  cat <<'EOF'

Bootstrap complete! Next manual steps:
  1. Copy git/config.local.example -> ~/.config/git/config.local and fill in identity/signing key.
  2. Restart your terminal (or log out/in for all macOS defaults to take effect).
EOF
}

main "$@"
