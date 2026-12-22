#!/bin/bash

# SketchyBar installer
# Installs SketchyBar (or upgrades it to the latest version), its fonts and the
# latest sketchybar-app-font, copies this repo's sketchybar/ config to
# ~/.config/sketchybar and starts it as a brew service.
#
# Usage:
#   ./install-sketchybar.sh            # asks before changing anything
#   ./install-sketchybar.sh --yes      # don't ask; replaces an existing config
#   ./install-sketchybar.sh --dry-run  # show what would happen
#
# install.sh runs this. Fonts named in DOTFILES_SKIP (space separated, set by
# install.sh --skip) are not installed.
#
# Based on: https://felixkratz.github.io/SketchyBar/setup

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_CONFIG_DIR="$SCRIPT_DIR/sketchybar"
CONFIG_DIR="$HOME/.config/sketchybar"
PLUGINS_DIR="$CONFIG_DIR/plugins"
ICON_MAP_FN="$PLUGINS_DIR/icon_map_fn.sh"
APP_FONT="$HOME/Library/Fonts/sketchybar-app-font.ttf"

# sketchybar-app-font provides the app icons. The icon map and the font must
# come from the same release; this one is used if GitHub can't be reached.
APP_FONT_REPO="kvndrsslr/sketchybar-app-font"
APP_FONT_FALLBACK_TAG="v3.0.54"

ASSUME_YES=0
DRY_RUN=0
SKIP=($DOTFILES_SKIP)

# cleanup() only stops SketchyBar if the install never got it running.
INSTALL_COMPLETE=0

print_step()    { echo -e "${BLUE}[INFO]${NC} $1"; }
print_success() { echo -e "${GREEN}[OK]${NC} $1"; }
print_warning() { echo -e "${YELLOW}[WARN]${NC} $1"; }
print_error()   { echo -e "${RED}[ERR]${NC} $1"; }

run() {
    if [[ $DRY_RUN -eq 1 ]]; then
        echo "  [dry-run] $*"
        return 0
    fi
    "$@"
}

is_skipped() {
    local name="$1" item
    for item in ${SKIP[@]+"${SKIP[@]}"}; do
        [[ "$item" == "$name" || "$item" == fonts && "$name" == font* ]] && return 0
        [[ "$item" == fonts && "$name" == sf-symbols ]] && return 0
    done
    return 1
}

ask() {   # ask "<question>" <default Y|N>  → 0 for yes
    local reply
    [[ $ASSUME_YES -eq 1 ]] && return 0
    [[ $DRY_RUN -eq 1 ]] && return 0
    read -p "$1 " -n 1 -r reply
    echo
    if [[ "$2" == Y ]]; then [[ ! $reply =~ ^[Nn]$ ]]; else [[ $reply =~ ^[Yy]$ ]]; fi
}

parse_args() {
    for arg in "$@"; do
        case "$arg" in
            -y|--yes)     ASSUME_YES=1 ;;
            -n|--dry-run) DRY_RUN=1 ;;
            -h|--help)    sed -n '3,15p' "$0" | sed -E 's/^# ?//'; exit 0 ;;
            *)            print_error "Unknown argument: $arg"; exit 1 ;;
        esac
    done
}

check_macos() {
    if [[ "$OSTYPE" != "darwin"* ]]; then
        print_error "This script is for macOS only (detected: $OSTYPE)"
        exit 1
    fi
    print_success "macOS $(sw_vers -productVersion)"
}

check_homebrew() {
    if ! command -v brew &>/dev/null; then
        print_error "Homebrew is not installed. Install it first: https://brew.sh"
        exit 1
    fi
    print_success "Homebrew $(brew --version | head -n1 | awk '{print $2}')"
}

# Install a formula, or upgrade it when a newer version exists.
install_or_upgrade() {
    local pkg="$1" short="${1##*/}"
    if brew list --formula "$short" &>/dev/null; then
        if brew outdated --formula --quiet "$short" 2>/dev/null | grep -q .; then
            print_step "Upgrading $short..."
            run brew upgrade --formula "$pkg"
            print_success "$short upgraded"
        else
            print_success "$short is up to date"
        fi
    else
        print_step "Installing $short..."
        run brew install "$pkg"
        print_success "$short installed"
    fi
}

