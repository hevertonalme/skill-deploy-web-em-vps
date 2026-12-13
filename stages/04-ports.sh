#!/bin/bash
# Etapa 04 — Portas: reaproveita a porta no update, ou escolhe uma livre no range

PORT_RANGE_START="${PORT_RANGE_START:-8100}"
PORT_RANGE_END="${PORT_RANGE_END:-8999}"

stage_ports() {
    log_section "ETAPA 04 — PORTAS"
    state_save_stage "04-ports"

    # update: mantém a mesma porta (o nginx já aponta para ela)
    local current_port
    current_port=$(vps "docker inspect '${CONTAINER_NAME}' \
        --format '{{range \$p, \$b := .HostConfig.PortBindings}}{{range \$b}}{{.HostPort}} {{end}}{{end}}' 2>/dev/null" \
        | awk '{print $1}' || true)

    if [[ "$current_port" =~ ^[0-9]+$ ]]; then
        CONTAINER_PORT="$current_port"
        log_ok "Container '${CONTAINER_NAME}' já existe — mantendo a porta ${CONTAINER_PORT}."
    else
        log_info "Verificando portas em uso na VPS (containers, sistema e nginx)..."
        local used_ports
        used_ports=$(_get_all_used_ports)
        [[ -n "$used_ports" ]] && log_info "Portas ocupadas no range: $(_in_range <<<"$used_ports" | tr '\n' ' ')"

        CONTAINER_PORT=$(_find_free_port "$used_ports")
        [[ -n "$CONTAINER_PORT" ]] \
            || log_fatal "Nenhuma porta livre encontrada no range ${PORT_RANGE_START}-${PORT_RANGE_END}."
        log_ok "Porta selecionada para o container: ${CONTAINER_PORT}"
    fi

    state_set "CONTAINER_PORT" "$CONTAINER_PORT"
    export CONTAINER_PORT
}

# lista portas ocupadas, em uma única conexão:
#  - containers ativos e parados (qualquer IP de bind)
#  - portas escutando no sistema
#  - portas já usadas em proxy_pass do nginx (sites que estão fora do ar também contam)
_get_all_used_ports() {
    vps 'bash -s' <<'REMOTE' | grep -E '^[0-9]+$' | sort -un
docker ps -a --format '{{.Ports}}' 2>/dev/null | grep -oE ':[0-9]+->' | grep -oE '[0-9]+'
docker ps -a -q 2>/dev/null | xargs -r docker inspect \
    --format '{{range $p, $b := .HostConfig.PortBindings}}{{range $b}}{{.HostPort}}{{"\n"}}{{end}}{{end}}' 2>/dev/null
ss -Htln 2>/dev/null | awk '{print $4}' | grep -oE '[0-9]+$'
grep -rhoE 'proxy_pass[[:space:]]+https?://[^;]*:[0-9]+' /etc/nginx/sites-available/ /etc/nginx/conf.d/ 2>/dev/null \
    | grep -oE '[0-9]+$'
true
REMOTE
}

_in_range() {
    awk -v a="$PORT_RANGE_START" -v b="$PORT_RANGE_END" '$1 >= a && $1 <= b'
}

_find_free_port() {
    local used_ports="$1"
    local port
    for ((port = PORT_RANGE_START; port <= PORT_RANGE_END; port++)); do
        if ! grep -qx "$port" <<<"$used_ports"; then
            echo "$port"
            return 0
        fi
    done
}
