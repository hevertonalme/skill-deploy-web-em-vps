#!/bin/bash
# Controle de lock — impede deploys simultâneos e mostra fila

LOCK_DIR="${SKILL_ROOT}/.locks"
QUEUE_FILE="${LOCK_DIR}/queue"

mkdir -p "$LOCK_DIR"

lock_acquire() {
    local project="$1"
    local lock_file="${LOCK_DIR}/${project}.lock"

    if [[ -f "$lock_file" ]]; then
        local pid
        pid=$(cat "$lock_file" 2>/dev/null)
        log_warn "Deploy em andamento para '${project}' (PID: ${pid})"
        queue_show
        return 1
    fi

    echo "$$" > "$lock_file"
    echo "${project}:$$:$(date '+%Y-%m-%d %H:%M:%S')" >> "$QUEUE_FILE"
    log_ok "Lock adquirido para '${project}'"
    return 0
}

lock_release() {
    local project="$1"
    local lock_file="${LOCK_DIR}/${project}.lock"

    rm -f "$lock_file"
    # remove entrada da fila
    sed -i "/^${project}:/d" "$QUEUE_FILE" 2>/dev/null
    log_ok "Lock liberado para '${project}'"
}

queue_show() {
    if [[ -f "$QUEUE_FILE" ]] && [[ -s "$QUEUE_FILE" ]]; then
        log_info "Deploys na fila:"
        while IFS=':' read -r proj pid started; do
            echo "  → projeto: ${proj} | PID: ${pid} | iniciado: ${started}"
        done < "$QUEUE_FILE"
    else
        log_info "Nenhum deploy na fila."
    fi
}

lock_cleanup_stale() {
    local project="$1"
    local lock_file="${LOCK_DIR}/${project}.lock"

    if [[ -f "$lock_file" ]]; then
        local pid
        pid=$(cat "$lock_file" 2>/dev/null)
        if ! kill -0 "$pid" 2>/dev/null; then
            log_warn "Lock órfão detectado para '${project}' (PID ${pid} não existe). Removendo."
            rm -f "$lock_file"
            sed -i "/^${project}:/d" "$QUEUE_FILE" 2>/dev/null
        fi
    fi
}
