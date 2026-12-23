#!/usr/bin/env bash

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Install URLs (update these when upstream changes)
STARSHIP_INSTALL_URL="https://starship.rs/install.sh"
ZOXIDE_INSTALL_URL="https://raw.githubusercontent.com/ajeetdsouza/zoxide/main/install.sh"
FNM_INSTALL_URL="https://fnm.vercel.app/install"

# Model the claude-model git filter pins ai/.claude/settings.json to
CLAUDE_CANONICAL_MODEL="fable"

RED='\e[31m'
GREEN='\e[32m'
YELLOW='\e[33m'
BLUE='\e[34m'
RESET='\e[0m'

log_info()  { echo -e "${GREEN}[INFO]${RESET} $1"; }
log_warn()  { echo -e "${YELLOW}[WARN]${RESET} $1"; }
log_error() { echo -e "${RED}[ERROR]${RESET} $1"; }
log_step()  { echo -e "${BLUE}[STEP]${RESET} $1"; }

# Use sudo only when not root
SUDO=""
[[ $EUID -ne 0 ]] && SUDO="sudo"

HAS_GUM=false
IS_TTY=false
[[ -t 0 ]] && IS_TTY=true

TMPDIR_BOOTSTRAP=""
cleanup() { [[ -n "$TMPDIR_BOOTSTRAP" ]] && rm -rf "$TMPDIR_BOOTSTRAP"; }
trap cleanup EXIT

# ── Prompts (gum with read fallback) ──────────────────────────

# Multi-select from a list. Prints selected items, one per line.
# Usage: choose_many <header> <comma-separated pre-selected items> <items...>
choose_many() {
    local header="$1"
    shift
    local selected_csv="$1"
    shift
    local items=("$@")

    if $HAS_GUM; then
        local args=(--no-limit --header "$header")
        [[ -n "$selected_csv" ]] && args+=(--selected "$selected_csv")
        printf '%s\n' "${items[@]}" | gum choose "${args[@]}"
    else
        # Parse pre-selected items
        local -A selected_map=()
        IFS=',' read -ra sel_arr <<< "$selected_csv"
        for s in "${sel_arr[@]}"; do
            selected_map["$s"]=1
        done

        echo "$header" >&2
        for item in "${items[@]}"; do
            if [[ -n "${selected_map[$item]:-}" ]]; then
                echo -e "  ${GREEN}[x]${RESET} $item" >&2
            else
                echo -e "  [ ] $item" >&2
            fi
        done
        echo "" >&2
        echo "Enter to accept [x] defaults, 'all' for everything, or type names:" >&2
        read -rp "> " input
        if [[ -z "$input" ]]; then
            # Accept defaults
            for item in "${items[@]}"; do
                [[ -n "${selected_map[$item]:-}" ]] && echo "$item"
            done
        elif [[ "$input" == "all" ]]; then
            printf '%s\n' "${items[@]}"
        elif [[ "$input" == "none" ]]; then
            return 0
        else
            echo "$input" | tr ' ' '\n'
        fi
    fi
}

# ── Utilities ─────────────────────────────────────────────────

# Usage: contains <needle> <items...>
contains() {
    local needle="$1" item
    shift
    for item in "$@"; do
        [[ "$item" == "$needle" ]] && return 0
    done
    return 1
}

# Prints the first available package manager, or nothing.
detect_package_manager() {
    local manager
    for manager in pacman dnf apt brew; do
        if command -v "$manager" &>/dev/null; then
            echo "$manager"
            return
        fi
    done
}

install_pkg() {
    local pkg="$1"
    case "$(detect_package_manager)" in
        pacman)
            $SUDO pacman -S --needed --noconfirm "$pkg"
            ;;
        dnf)
            $SUDO dnf install -y --setopt=install_weak_deps=False "$pkg" || {
                # stow/gum may need EPEL
                $SUDO dnf install -y epel-release &>/dev/null
                $SUDO dnf install -y --setopt=install_weak_deps=False "$pkg"
            }
            ;;
        apt)
            $SUDO apt update -qq && $SUDO apt install -y "$pkg"
            ;;
        brew)
            brew install "$pkg"
            ;;
        *)
            return 1
            ;;
    esac
}

