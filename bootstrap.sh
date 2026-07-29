#!/usr/bin/env bash
set -Eeuo pipefail

readonly TERM_ARCHIVE_URL="https://github.com/malinatrash/term/archive/refs/heads/main.tar.gz"
readonly BOOTSTRAP_TMP_DIR="$(mktemp -d)"

if [[ -t 1 ]]; then
  readonly BOOTSTRAP_RESET=$'\033[0m'
  readonly BOOTSTRAP_BOLD=$'\033[1m'
  readonly BOOTSTRAP_CYAN=$'\033[36m'
  readonly BOOTSTRAP_GREEN=$'\033[32m'
else
  readonly BOOTSTRAP_RESET="" BOOTSTRAP_BOLD=""
  readonly BOOTSTRAP_CYAN="" BOOTSTRAP_GREEN=""
fi

cleanup_bootstrap() {
  rm -rf "$BOOTSTRAP_TMP_DIR"
}
trap cleanup_bootstrap EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

printf '\n%s%s↓%s Downloading TERM setup…\n' \
  "$BOOTSTRAP_BOLD" "$BOOTSTRAP_CYAN" "$BOOTSTRAP_RESET"

curl -fsSL "$TERM_ARCHIVE_URL" -o "$BOOTSTRAP_TMP_DIR/term.tar.gz"
tar -xzf "$BOOTSTRAP_TMP_DIR/term.tar.gz" \
  -C "$BOOTSTRAP_TMP_DIR" \
  --strip-components=1

printf '%s✓%s Download complete\n' "$BOOTSTRAP_GREEN" "$BOOTSTRAP_RESET"
bash "$BOOTSTRAP_TMP_DIR/install.sh" "$@"
