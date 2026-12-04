# shellcheck disable=all

# Env & PATH
typeset -U path fpath                                       # Deduplicate PATH and fpath

# XDG Base Directories
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"

# Core defaults
export EDITOR="nvim"
export VISUAL="nvim"

export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_INSTALL_CLEANUP=1

# CLI configs & pager
export RIPGREP_CONFIG_PATH="$XDG_CONFIG_HOME/ripgrep/config"
export STARSHIP_CONFIG="$XDG_CONFIG_HOME/starship/starship.toml"
export MANPAGER="sh -c 'col -bx | bat -l man -p'"
export MANROFFOPT="-c"
export LESSHISTFILE="-"                                     # Disable ~/.lesshst
export ABBR_SET_EXPANSION_CURSOR=1                          # Place cursor at '%' on abbr expand
export LS_COLORS="di=1;34:ln=36:so=35:pi=33:ex=1;32:bd=33;40:cd=33;40:su=37;41:sg=30;43:tw=30;42:ow=34;42:*.tar=31:*.tgz=31:*.zip=31:*.gz=31:*.bz2=31:*.xz=31:*.zst=31:*.7z=31:*.rar=31:*.png=35:*.jpg=35:*.jpeg=35:*.gif=35:*.webp=35:*.svg=35:*.mp4=35:*.mkv=35:*.mp3=35:*.flac=35:*.pdf=33:*.md=36:*.json=33:*.yaml=33:*.yml=33:*.toml=33"

# Language runtimes & caches (XDG compliance — keep before mise activate)
export GOPATH="$XDG_DATA_HOME/go"
export GOMODCACHE="$XDG_CACHE_HOME/go/mod"
export GOENV="$XDG_CONFIG_HOME/go/env"
export GOBIN="$HOME/.local/bin"
export GOTOOLCHAIN="local"

export CARGO_HOME="$XDG_DATA_HOME/cargo"
export RUSTUP_HOME="$XDG_DATA_HOME/rustup"

export BUN_INSTALL="$XDG_DATA_HOME/bun"
export BUN_INSTALL_CACHE_DIR="$XDG_CACHE_HOME/bun"

export NPM_CONFIG_USERCONFIG="$XDG_CONFIG_HOME/npm/npmrc"
export NPM_CONFIG_CACHE="$XDG_CACHE_HOME/npm"
export NODE_REPL_HISTORY="$XDG_STATE_HOME/node_repl_history"

export PYTHON_HISTORY="$XDG_STATE_HOME/python_history"

# User-installed CLI bins (mise activate runs later and stays at the front of PATH)
path=("$HOME/.local/bin" "$CARGO_HOME/bin" "$BUN_INSTALL/bin" $path)

# Core Options
bindkey -e                                                  # Keep Emacs mode even when EDITOR=nvim
WORDCHARS="${WORDCHARS//\//}"                               # Treat '/' as a word boundary

setopt interactive_comments                                 # Allow '#' comments in interactive shell
setopt no_beep
setopt no_flow_control                                      # Disable Ctrl+S terminal freeze
setopt auto_cd
setopt auto_pushd                                           # Track visited dirs in stack (use `dirs -v` / `cd -2`)
setopt pushd_ignore_dups
setopt pushd_silent

# History
HISTFILE="$XDG_STATE_HOME/zsh/history"
[[ -d "${HISTFILE:h}" ]] || mkdir -p "${HISTFILE:h}"
HISTSIZE=50000
SAVEHIST=50000
HISTORY_IGNORE='(ls|ll|la|cd|cd -|pwd|exit|cls|clear|history|* --help)'

setopt extended_history                                     # Save timestamps and duration
setopt share_history                                        # Sync history across sessions in real time
setopt hist_ignore_space                                    # Prefix with a space to exclude from history
setopt hist_ignore_all_dups
setopt hist_save_no_dups
setopt hist_find_no_dups
setopt hist_reduce_blanks

# ZLE Widgets
# Prefix history search with Up/Down arrows
autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search
bindkey '^[[A' up-line-or-beginning-search
bindkey '^[[B' down-line-or-beginning-search
bindkey '^[OA' up-line-or-beginning-search
bindkey '^[OB' down-line-or-beginning-search

# Edit current command in $EDITOR (Ctrl+X Ctrl+E)
autoload -Uz edit-command-line
zle -N edit-command-line
bindkey '^X^E' edit-command-line

