#!/bin/sh
# shellcheck disable=SC2016
set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
PROJECT_ROOT=$(CDPATH='' cd -- "${SCRIPT_DIR}/.." && pwd)
cd "${PROJECT_ROOT}"

PASS_COUNT=0

pass() {
    PASS_COUNT=$((PASS_COUNT + 1))
    printf 'ok %d - %s\n' "${PASS_COUNT}" "$1"
}

fail() {
    printf 'not ok - %s\n' "$1" >&2
    exit 1
}

for required_command in git python3 ruby sh zsh; do
    command -v "${required_command}" >/dev/null 2>&1 ||
        fail "required command is missing: ${required_command}"
done

python3 -c 'import tomllib' >/dev/null 2>&1 ||
    fail "Python 3.11 or newer is required"

sh -n scripts/install.sh
scripts/install.sh --help >/dev/null
zsh -n config/zshrc
ruby -c Brewfile >/dev/null
ruby -e \
    'require "yaml"; Dir[".github/**/*.{yml,yaml}"].each { |path| YAML.load_file(path) }' \
    >/dev/null
pass "shell and Brewfile syntax"

python3 <<'PY'
from __future__ import annotations

import re
import tomllib
from pathlib import Path

root = Path.cwd()

with (root / "config/starship.toml").open("rb") as source:
    tomllib.load(source)

link_pattern = re.compile(r"\[[^\]]+\]\(([^)]+)\)")
missing: list[str] = []
whitespace_errors: list[str] = []
for markdown in root.rglob("*.md"):
    if ".git" in markdown.parts:
        continue
    text = markdown.read_text(encoding="utf-8")
    for raw_target in link_pattern.findall(text):
        target = raw_target.split("#", 1)[0].strip()
        if not target or "://" in target or target.startswith(("mailto:", "#")):
            continue
        if not (markdown.parent / target).exists():
            missing.append(f"{markdown.relative_to(root)} -> {raw_target}")

for candidate in root.rglob("*"):
    if not candidate.is_file() or ".git" in candidate.parts:
        continue
    data = candidate.read_bytes()
    if b"\0" in data:
        continue
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        continue
    for line_number, line in enumerate(text.splitlines(), 1):
        if line.endswith((" ", "\t")):
            whitespace_errors.append(
                f"{candidate.relative_to(root)}:{line_number}"
            )

if missing:
    raise SystemExit("missing local Markdown links:\n" + "\n".join(missing))
if whitespace_errors:
    raise SystemExit("trailing whitespace:\n" + "\n".join(whitespace_errors))
PY
pass "TOML, YAML, Markdown links, and whitespace"

for removed_path in \
    cmd commands docs integration internal root spec justfiles \
    go.mod go.sum flake.nix flake.lock justfile .golangci.yml; do
    [ ! -e "${removed_path}" ] || fail "vendored Iris artifact remains: ${removed_path}"
done

if find . -path './.git' -prune -o -name '*.go' -print -quit | grep -q .; then
    fail "Go source remains in the terminal setup repository"
fi

[ ! -e .github/workflows/release.yml ] ||
    fail "local Iris release workflow remains"
[ ! -e .github/workflows/nightly.yml ] ||
    fail "local Iris nightly workflow remains"
[ ! -e config/iris ] ||
    fail "a bundled Iris configuration remains"

forbidden_iris_repo=$(printf '%s/%s' 'malinatrash' 'iris')
if grep -RniI --exclude-dir=.git "${forbidden_iris_repo}" .; then
    fail "reference to the deleted Iris fork remains"
fi

if grep -RniEI \
    'gitlab\.nlg\.kz|/Users/|~/dev/|ambsd_shop|dev/bereke|dev/halyk' \
    config scripts; then
    fail "personal or corporate path remains in distributed configuration"
fi

grep -Fqx 'brew "versenilvis/iris/iris", trusted: true' Brewfile ||
    fail "official Iris formula is missing"
[ "$(grep -Fc 'versenilvis/iris' Brewfile)" -eq 1 ] ||
    fail "Iris must have exactly one Brewfile declaration"
grep -Fq 'brew --prefix versenilvis/iris/iris' config/zshrc ||
    fail "Iris startup does not resolve the official formula prefix"
grep -Fq '"$TERM_IRIS_BIN" init zsh' config/zshrc ||
    fail "Iris startup does not execute the resolved formula binary"
if grep -Fq 'eval "$(iris init zsh)"' config/zshrc; then
    fail "Iris startup still uses an unqualified PATH binary"
