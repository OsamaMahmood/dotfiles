#!/bin/bash

# Dotfiles installer
# Installs (or upgrades to the latest version) the tools listed below, copies
# the configs for the tools that end up installed into ~/.config, and starts
# AeroSpace and SketchyBar.
#
# Usage:
#   ./install.sh                      # install everything (asks first)
#   ./install.sh --yes                # don't ask
#   ./install.sh --skip ngrok,google-cloud-sdk
#   ./install.sh --skip casks         # skip a whole group: formulae, casks, fonts
#   ./install.sh --skip sketchybar    # same as --no-sketchybar
#   ./install.sh --dry-run            # show what would happen, change nothing
#   ./install.sh --list               # list the names --skip accepts
#   ./install.sh --help
#
# --skip takes a comma-separated list and can be given more than once.
# Casks can be named with or without their tap (aerospace or
# nikitabobko/tap/aerospace). A skipped tool's config is not copied.

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_CONFIG="$HOME/.config"
ASSUME_YES=0
DRY_RUN=0
SKIP=()            # names given with --skip
AEROSPACE_UPGRADED=0

# Tool inventory.
BREW_FORMULAE=(
    jq
    curl
    btop
    micro
    gh
)

BREW_CASKS=(
    nikitabobko/tap/aerospace
    raycast
    ngrok
    google-cloud-sdk
)

BREW_FONTS=(
    font-hack-nerd-font
    font-sf-pro
    sf-symbols
)

# Configs copied into ~/.config, each with the tool it belongs to:
#   <path in this repo>|<tool>
# A config is copied only when its tool is installed and not skipped.
# SketchyBar's config is copied by install-sketchybar.sh.
CONFIGS=(
    "aerospace|aerospace"
    "micro/bindings.json|micro"
    "git/ignore|git"
)

print_step()    { echo -e "${BLUE}[INFO]${NC} $1"; }
print_success() { echo -e "${GREEN}[OK]${NC} $1"; }
print_warning() { echo -e "${YELLOW}[WARN]${NC} $1"; }
print_error()   { echo -e "${RED}[ERR]${NC} $1"; }

# Run a command, or only print it with --dry-run.
run() {
    if [[ $DRY_RUN -eq 1 ]]; then
        echo "  [dry-run] $*"
        return 0
    fi
    "$@"
}

usage() {
    sed -n '3,21p' "$0" | sed -E 's/^# ?//'
    exit 0
}

short_name() { echo "${1##*/}"; }

# All names --skip accepts.
known_names() {
    local p
    printf "%s\n" formulae casks fonts sketchybar
    for p in "${BREW_FORMULAE[@]}" "${BREW_FONTS[@]}"; do echo "$p"; done
    for p in "${BREW_CASKS[@]}"; do echo "$p"; short_name "$p"; done
}

list_names() {
    echo "Formulae: ${BREW_FORMULAE[*]}"
    echo "Casks:    $(for p in "${BREW_CASKS[@]}"; do printf '%s ' "$(short_name "$p")"; done)"
    echo "Fonts:    ${BREW_FONTS[*]}"
    echo "Other:    sketchybar (runs install-sketchybar.sh)"
    echo "Groups:   formulae casks fonts"
    exit 0
}

in_list() {   # in_list <needle> <items...>
    local needle="$1" item
    shift
    for item in "$@"; do [[ "$item" == "$needle" ]] && return 0; done
    return 1
}

# is_skipped <package> [group]   (SKIP holds short names, see add_skips)
is_skipped() {
    local pkg="$1" group="$2"
    [[ ${#SKIP[@]} -eq 0 ]] && return 1
    in_list "$(short_name "$pkg")" "${SKIP[@]}" && return 0
    [[ -n "$group" ]] && in_list "$group" "${SKIP[@]}" && return 0
    return 1
}

add_skips() {
    local list="$1" name
    if [[ -z "$list" ]]; then
        print_error "--skip needs a list, e.g. --skip ngrok,raycast"
        exit 1
    fi
    IFS=',' read -r -a names <<< "$list"
    for name in "${names[@]}"; do
        name="$(echo "$name" | tr -d '[:space:]')"
        [[ -z "$name" ]] && continue
        if ! known_names | grep -qx -- "$name"; then
            print_error "Unknown name for --skip: $name"
            echo "Run ./install.sh --list to see the names you can skip."
            exit 1
        fi
        SKIP+=("$(short_name "$name")")
    done
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -y|--yes)        ASSUME_YES=1 ;;
            -n|--dry-run)    DRY_RUN=1 ;;
            --skip)          add_skips "$2"; shift ;;
            --skip=*)        add_skips "${1#--skip=}" ;;
            --skip-casks)    SKIP+=(casks) ;;      # older flag, kept working
            --no-sketchybar) SKIP+=(sketchybar) ;; # older flag, kept working
            --list)          list_names ;;
            -h|--help)       usage ;;
            *)               print_error "Unknown argument: $1 (see --help)"; exit 1 ;;
        esac
        shift
    done
}

