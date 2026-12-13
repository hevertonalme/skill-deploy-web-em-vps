#!/bin/bash
# Gerenciamento de estado por deploy — salva onde parou se falhar

STATE_DIR="${SKILL_ROOT}/.state"
mkdir -p "$STATE_DIR"

STATE_FILE=""
# guarda a etapa atual em memória (funciona mesmo antes do arquivo de estado existir)
_CURRENT_STAGE=""

state_init() {
    local project="$1"
    STATE_FILE="${STATE_DIR}/${project}.state"
    # limpa estado anterior se existir
    : > "$STATE_FILE"
    [[ -n "$_CURRENT_STAGE" ]] && state_set "CURRENT_STAGE" "$_CURRENT_STAGE"
    log_info "Estado inicializado para '${project}'"
}

state_set() {
    local key="$1"
    local value="$2"
    [[ "$key" == "CURRENT_STAGE" ]] && _CURRENT_STAGE="$value"
    # antes do state_init não há arquivo — mantém só em memória
    [[ -z "$STATE_FILE" ]] && return 0
    local tmp
    tmp=$(grep -v "^${key}=" "$STATE_FILE" 2>/dev/null || true)
    { [[ -n "$tmp" ]] && printf '%s\n' "$tmp"; printf '%s=%s\n' "$key" "$value"; } > "$STATE_FILE"
}

state_get() {
    local key="$1"
    if [[ "$key" == "CURRENT_STAGE" && -n "$_CURRENT_STAGE" ]]; then
        echo "$_CURRENT_STAGE"
        return 0
    fi
    [[ -z "$STATE_FILE" ]] && return 0
    grep "^${key}=" "$STATE_FILE" 2>/dev/null | cut -d'=' -f2- || true
}

state_save_stage() {
    local stage="$1"
    state_set "CURRENT_STAGE" "$stage"
    state_set "LAST_OK_STAGE" "$stage"
}

state_save_inputs() {
    local key
    for key in DOMAIN PROJECT_NAME BRANCH VPS_USER VPS_HOST LOCAL_PROJECT_PATH \
               VPS_PROJECT_PATH CONTAINER_NAME; do
        state_set "$key" "${!key:-}"
    done
}

state_fail() {
    local stage="$1"
    local reason="$2"
    state_set "FAILED_STAGE" "$stage"
    state_set "FAIL_REASON" "$reason"
    state_set "FAILED_AT" "$(date '+%Y-%m-%d %H:%M:%S')"
}

state_clear() {
    local project="$1"
    rm -f "${STATE_DIR}/${project}.state"
}

state_dump() {
    log_info "Estado atual do deploy:"
    if [[ -n "$STATE_FILE" && -f "$STATE_FILE" ]]; then
        while IFS='=' read -r key value; do
            echo "  ${key}: ${value}"
        done < "$STATE_FILE"
    else
        echo "  etapa: ${_CURRENT_STAGE:-desconhecida}"
    fi
}
