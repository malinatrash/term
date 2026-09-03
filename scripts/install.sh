#!/bin/sh
# shellcheck disable=SC2016
set -eu

umask 077

: "${HOME:?Переменная HOME должна быть задана}"

OH_MY_ZSH_REPO="https://github.com/ohmyzsh/ohmyzsh.git"
OH_MY_ZSH_COMMIT="677a4592b18c08ddea737f8aca70bac0e9fc9313"
IRIS_TAP_REPO="https://github.com/versenilvis/homebrew-iris"
LEGACY_ZSHRC_SHA256="10d2801624eec97236973f751bba13d28d4e0e2dd0d2efe227032bff5b47f621"

if [ "${TERM_SETUP_TESTING:-0}" = "1" ] && [ -n "${TERM_SETUP_HOME:-}" ]; then
    INSTALL_HOME=${TERM_SETUP_HOME}
else
    INSTALL_HOME=${HOME}
fi

CONFIG_HOME="${XDG_CONFIG_HOME:-${INSTALL_HOME}/.config}"
TERM_CONFIG_DIR="${CONFIG_HOME}/term"
GHOSTTY_DIR="${CONFIG_HOME}/ghostty"
ZSHRC_TARGET="${ZDOTDIR:-${INSTALL_HOME}}/.zshrc"
BACKUP_ROOT="${INSTALL_HOME}/.term-backups"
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
Использование: install.sh [--check] [--no-open]

  --check    проверить установленное окружение без изменений
  --no-open  не запускать Ghostty после установки
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --check) CHECK_ONLY=1 ;;
        --no-open) NO_OPEN=1 ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'Неизвестный параметр: %s\n' "$1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

cleanup() {
    if [ -n "${TMP_DIR}" ] && [ -d "${TMP_DIR}" ]; then
        rm -rf -- "${TMP_DIR}"
    fi
}

trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

banner() {
    printf '\n%s%s' "${MAGENTA}${BOLD}" '  ╭────────────────────────────────────────╮'
    printf '\n  │          TERM × GHOSTTY SETUP         │'
    printf '\n  ╰────────────────────────────────────────╯%s\n' "${RESET}"
    printf '%sБыстрый терминал, переносимый shell, официальный Iris.%s\n\n' "${DIM}" "${RESET}"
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

    printf '→ %s\n' "${label}"
    if "$@" >"${log_file}" 2>&1; then
        ok "${label}"
    else
        printf '%s✗%s %s\n' "${RED}" "${RESET}" "${label}" >&2
        printf '%s\n' '--- вывод установщика ---' >&2
        sed -n '1,220p' "${log_file}" >&2
        die "Установка остановлена."
    fi
}

require_macos() {
    [ "$(uname -s)" = "Darwin" ] || die "Это окружение поддерживает только macOS."

    major=$(sw_vers -productVersion | cut -d. -f1)
    [ "${major}" -ge 13 ] || die "Для Ghostty требуется macOS 13 или новее."
}

setup_homebrew_env() {
    if brew_binary=$(command -v brew 2>/dev/null); then
        eval "$("${brew_binary}" shellenv)"
    elif [ -x /opt/homebrew/bin/brew ]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [ -x /usr/local/bin/brew ]; then
        eval "$(/usr/local/bin/brew shellenv)"
    fi
}

ensure_homebrew() {
    setup_homebrew_env
    command -v brew >/dev/null 2>&1 ||
        die "Требуется Homebrew. Установите его с https://brew.sh и повторите запуск."
}

validate_destination_paths() {
    for destination_path in "${INSTALL_HOME}" "${CONFIG_HOME}" "$(dirname "${ZSHRC_TARGET}")"; do
        case "${destination_path}" in
            /*) ;;
            *) die "HOME, XDG_CONFIG_HOME и ZDOTDIR должны задавать абсолютные пути." ;;
        esac

        sanitized_path=$(printf '%s' "${destination_path}" | tr -d '\r\n')
        [ "${sanitized_path}" = "${destination_path}" ] ||
            die "Пути назначения не должны содержать переносы строк."
    done
}

asset_source() {
    relative_path=$1
    project_root=""

    if [ "${TERM_SETUP_TESTING:-0}" = "1" ] &&
       [ -n "${TERM_SETUP_SOURCE_DIR:-}" ] &&
       [ -f "${TERM_SETUP_SOURCE_DIR}/Brewfile" ] &&
       [ -d "${TERM_SETUP_SOURCE_DIR}/config" ]; then
        project_root=${TERM_SETUP_SOURCE_DIR}
    else
        case "$0" in
            */*)
            script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" 2>/dev/null && pwd || true)
            if [ -n "${script_dir}" ]; then
                candidate_root=$(CDPATH='' cd -- "${script_dir}/.." 2>/dev/null && pwd || true)
                if [ -n "${candidate_root}" ] &&
                   [ -f "${candidate_root}/Brewfile" ] &&
                   [ -d "${candidate_root}/config" ]; then
                    project_root="${candidate_root}"
                fi
            fi
            ;;
        esac
    fi

    [ -n "${project_root}" ] && [ -f "${project_root}/${relative_path}" ] ||
        die "Запустите установщик из полного checkout репозитория term."

    printf '%s\n' "${project_root}/${relative_path}"
}