check_macos() {
    if [[ "$OSTYPE" != "darwin"* ]]; then
        print_error "This installer is macOS-only (detected: $OSTYPE)"
        exit 1
    fi
    print_success "macOS $(sw_vers -productVersion)"
}

check_homebrew() {
    if ! command -v brew &>/dev/null; then
        print_error "Homebrew is required. Install it first:"
        print_error '  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
        exit 1
    fi
    print_success "Homebrew $(brew --version | head -n1 | awk '{print $2}')"
}

# Refresh Homebrew and note which packages have a newer version.
OUTDATED=""
refresh_homebrew() {
    print_step "Updating Homebrew to find the latest versions..."
    if [[ $DRY_RUN -eq 0 ]]; then
        brew update --quiet >/dev/null 2>&1 || print_warning "brew update failed; using the current package index"
    fi
    OUTDATED="$(brew outdated --quiet 2>/dev/null || true)"
}

is_outdated() {
    local pkg="$1"
    printf '%s\n' "$OUTDATED" | grep -qx -- "$pkg" && return 0
    printf '%s\n' "$OUTDATED" | grep -qx -- "$(short_name "$pkg")"
}

install_formula() {
    local pkg="$1"
    if brew list --formula "$pkg" &>/dev/null; then
        if is_outdated "$pkg"; then
            print_step "Upgrading $pkg..."
            run brew upgrade --formula "$pkg" && print_success "$pkg upgraded" \
                || print_warning "Failed to upgrade $pkg"
        else
            print_success "$pkg is up to date"
        fi
    else
        print_step "Installing $pkg..."
        run brew install "$pkg" && print_success "$pkg installed" \
            || print_warning "Failed to install $pkg"
    fi
}

install_cask() {
    local pkg="$1"
    local short; short="$(short_name "$pkg")"

    if brew list --cask "$short" &>/dev/null; then
        if is_outdated "$pkg"; then
            print_step "Upgrading $short..."
            if run brew upgrade --cask "$pkg"; then
                print_success "$short upgraded"
                if [[ "$short" == aerospace ]]; then AEROSPACE_UPGRADED=1; fi
            else
                print_warning "Failed to upgrade $short"
            fi
        else
            print_success "$short is up to date"
        fi
        return
    fi

    print_step "Installing $pkg..."
    if [[ $DRY_RUN -eq 1 ]]; then
        run brew install --cask "$pkg"
        return
    fi
    local log; log="$(mktemp)"
    if brew install --cask "$pkg" 2>&1 | tee "$log" && brew list --cask "$short" &>/dev/null; then
        print_success "$pkg installed"
        rm -f "$log"
        return
    fi

    # Workaround for Homebrew API bug: "undefined method 'to_sym' for nil"
    if grep -q "to_sym" "$log" 2>/dev/null; then
        print_warning "Hit Homebrew API bug, retrying with HOMEBREW_NO_INSTALL_FROM_API=1..."
        if HOMEBREW_NO_INSTALL_FROM_API=1 brew install --cask "$pkg"; then
            print_success "$pkg installed (via no-API fallback)"
            rm -f "$log"
            return
        fi
    fi

    print_warning "Failed to install $pkg"
    rm -f "$log"
}

install_brew_packages() {
    local pkg
    print_step "CLI formulae..."
    for pkg in "${BREW_FORMULAE[@]}"; do
        if is_skipped "$pkg" formulae; then print_step "Skipping $pkg"; continue; fi
        install_formula "$pkg"
    done

    print_step "Fonts..."
    for pkg in "${BREW_FONTS[@]}"; do
        if is_skipped "$pkg" fonts; then print_step "Skipping $pkg"; continue; fi
        install_cask "$pkg"
    done

    print_step "GUI casks..."
    for pkg in "${BREW_CASKS[@]}"; do
        if is_skipped "$pkg" casks; then print_step "Skipping $(short_name "$pkg")"; continue; fi
        install_cask "$pkg"
    done
}

# Is this tool installed (and not skipped)? Decides whether its config is copied.
tool_in_use() {
    local tool="$1"
    case "$tool" in
        aerospace)
            is_skipped aerospace casks && return 1
            [[ $DRY_RUN -eq 1 ]] && return 0   # a real run would install it
            [[ -d /Applications/AeroSpace.app ]] || command -v aerospace &>/dev/null ;;
        git)
            command -v git &>/dev/null ;;
        *)
            is_skipped "$tool" formulae && return 1
            [[ $DRY_RUN -eq 1 ]] && return 0
            command -v "$tool" &>/dev/null ;;
    esac
}

