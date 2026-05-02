#!/bin/bash
# skill-deploy-web-em-vps — orquestrador principal
set -euo pipefail

SKILL_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export SKILL_ROOT

# carrega libs
source "${SKILL_ROOT}/lib/logger.sh"
source "${SKILL_ROOT}/lib/lock.sh"
source "${SKILL_ROOT}/lib/state.sh"

# carrega etapas
source "${SKILL_ROOT}/stages/00-input.sh"
source "${SKILL_ROOT}/stages/01-checks.sh"
source "${SKILL_ROOT}/stages/02-git.sh"
source "${SKILL_ROOT}/stages/03-dockerfile.sh"
source "${SKILL_ROOT}/stages/04-ports.sh"
source "${SKILL_ROOT}/stages/05-container.sh"
source "${SKILL_ROOT}/stages/06-nginx-check.sh"
source "${SKILL_ROOT}/stages/07-nginx-config.sh"
source "${SKILL_ROOT}/stages/08-ssl.sh"
source "${SKILL_ROOT}/stages/09-verify.sh"

# variáveis de input (podem ser passadas como argumentos ou preenchidas interativamente)
PROJECT_NAME="${1:-}"
DOMAIN="${2:-}"
BRANCH="${3:-}"
LOCAL_PROJECT_PATH="${4:-}"
VPS_USER="${5:-}"
VPS_HOST="${6:-}"

# handler de erro global
_on_error() {
    local exit_code=$?
    local line=$1
    log_error "Erro inesperado na linha ${line} (código: ${exit_code})"
    state_fail "$(state_get CURRENT_STAGE)" "erro na linha ${line}"
    state_dump
    if [[ -n "${PROJECT_NAME:-}" ]]; then
        lock_release "$PROJECT_NAME" 2>/dev/null || true
    fi
    echo ""
    echo "Log completo: ${LOG_FILE}"
    exit $exit_code
}

trap '_on_error $LINENO' ERR

main() {
    echo ""
    log_section "SKILL — DEPLOY WEB EM VPS"

    # etapa 00: coleta inputs e valida
    stage_input

    # adquire lock após ter o nome do projeto
    lock_cleanup_stale "$PROJECT_NAME"
    lock_acquire "$PROJECT_NAME" || exit 1
    state_init "$PROJECT_NAME"

    # etapas em sequência
    stage_checks
    stage_git
    stage_dockerfile
    stage_ports
    stage_container
    stage_nginx_check
    stage_nginx_config
    stage_ssl
    stage_verify

    # libera lock e limpa estado
    lock_release "$PROJECT_NAME"
    state_clear "$PROJECT_NAME"
}

main "$@"