fi
if grep -Fq '$HOME/.local/bin/iris' config/zshrc; then
    fail "managed Zsh still references the legacy local Iris binary"
fi
if grep -RniEI --include='*.sh' \
    'raw\.githubusercontent\.com|curl[^#]*(\||-o).*install|Homebrew/install/HEAD' \
    scripts; then
    fail "installer still executes or fetches mutable remote assets"
fi
pass "official Iris-only repository policy"

TEST_TMP=$(mktemp -d "${TMPDIR:-/tmp}/term-tests.XXXXXX")
trap 'rm -rf -- "$TEST_TMP"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir -p "${TEST_TMP}/home" "${TEST_TMP}/zdot" "${TEST_TMP}/work"
printf '%s\n' \
    'export KEEP_EXISTING_ZSHRC=1' \
    '# Iris Autocomplete' \
    'eval "$("$HOME/.local/bin/iris" init zsh)"' \
    >"${TEST_TMP}/zdot/.zshrc"

TERM_SETUP_HOME="${TEST_TMP}/home"
XDG_CONFIG_HOME="${TEST_TMP}/xdg space &|quote'back\\slash"'$dollar`tick'
ZDOTDIR="${TEST_TMP}/zdot"
TERM_SETUP_SOURCE_DIR="${PROJECT_ROOT}"
TERM_SETUP_TESTING=1
NO_COLOR=1
export TERM_SETUP_HOME XDG_CONFIG_HOME ZDOTDIR TERM_SETUP_SOURCE_DIR
export TERM_SETUP_TESTING NO_COLOR

# shellcheck source=../scripts/install.sh
# shellcheck disable=SC1091
. "${PROJECT_ROOT}/scripts/install.sh"

trap 'rm -rf -- "$TEST_TMP"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

TMP_DIR="${TEST_TMP}/work"
BACKUP_ROOT="${TEST_TMP}/backups"
BACKUP_DIR=""
export TMP_DIR BACKUP_ROOT BACKUP_DIR

install_shell_config
install_shell_config

[ "$(grep -Fxc '# >>> term setup >>>' "${ZSHRC_TARGET}")" -eq 1 ] ||
    fail "managed Zsh block was duplicated"
[ "$(grep -Fxc '# <<< term setup <<<' "${ZSHRC_TARGET}")" -eq 1 ] ||
    fail "managed Zsh block end marker was duplicated"
[ "$(sed -n '1p' "${ZSHRC_TARGET}")" = '# >>> term setup >>>' ] ||
    fail "managed Zsh block must run before existing shell content"
grep -Fq 'export KEEP_EXISTING_ZSHRC=1' "${ZSHRC_TARGET}" ||
    fail "existing .zshrc content was not preserved"
if grep -Fq 'init zsh' "${ZSHRC_TARGET}"; then
    fail "legacy Iris startup hook was not removed"
fi
quoted_test_config_home=$(shell_quote "${TERM_CONFIG_DIR}")
grep -Fxq "TERM_SETUP_CONFIG_HOME=${quoted_test_config_home}" "${ZSHRC_TARGET}" ||
    fail "managed Zsh block does not use the installed XDG path"
zsh -n "${ZSHRC_TARGET}"
zsh -n "${TERM_CONFIG_DIR}/zshrc"
[ -s "${TERM_CONFIG_DIR}/starship.toml" ] ||
    fail "managed Starship configuration was not installed"
[ -f "${BACKUP_DIR}/zshrc" ] ||
    fail "existing .zshrc was not backed up"

if stat -f '%Lp' "${BACKUP_DIR}" >/dev/null 2>&1; then
    backup_mode=$(stat -f '%Lp' "${BACKUP_DIR}")
else
    backup_mode=$(stat -c '%a' "${BACKUP_DIR}")
fi
[ "${backup_mode}" = "700" ] ||
    fail "backup directory permissions are not private"
pass "idempotent managed Zsh installation and private backup"

cp "${ZSHRC_TARGET}" "${TEST_TMP}/zshrc-before-malformed-test"
printf '%s\n' '# >>> term setup >>>' 'broken block' >"${ZSHRC_TARGET}"
if (
    trap - EXIT HUP INT TERM
    write_zshrc_hook >/dev/null 2>&1
); then
    fail "malformed managed block was accepted"
fi
grep -Fqx 'broken block' "${ZSHRC_TARGET}" ||
    fail "malformed .zshrc was modified after validation failure"