# aerospace.toml ends with a block that sketchybar/plugins/rebalance.sh
# generates for the connected monitors. Keep this machine's block instead of
# the one in the repo. Prints the path of the file to copy.
BEGIN_MARK='# BEGIN generated monitor assignments'
END_MARK='# END generated monitor assignments'
keep_generated_block() {
    local src="$1" dst="$2" tmp
    if [[ -f "$dst" ]] && grep -qxF "$BEGIN_MARK" "$dst" && grep -qxF "$BEGIN_MARK" "$src"; then
        tmp="$(mktemp)"
        awk -v b="$BEGIN_MARK" -v e="$END_MARK" '$0 == b { on = 1 } on { print } $0 == e { on = 0 }' \
            "$dst" > "$tmp.block"
        awk -v b="$BEGIN_MARK" -v e="$END_MARK" -v f="$tmp.block" '
            $0 == b { while ((getline l < f) > 0) print l; skip = 1; next }
            $0 == e { skip = 0; next }
            !skip   { print }' "$src" > "$tmp"
        rm -f "$tmp.block"
        echo "$tmp"
    else
        echo "$src"
    fi
}

# Copy one file, backing up a different existing file first.
copy_file() {
    local src="$1" dst="$2" label="$3" stamp="$4"
    [[ "$label" == aerospace/aerospace.toml ]] && src="$(keep_generated_block "$src" "$dst")"
    if [[ -f "$dst" ]] && cmp -s "$src" "$dst"; then
        print_success "$label is already up to date"
        return
    fi
    run mkdir -p "$(dirname "$dst")"
    if [[ -e "$dst" ]]; then
        run cp "$dst" "${dst}.backup.${stamp}"
        print_warning "Backed up existing $label → $(basename "$dst").backup.${stamp}"
    fi
    run cp "$src" "$dst" && print_success "Copied $label"
}

sync_configs() {
    if [[ "$SCRIPT_DIR" == "$TARGET_CONFIG" ]]; then
        print_step "Repo is already at $TARGET_CONFIG — no copy needed"
        return
    fi

    print_step "Copying configs for installed tools to $TARGET_CONFIG"
    local stamp entry rel tool src f
    stamp="$(date +%Y%m%d_%H%M%S)"

    for entry in "${CONFIGS[@]}"; do
        rel="${entry%%|*}"
        tool="${entry##*|}"
        src="$SCRIPT_DIR/$rel"
        [[ -e "$src" ]] || continue
        if ! tool_in_use "$tool"; then
            print_step "Not copying $rel ($tool is skipped or not installed)"
            continue
        fi
        if [[ -d "$src" ]]; then
            while IFS= read -r f; do
                copy_file "$src/$f" "$TARGET_CONFIG/$rel/$f" "$rel/$f" "$stamp"
            done < <(cd "$src" && find . -type f ! -name .DS_Store | sed 's|^\./||' | sort)
        else
            copy_file "$src" "$TARGET_CONFIG/$rel" "$rel" "$stamp"
        fi
    done
}

start_aerospace() {
    is_skipped aerospace casks && return
    [[ -d /Applications/AeroSpace.app ]] || [[ $DRY_RUN -eq 1 ]] || return

    if pgrep -xq AeroSpace && [[ $AEROSPACE_UPGRADED -eq 1 ]]; then
        print_step "Restarting AeroSpace to run the new version..."
        run osascript -e 'quit app "AeroSpace"' >/dev/null 2>&1 || run pkill -x AeroSpace || true
        [[ $DRY_RUN -eq 1 ]] || sleep 2
    fi

    if pgrep -xq AeroSpace; then
        print_step "AeroSpace already running, reloading config..."
    else
        print_step "Launching AeroSpace..."
        run open -a AeroSpace 2>/dev/null || {
            print_warning "Could not auto-launch AeroSpace"
            return
        }
    fi
    [[ $DRY_RUN -eq 1 ]] && return

    local tries=0
    until pgrep -xq AeroSpace || [[ $tries -ge 10 ]]; do
        sleep 1
        tries=$((tries + 1))
    done

    if ! pgrep -xq AeroSpace; then
        print_warning "AeroSpace did not start within 10s — check Accessibility permissions"
        return
    fi

    if command -v aerospace &>/dev/null; then
        aerospace reload-config 2>/dev/null \
            && print_success "AeroSpace $(aerospace --version 2>/dev/null | awk '/server/ {print $NF; exit}') running, config reloaded" \
            || print_warning "AeroSpace running but reload-config failed (config may have errors)"
    else
        print_success "AeroSpace running"
    fi
}

