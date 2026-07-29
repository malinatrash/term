#!/usr/bin/env bash
set -Eeuo pipefail

readonly PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly TERM_PROFILE_GUID="1EC68FFD-8D22-4B41-950A-8228968C9375"
readonly OH_MY_ZSH_COMMIT="677a4592b18c08ddea737f8aca70bac0e9fc9313"
readonly DYNAMIC_PROFILE_DIR="$HOME/Library/Application Support/iTerm2/DynamicProfiles"
readonly DYNAMIC_PROFILE_FILE="$DYNAMIC_PROFILE_DIR/term.json"
readonly BACKUP_DIR="$HOME/.term-backups/$(date +%Y%m%d-%H%M%S)"
readonly UI_TMP_DIR="$(mktemp -d)"
readonly TOTAL_STEPS=7

if [[ -t 1 ]]; then
  readonly RESET=$'\033[0m'
  readonly BOLD=$'\033[1m'
  readonly DIM=$'\033[2m'
  readonly RED=$'\033[31m'
  readonly GREEN=$'\033[32m'
  readonly YELLOW=$'\033[33m'
  readonly BLUE=$'\033[34m'
  readonly MAGENTA=$'\033[35m'
  readonly CYAN=$'\033[36m'
else
  readonly RESET="" BOLD="" DIM="" RED="" GREEN="" YELLOW=""
  readonly BLUE="" MAGENTA="" CYAN=""
fi