fetch_asset() {
    relative_path=$1
    destination=$2
    source=$(asset_source "${relative_path}")

    cp "${source}" "${destination}"
}

ensure_backup_dir() {
    if [ -z "${BACKUP_DIR}" ]; then
        mkdir -p "${BACKUP_ROOT}"
        BACKUP_DIR=$(mktemp -d "${BACKUP_ROOT}/$(date '+%Y%m%d-%H%M%S').XXXXXX")
        chmod 0700 "${BACKUP_DIR}"
    fi
}

backup_path() {
    target=$1
    backup_relative=$2

    if [ ! -e "${target}" ] && [ ! -L "${target}" ]; then
        return
    fi

    ensure_backup_dir
    backup_target="${BACKUP_DIR}/${backup_relative}"
    if [ -e "${backup_target}" ] || [ -L "${backup_target}" ] ||
       [ -e "${backup_target}.symlink-target" ]; then
        return
    fi

    mkdir -p "$(dirname "${backup_target}")"
    if [ -L "${target}" ]; then
        readlink "${target}" >"${backup_target}.symlink-target"
        if [ -e "${target}" ]; then
            cp -pL "${target}" "${backup_target}"
        else
            : >"${backup_target}.broken-symlink"
        fi
    else
        cp -pR "${target}" "${backup_target}"
    fi
}

move_path_to_backup() {
    target=$1
    backup_relative=$2

    ensure_backup_dir
    backup_target="${BACKUP_DIR}/${backup_relative}"
    [ ! -e "${backup_target}" ] && [ ! -L "${backup_target}" ] ||
        die "Путь резервной копии уже существует: ${backup_target}"
    mkdir -p "$(dirname "${backup_target}")"
    mv "${target}" "${backup_target}"
}

install_managed_file() {
    source_file=$1
    target=$2
    mode=$3

    mkdir -p "$(dirname "${target}")"
    if [ -L "${target}" ]; then
        [ -f "${target}" ] || die "Нельзя заменить битую ссылку или ссылку не на файл: ${target}"
        cat "${source_file}" >"${target}"
        chmod "${mode}" "${target}"
    else
        install -m "${mode}" "${source_file}" "${target}"
    fi
}

install_dependencies() {
    brewfile_download="${TMP_DIR}/Brewfile"
    fetch_asset "Brewfile" "${brewfile_download}"

    if existing_tap=$(brew --repository versenilvis/iris 2>/dev/null) &&
       [ -e "${existing_tap}" ] &&
       ! iris_tap_is_official; then
        die "Существующий tap versenilvis/iris указывает не на официальный репозиторий."
    fi

    brew bundle --file "${brewfile_download}"

    iris_binary=$(official_iris_binary) ||
        die "Homebrew завершил работу, но бинарник официальной формулы Iris не найден."
    PATH="$(dirname "${iris_binary}"):${PATH}"
    export PATH
}

oh_my_zsh_is_valid() {
    checkout_dir=$1
    checkout_status=$(git -C "${checkout_dir}" status --porcelain --untracked-files=all 2>/dev/null) || return 1
    [ -d "${checkout_dir}/.git" ] &&
        [ -f "${checkout_dir}/oh-my-zsh.sh" ] &&
        [ -z "${checkout_status}" ] &&
        [ "$(git -C "${checkout_dir}" remote get-url origin 2>/dev/null || true)" = "${OH_MY_ZSH_REPO}" ] &&
        [ "$(git -C "${checkout_dir}" rev-parse HEAD 2>/dev/null || true)" = "${OH_MY_ZSH_COMMIT}" ]
}