run_sketchybar_installer() {
    if is_skipped sketchybar; then
        print_step "Skipping SketchyBar"
        return
    fi
    local sb="$SCRIPT_DIR/install-sketchybar.sh"
    if [[ ! -x "$sb" ]]; then
        print_warning "install-sketchybar.sh not found or not executable; skipping"
        return
    fi
    if is_skipped aerospace casks; then
        print_warning "SketchyBar's workspace items need AeroSpace, which you skipped"
    fi

    local args=()
    [[ $ASSUME_YES -eq 1 ]] && args+=(--yes)
    [[ $DRY_RUN -eq 1 ]] && args+=(--dry-run)

    print_step "Running SketchyBar installer..."
    # Fonts skipped here are skipped there too.
    DOTFILES_SKIP="${SKIP[*]}" "$sb" ${args[@]+"${args[@]}"} \
        || print_warning "SketchyBar installer reported errors"
}

verify_runtime() {
    [[ $DRY_RUN -eq 1 ]] && return 0
    echo
    print_step "Verifying tools..."
    local failed=0 pkg

    for pkg in "${BREW_FORMULAE[@]}"; do
        is_skipped "$pkg" formulae && continue
        if command -v "$pkg" &>/dev/null; then
            print_success "$pkg on PATH ($(command -v "$pkg"))"
        else
            print_error "$pkg not found on PATH"
            failed=$((failed + 1))
        fi
    done

    if ! is_skipped sketchybar; then
        if pgrep -xq sketchybar; then
            print_success "sketchybar running ($(sketchybar --version 2>/dev/null))"
        else
            print_error "sketchybar is NOT running"
            failed=$((failed + 1))
        fi
    fi

    if ! is_skipped aerospace casks; then
        if pgrep -xq AeroSpace; then
            print_success "AeroSpace running"
        else
            print_error "AeroSpace is NOT running"
            failed=$((failed + 1))
        fi
    fi

    if [[ $failed -gt 0 ]]; then
        print_warning "$failed verification check(s) failed — see messages above"
        return 1
    fi
    print_success "All verification checks passed"
}

# Packages of a list that are not skipped, for the summary.
kept() {
    local group="$1" p out=""
    shift
    for p in "$@"; do
        is_skipped "$p" "$group" || out="$out $(short_name "$p")"
    done
    out="${out# }"
    echo "${out:-(skipped)}"
}

confirm() {
    echo
    print_step "Plan (installs missing tools, upgrades outdated ones):"
    echo "  formulae: $(kept formulae "${BREW_FORMULAE[@]}")"
    echo "  fonts:    $(kept fonts "${BREW_FONTS[@]}")"
    echo "  casks:    $(kept casks "${BREW_CASKS[@]}")"
    is_skipped sketchybar || echo "  + SketchyBar (via install-sketchybar.sh)"
    [[ ${#SKIP[@]} -gt 0 ]] && echo "  skipping: ${SKIP[*]}"
    if [[ "$SCRIPT_DIR" != "$TARGET_CONFIG" ]]; then
        echo "  + copy configs to $TARGET_CONFIG for the tools that are installed"
    fi
    [[ $DRY_RUN -eq 1 ]] && echo "  (dry run: nothing will be changed)"
    echo
    [[ $ASSUME_YES -eq 1 || $DRY_RUN -eq 1 ]] && return 0
    read -p "Continue? (Y/n): " -n 1 -r reply
    echo
    if [[ $reply =~ ^[Nn]$ ]]; then
        print_step "Cancelled"
        exit 0
    fi
}

post_install_notes() {
    echo
    echo -e "${GREEN}Done.${NC} One-time manual steps, if not done yet:"
    is_skipped gh formulae               || echo "  • gh auth login                        # GitHub CLI"
    is_skipped google-cloud-sdk casks    || echo "  • gcloud init                          # Google Cloud SDK"
    is_skipped ngrok casks               || echo "  • ngrok config add-authtoken <TOKEN>   # ngrok"
    is_skipped raycast casks             || echo "  • Open Raycast and grant Accessibility permissions"
    is_skipped aerospace casks           || echo "  • Open AeroSpace and grant Accessibility permissions"
}

main() {
    parse_args "$@"

    echo -e "${BLUE}===============================================${NC}"
    echo -e "${BLUE}  dotfiles installer${NC}"
    echo -e "${BLUE}===============================================${NC}"

    check_macos
    check_homebrew
    confirm

    refresh_homebrew
    install_brew_packages
    sync_configs
    run_sketchybar_installer
    start_aerospace
    verify_runtime || true

    post_install_notes
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