# Zinit & Completions
ZINIT_HOME="$XDG_DATA_HOME/zinit/zinit.git"
if [[ ! -f "$ZINIT_HOME/zinit.zsh" ]]; then
    mkdir -p "${ZINIT_HOME:h}" && chmod g-rwX "${ZINIT_HOME:h}"
    rm -rf "$ZINIT_HOME"
    if ! git clone --depth=1 https://github.com/zdharma-continuum/zinit "$ZINIT_HOME"; then
        rm -rf "$ZINIT_HOME"
        print -P "%F{yellow}WARN: failed to clone zinit (check network/proxy); plugins disabled for this session.%f" >&2
    fi
fi
if [[ -f "$ZINIT_HOME/zinit.zsh" ]]; then
    source "$ZINIT_HOME/zinit.zsh"
    zinit light zsh-users/zsh-completions
fi

_brew_prefix="${HOMEBREW_PREFIX:-/opt/homebrew}"
[[ -d "$_brew_prefix/share/zsh/site-functions" ]] && fpath=("$_brew_prefix/share/zsh/site-functions" $fpath)
unset _brew_prefix
[[ -d "$XDG_DATA_HOME/zsh/site-functions" ]] && fpath=("$XDG_DATA_HOME/zsh/site-functions" $fpath)

