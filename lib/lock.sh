#!/bin/bash
# Controle de lock — impede deploys simultâneos do mesmo projeto e mostra fila

LOCK_DIR="${SKILL_ROOT}/.locks"
QUEUE_FILE="${LOCK_DIR}/queue"

mkdir -p "$LOCK_DIR"
touch "$QUEUE_FILE"

_queue_remove() {
    local project="$1"
    local tmp
    tmp=$(grep -v "^${project}:" "$QUEUE_FILE" 2>/dev/null || true)
    if [[ -n "$tmp" ]]; then printf '%s\n' "$tmp" > "$QUEUE_FILE"; else : > "$QUEUE_FILE"; fi
}

lock_acquire() {
    local project="$1"
    local lock_file="${LOCK_DIR}/${project}.lock"

    # noclobber torna a criação atômica: dois deploys ao mesmo tempo não pegam o mesmo lock
    if ! ( set -o noclobber; echo "$$" > "$lock_file" ) 2>/dev/null; then
        local pid
        pid=$(cat "$lock_file" 2>/dev/null || echo "?")
        log_warn "Deploy em andamento para '${project}' (PID: ${pid})"
        queue_show
        return 1
    fi

    echo "${project}:$$:$(date '+%Y-%m-%d %H:%M:%S')" >> "$QUEUE_FILE"
    _LOCK_HELD="$project"
    log_ok "Lock adquirido para '${project}'"
    return 0
}

lock_release() {
    local project="$1"
    # só libera o lock que este processo pegou
    [[ "${_LOCK_HELD:-}" == "$project" ]] || return 0
    rm -f "${LOCK_DIR}/${project}.lock"
    _queue_remove "$project"
    _LOCK_HELD=""
    log_ok "Lock liberado para '${project}'"
}

queue_show() {
    if [[ -s "$QUEUE_FILE" ]]; then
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
        pid=$(cat "$lock_file" 2>/dev/null || true)
        if [[ -z "$pid" ]] || ! kill -0 "$pid" 2>/dev/null; then
            log_warn "Lock órfão detectado para '${project}' (PID ${pid:-?} não existe). Removendo."
            rm -f "$lock_file"
            _queue_remove "$project"
        fi
    fi
}
