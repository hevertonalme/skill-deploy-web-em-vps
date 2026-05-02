#!/bin/bash
# Etapa 04 — Gerenciamento de portas: verifica ativos e inativos, encontra porta livre

PORT_RANGE_START=8100
PORT_RANGE_END=8999

stage_ports() {
    log_section "ETAPA 04 — PORTAS"
    state_save_stage "04-ports"

    log_info "Verificando portas em uso na VPS (containers ativos e inativos)..."

    local used_ports
    used_ports=$(_get_all_used_ports)

    if [[ -n "$used_ports" ]]; then
        log_info "Portas já ocupadas: $(echo "$used_ports" | tr '\n' ' ')"
    fi

    # encontra porta livre
    CONTAINER_PORT=$(_find_free_port "$used_ports")

    if [[ -z "$CONTAINER_PORT" ]]; then
        log_fatal "Nenhuma porta livre encontrada no range ${PORT_RANGE_START}-${PORT_RANGE_END}."
    fi

    # valida a porta encontrada nas duas direções
    _validate_port "$CONTAINER_PORT"

    state_set "CONTAINER_PORT" "$CONTAINER_PORT"
    export CONTAINER_PORT

    log_ok "Porta selecionada para o container: ${CONTAINER_PORT}"
}

_get_all_used_ports() {
    # portas de containers ATIVOS
    local active_ports
    active_ports=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "docker ps --format '{{.Ports}}' 2>/dev/null | grep -oE '0\.0\.0\.0:[0-9]+->' | grep -oE '[0-9]+' " 2>/dev/null)

    # portas de containers INATIVOS (criados mas parados)
    local inactive_ports
    inactive_ports=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "docker ps -a --format '{{.Ports}}' 2>/dev/null | grep -oE '0\.0\.0\.0:[0-9]+->' | grep -oE '[0-9]+' " 2>/dev/null)

    # portas do sistema na VPS (além do docker)
    local system_ports
    system_ports=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "ss -tlnp 2>/dev/null | awk 'NR>1 {print \$4}' | grep -oE '[0-9]+$'" 2>/dev/null)

    echo -e "${active_ports}\n${inactive_ports}\n${system_ports}" | sort -u | grep -E '^[0-9]+$'
}

_find_free_port() {
    local used_ports="$1"

    for port in $(seq "$PORT_RANGE_START" "$PORT_RANGE_END"); do
        if ! echo "$used_ports" | grep -qx "$port"; then
            echo "$port"
            return 0
        fi
    done
}

_validate_port() {
    local port="$1"

    # confirma que a porta está mesmo livre (double-check direto)
    local in_use
    in_use=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "docker ps -a --format '{{.Ports}}' | grep -c ':${port}->' 2>/dev/null || echo 0")

    if [[ "$in_use" -gt 0 ]]; then
        log_warn "Porta ${port} aparece em container(s). Buscando próxima..."
        # recursão simples — busca a próxima
        local next_port=$(( port + 1 ))
        if [[ $next_port -gt $PORT_RANGE_END ]]; then
            log_fatal "Sem portas disponíveis após validação."
        fi
        CONTAINER_PORT=$(_find_free_port "$(seq "$PORT_RANGE_START" "$next_port")")
        return
    fi

    # confirma também via ss
    in_use=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "ss -tlnp 2>/dev/null | grep -c ':${port} ' || echo 0")

    if [[ "$in_use" -gt 0 ]]; then
        log_warn "Porta ${port} em uso pelo sistema. Buscando próxima..."
        local next_port=$(( port + 1 ))
        CONTAINER_PORT=$(_find_free_port "$(seq "$PORT_RANGE_START" "$next_port")")
    fi
}