check_dependencies() {
    local required=(git stow curl zsh)
    local missing=()
    for cmd in "${required[@]}"; do
        command -v "$cmd" &>/dev/null || missing+=("$cmd")
    done

    if [[ ${#missing[@]} -eq 0 ]]; then
        return
    fi

    log_warn "Missing required tools: ${missing[*]}"
    log_info "Attempting to install..."

    for cmd in "${missing[@]}"; do
        if install_pkg "$cmd"; then
            log_info "$cmd installed"
        else
            log_error "Failed to install $cmd — install it manually and re-run"
            exit 1
        fi
    done
}

download_and_exec() {
    local url="$1"
    shift
    local shell_cmd=("$@")

    TMPDIR_BOOTSTRAP="${TMPDIR_BOOTSTRAP:-$(mktemp -d)}"
    local tmpfile="$TMPDIR_BOOTSTRAP/installer_$$_$RANDOM"

    if ! curl -fsSL --retry 3 --retry-delay 2 -o "$tmpfile" "$url"; then
        log_error "Failed to download: $url"
        return 1
    fi

    if [[ ! -s "$tmpfile" ]]; then
        log_error "Downloaded empty file from: $url"
        return 1
    fi

    "${shell_cmd[@]}" "$tmpfile"
}

try_install() {
    local name="$1"
    shift
    log_info "Installing $name..."
    if "$@"; then
        log_info "$name installed"
    else
        log_warn "Failed to install $name, skipping"
    fi
}

detect_platform() {
    case "$(uname -s)" in
        Linux*)
            if grep -qi microsoft /proc/version 2>/dev/null; then
                echo "wsl"
            else
                echo "linux"
            fi
            ;;
        Darwin*)  echo "macos" ;;
        MINGW*|MSYS*|CYGWIN*) echo "windows" ;;
        *)        echo "unknown" ;;
    esac
}

# ── Gum detection ────────────────────────────────────────────

# Use gum for prompts when it's already installed; plain read otherwise
detect_gum() {
    if ! $IS_TTY; then
        log_warn "No TTY detected, falling back to basic prompts"
        return
    fi

    command -v gum &>/dev/null && HAS_GUM=true
}

# ── Package name mapping ─────────────────────────────────────

# Prints the package name if the manager ships this tool, empty otherwise.
# Package names happen to match command names for everything we install.
pkg_name() {
    local manager="$1" cmd="$2" known=""
    case "$manager" in
        pacman) known="bat eza fzf gum zoxide starship fnm" ;;
        apt)    known="bat fzf" ;;
        dnf)    known="bat fzf eza zoxide" ;;
        brew)   known="$cmd" ;;
    esac
    case " $known " in
        *" $cmd "*) echo "$cmd" ;;
    esac
}

# ── Tool installation ─────────────────────────────────────────

install_tool() {
    local tool="$1" pkg
    pkg=$(pkg_name "$(detect_package_manager)" "$tool")

    if [[ -n "$pkg" ]]; then
        try_install "$tool" install_pkg "$pkg"
    else
        install_tool_from_upstream "$tool"
    fi
}

# For tools the package manager doesn't ship
install_tool_from_upstream() {
    local tool="$1"
    case "$tool" in
        starship) try_install starship download_and_exec "$STARSHIP_INSTALL_URL" sh -s -- -y ;;
        zoxide)   try_install zoxide download_and_exec "$ZOXIDE_INSTALL_URL" sh ;;
        fnm)      try_install fnm download_and_exec "$FNM_INSTALL_URL" bash -s -- --skip-shell ;;
        eza)
            if command -v cargo &>/dev/null; then
                try_install eza cargo install eza
            else
                log_warn "eza requires cargo, skipping"
            fi
            ;;
        *)
            log_warn "No auto-install method for $tool"
            ;;
    esac
}