cleanup() {
  printf '\033[?25h' 2>/dev/null || true
  rm -rf "$UI_TMP_DIR"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

die() {
  printf '\n%s%s✗%s %s\n' "$BOLD" "$RED" "$RESET" "$*" >&2
  exit 1
}

info() {
  printf '  %s•%s %s\n' "$CYAN" "$RESET" "$*"
}

success() {
  printf '  %s✓%s %s\n' "$GREEN" "$RESET" "$*"
}

step_header() {
  printf '\n%s%s[%s/%s]%s %s%s%s\n' \
    "$BOLD" "$BLUE" "$1" "$TOTAL_STEPS" "$RESET" "$BOLD" "$2" "$RESET"
}

run_step() {
  local step_number="$1"
  local title="$2"
  shift 2

  local log_file="$UI_TMP_DIR/step-$step_number.log"
  local frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  local frame_index=0
  local command_pid exit_code

  step_header "$step_number" "$title"
  "$@" >"$log_file" 2>&1 &
  command_pid=$!

  if [[ -t 1 ]]; then
    printf '\033[?25l'
    while kill -0 "$command_pid" 2>/dev/null; do
      printf '\r  %s%s%s %s%s%s' \
        "$MAGENTA" "${frames[$frame_index]}" "$RESET" "$DIM" "Working…" "$RESET"
      frame_index=$(( (frame_index + 1) % ${#frames[@]} ))
      sleep 0.09
    done
  fi

  if wait "$command_pid"; then
    exit_code=0
  else
    exit_code=$?
  fi

  if [[ -t 1 ]]; then
    printf '\r\033[2K\033[?25h'
  fi

  if (( exit_code != 0 )); then
    printf '  %s✗ Failed%s\n\n' "$RED" "$RESET" >&2
    tail -80 "$log_file" >&2
    die "$title failed"
  fi

  success "$title complete"
}

backup_file() {
  local source_path="$1"
  local backup_name="$2"

  if [[ -e "$source_path" ]]; then
    mkdir -p "$BACKUP_DIR"
    cp -a "$source_path" "$BACKUP_DIR/$backup_name"
  fi
}

install_dependencies() {
  brew bundle --file "$PROJECT_DIR/Brewfile"

  # Zsh ignores completion directories writable by group/others.
  chmod go-w "$BREW_PREFIX/share" 2>/dev/null || true
  chmod -R go-w "$BREW_PREFIX/share/zsh" 2>/dev/null || true
}

install_oh_my_zsh() {
  if [[ ! -d "$HOME/.oh-my-zsh/.git" ]]; then
    if [[ -e "$HOME/.oh-my-zsh" ]]; then
      mkdir -p "$BACKUP_DIR"
      mv "$HOME/.oh-my-zsh" "$BACKUP_DIR/oh-my-zsh"
    fi
    git clone --quiet https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"
  fi

  git -C "$HOME/.oh-my-zsh" fetch --quiet origin master
  git -C "$HOME/.oh-my-zsh" checkout --quiet "$OH_MY_ZSH_COMMIT"
}

install_config_files() {
  backup_file "$HOME/.zshrc" "zshrc"
  backup_file "$HOME/.config/starship.toml" "starship.toml"
  backup_file "$HOME/.config/term/background.webp" "background.webp"

  install -d "$HOME/.config/term" "$HOME/.config"
  install -m 0644 "$PROJECT_DIR/config/zshrc" "$HOME/.zshrc"
  install -m 0644 "$PROJECT_DIR/config/starship.toml" "$HOME/.config/starship.toml"
  install -m 0644 "$PROJECT_DIR/assets/background.webp" \
    "$HOME/.config/term/background.webp"
}

install_iterm_profile() {
  local profile_tmp="$UI_TMP_DIR/term-profile.json"

  backup_file "$DYNAMIC_PROFILE_FILE" "term-profile.json"
  install -d "$DYNAMIC_PROFILE_DIR"
  sed "s|__HOME__|$HOME|g" \
    "$PROJECT_DIR/iterm2/term-profile.json.template" >"$profile_tmp"
  install -m 0644 "$profile_tmp" "$DYNAMIC_PROFILE_FILE"

  defaults write com.googlecode.iterm2 "Default Bookmark Guid" \
    -string "$TERM_PROFILE_GUID"
  defaults write com.googlecode.iterm2 ApplePressAndHoldEnabled -bool false
  defaults write com.googlecode.iterm2 DimInactiveSplitPanes -bool true
}

configure_git() {
  git config --global core.pager delta
  git config --global interactive.diffFilter "delta --color-only"
  git config --global delta.navigate true
  git config --global delta.line-numbers true
  git config --global delta.syntax-theme "Monokai Extended"
  git config --global merge.conflictStyle zdiff3
}

check_installation() {
  local missing=0
  local command_name

  if ! zsh -n "$HOME/.zshrc"; then
    printf 'invalid zsh config: %s\n' "$HOME/.zshrc" >&2
    missing=1
  fi

  for command_name in brew eza starship fzf zoxide bat fd delta; do
    if ! command -v "$command_name" >/dev/null 2>&1; then
      printf 'missing command: %s\n' "$command_name" >&2
      missing=1
    fi
  done

  if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
    printf 'missing directory: %s\n' "$HOME/.oh-my-zsh" >&2
    missing=1
  fi
  if [[ ! -f "$DYNAMIC_PROFILE_FILE" ]]; then
    printf 'missing profile: %s\n' "$DYNAMIC_PROFILE_FILE" >&2
    missing=1
  fi
  if [[ ! -f "$HOME/.config/starship.toml" ]]; then
    printf 'missing config: %s\n' "$HOME/.config/starship.toml" >&2
    missing=1
  fi
  if [[ ! -f "$HOME/.config/term/background.webp" ]]; then
    printf 'missing asset: %s\n' "$HOME/.config/term/background.webp" >&2
    missing=1
  fi

  return "$missing"
}

print_banner() {
  printf '\n%s%s' "$BOLD" "$MAGENTA"
  printf '  ╭──────────────────────────────────────╮\n'
  printf '  │             TERM SETUP               │\n'
  printf '  │     a fast, focused macOS shell       │\n'
  printf '  ╰──────────────────────────────────────╯'
  printf '%s\n' "$RESET"
  printf '  %sThis installer will configure:%s\n' "$BOLD" "$RESET"
  printf '  %s•%s iTerm2 + JetBrains Mono Nerd Font\n' "$CYAN" "$RESET"
  printf '  %s•%s Starship + Oh My Zsh\n' "$CYAN" "$RESET"
  printf '  %s•%s Minimal fuzzy Tab completion\n' "$CYAN" "$RESET"
  printf '  %s•%s eza, bat, fd, zoxide, fzf and Git Delta\n' "$CYAN" "$RESET"
  printf '  %s•%s Colors, background, scrollback and key bindings\n' "$CYAN" "$RESET"
}

[[ "$(uname -s)" == "Darwin" ]] || die "this setup supports macOS only"

if [[ "${1:-}" == "--check" ]]; then
  print_banner
  printf '\n%s%sCHECK%s Verifying the current installation\n' \
    "$BOLD" "$BLUE" "$RESET"
  if check_installation; then
    success "Installation is healthy"
    exit 0
  fi
  die "installation check failed"
fi

print_banner

step_header 1 "Homebrew"
if command -v brew >/dev/null 2>&1; then
  success "Homebrew already installed ($(brew --version | head -1))"
else
  info "Homebrew is required to install and update all dependencies."
  info "macOS may ask for your password and Command Line Tools approval."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" \
    </dev/tty

  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  else
    die "Homebrew was installed but brew is not on PATH"
  fi
  success "Homebrew installed"
fi

readonly BREW_PREFIX="$(brew --prefix)"

info "Dependencies: iTerm2, Nerd Font, Starship, fzf-tab, eza, bat, fd,"
info "              zoxide, fzf, Delta and Zsh plugins."
run_step 2 "Terminal dependencies" install_dependencies
run_step 3 "Oh My Zsh" install_oh_my_zsh
run_step 4 "Shell, prompt and background" install_config_files
run_step 5 "iTerm2 profile" install_iterm_profile
run_step 6 "Git Delta integration" configure_git
run_step 7 "Installation verification" check_installation

printf '\n%s%s✓ TERM IS READY%s\n' "$BOLD" "$GREEN" "$RESET"
if [[ -d "$BACKUP_DIR" ]]; then
  printf '  %sBackups:%s %s\n' "$DIM" "$RESET" "$BACKUP_DIR"
fi
printf '  Restart iTerm2, then open a new tab or run %sexec zsh%s.\n\n' \
  "$CYAN" "$RESET"

printf '  %sTab%s        completion panel\n' "$BOLD" "$RESET"
printf '  %sCtrl+R%s     fuzzy history\n' "$BOLD" "$RESET"
printf '  %sCtrl+T%s     fuzzy file search\n' "$BOLD" "$RESET"
printf '  %sz <name>%s   smart directory jump\n\n' "$BOLD" "$RESET"