install_oh_my_zsh() {
    oh_my_zsh_dir="${TERM_CONFIG_DIR}/oh-my-zsh"
    oh_my_zsh_candidate="${TMP_DIR}/oh-my-zsh"

    if oh_my_zsh_is_valid "${oh_my_zsh_dir}"; then
        return
    fi

    git clone --quiet --no-checkout "${OH_MY_ZSH_REPO}" "${oh_my_zsh_candidate}"
    git -C "${oh_my_zsh_candidate}" checkout --quiet "${OH_MY_ZSH_COMMIT}"
    oh_my_zsh_is_valid "${oh_my_zsh_candidate}" ||
        die "Загруженный checkout Oh My Zsh не прошёл проверку."

    if [ -e "${oh_my_zsh_dir}" ] || [ -L "${oh_my_zsh_dir}" ]; then
        move_path_to_backup "${oh_my_zsh_dir}" "term/oh-my-zsh"
    fi

    mkdir -p "${TERM_CONFIG_DIR}"
    mv "${oh_my_zsh_candidate}" "${oh_my_zsh_dir}"
}

render_ghostty_config() {
    source_file=$1
    destination=$2
    shader_path=$3
    placeholder='custom-shader = __TERM_CURSOR_SHADER__'

    [ "$(grep -Fxc "${placeholder}" "${source_file}" || true)" -eq 1 ] ||
        die "Шаблон Ghostty должен содержать ровно один placeholder шейдера."

    while IFS= read -r line || [ -n "${line}" ]; do
        if [ "${line}" = "${placeholder}" ]; then
            printf 'custom-shader = %s\n' "${shader_path}"
        else
            printf '%s\n' "${line}"
        fi
    done <"${source_file}" >"${destination}"
}

install_ghostty_config() {
    config_download="${TMP_DIR}/ghostty-config"
    config_rendered="${TMP_DIR}/ghostty-config-rendered"
    shader_download="${TMP_DIR}/cursor_smear.glsl"

    fetch_asset "config/ghostty/config" "${config_download}"
    fetch_asset "config/ghostty/shaders/cursor_smear.glsl" "${shader_download}"

    backup_path "${GHOSTTY_DIR}/config" "ghostty/config"
    backup_path "${GHOSTTY_DIR}/shaders/cursor_smear.glsl" "ghostty/shaders/cursor_smear.glsl"

    render_ghostty_config \
        "${config_download}" \
        "${config_rendered}" \
        "${GHOSTTY_DIR}/shaders/cursor_smear.glsl"

    install_managed_file "${config_rendered}" "${GHOSTTY_DIR}/config" 0644
    install_managed_file \
        "${shader_download}" \
        "${GHOSTTY_DIR}/shaders/cursor_smear.glsl" \
        0644
}

remove_managed_zsh_block() {
    source_file=$1
    destination=$2
    begin_marker='# >>> term setup >>>'
    end_marker='# <<< term setup <<<'

    awk -v begin_marker="${begin_marker}" -v end_marker="${end_marker}" '
        $0 == begin_marker {
            if (inside) {
                exit 2
            }
            inside = 1
            next
        }
        $0 == end_marker {
            if (!inside) {
                exit 3
            }
            inside = 0
            next
        }
        !inside { print }
        END {
            if (inside) {
                exit 4
            }
        }
    ' "${source_file}" >"${destination}"
}

remove_legacy_iris_hook() {
    source_file=$1
    destination=$2

    awk '
        $0 == "# Iris must be reachable before its autostart hook is evaluated." { next }
        $0 == "# Iris Autocomplete" { next }
        index($0, "iris") && index($0, "init zsh") { next }
        { print }
    ' "${source_file}" >"${destination}"
}

shell_quote() (
    value=$1
    printf "'"

    while :; do
        case "${value}" in
            *"'"*)
                prefix=${value%%"'"*}
                printf '%s%s' "${prefix}" "'\\''"
                value=${value#*"'"}
                ;;
            *)
                printf "%s'" "${value}"
                break
                ;;
        esac
    done
)

write_zshrc_hook() {
    without_block="${TMP_DIR}/zshrc-without-block"
    stripped="${TMP_DIR}/zshrc-stripped"
    candidate="${TMP_DIR}/zshrc"

    if [ -f "${ZSHRC_TARGET}" ]; then
        current_hash=$(shasum -a 256 "${ZSHRC_TARGET}" | awk '{print $1}')
        if [ "${current_hash}" = "${LEGACY_ZSHRC_SHA256}" ]; then
            : >"${stripped}"
        else
            if ! remove_managed_zsh_block "${ZSHRC_TARGET}" "${without_block}"; then
                die "Существующий блок term в ${ZSHRC_TARGET} повреждён."
            fi
            remove_legacy_iris_hook "${without_block}" "${stripped}"
        fi
    else
        : >"${stripped}"
    fi

    quoted_config_home=$(shell_quote "${TERM_CONFIG_DIR}")
    {
        printf '%s\n' '# >>> term setup >>>'
        printf 'TERM_SETUP_CONFIG_HOME=%s\n' "${quoted_config_home}"
        printf '%s\n' 'export TERM_SETUP_CONFIG_HOME'
        printf '%s\n' 'if [ -r "$TERM_SETUP_CONFIG_HOME/zshrc" ]; then'
        printf '%s\n' '  source "$TERM_SETUP_CONFIG_HOME/zshrc"'
        printf '%s\n' 'fi'
        printf '%s\n' '# <<< term setup <<<'
        cat "${stripped}"
    } >"${candidate}"

    zsh -n "${candidate}" || die "Сгенерированная конфигурация Zsh некорректна."
    install_managed_file "${candidate}" "${ZSHRC_TARGET}" 0600
}