# Rebuild completion cache every 24h
autoload -Uz compinit
_zcompdump="$XDG_CACHE_HOME/zsh/zcompdump"
[[ -d "${_zcompdump:h}" ]] || mkdir -p "${_zcompdump:h}"
_zcompdump_stale=("$_zcompdump"(N.mh+24))
if [[ ! -f "$_zcompdump" || ${#_zcompdump_stale} -gt 0 ]]; then
    compinit -d "$_zcompdump"
    touch "$_zcompdump"
    zcompile "$_zcompdump"
else
    compinit -C -d "$_zcompdump"
fi
unset _zcompdump _zcompdump_stale

autoload -Uz _zinit
(( ${+_comps} )) && _comps[zinit]=_zinit

zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'      # Case-insensitive matching
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
zstyle ':completion:*' menu no                              # Required for fzf-tab
zstyle ':completion:*' group-name ''
zstyle ':completion:*:descriptions' format '[%d]'
zstyle ':completion:*' use-cache on
zstyle ':completion:*' cache-path "$XDG_CACHE_HOME/zsh/zcompcache"

# External Tools (cached init scripts, auto-invalidated on binary upgrade)
_ensure_cache() {
    local name=$1; shift
    local bin="${commands[$name]:A}"
    REPLY=""
    [[ -n "$bin" ]] || return 1
    local cache="$XDG_CACHE_HOME/zsh/init-${name}.zsh"
    local header="# $bin"
    local first_line="" second_line="" has_body=0
    if [[ -r "$cache" ]]; then
        { IFS= read -r first_line && { IFS= read -r second_line || [[ -n "$second_line" ]]; } && has_body=1; } < "$cache"
    fi
    if [[ "$first_line" != "$header" || "$has_body" -eq 0 || "$bin" -nt "$cache" ]]; then
        mkdir -p "${cache:h}" || return 1
        local tmp body
        tmp="$(mktemp "${cache}.tmp.XXXXXX")" || return 1
        if body="$("$@")" && [[ -n "$body" ]] \
            && { print -r -- "$header"; print -r -- "$body"; } >| "$tmp" \
            && zsh -n "$tmp" 2>/dev/null; then
            mv -f -- "$tmp" "$cache" || { rm -f -- "$tmp"; return 1; }
            rm -f -- "${cache}.zwc"
            zcompile "$cache" 2>/dev/null || rm -f -- "${cache}.zwc"
        else
            rm -f -- "$tmp"
            return 1
        fi
    fi
    REPLY="$cache"
}

export FZF_DEFAULT_COMMAND='fd --type f --strip-cwd-prefix --hidden --follow --exclude .git'
export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
export FZF_ALT_C_COMMAND='fd --type d --strip-cwd-prefix --hidden --follow --exclude .git'

export FZF_DEFAULT_OPTS="
  --height=50% --layout=reverse --border=rounded --info=inline-right
  --pointer='▶' --marker='✓'
  --bind shift-up:preview-page-up,shift-down:preview-page-down
  --color=bg+:#313244,spinner:#f5e0dc,hl:#f38ba8
  --color=fg:#cdd6f4,header:#f38ba8,info:#cba6f7,pointer:#f5e0dc
  --color=marker:#b4befe,fg+:#cdd6f4,prompt:#cba6f7,hl+:#f38ba8
  --color=selected-bg:#45475a,border:#6c7086,label:#cdd6f4
"

export FZF_CTRL_T_OPTS="
  --preview 'bat --color=always --style=numbers,grid --line-range :500 {}'
  --preview-window='right:55%:border-left'
"
export FZF_ALT_C_OPTS="
  --preview 'eza --tree --level=2 --color=always --icons=always {} | head -200'
  --preview-window='right:50%:border-left'
"
export _ZO_FZF_OPTS="
  $FZF_DEFAULT_OPTS
  --no-sort --exact --bind=ctrl-z:ignore
  --preview 'eza -1 --color=always --icons=always {2..}'
  --preview-window='right:50%:border-left'
"

if (( $+commands[mise] )); then
    _mise_init="$(mise activate zsh)" && eval "$_mise_init"  # Keep mise at the front of PATH (never cache: embeds current PATH)
    unset _mise_init
fi
_ensure_cache fzf fzf --zsh && source "$REPLY"
_ensure_cache atuin atuin init zsh --disable-up-arrow && source "$REPLY"
_ensure_cache zoxide zoxide init zsh && source "$REPLY"
_ensure_cache starship starship init zsh && source "$REPLY"
unset -f _ensure_cache; unset REPLY

# Yazi wrapper: exit with 'q' to cd, 'Q' to stay
function y() {
    local tmp cwd
    tmp="$(mktemp -t "yazi-cwd.XXXXXX")"
    command yazi "$@" --cwd-file="$tmp"
    IFS= read -r -d '' cwd < "$tmp"
    rm -f -- "$tmp"
    if [[ -n "$cwd" && "$cwd" != "$PWD" && -d "$cwd" ]]; then
        builtin cd -- "$cwd" || return
    fi
}

# System & toolchain upgrade (pass -a/--all to include auto-updating casks)
function upgrade() {
    local greedy=0
    local -a failed=()
    [[ "${1:-}" == "-a" || "${1:-}" == "--all" ]] && greedy=1

    print -P "%F{blue}==> Homebrew%f"
    if ! brew update; then
        failed+=("brew update")
    else
        if (( greedy )); then
            brew upgrade --greedy || failed+=("brew upgrade --greedy")
        else
            brew upgrade || failed+=("brew upgrade")
        fi
        brew cleanup || failed+=("brew cleanup")
    fi

    if (( $+commands[mas] )); then
        print -P "\n%F{blue}==> Mac App Store%f"
        mas upgrade || failed+=("mas upgrade")
    fi

    if (( $+commands[mise] )); then
        print -P "\n%F{blue}==> mise%f"
        mise self-update -y || failed+=("mise self-update")
        mise upgrade || failed+=("mise upgrade")
    fi

    if (( $+commands[tldr] )); then
        print -P "\n%F{blue}==> tealdeer%f"
        tldr --update || failed+=("tldr --update")
    fi

    if (( ${#failed} > 0 )); then
        print -P "\n%F{red}==> Upgrade failed steps:%f ${(j:, :)failed}" >&2
        return 1
    fi
}

# Aliases (drop-in replacements & thin wrappers; expandable shortcuts live in zsh-abbr)
alias cd="z"
alias cls="clear"
alias hist="fc -il 1"
alias cat="bat"
alias vi="nvim"
alias vim="nvim"
alias ls="eza --icons --group-directories-first"
alias ll="eza --time-style=default --icons --git --group-directories-first -l"
alias la="eza --time-style=long-iso --icons --group --git --binary --group-directories-first -la"
alias tree="eza --tree --icons --git-ignore"
alias pf='fzf --preview="bat --color=always --style=header,grid --line-range :500 {}"'

# Interactive Plugins (deferred via Turbo Mode, strict load order)
zstyle ':fzf-tab:*' use-fzf-default-opts yes
zstyle ':fzf-tab:complete:(cd|z|__zoxide_z):*' fzf-preview 'eza --icons -1 --color=always $realpath'

# Must be last
if (( $+functions[zinit] )); then
    zinit wait lucid light-mode for \
        Aloxaf/fzf-tab \
        olets/zsh-abbr \
        atload"!_zsh_autosuggest_start" zsh-users/zsh-autosuggestions \
        zdharma-continuum/fast-syntax-highlighting
fi