install_dependencies() {
    print_step "SketchyBar and its tools..."
    # brew taps FelixKratz/formulae by itself when given the full name.
    install_or_upgrade FelixKratz/formulae/sketchybar
    install_or_upgrade jq
    install_or_upgrade curl
}

install_font_cask() {
    local cask="$1"
    if is_skipped "$cask"; then
        print_step "Skipping $cask"
    elif brew list --cask "$cask" &>/dev/null; then
        print_success "$cask installed"
    else
        print_step "Installing $cask..."
        run brew install --cask "$cask" && print_success "$cask installed" \
            || print_warning "Failed to install $cask"
    fi
}

install_fonts() {
    print_step "Fonts..."
    install_font_cask font-hack-nerd-font
    install_font_cask font-sf-pro
    install_font_cask sf-symbols
}

latest_app_font_tag() {
    local tag
    tag=$(curl -fsSL "https://api.github.com/repos/$APP_FONT_REPO/releases/latest" 2>/dev/null \
          | jq -r .tag_name 2>/dev/null)
    if [[ "$tag" =~ ^v[0-9] ]]; then
        echo "$tag"
    else
        echo "$APP_FONT_FALLBACK_TAG"
    fi
}

# The latest app font and its icon map, both from the same release. Runs after
# the config is copied so the repo's icon_map_fn.sh doesn't overwrite it.
install_app_font_and_icon_map() {
    local tag tmp base
    tag="$(latest_app_font_tag)"
    base="https://github.com/$APP_FONT_REPO/releases/download/$tag"
    print_step "sketchybar-app-font $tag..."
    if [[ $DRY_RUN -eq 1 ]]; then
        run curl -fsSL "$base/sketchybar-app-font.ttf" -o "$APP_FONT"
        run curl -fsSL "$base/icon_map.sh" -o "$ICON_MAP_FN"
        return
    fi

    tmp="$(mktemp -d)"
    if curl -fsSL "$base/sketchybar-app-font.ttf" -o "$tmp/font.ttf"; then
        if [[ -f "$APP_FONT" ]] && cmp -s "$tmp/font.ttf" "$APP_FONT"; then
            print_success "App font is up to date"
        else
            mkdir -p "$(dirname "$APP_FONT")"
            cp "$tmp/font.ttf" "$APP_FONT" && print_success "App font $tag installed"
        fi
    else
        print_warning "Could not download the app font"
    fi

    # Only replace the icon map with a download that looks right.
    if curl -fsSL "$base/icon_map.sh" -o "$tmp/icon_map.sh" \
            && grep -q 'icon_result=' "$tmp/icon_map.sh"; then
        mkdir -p "$PLUGINS_DIR"
        cp "$tmp/icon_map.sh" "$ICON_MAP_FN"
        chmod +x "$ICON_MAP_FN"
        print_success "Icon map $tag installed"
    else
        print_warning "Could not download the icon map; keeping the one from this repo"
    fi
    rm -rf "$tmp"
}

setup_configuration() {
    print_step "SketchyBar config..."
    if [[ ! -d "$SOURCE_CONFIG_DIR" ]]; then
        print_error "No sketchybar/ folder next to this script ($SOURCE_CONFIG_DIR)"
        exit 1
    fi

    if [[ "$SOURCE_CONFIG_DIR" == "$CONFIG_DIR" ]]; then
        print_success "Config is already in place"
        return
    fi

    if [[ -d "$CONFIG_DIR" ]]; then
        if diff -rq -x .DS_Store -x icon_map_fn.sh "$SOURCE_CONFIG_DIR" "$CONFIG_DIR" >/dev/null 2>&1; then
            print_success "Config at $CONFIG_DIR is already up to date"
            return
        fi
        print_warning "A different config exists at $CONFIG_DIR"
        if ! ask "Back it up and replace it with this repo's config? (y/N):" N; then
            print_step "Keeping the existing config"
            return
        fi
        local backup="$CONFIG_DIR.backup.$(date +%Y%m%d_%H%M%S)"
        run mv "$CONFIG_DIR" "$backup"
        print_success "Existing config backed up to $backup"
    fi

    run mkdir -p "$CONFIG_DIR"
    run cp -R "$SOURCE_CONFIG_DIR"/. "$CONFIG_DIR/"
    [[ $DRY_RUN -eq 1 ]] || find "$CONFIG_DIR" -name .DS_Store -delete
    print_success "Config copied to $CONFIG_DIR"
}