mv "${TEST_TMP}/zshrc-before-malformed-test" "${ZSHRC_TARGET}"
pass "malformed managed block fails without overwriting .zshrc"

(
    legacy_root="${TEST_TMP}/legacy-migration"
    mkdir -p "${legacy_root}/home" "${legacy_root}/zdot" "${legacy_root}/work"
    printf '%s\n' 'LEGACY_GENERATED_CONFIG=1' >"${legacy_root}/zdot/.zshrc"

    TERM_SETUP_HOME="${legacy_root}/home"
    XDG_CONFIG_HOME="${legacy_root}/xdg"
    ZDOTDIR="${legacy_root}/zdot"
    TERM_SETUP_SOURCE_DIR="${PROJECT_ROOT}"
    TERM_SETUP_TESTING=1
    NO_COLOR=1
    export TERM_SETUP_HOME XDG_CONFIG_HOME ZDOTDIR TERM_SETUP_SOURCE_DIR
    export TERM_SETUP_TESTING NO_COLOR

    # shellcheck source=../scripts/install.sh
    # shellcheck disable=SC1091
    . "${PROJECT_ROOT}/scripts/install.sh"

    TMP_DIR="${legacy_root}/work"
    BACKUP_ROOT="${legacy_root}/backups"
    BACKUP_DIR=""
    LEGACY_ZSHRC_SHA256=$(shasum -a 256 "${ZSHRC_TARGET}" | awk '{print $1}')
    export TMP_DIR BACKUP_ROOT BACKUP_DIR LEGACY_ZSHRC_SHA256

    install_shell_config
    if grep -Fq 'LEGACY_GENERATED_CONFIG=1' "${ZSHRC_TARGET}"; then
        fail "known legacy generated .zshrc was preserved"
    fi
    [ -f "${BACKUP_DIR}/zshrc" ] || fail "legacy .zshrc was not backed up"
)
pass "known legacy generated .zshrc migration"

(
    symlink_root="${TEST_TMP}/symlink-install"
    mkdir -p \
        "${symlink_root}/home" \
        "${symlink_root}/dotfiles" \
        "${symlink_root}/zdot" \
        "${symlink_root}/work"
    printf '%s\n' 'export KEEP_SYMLINKED_ZSHRC=1' >"${symlink_root}/dotfiles/zshrc"
    (
        cd "${symlink_root}/zdot"
        ln -s ../dotfiles/zshrc .zshrc
    )

    TERM_SETUP_HOME="${symlink_root}/home"
    XDG_CONFIG_HOME="${symlink_root}/xdg"
    ZDOTDIR="${symlink_root}/zdot"
    TERM_SETUP_SOURCE_DIR="${PROJECT_ROOT}"
    TERM_SETUP_TESTING=1
    NO_COLOR=1
    export TERM_SETUP_HOME XDG_CONFIG_HOME ZDOTDIR TERM_SETUP_SOURCE_DIR
    export TERM_SETUP_TESTING NO_COLOR

    # shellcheck source=../scripts/install.sh
    # shellcheck disable=SC1091
    . "${PROJECT_ROOT}/scripts/install.sh"

    TMP_DIR="${symlink_root}/work"
    BACKUP_ROOT="${symlink_root}/backups"
    BACKUP_DIR=""
    export TMP_DIR BACKUP_ROOT BACKUP_DIR

    install_shell_config
    install_shell_config

    [ -L "${ZSHRC_TARGET}" ] || fail ".zshrc symlink was replaced"
    grep -Fq 'export KEEP_SYMLINKED_ZSHRC=1' "${symlink_root}/dotfiles/zshrc" ||
        fail "symlink target content was not preserved"
    [ -f "${BACKUP_DIR}/zshrc" ] || fail "symlink target content was not backed up"
    [ -f "${BACKUP_DIR}/zshrc.symlink-target" ] ||
        fail "symlink topology was not recorded"
)
pass "idempotent installation preserves .zshrc symlinks"

if (
    TERM_SETUP_HOME="${TEST_TMP}/relative-home"
    XDG_CONFIG_HOME=relative/config
    ZDOTDIR="${TEST_TMP}/relative-zdot"
    TERM_SETUP_SOURCE_DIR="${PROJECT_ROOT}"
    TERM_SETUP_TESTING=1
    export TERM_SETUP_HOME XDG_CONFIG_HOME ZDOTDIR TERM_SETUP_SOURCE_DIR
    export TERM_SETUP_TESTING
    # shellcheck source=../scripts/install.sh
    # shellcheck disable=SC1091
    . "${PROJECT_ROOT}/scripts/install.sh"
    validate_destination_paths >/dev/null 2>&1
); then
    fail "relative XDG_CONFIG_HOME was accepted"
