#!/bin/sh
set -eu

SETUP_REPO="${TERM_SETUP_REPO:-malinatrash/term}"
IRIS_REPO="versenilvis/IRIS"
RAW_BASE="${TERM_SETUP_RAW_BASE:-https://raw.githubusercontent.com/${SETUP_REPO}/main}"
IRIS_BIN_DIR="${IRIS_BIN_DIR:-${HOME}/.local/bin}"
GHOSTTY_DIR="${HOME}/.config/ghostty"
BACKUP_ROOT="${HOME}/.term-backups"
NO_OPEN=0
CHECK_ONLY=0
TMP_DIR=""
BACKUP_DIR=""

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    RESET=$(printf '\033[0m')
    BOLD=$(printf '\033[1m')
    DIM=$(printf '\033[2m')
    RED=$(printf '\033[31m')
    GREEN=$(printf '\033[32m')
    YELLOW=$(printf '\033[33m')
    BLUE=$(printf '\033[34m')
    MAGENTA=$(printf '\033[35m')
    CYAN=$(printf '\033[36m')
else
    RESET=""
    BOLD=""
    DIM=""
    RED=""
    GREEN=""
    YELLOW=""
    BLUE=""
    MAGENTA=""
    CYAN=""
fi

usage() {
    cat <<'EOF'
Usage: install.sh [--check] [--no-open]

  --check    verify the installed setup without changing anything
  --no-open  do not launch Ghostty after installation
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --check) CHECK_ONLY=1 ;;
        --no-open) NO_OPEN=1 ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

cleanup() {
    if [ -n "${TMP_DIR}" ] && [ -d "${TMP_DIR}" ]; then
        rm -rf "${TMP_DIR}"
    fi
}
trap cleanup EXIT HUP INT TERM

banner() {
    printf '\n%s%s' "${MAGENTA}${BOLD}" '  ╭────────────────────────────────────────╮'
    printf '\n  │        IRIS × GHOSTTY SETUP           │'
    printf '\n  ╰────────────────────────────────────────╯%s\n' "${RESET}"
    printf '%sA fast terminal, a fluid cursor, and smart completion.%s\n\n' "${DIM}" "${RESET}"
}

section() {
    printf '\n%s%s▸ %s%s\n' "${BLUE}" "${BOLD}" "$1" "${RESET}"
}

ok() {
    printf '%s✓%s %s\n' "${GREEN}" "${RESET}" "$1"
}

warn() {
    printf '%s!%s %s\n' "${YELLOW}" "${RESET}" "$1"
}

die() {
    printf '\n%s✗ %s%s\n' "${RED}${BOLD}" "$1" "${RESET}" >&2
    exit 1
}

run_step() {
    label=$1
    shift
    log_file="${TMP_DIR}/step.log"
    : >"${log_file}"

    "$@" >"${log_file}" 2>&1 &
    command_pid=$!

    if [ -t 1 ]; then
        frame=0
        while kill -0 "${command_pid}" 2>/dev/null; do
            case "${frame}" in
                0) glyph='⠋' ;;
                1) glyph='⠙' ;;
                2) glyph='⠹' ;;
                3) glyph='⠸' ;;
                4) glyph='⠼' ;;
                5) glyph='⠴' ;;
                6) glyph='⠦' ;;
                7) glyph='⠧' ;;
                8) glyph='⠇' ;;
                *) glyph='⠏'; frame=-1 ;;
            esac
            printf '\r%s%s%s %s' "${CYAN}" "${glyph}" "${RESET}" "${label}"
            frame=$((frame + 1))
            sleep 0.08
        done
    else
        printf '→ %s\n' "${label}"
    fi

    if wait "${command_pid}"; then
        if [ -t 1 ]; then
            printf '\r\033[2K'
        fi
        ok "${label}"
    else
        if [ -t 1 ]; then
            printf '\r\033[2K'
        fi
        printf '%s✗%s %s\n' "${RED}" "${RESET}" "${label}" >&2
        printf '%s\n' '--- installer output ---' >&2
        sed -n '1,220p' "${log_file}" >&2
        die "Installation stopped."
    fi
}

require_macos() {
    [ "$(uname -s)" = "Darwin" ] || die "This full setup currently supports macOS only."

    major=$(sw_vers -productVersion | cut -d. -f1)
    [ "${major}" -ge 13 ] || die "Ghostty requires macOS 13 or newer."
}