setup_permissions() {
    [[ $DRY_RUN -eq 1 ]] && return
    find "$CONFIG_DIR" -name "*.sh" -exec chmod +x {} \;
    [[ -f "$CONFIG_DIR/sketchybarrc" ]] && chmod +x "$CONFIG_DIR/sketchybarrc"
    print_success "Scripts made executable"
}

start_sketchybar() {
    if [[ $DRY_RUN -eq 1 ]]; then
        run brew services restart sketchybar
        return
    fi
    if [[ ! -f "$CONFIG_DIR/sketchybarrc" ]]; then
        print_error "Config file not found: $CONFIG_DIR/sketchybarrc"
        exit 1
    fi

    # Restart so a new version, new fonts and the new config are all loaded.
    # Stop the daemon by exact name; `-f` would also match plugin scripts.
    print_step "Starting SketchyBar..."
    brew services stop sketchybar >/dev/null 2>&1 || true
    pkill -x sketchybar 2>/dev/null && sleep 1 || true

    if brew services start sketchybar >/dev/null 2>&1; then
        sleep 3
    else
        print_warning "brew services failed, starting SketchyBar directly..."
        sketchybar --config "$CONFIG_DIR/sketchybarrc" >/dev/null 2>&1 &
        sleep 2
    fi

    if pgrep -xq sketchybar; then
        print_success "SketchyBar $(sketchybar --version 2>/dev/null) is running"
    else
        print_error "SketchyBar did not start. Run 'sketchybar' in a terminal to see why."
        exit 1
    fi
}

validate_installation() {
    [[ $DRY_RUN -eq 1 ]] && return 0
    local errors=0
    command -v sketchybar &>/dev/null || { print_error "sketchybar command not found"; errors=$((errors + 1)); }
    [[ -f "$CONFIG_DIR/sketchybarrc" ]] || { print_error "sketchybarrc missing"; errors=$((errors + 1)); }
    [[ -f "$APP_FONT" ]] || print_warning "sketchybar-app-font is not installed; app icons won't show"
    command -v aerospace &>/dev/null || print_warning "AeroSpace is not installed; the workspace items need it"
    return $errors
}

display_post_install_info() {
    [[ $DRY_RUN -eq 1 ]] && { echo; print_step "SketchyBar dry run finished; nothing was changed."; return; }
    echo
    print_success "SketchyBar is installed and running."
    echo
    echo -e "${BLUE}Settings to check once:${NC}"
    echo "  • Hide the macOS menu bar: System Settings → Control Center →"
    echo "    Automatically hide and show the menu bar → Always"
    echo "  • Keep 'Displays have separate Spaces' on (the default):"
    echo "    System Settings → Desktop & Dock"
    echo
    echo -e "${BLUE}Useful commands:${NC}"
    echo "  sketchybar --reload                        # reload the config"
    echo "  brew services restart sketchybar           # restart"
    echo "  cat /tmp/sketchybar-\$USER/rebalance.log    # multi-monitor log"
}

cleanup() {
    local exit_code=$?
    if [[ $exit_code -ne 0 && $INSTALL_COMPLETE -eq 0 && $DRY_RUN -eq 0 ]]; then
        print_error "Installation failed (exit code $exit_code). See the messages above."
    fi
}
trap cleanup EXIT

main() {
    parse_args "$@"

    echo -e "${BLUE}===============================================${NC}"
    echo -e "${BLUE}  SketchyBar installer${NC}"
    echo -e "${BLUE}===============================================${NC}"

    check_macos
    check_homebrew

    if ! ask "Install or update SketchyBar and its config? (Y/n):" Y; then
        print_step "Cancelled"
        exit 0
    fi

    install_dependencies
    install_fonts
    setup_configuration
    install_app_font_and_icon_map
    setup_permissions
    start_sketchybar

    if validate_installation; then
        INSTALL_COMPLETE=1
        display_post_install_info
    else
        INSTALL_COMPLETE=1
        print_error "Installed with problems; see the messages above."
        exit 1
    fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