install_shell_config() {
    zsh_download="${TMP_DIR}/term-zshrc"
    starship_download="${TMP_DIR}/term-starship.toml"

    fetch_asset "config/zshrc" "${zsh_download}"
    fetch_asset "config/starship.toml" "${starship_download}"

    zsh -n "${zsh_download}" || die "Конфигурация Zsh из репозитория некорректна."

    backup_path "${ZSHRC_TARGET}" "zshrc"
    backup_path "${TERM_CONFIG_DIR}/zshrc" "term/zshrc"
    backup_path "${TERM_CONFIG_DIR}/starship.toml" "term/starship.toml"

    install_managed_file "${zsh_download}" "${TERM_CONFIG_DIR}/zshrc" 0644
    install_managed_file "${starship_download}" "${TERM_CONFIG_DIR}/starship.toml" 0644
    write_zshrc_hook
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

iris_tap_is_official() {
    tap_directory=$(brew --repository versenilvis/iris 2>/dev/null) || return 1
    tap_origin=$(git -C "${tap_directory}" remote get-url origin 2>/dev/null) || return 1
    tap_status=$(git -C "${tap_directory}" status --porcelain --untracked-files=all 2>/dev/null) || return 1

    [ -z "${tap_status}" ] || return 1

    case "${tap_origin}" in
        "${IRIS_TAP_REPO}"|"${IRIS_TAP_REPO}.git"|git@github.com:versenilvis/homebrew-iris|git@github.com:versenilvis/homebrew-iris.git)
            return 0
            ;;
        *) return 1 ;;
    esac
}

official_iris_binary() {
    command -v brew >/dev/null 2>&1 || return 1
    brew list --formula versenilvis/iris/iris >/dev/null 2>&1 || return 1
    iris_tap_is_official || return 1
    iris_prefix=$(brew --prefix versenilvis/iris/iris 2>/dev/null) || return 1
    iris_binary="${iris_prefix}/bin/iris"
    [ -x "${iris_binary}" ] || return 1
    printf '%s\n' "${iris_binary}"
}

