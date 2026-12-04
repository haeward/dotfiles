#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "This script is intended for macOS (Darwin) only." >&2
  exit 1
fi

log()  { printf '==> %s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }

# Sandboxed Apple apps store preferences inside ~/Library/Containers/<bundle>/Data/Library/Preferences/.
# Writing to them requires Full Disk Access for the terminal; never use sudo (which writes to root's prefs).
write_container_default() {
  local bundle="$1"
  local key="$2"
  shift 2
  local plist="$HOME/Library/Containers/$bundle/Data/Library/Preferences/$bundle"

  if [[ ! -d "$HOME/Library/Containers/$bundle" ]]; then
    warn "Container for '$bundle' not found (open the app once first); skipping '$key'."
    return 0
  fi

  if ! defaults write "$plist" "$key" "$@" 2>/dev/null; then
    warn "Skipped '$bundle $key' (grant Full Disk Access to your terminal to apply)."
  fi
}

# Close System Settings so it doesn't overwrite changes when quitting.
osascript -e 'tell application "System Settings" to quit' 2>/dev/null || true

log "Applying keyboard & input defaults..."
defaults write NSGlobalDomain KeyRepeat -int 1
defaults write NSGlobalDomain InitialKeyRepeat -int 15
defaults write NSGlobalDomain NSAutomaticSpellingCorrectionEnabled -bool false

log "Applying window, Dock & UI defaults..."
defaults write NSGlobalDomain NSWindowShouldDragOnGesture -bool true
defaults write NSGlobalDomain NSColorSimulateHardwareAccent -bool true
defaults write NSGlobalDomain NSColorSimulatedHardwareEnclosureNumber -int 7
defaults write com.apple.spaces spans-displays -bool false
defaults write com.apple.dock mru-spaces -bool false

log "Applying Finder & desktop defaults..."
defaults write NSGlobalDomain AppleShowAllExtensions -bool true
defaults write com.apple.finder AppleShowAllFiles -bool true
defaults write com.apple.finder DisableAllAnimations -bool true
defaults write com.apple.finder FXDefaultSearchScope -string "SCcf"
defaults write com.apple.finder FXEnableExtensionChangeWarning -bool false
defaults write com.apple.finder _FXShowPosixPathInTitle -bool true
defaults write com.apple.finder FXPreferredViewStyle -string "Nlsv"
defaults write com.apple.finder ShowStatusBar -bool true
defaults write com.apple.finder ShowExternalHardDrivesOnDesktop -bool false
defaults write com.apple.finder ShowHardDrivesOnDesktop -bool false
defaults write com.apple.finder ShowMountedServersOnDesktop -bool false
defaults write com.apple.finder ShowRemovableMediaOnDesktop -bool false
defaults write com.apple.desktopservices DSDontWriteNetworkStores -bool true
defaults write com.apple.desktopservices DSDontWriteUSBStores -bool true
defaults write com.apple.NetworkBrowser BrowseAllInterfaces -bool true

log "Applying screenshot defaults..."
mkdir -p "$HOME/Downloads"
defaults write com.apple.screencapture location -string "$HOME/Downloads"
defaults write com.apple.screencapture disable-shadow -bool true

log "Applying system & developer defaults..."
defaults write com.apple.TimeMachine DoNotOfferNewDisksForBackup -bool true
defaults write NSGlobalDomain WebKitDeveloperExtras -bool true

log "Applying Safari & Mail defaults..."
write_container_default com.apple.Safari AutoOpenSafeDownloads -bool false
write_container_default com.apple.Safari IncludeDevelopMenu -bool true
write_container_default com.apple.Safari WebKitDeveloperExtrasEnabledPreferenceKey -bool true
write_container_default com.apple.Safari com.apple.Safari.ContentPageGroupIdentifier.WebKit2DeveloperExtrasEnabled -bool true
write_container_default com.apple.mail AddressesIncludeNameOnPasteboard -bool false

log "Refreshing affected services..."
killall cfprefsd Finder Dock SystemUIServer 2>/dev/null || true

log "macOS defaults applied. Some changes (e.g. KeyRepeat) require a logout or restart."