fi
pass "relative destination paths are rejected"

(
    runtime_root="${TEST_TMP}/zsh-runtime"
    official_prefix="${runtime_root}/official-iris"
    mkdir -p \
        "${official_prefix}/bin" \
        "${official_prefix}/share/zsh-completions" \
        "${runtime_root}/home/.local/bin" \
        "${runtime_root}/term/oh-my-zsh"

    cat >"${official_prefix}/bin/iris" <<'EOF'
#!/bin/sh
printf 'official:%s\n' "${1:-}" >>"${IRIS_RUNTIME_LOG}"
[ "${1:-}" = init ] && printf '%s\n' ':'
exit 0
EOF
    cat >"${runtime_root}/home/.local/bin/iris" <<'EOF'
#!/bin/sh
printf 'legacy:%s\n' "${1:-}" >>"${IRIS_RUNTIME_LOG}"
[ "${1:-}" = init ] && printf '%s\n' ':'
exit 0
EOF
    chmod 0755 "${official_prefix}/bin/iris" "${runtime_root}/home/.local/bin/iris"

    printf '%s\n' '#compdef term-fixture' '_term-fixture() { :; }' \
        >"${official_prefix}/share/zsh-completions/_term-fixture"
    printf '%s\n' 'autoload -Uz compinit' 'compinit -u -D' \
        >"${runtime_root}/term/oh-my-zsh/oh-my-zsh.sh"

    cat >"${runtime_root}/verify.zsh" <<'EOF'
brew() {
  print -r -- "$OFFICIAL_IRIS_PREFIX"
}
fzf() {
  print -r -- ':'
}
zoxide() {
  print -r -- ':'
}
starship() {
  print -r -- ':'
}
source "$TERM_ZSH_CONFIG"
[[ "${_comps[term-fixture]-}" == _term-fixture ]] || exit 42
iris version >/dev/null
EOF

    HOME="${runtime_root}/home"
    OFFICIAL_IRIS_PREFIX="${official_prefix}"
    IRIS_RUNTIME_LOG="${runtime_root}/iris.log"
    TERM_SETUP_CONFIG_HOME="${runtime_root}/term"
    TERM_ZSH_CONFIG="${PROJECT_ROOT}/config/zshrc"
    export HOME OFFICIAL_IRIS_PREFIX IRIS_RUNTIME_LOG
    export TERM_SETUP_CONFIG_HOME TERM_ZSH_CONFIG

    if ! zsh -x "${runtime_root}/verify.zsh" >"${runtime_root}/zsh.log" 2>&1; then
        sed -n '1,220p' "${runtime_root}/zsh.log" >&2
        fail "managed Zsh runtime check failed"
    fi
    grep -Fqx 'official:init' "${IRIS_RUNTIME_LOG}"
    grep -Fqx 'official:version' "${IRIS_RUNTIME_LOG}"
    if grep -Fq 'legacy:' "${IRIS_RUNTIME_LOG}"; then
        fail "managed Zsh executed the legacy PATH-shadowing Iris binary"
    fi
)
pass "managed Zsh executes only the official formula binary"

(
    mock_root="${TEST_TMP}/full-install"
    mock_bin="${mock_root}/bin"
    fake_prefix="${mock_root}/brew"
    fake_tap="${mock_root}/homebrew-iris"
    mkdir -p \
        "${mock_bin}" \
        "${fake_prefix}/bin" \
        "${fake_tap}/.git" \
        "${mock_root}/home" \
        "${mock_root}/zdot"
    printf '%s\n' 'export KEEP_FULL_INSTALL_ZSHRC=1' >"${mock_root}/zdot/.zshrc"

    cat >"${mock_bin}/brew" <<'EOF'
#!/bin/sh
case "$1" in
    shellenv)
        exit 0
        ;;
    bundle)
        grep -Fqx 'brew "versenilvis/iris/iris", trusted: true' "$3"
        : >"${BREWFILE_SEEN}"
        ;;
    --prefix)
        printf '%s\n' "${FAKE_BREW_PREFIX}"
        ;;
    --repository)
        printf '%s\n' "${FAKE_TAP_DIRECTORY}"
        ;;
    list)
        exit 0
        ;;
    *)
        exit 0
        ;;