setup_homebrew_env() {
    if command -v brew >/dev/null 2>&1; then
        return
    fi
    if [ -x /opt/homebrew/bin/brew ]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [ -x /usr/local/bin/brew ]; then
        eval "$(/usr/local/bin/brew shellenv)"
    fi
}

ensure_homebrew() {
    setup_homebrew_env
    if command -v brew >/dev/null 2>&1; then
        return
    fi

    warn "Homebrew is required and will be installed from brew.sh."
    printf '%sThe official installer may request your macOS password.%s\n' "${DIM}" "${RESET}"
    NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    setup_homebrew_env
    command -v brew >/dev/null 2>&1 || die "Homebrew was installed but is not available in PATH."
}

asset_source() {
    relative_path=$1
    script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd || true)
    project_root=$(CDPATH= cd -- "${script_dir}/.." 2>/dev/null && pwd || true)

    if [ -n "${project_root}" ] && [ -f "${project_root}/${relative_path}" ]; then
        printf '%s\n' "${project_root}/${relative_path}"
    else
        printf '%s\n' "${RAW_BASE}/${relative_path}"
    fi
}

fetch_asset() {
    relative_path=$1
    destination=$2
    source=$(asset_source "${relative_path}")

    case "${source}" in
        http://*|https://*) curl -fsSL "${source}" -o "${destination}" ;;
        *) cp "${source}" "${destination}" ;;
    esac
}

ensure_backup_dir() {
    if [ -z "${BACKUP_DIR}" ]; then
        timestamp=$(date '+%Y%m%d-%H%M%S')
        BACKUP_DIR="${BACKUP_ROOT}/${timestamp}"
    fi
    mkdir -p "${BACKUP_DIR}"
}

backup_file() {
    target=$1
    backup_relative=$2
    if [ -f "${target}" ]; then
        ensure_backup_dir
        mkdir -p "$(dirname "${BACKUP_DIR}/${backup_relative}")"
        cp "${target}" "${BACKUP_DIR}/${backup_relative}"
    fi
}

install_dependencies() {
    brewfile_download="${TMP_DIR}/Brewfile"
    fetch_asset "Brewfile" "${brewfile_download}"
    brew bundle --file "${brewfile_download}"

    brew_prefix=$(brew --prefix)
    chmod go-w "${brew_prefix}/share" 2>/dev/null || true
    chmod -R go-w "${brew_prefix}/share/zsh" 2>/dev/null || true
}

install_oh_my_zsh() {
    oh_my_zsh_dir="${HOME}/.oh-my-zsh"
    oh_my_zsh_commit="677a4592b18c08ddea737f8aca70bac0e9fc9313"

    if [ -d "${oh_my_zsh_dir}/.git" ]; then
        return
    fi

    if [ -e "${oh_my_zsh_dir}" ]; then
        ensure_backup_dir
        mv "${oh_my_zsh_dir}" "${BACKUP_DIR}/oh-my-zsh"
    fi

    git clone --quiet https://github.com/ohmyzsh/ohmyzsh.git "${oh_my_zsh_dir}"
    git -C "${oh_my_zsh_dir}" checkout --quiet "${oh_my_zsh_commit}"
}

install_ghostty_config() {
    config_download="${TMP_DIR}/ghostty-config"
    shader_download="${TMP_DIR}/cursor_smear.glsl"

    fetch_asset "config/ghostty/config" "${config_download}"
    fetch_asset "config/ghostty/shaders/cursor_smear.glsl" "${shader_download}"

    backup_file "${GHOSTTY_DIR}/config" "ghostty/config"
    backup_file "${GHOSTTY_DIR}/shaders/cursor_smear.glsl" "ghostty/shaders/cursor_smear.glsl"

    mkdir -p "${GHOSTTY_DIR}/shaders"
    install -m 0644 "${config_download}" "${GHOSTTY_DIR}/config"
    install -m 0644 "${shader_download}" "${GHOSTTY_DIR}/shaders/cursor_smear.glsl"
}

