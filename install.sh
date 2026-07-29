#!/usr/bin/env bash
set -Eeuo pipefail

readonly PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly TERM_PROFILE_GUID="1EC68FFD-8D22-4B41-950A-8228968C9375"
readonly OH_MY_ZSH_COMMIT="677a4592b18c08ddea737f8aca70bac0e9fc9313"
readonly DYNAMIC_PROFILE_DIR="$HOME/Library/Application Support/iTerm2/DynamicProfiles"
readonly DYNAMIC_PROFILE_FILE="$DYNAMIC_PROFILE_DIR/term.json"
readonly BACKUP_DIR="$HOME/.term-backups/$(date +%Y%m%d-%H%M%S)"

die() {
  printf 'term: %s\n' "$*" >&2
  exit 1
}

backup_file() {
  local source_path="$1"
  local backup_name="$2"

  if [[ -e "$source_path" ]]; then
    mkdir -p "$BACKUP_DIR"
    cp -a "$source_path" "$BACKUP_DIR/$backup_name"
  fi
}

check_installation() {
  local missing=0
  local command_name

  zsh -n "$HOME/.zshrc" || missing=1

  for command_name in brew eza starship fzf zoxide bat fd delta; do
    if ! command -v "$command_name" >/dev/null 2>&1; then
      printf 'missing command: %s\n' "$command_name" >&2
      missing=1
    fi
  done

  [[ -d "$HOME/.oh-my-zsh" ]] || {
    printf 'missing: %s\n' "$HOME/.oh-my-zsh" >&2
    missing=1
  }
  [[ -f "$DYNAMIC_PROFILE_FILE" ]] || {
    printf 'missing: %s\n' "$DYNAMIC_PROFILE_FILE" >&2
    missing=1
  }
  [[ -f "$HOME/.config/starship.toml" ]] || {
    printf 'missing: %s\n' "$HOME/.config/starship.toml" >&2
    missing=1
  }

  if (( missing )); then
    die "installation check failed"
  fi

  printf 'term: installation is healthy\n'
}

if [[ "${1:-}" == "--check" ]]; then
  check_installation
  exit 0
fi

[[ "$(uname -s)" == "Darwin" ]] || die "this setup supports macOS only"

if ! command -v brew >/dev/null 2>&1; then
  printf 'term: installing Homebrew\n'
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  else
    die "Homebrew was installed but brew is not on PATH"
  fi
fi

readonly BREW_PREFIX="$(brew --prefix)"

printf 'term: installing terminal dependencies\n'
brew bundle --file "$PROJECT_DIR/Brewfile"

# Zsh rejects completion directories writable by group/others.
chmod go-w "$BREW_PREFIX/share" 2>/dev/null || true
chmod -R go-w "$BREW_PREFIX/share/zsh" 2>/dev/null || true

if [[ ! -d "$HOME/.oh-my-zsh/.git" ]]; then
  if [[ -e "$HOME/.oh-my-zsh" ]]; then
    mkdir -p "$BACKUP_DIR"
    mv "$HOME/.oh-my-zsh" "$BACKUP_DIR/oh-my-zsh"
  fi
  git clone https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"
fi

printf 'term: selecting the tested Oh My Zsh revision\n'
git -C "$HOME/.oh-my-zsh" fetch --quiet origin master
git -C "$HOME/.oh-my-zsh" checkout --quiet "$OH_MY_ZSH_COMMIT"

backup_file "$HOME/.zshrc" "zshrc"
backup_file "$HOME/.config/starship.toml" "starship.toml"
backup_file "$HOME/.config/term/background.webp" "background.webp"
backup_file "$DYNAMIC_PROFILE_FILE" "term-profile.json"

install -d "$HOME/.config/term" "$HOME/.config" "$DYNAMIC_PROFILE_DIR"
install -m 0644 "$PROJECT_DIR/config/zshrc" "$HOME/.zshrc"
install -m 0644 "$PROJECT_DIR/config/starship.toml" "$HOME/.config/starship.toml"
install -m 0644 "$PROJECT_DIR/assets/background.webp" "$HOME/.config/term/background.webp"

profile_tmp="$(mktemp)"
trap 'rm -f "$profile_tmp"' EXIT
sed "s|__HOME__|$HOME|g" \
  "$PROJECT_DIR/iterm2/term-profile.json.template" > "$profile_tmp"
install -m 0644 "$profile_tmp" "$DYNAMIC_PROFILE_FILE"

defaults write com.googlecode.iterm2 "Default Bookmark Guid" \
  -string "$TERM_PROFILE_GUID"
defaults write com.googlecode.iterm2 ApplePressAndHoldEnabled -bool false
defaults write com.googlecode.iterm2 DimInactiveSplitPanes -bool true

git config --global core.pager delta
git config --global interactive.diffFilter "delta --color-only"
git config --global delta.navigate true
git config --global delta.line-numbers true
git config --global delta.syntax-theme "Monokai Extended"
git config --global merge.conflictStyle zdiff3

check_installation

printf '\nterm: done\n'
if [[ -d "$BACKUP_DIR" ]]; then
  printf 'Backups: %s\n' "$BACKUP_DIR"
fi
printf 'Restart iTerm2, then open a new tab or run: exec zsh\n'
