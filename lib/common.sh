#!/bin/bash
# Funções comuns — SSH reaproveitado, confirmações e utilitários

# conexão SSH reaproveitada (ControlMaster): um único handshake para todo o deploy
SSH_CONTROL_PATH="${TMPDIR:-/tmp}/deploy-ssh-%r@%h:%p"
SSH_OPTS=(
    -o ControlMaster=auto
    -o "ControlPath=${SSH_CONTROL_PATH}"
    -o ControlPersist=120
    -o ConnectTimeout=10
    -o ServerAliveInterval=30
)

# executa comando na VPS
# shellcheck disable=SC2029  # comandos remotos são montados localmente de propósito
vps() {
    ssh "${SSH_OPTS[@]}" "${VPS_USER}@${VPS_HOST}" "$@"
}

# copia arquivo local para a VPS
vps_copy() {
    scp -q "${SSH_OPTS[@]}" "$1" "${VPS_USER}@${VPS_HOST}:$2"
}

# encerra a conexão SSH compartilhada
vps_close() {
    ssh "${SSH_OPTS[@]}" -O exit "${VPS_USER}@${VPS_HOST}" &>/dev/null || true
}

# pergunta s/N — com --yes responde "sim" automaticamente
confirm() {
    local prompt="$1"
    if [[ "${ASSUME_YES:-false}" == "true" ]]; then
        log_info "${prompt} → sim (--yes)"
        return 0
    fi
    if [[ ! -t 0 ]]; then
        log_fatal "Confirmação necessária ('${prompt}'), mas não há terminal. Use --yes."
    fi
    local answer
    read -rp "${prompt} [s/N]: " answer
    [[ "$answer" =~ ^[sS]$ ]]
}

# pede um valor se ainda não foi definido (por argumento, config ou ambiente)
ask_if_empty() {
    local var_name="$1"
    local prompt="$2"
    local default="${3:-}"

    [[ -n "${!var_name:-}" ]] && return 0

    if [[ "${ASSUME_YES:-false}" == "true" || ! -t 0 ]]; then
        if [[ -n "$default" ]]; then
            printf -v "$var_name" '%s' "$default"
            return 0
        fi
        log_fatal "Valor obrigatório ausente: ${var_name}. Passe por argumento ou no arquivo --config."
    fi

    local value
    if [[ -n "$default" ]]; then
        read -rp "${prompt} [${default}]: " value
        value="${value:-$default}"
    else
        read -rp "${prompt}: " value
    fi
    printf -v "$var_name" '%s' "$value"
}

# resolve um host para IPv4 (se já for IP, devolve o próprio)
resolve_ipv4() {
    local host="$1"
    if [[ "$host" =~ ^[0-9]+(\.[0-9]+){3}$ ]]; then
        echo "$host"
        return
    fi
    if command -v dig &>/dev/null; then
        dig +short A "$host" 2>/dev/null | grep -E '^[0-9.]+$' | head -1 || true
    else
        getent ahostsv4 "$host" 2>/dev/null | awk 'NR==1 {print $1}' || true
    fi
}