install_shell_config() {
    zshrc_download="${TMP_DIR}/zshrc"
    starship_download="${TMP_DIR}/starship.toml"
    iris_config_download="${TMP_DIR}/iris-config.toml"
    zshrc_target="${ZDOTDIR:-${HOME}}/.zshrc"
    starship_target="${HOME}/.config/starship.toml"
    iris_config_target="${HOME}/Library/Application Support/iris/config.toml"

    fetch_asset "config/zshrc" "${zshrc_download}"
    fetch_asset "config/starship.toml" "${starship_download}"
    fetch_asset "config/iris/config.toml" "${iris_config_download}"

    backup_file "${zshrc_target}" "zshrc"
    backup_file "${starship_target}" "starship.toml"
    backup_file "${iris_config_target}" "iris/config.toml"

    mkdir -p \
        "$(dirname "${zshrc_target}")" \
        "$(dirname "${starship_target}")" \
        "$(dirname "${iris_config_target}")"
    install -m 0644 "${zshrc_download}" "${zshrc_target}"
    install -m 0644 "${starship_download}" "${starship_target}"
    install -m 0644 "${iris_config_download}" "${iris_config_target}"
}

iris_asset_name() {
    case "$(uname -m)" in
        arm64|aarch64) printf 'iris_darwin_arm64.tar.gz\n' ;;
        x86_64|amd64) printf 'iris_darwin_amd64.tar.gz\n' ;;
        *) die "Unsupported CPU architecture: $(uname -m)" ;;
    esac
}

install_iris() {
    asset=$(iris_asset_name)
    archive="${TMP_DIR}/${asset}"
    checksums="${TMP_DIR}/iris-checksums.txt"
    extract_dir="${TMP_DIR}/iris"
    url="https://github.com/${IRIS_REPO}/releases/latest/download/${asset}"
    checksums_url="https://github.com/${IRIS_REPO}/releases/latest/download/checksums.txt"

    mkdir -p "${extract_dir}" "${IRIS_BIN_DIR}"
    curl -fsSL "${url}" -o "${archive}"
    curl -fsSL "${checksums_url}" -o "${checksums}"

    expected_checksum=$(awk -v asset="${asset}" '$2 == asset { print $1 }' "${checksums}")
    [ -n "${expected_checksum}" ] || die "The official Iris checksum for ${asset} is missing."
    actual_checksum=$(shasum -a 256 "${archive}" | awk '{ print $1 }')
    [ "${actual_checksum}" = "${expected_checksum}" ] || die "The official Iris archive checksum did not match."

    tar -xzf "${archive}" -C "${extract_dir}"
    iris_source=$(find "${extract_dir}" -name iris -type f | head -1)
    [ -n "${iris_source}" ] || die "The Iris release did not contain an iris binary."

    install -m 0755 "${iris_source}" "${IRIS_BIN_DIR}/iris"
    "${IRIS_BIN_DIR}/iris" version >/dev/null
}

configure_git() {
    git config --global core.pager delta
    git config --global interactive.diffFilter "delta --color-only"
    git config --global delta.navigate true
    git config --global delta.line-numbers true
    git config --global delta.syntax-theme "Monokai Extended"
    git config --global merge.conflictStyle zdiff3
}

ghostty_binary() {
    if [ -x /Applications/Ghostty.app/Contents/MacOS/ghostty ]; then
        printf '/Applications/Ghostty.app/Contents/MacOS/ghostty\n'
    elif command -v ghostty >/dev/null 2>&1; then
        command -v ghostty
    else
        return 1
    fi
}

