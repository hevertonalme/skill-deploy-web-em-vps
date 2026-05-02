#!/bin/bash
# Gerenciamento de estado por deploy — salva onde parou se falhar

STATE_DIR="${SKILL_ROOT}/.state"
mkdir -p "$STATE_DIR"

STATE_FILE=""

state_init() {
    local project="$1"
    STATE_FILE="${STATE_DIR}/${project}.state"
    # limpa estado anterior se existir
    : > "$STATE_FILE"
    log_info "Estado inicializado para '${project}'"
}

state_set() {
    local key="$1"
    local value="$2"
    # remove chave anterior se existir
    sed -i "/^${key}=/d" "$STATE_FILE" 2>/dev/null
    echo "${key}=${value}" >> "$STATE_FILE"
}

state_get() {
    local key="$1"
    grep "^${key}=" "$STATE_FILE" 2>/dev/null | cut -d'=' -f2-
}

state_save_stage() {
    local stage="$1"
    state_set "CURRENT_STAGE" "$stage"
    state_set "LAST_OK_STAGE" "$stage"
    log_info "Etapa salva: ${stage}"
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
    if [[ -f "$STATE_FILE" ]]; then
        while IFS='=' read -r key value; do
            echo "  ${key}: ${value}"
        done < "$STATE_FILE"
    else
        echo "  (sem estado)"
    fi
}