esac
EOF

    cat >"${mock_bin}/git" <<'EOF'
#!/bin/sh
if [ "$1" = "clone" ]; then
    for argument in "$@"; do
        destination=${argument}
    done
    mkdir -p "${destination}/.git"
    : >"${destination}/oh-my-zsh.sh"
    exit 0
fi
if [ "$1" = "-C" ]; then
    checkout_dir=$2
    case "$3" in
        checkout)
            exit 0
            ;;
        remote)
            if [ "${checkout_dir}" = "${FAKE_TAP_DIRECTORY}" ]; then
                printf '%s\n' "${FAKE_IRIS_TAP_REPO}"
            else
                printf '%s\n' "${FAKE_OH_MY_ZSH_REPO}"
            fi
            exit 0
            ;;
        rev-parse)
            printf '%s\n' "${FAKE_OH_MY_ZSH_COMMIT}"
            exit 0
            ;;
        status)
            if [ -n "${FAKE_GIT_STATUS:-}" ]; then
                printf '%s\n' "${FAKE_GIT_STATUS}"
            fi
            exit 0
            ;;
    esac
fi
exit 1
EOF

    cat >"${mock_bin}/iris" <<'EOF'
#!/bin/sh
case "${1:-}" in
    version) printf '%s\n' 'iris legacy-shadow' ;;
    init) exit 0 ;;
    *) exit 0 ;;
esac
EOF

    cat >"${fake_prefix}/bin/iris" <<'EOF'
#!/bin/sh
case "${1:-}" in
    version) printf '%s\n' 'iris test-official' ;;
    init) exit 0 ;;
    *) exit 0 ;;
esac
EOF

    cat >"${mock_bin}/uname" <<'EOF'
#!/bin/sh
printf '%s\n' 'Darwin'
EOF

    cat >"${mock_bin}/sw_vers" <<'EOF'
#!/bin/sh
printf '%s\n' '15.6'
EOF

    cat >"${mock_bin}/ghostty" <<'EOF'
#!/bin/sh
exit 0
EOF

    cat >"${mock_bin}/curl" <<'EOF'