verify_setup() {
    failures=0

    if ghostty_bin=$(ghostty_binary); then
        ok "Ghostty установлен"
    else
        printf '%s✗%s Ghostty не установлен\n' "${RED}" "${RESET}"
        failures=$((failures + 1))
        ghostty_bin=""
    fi

    if [ -f "${GHOSTTY_DIR}/config" ] &&
       [ -f "${GHOSTTY_DIR}/shaders/cursor_smear.glsl" ] &&
       grep -Fq "custom-shader = ${GHOSTTY_DIR}/shaders/cursor_smear.glsl" "${GHOSTTY_DIR}/config"; then
        ok "Профиль Ghostty и шейдер курсора установлены"
    else
        printf '%s✗%s Профиль Ghostty или шейдер отсутствует\n' "${RED}" "${RESET}"
        failures=$((failures + 1))
    fi

    if [ -n "${ghostty_bin}" ]; then
        if "${ghostty_bin}" +validate-config --config-file="${GHOSTTY_DIR}/config" >/dev/null 2>&1; then
            ok "Конфигурация Ghostty корректна"
        else
            printf '%s✗%s Ghostty отклонил конфигурацию\n' "${RED}" "${RESET}"
            failures=$((failures + 1))
        fi
    fi

    if iris_bin=$(official_iris_binary) &&
       iris_version=$("${iris_bin}" version 2>/dev/null); then
        ok "Официальный пакет Iris установлен (${iris_version})"
    else
        printf '%s✗%s Официальная формула Iris или origin tap некорректны\n' "${RED}" "${RESET}"
        failures=$((failures + 1))
    fi

    if [ -x "${INSTALL_HOME}/.local/bin/iris" ]; then
        warn "Старый ${INSTALL_HOME}/.local/bin/iris существует, но term его не использует"
    fi

    begin_count=0
    end_count=0
    if [ -f "${ZSHRC_TARGET}" ]; then
        begin_count=$(grep -Fxc '# >>> term setup >>>' "${ZSHRC_TARGET}" || true)
        end_count=$(grep -Fxc '# <<< term setup <<<' "${ZSHRC_TARGET}" || true)
    fi

    quoted_config_home=$(shell_quote "${TERM_CONFIG_DIR}")
    expected_config_assignment="TERM_SETUP_CONFIG_HOME=${quoted_config_home}"

    if [ -f "${ZSHRC_TARGET}" ] &&
       [ -f "${TERM_CONFIG_DIR}/zshrc" ] &&
       [ "${begin_count}" -eq 1 ] &&
       [ "${end_count}" -eq 1 ] &&
       grep -Fxq "${expected_config_assignment}" "${ZSHRC_TARGET}" &&
       grep -Fq 'brew --prefix versenilvis/iris/iris' "${TERM_CONFIG_DIR}/zshrc" &&
       zsh -n "${ZSHRC_TARGET}" >/dev/null 2>&1 &&
       zsh -n "${TERM_CONFIG_DIR}/zshrc" >/dev/null 2>&1; then
        ok "Переносимый слой Zsh настроен"
    else
        printf '%s✗%s Конфигурация Zsh или управляемый блок некорректны\n' "${RED}" "${RESET}"
        failures=$((failures + 1))
    fi

    if [ -f "${TERM_CONFIG_DIR}/starship.toml" ] &&
       oh_my_zsh_is_valid "${TERM_CONFIG_DIR}/oh-my-zsh"; then
        ok "Starship и Oh My Zsh настроены"
    else
        printf '%s✗%s Конфигурация Starship или Oh My Zsh отсутствует\n' "${RED}" "${RESET}"
        failures=$((failures + 1))
    fi

    for command_name in brew git eza starship fzf zoxide bat fd delta; do
        if ! command -v "${command_name}" >/dev/null 2>&1; then
            printf '%s✗%s Не найдена команда: %s\n' "${RED}" "${RESET}" "${command_name}"
            failures=$((failures + 1))
        fi
    done

    [ "${failures}" -eq 0 ] || die "Проверок с ошибками: ${failures}."
}

main() {
    banner
    require_macos
    validate_destination_paths
    TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/term-setup.XXXXXX")

    if [ "${CHECK_ONLY}" -eq 1 ]; then
        section "Проверка текущего окружения"
        setup_homebrew_env
        verify_setup
        printf '\n%s%sОкружение готово.%s\n' "${GREEN}" "${BOLD}" "${RESET}"
        return
    fi

    printf '%sУстановщик настроит:%s\n' "${BOLD}" "${RESET}"
    printf '  %s•%s терминал Ghostty и Nerd Font\n' "${MAGENTA}" "${RESET}"
    printf '  %s•%s официальный Iris из versenilvis/iris\n' "${MAGENTA}" "${RESET}"
    printf '  %s•%s Oh My Zsh и управляемый переносимый слой shell\n' "${MAGENTA}" "${RESET}"
    printf '  %s•%s Starship, fzf, zoxide, eza, bat, fd и Delta\n' "${MAGENTA}" "${RESET}"

    section "1/5 · Зависимости"
    ensure_homebrew
    run_step "Установка официальных пакетов через Homebrew" install_dependencies
    ensure_backup_dir

    section "2/5 · Shell-фреймворк"
    run_step "Установка Oh My Zsh" install_oh_my_zsh

    section "3/5 · Оформление"
    run_step "Установка профиля Ghostty и шейдера курсора" install_ghostty_config

    section "4/5 · Shell и prompt"
    run_step "Установка управляемых конфигураций Zsh и Starship" install_shell_config

    section "5/5 · Проверка"
    verify_setup

    if [ -n "${BACKUP_DIR}" ] && [ -d "${BACKUP_DIR}" ]; then
        printf '%sРезервная копия:%s %s\n' "${DIM}" "${RESET}" "${BACKUP_DIR}"
    fi

    printf '\n%s%s✓ Терминал готов.%s\n' "${GREEN}" "${BOLD}" "${RESET}"
    printf 'Запустите %sGhostty%s из Applications. Существующая конфигурация Zsh сохранена.\n' "${CYAN}" "${RESET}"

    if [ "${NO_OPEN}" -eq 0 ] && ! open -na Ghostty.app; then
        warn "Ghostty установлен, но автоматически открыть его не удалось."
    fi
}

if [ "${TERM_SETUP_TESTING:-0}" != "1" ]; then
    main
fi
