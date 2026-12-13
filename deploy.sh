#!/bin/bash
# skill-deploy-web-em-vps — orquestrador principal
set -Eeuo pipefail

SKILL_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export SKILL_ROOT

_usage() {
    cat <<'EOF'
Uso:
  ./deploy.sh                                   # interativo
  ./deploy.sh --config deploy.conf --yes        # sem perguntas (CI / agente de IA)
  ./deploy.sh <projeto> <dominio> <branch> <caminho-local> <vps-user> <vps-host> [email-ssl]

Opções:
  -c, --config ARQ     Carrega variáveis de um arquivo (veja deploy.conf.example)
  -y, --yes            Responde "sim" a todas as confirmações (modo não interativo)
  -e, --email EMAIL    Email para o certificado SSL (Let's Encrypt)
  -p, --port PORTA     Porta interna do app no container (padrão: EXPOSE do Dockerfile)
      --www            Inclui www.<dominio> no nginx e no certificado
      --no-www         Não inclui www.<dominio> (padrão: automático, se o DNS existir)
      --dry-run        Só roda input, pré-checks e validações; não altera nada na VPS
  -h, --help           Mostra esta ajuda
EOF
}

# valores padrão (podem vir do ambiente, do --config ou de argumentos)
PROJECT_NAME="${PROJECT_NAME:-}"
DOMAIN="${DOMAIN:-}"
BRANCH="${BRANCH:-}"
LOCAL_PROJECT_PATH="${LOCAL_PROJECT_PATH:-}"
VPS_USER="${VPS_USER:-}"
VPS_HOST="${VPS_HOST:-}"
SSL_EMAIL="${SSL_EMAIL:-}"
CONTAINER_INTERNAL_PORT="${CONTAINER_INTERNAL_PORT:-}"
INCLUDE_WWW="${INCLUDE_WWW:-auto}"
ASSUME_YES="${ASSUME_YES:-false}"
DRY_RUN="${DRY_RUN:-false}"

# 1ª passada: só o --config, para que argumentos da linha de comando tenham prioridade
_args=("$@")
for ((i = 0; i < ${#_args[@]}; i++)); do
    if [[ "${_args[$i]}" == "-c" || "${_args[$i]}" == "--config" ]]; then
        _cfg="${_args[$((i + 1))]:-}"
        [[ -f "$_cfg" ]] || { echo "Arquivo de config não encontrado: ${_cfg}" >&2; exit 1; }
        # shellcheck disable=SC1090
        source "$_cfg"
    fi
done

_positional=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        -c|--config) shift 2 ;;
        -y|--yes)    ASSUME_YES=true; shift ;;
        -e|--email)  SSL_EMAIL="${2:?--email precisa de um valor}"; shift 2 ;;
        -p|--port)   CONTAINER_INTERNAL_PORT="${2:?--port precisa de um valor}"; shift 2 ;;
        --www)       INCLUDE_WWW=true; shift ;;
        --no-www)    INCLUDE_WWW=false; shift ;;
        --dry-run)   DRY_RUN=true; shift ;;
        -h|--help)   _usage; exit 0 ;;
        -*)          echo "Opção desconhecida: $1" >&2; _usage; exit 1 ;;
        *)           _positional+=("$1"); shift ;;
    esac
done

[[ -n "${_positional[0]:-}" ]] && PROJECT_NAME="${_positional[0]}"
[[ -n "${_positional[1]:-}" ]] && DOMAIN="${_positional[1]}"
[[ -n "${_positional[2]:-}" ]] && BRANCH="${_positional[2]}"
[[ -n "${_positional[3]:-}" ]] && LOCAL_PROJECT_PATH="${_positional[3]}"
[[ -n "${_positional[4]:-}" ]] && VPS_USER="${_positional[4]}"
[[ -n "${_positional[5]:-}" ]] && VPS_HOST="${_positional[5]}"
[[ -n "${_positional[6]:-}" ]] && SSL_EMAIL="${_positional[6]}"

export ASSUME_YES DRY_RUN

# carrega libs
source "${SKILL_ROOT}/lib/logger.sh"
source "${SKILL_ROOT}/lib/common.sh"
source "${SKILL_ROOT}/lib/lock.sh"
source "${SKILL_ROOT}/lib/state.sh"

# carrega etapas
for _stage in "${SKILL_ROOT}"/stages/[0-9][0-9]-*.sh; do
    # shellcheck disable=SC1090
    source "$_stage"
done

# handler de erro global
_on_error() {
    local exit_code=$?
    local line=$1 file=${2:-deploy.sh}
    trap - ERR
    log_error "Erro inesperado em ${file}:${line} (código: ${exit_code})"
    state_fail "$(state_get CURRENT_STAGE)" "erro em ${file}:${line}"
    state_dump
    _cleanup
    echo ""
    echo "Log completo: ${LOG_FILE}"
    exit "$exit_code"
}

_cleanup() {
    if [[ -n "${PROJECT_NAME:-}" ]]; then
        lock_release "$PROJECT_NAME" 2>/dev/null || true
    fi
    [[ -n "${VPS_HOST:-}" ]] && vps_close
}

trap '_on_error $LINENO "${BASH_SOURCE[0]##*/}"' ERR
# libera lock e fecha SSH em qualquer saída (inclusive log_fatal e Ctrl+C)
trap '_cleanup' EXIT
trap 'exit 130' INT TERM

main() {
    echo ""
    log_section "SKILL — DEPLOY WEB EM VPS"

    # etapa 00: coleta inputs e valida
    stage_input

    # adquire lock após ter o nome do projeto
    lock_cleanup_stale "$PROJECT_NAME"
    lock_acquire "$PROJECT_NAME" || exit 1
    state_init "$PROJECT_NAME"
    state_save_inputs

    stage_checks
    stage_git
    stage_dockerfile
    stage_ports
    stage_nginx_check

    if [[ "$DRY_RUN" == "true" ]]; then
        log_ok "Dry-run concluído: nada foi alterado na VPS."
        log_info "Porta escolhida: ${CONTAINER_PORT} → interna ${CONTAINER_INTERNAL_PORT}"
        _cleanup
        state_clear "$PROJECT_NAME"
        return 0
    fi

    stage_container
    stage_nginx_config
    stage_ssl
    stage_verify

    _cleanup
    state_clear "$PROJECT_NAME"
}

main