#!/bin/sh
printf '%s\n' 'unexpected network request in isolated installer test' >&2
exit 99
EOF

    for command_name in eza starship fzf zoxide bat fd delta; do
        printf '%s\n' '#!/bin/sh' 'exit 0' >"${mock_bin}/${command_name}"
    done
    chmod 0755 "${mock_bin}"/* "${fake_prefix}/bin/iris"

    TERM_SETUP_HOME="${mock_root}/home"
    XDG_CONFIG_HOME="${mock_root}/xdg space &|quote'back\\slash"'$dollar`tick'
    ZDOTDIR="${mock_root}/zdot"
    TERM_SETUP_SOURCE_DIR="${PROJECT_ROOT}"
    TERM_SETUP_TESTING=1
    NO_COLOR=1
    NO_OPEN=1
    FAKE_BREW_PREFIX="${fake_prefix}"
    FAKE_TAP_DIRECTORY="${fake_tap}"
    FAKE_IRIS_TAP_REPO="https://github.com/versenilvis/homebrew-iris"
    FAKE_OH_MY_ZSH_REPO="https://github.com/ohmyzsh/ohmyzsh.git"
    FAKE_OH_MY_ZSH_COMMIT="677a4592b18c08ddea737f8aca70bac0e9fc9313"
    BREWFILE_SEEN="${mock_root}/brewfile-seen"
    PATH="${mock_bin}:${PATH}"
    export TERM_SETUP_HOME XDG_CONFIG_HOME ZDOTDIR TERM_SETUP_SOURCE_DIR
    export TERM_SETUP_TESTING NO_COLOR NO_OPEN FAKE_BREW_PREFIX BREWFILE_SEEN PATH
    export FAKE_TAP_DIRECTORY FAKE_IRIS_TAP_REPO
    export FAKE_OH_MY_ZSH_REPO FAKE_OH_MY_ZSH_COMMIT

    # shellcheck source=../scripts/install.sh
    # shellcheck disable=SC1091
    . "${PROJECT_ROOT}/scripts/install.sh"

    NO_OPEN=1

    mkdir -p "${mock_root}/precheck"
    TMP_DIR="${mock_root}/precheck"
    FAKE_IRIS_TAP_REPO="https://example.invalid/untrusted/homebrew-iris"
    export TMP_DIR FAKE_IRIS_TAP_REPO
    if (
        trap - EXIT HUP INT TERM
        install_dependencies >/dev/null 2>&1
    ); then
        fail "unofficial pre-existing Iris tap was accepted"
    fi
    [ ! -e "${BREWFILE_SEEN}" ] ||
        fail "Homebrew ran before the existing Iris tap was verified"
    FAKE_IRIS_TAP_REPO="https://github.com/versenilvis/homebrew-iris"
    export FAKE_IRIS_TAP_REPO

    # shellcheck disable=SC2329
    ghostty_binary() {
        # shellcheck disable=SC2317
        command -v ghostty
    }

    main >"${mock_root}/installer.log"

    [ -f "${BREWFILE_SEEN}" ]
    [ -f "${TERM_CONFIG_DIR}/zshrc" ]
    [ -f "${TERM_CONFIG_DIR}/starship.toml" ]
    [ -f "${GHOSTTY_DIR}/config" ]
    [ -f "${GHOSTTY_DIR}/shaders/cursor_smear.glsl" ]
    [ -f "${TERM_CONFIG_DIR}/oh-my-zsh/oh-my-zsh.sh" ]
    grep -Fq 'export KEEP_FULL_INSTALL_ZSHRC=1' "${ZSHRC_TARGET}"
    grep -Fq "custom-shader = ${GHOSTTY_DIR}/shaders/cursor_smear.glsl" \
        "${GHOSTTY_DIR}/config"
    grep -Fq 'iris test-official' "${mock_root}/installer.log"
    if grep -Fq 'legacy-shadow' "${mock_root}/installer.log"; then
        fail "PATH-shadowed Iris was accepted as official"
    fi
    FAKE_GIT_STATUS=' M oh-my-zsh.sh'
    export FAKE_GIT_STATUS
    if oh_my_zsh_is_valid "${TERM_CONFIG_DIR}/oh-my-zsh"; then
        fail "dirty Oh My Zsh checkout was accepted as verified"
    fi
    unset FAKE_GIT_STATUS
    [ "$(find "${mock_root}/home/.term-backups" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')" -eq 1 ]
    grep -Fq 'Резервная копия: ' "${mock_root}/installer.log"
)
pass "isolated full installer flow without network or user-home changes"

rendered_ghostty="${TEST_TMP}/ghostty-config"
meta_shader_path="${TEST_TMP}/shader space &|quote'back\\slash"'$dollar`tick.glsl'
render_ghostty_config config/ghostty/config "${rendered_ghostty}" "${meta_shader_path}"
grep -Fqx "custom-shader = ${meta_shader_path}" "${rendered_ghostty}" ||
    fail "Ghostty shader placeholder was not rendered"

printf '%s\n' 'font-size = 15' >"${TEST_TMP}/ghostty-no-placeholder"
if (
    trap - EXIT HUP INT TERM
    render_ghostty_config \
        "${TEST_TMP}/ghostty-no-placeholder" \
        "${TEST_TMP}/ghostty-invalid-output" \
        "${meta_shader_path}" >/dev/null 2>&1
); then
    fail "Ghostty template without a placeholder was accepted"
fi

{
    cat config/ghostty/config
    printf '%s\n' 'custom-shader = __TERM_CURSOR_SHADER__'
} >"${TEST_TMP}/ghostty-two-placeholders"
if (
    trap - EXIT HUP INT TERM
    render_ghostty_config \
        "${TEST_TMP}/ghostty-two-placeholders" \
        "${TEST_TMP}/ghostty-invalid-output" \
        "${meta_shader_path}" >/dev/null 2>&1
); then
    fail "Ghostty template with duplicate placeholders was accepted"
fi

render_ghostty_config \
    config/ghostty/config \
    "${rendered_ghostty}" \
    "${PROJECT_ROOT}/config/ghostty/shaders/cursor_smear.glsl"

if [ -x /Applications/Ghostty.app/Contents/MacOS/ghostty ]; then
    /Applications/Ghostty.app/Contents/MacOS/ghostty \
        +validate-config --config-file="${rendered_ghostty}" >/dev/null 2>&1
elif command -v ghostty >/dev/null 2>&1; then
    ghostty +validate-config --config-file="${rendered_ghostty}" >/dev/null 2>&1
fi
pass "Ghostty configuration template"

if command -v shellcheck >/dev/null 2>&1; then
    shellcheck scripts/install.sh tests/run.sh
    pass "ShellCheck"
fi

git diff --check
pass "Git diff check"

printf '1..%d\n' "${PASS_COUNT}"