install_optional_deps() {
    local all_deps=(fzf zoxide eza bat starship fnm)

    log_step "Checking optional dependencies..."
    local missing=()
    for cmd in "${all_deps[@]}"; do
        command -v "$cmd" &>/dev/null || missing+=("$cmd")
    done

    if [[ ${#missing[@]} -eq 0 ]]; then
        log_info "All optional dependencies already installed"
        return
    fi

    local selected
    selected=$(choose_many "Select tools to install:" "$(IFS=,; echo "${missing[*]}")" "${missing[@]}") || return 0

    [[ -z "$selected" ]] && return

    while IFS= read -r tool; do
        [[ -n "$tool" ]] && install_tool "$tool"
    done <<< "$selected"
}

# ── Submodules ────────────────────────────────────────────────

init_submodules() {
    log_step "Initializing git submodules..."
    cd "$DOTFILES_DIR"
    git submodule update --init --recursive
    log_info "Submodules initialized"
}

# ── Stow ──────────────────────────────────────────────────────

stow_package() {
    local package="$1"
    if [[ -d "$DOTFILES_DIR/$package" ]]; then
        log_info "Stowing $package..."
        stow -d "$DOTFILES_DIR" -t "$HOME" "$package"
    else
        log_warn "Package $package not found"
    fi
}

# Prints the stow packages relevant to a platform, one per line.
stowable_packages() {
    local platform="$1"

    local -a windows_only=(autohotkey glzr wt JetBrains windows)
    local -a linux_only=(hypr sway kime)
    local -a not_stowable=(assets)

    case "$platform" in
        linux)  not_stowable+=("${windows_only[@]}") ;;
        wsl)    not_stowable+=("${windows_only[@]}" "${linux_only[@]}") ;;
        macos)  not_stowable+=("${windows_only[@]}" "${linux_only[@]}" chromium) ;;
    esac

    local dir dir_name
    for dir in "$DOTFILES_DIR"/*/; do
        dir_name=$(basename "$dir")
        contains "$dir_name" "${not_stowable[@]}" || echo "$dir_name"
    done
}

# Prints the packages pre-selected for a platform, comma-separated.
suggested_packages() {
    local platform="$1"
    local suggested=(git zsh tmux nvim vim scripts tig yazi bat starship)

    case "$platform" in
        linux)  suggested+=(hypr sway ghostty kime) ;;
        macos)  suggested+=(ghostty) ;;
    esac

    (IFS=,; echo "${suggested[*]}")
}

interactive_stow() {
    local platform="$1"
    log_step "Platform detected: $platform"

    local available=()
    mapfile -t available < <(stowable_packages "$platform")

    local selected
    selected=$(choose_many "Select packages to stow:" "$(suggested_packages "$platform")" "${available[@]}") || return 0

    [[ -z "$selected" ]] && return

    while IFS= read -r pkg; do
        [[ -n "$pkg" ]] && stow_package "$pkg"
    done <<< "$selected"
}

# ── Git config ────────────────────────────────────────────────

setup_git_config() {
    if [[ -f "$HOME/.gitconfig" ]] && [[ ! -f "$HOME/.gitconfig.local" ]]; then
        log_warn "~/.gitconfig.local not found"
        log_info "Copy the example and fill in your details:"
        log_info "  cp $DOTFILES_DIR/git/.gitconfig.local.example ~/.gitconfig.local"
    fi
}

# Register the clean filter referenced by .gitattributes. Git filters live in
# .git/config (not tracked), so this must run per clone to hide local /model
# switches and Claude Code's reindenting of ai/.claude/settings.json from git.
setup_git_filters() {
    log_step "Registering git clean filters..."
    git -C "$DOTFILES_DIR" config filter.claude-model.clean \
        "jq --indent 2 '.model = \"$CLAUDE_CANONICAL_MODEL\"'"
    git -C "$DOTFILES_DIR" config filter.claude-model.smudge cat
    log_info "claude-model filter registered"
}

# ── Main ──────────────────────────────────────────────────────

main() {
    echo ""
    echo "╔═══════════════════════════════════════╗"
    echo "║         Dotfiles Bootstrap            ║"
    echo "╚═══════════════════════════════════════╝"
    echo ""

    check_dependencies

    local platform
    platform=$(detect_platform)

    detect_gum
    init_submodules
    install_optional_deps
    interactive_stow "$platform"
    setup_git_config
    setup_git_filters

    echo ""
    log_info "Bootstrap complete!"
}

main "$@"