verify_setup() {
    failures=0

    if ghostty_bin=$(ghostty_binary); then
        ok "Ghostty is installed"
    else
        printf '%s✗%s Ghostty is not installed\n' "${RED}" "${RESET}"
        failures=$((failures + 1))
        ghostty_bin=""
    fi

    if [ -f "${GHOSTTY_DIR}/config" ] &&
       [ -f "${GHOSTTY_DIR}/shaders/cursor_smear.glsl" ] &&
       grep -Fq 'custom-shader = ~/.config/ghostty/shaders/cursor_smear.glsl' "${GHOSTTY_DIR}/config"; then
        ok "Ghostty profile and smooth cursor shader are installed"
    else
        printf '%s✗%s Ghostty profile or shader is missing\n' "${RED}" "${RESET}"
        failures=$((failures + 1))
    fi

    if [ -n "${ghostty_bin}" ]; then
        if "${ghostty_bin}" +validate-config >/dev/null 2>&1; then
            ok "Ghostty configuration is valid"
        else
            printf '%s✗%s Ghostty rejected the configuration\n' "${RED}" "${RESET}"
            failures=$((failures + 1))
        fi
    fi

    if [ -x "${IRIS_BIN_DIR}/iris" ] && "${IRIS_BIN_DIR}/iris" version >/dev/null 2>&1; then
        iris_version=$("${IRIS_BIN_DIR}/iris" version)
        ok "Iris is installed (${iris_version})"
    else
        printf '%s✗%s Iris is not installed\n' "${RED}" "${RESET}"
        failures=$((failures + 1))
    fi

    zshrc_target="${ZDOTDIR:-${HOME}}/.zshrc"
    starship_target="${HOME}/.config/starship.toml"
    iris_config_target="${HOME}/Library/Application Support/iris/config.toml"

    if [ -f "${zshrc_target}" ] &&
       zsh -n "${zshrc_target}" >/dev/null 2>&1 &&
       grep -q 'iris.*init zsh' "${zshrc_target}"; then
        ok "Portable zsh and Iris autostart are configured"
    else
        printf '%s✗%s zsh config or Iris autostart is invalid\n' "${RED}" "${RESET}"
        failures=$((failures + 1))
    fi

    if [ -f "${starship_target}" ] && [ -d "${HOME}/.oh-my-zsh" ]; then
        ok "Starship and Oh My Zsh are configured"
    else
        printf '%s✗%s Starship config or Oh My Zsh is missing\n' "${RED}" "${RESET}"
        failures=$((failures + 1))
    fi

    if [ -f "${iris_config_target}" ]; then
        ok "Iris preferences are installed"
    else
        printf '%s✗%s Iris preferences are missing\n' "${RED}" "${RESET}"
        failures=$((failures + 1))
    fi

    for command_name in brew eza starship fzf zoxide bat fd delta; do
        if ! command -v "${command_name}" >/dev/null 2>&1; then
            printf '%s✗%s Missing command: %s\n' "${RED}" "${RESET}" "${command_name}"
            failures=$((failures + 1))
        fi
    done

    [ "${failures}" -eq 0 ] || die "${failures} setup check(s) failed."
}

main() {
    banner
    require_macos
    TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/term-setup.XXXXXX")

    if [ "${CHECK_ONLY}" -eq 1 ]; then
        section "Verifying the current setup"
        setup_homebrew_env
        verify_setup
        printf '\n%s%sEverything is ready.%s\n' "${GREEN}" "${BOLD}" "${RESET}"
        return
    fi

    printf '%sThe installer will configure:%s\n' "${BOLD}" "${RESET}"
    printf '  %s•%s Ghostty terminal\n' "${MAGENTA}" "${RESET}"
    printf '  %s•%s JetBrainsMono Nerd Font\n' "${MAGENTA}" "${RESET}"
    printf '  %s•%s smooth GPU cursor shader\n' "${MAGENTA}" "${RESET}"
    printf '  %s•%s Iris completion and portable zsh config\n' "${MAGENTA}" "${RESET}"
    printf '  %s•%s Starship, fzf, zoxide, eza, bat, fd and Delta\n' "${MAGENTA}" "${RESET}"

    BACKUP_DIR="${BACKUP_ROOT}/$(date '+%Y%m%d-%H%M%S')"

    section "1/6 · Dependencies"
    ensure_homebrew
    run_step "Install Ghostty, Nerd Font and CLI tools" install_dependencies

    section "2/6 · Shell framework"
    run_step "Install Oh My Zsh" install_oh_my_zsh

    section "3/6 · Appearance"
    run_step "Install Ghostty profile and cursor shader" install_ghostty_config

    section "4/6 · Completion"
    run_step "Install Iris" install_iris

    section "5/6 · Shell and prompt"
    run_step "Install zsh and Starship configuration" install_shell_config
    run_step "Configure Git Delta" configure_git

    section "6/6 · Verification"
    verify_setup

    if [ -d "${BACKUP_DIR}" ]; then
        printf '%sBackup:%s %s\n' "${DIM}" "${RESET}" "${BACKUP_DIR}"
    fi

    printf '\n%s%s✓ Your terminal is ready.%s\n' "${GREEN}" "${BOLD}" "${RESET}"
    printf 'Use %sGhostty%s from Applications. iTerm2 is not installed or changed.\n' "${CYAN}" "${RESET}"

    if [ "${NO_OPEN}" -eq 0 ]; then
        open -na Ghostty.app
    fi
}

main
