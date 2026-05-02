#!/bin/bash
# Etapa 02 — Git: pull local + pull na VPS

stage_git() {
    log_section "ETAPA 02 — GIT"
    state_save_stage "02-git"

    _git_local
    _git_vps
}

_git_local() {
    log_step "Git local: ${LOCAL_PROJECT_PATH}"
    cd "$LOCAL_PROJECT_PATH" || log_fatal "Não foi possível acessar: ${LOCAL_PROJECT_PATH}"

    # verifica se é repositório git
    if ! git rev-parse --is-inside-work-tree &>/dev/null; then
        log_fatal "O diretório '${LOCAL_PROJECT_PATH}' não é um repositório git."
    fi

    # verifica mudanças não commitadas
    if ! git diff --quiet || ! git diff --cached --quiet; then
        log_warn "Existem mudanças não commitadas no repositório local:"
        git status --short
        echo ""
        read -rp "Continuar mesmo assim? O pull pode falhar. [s/N]: " confirm
        [[ "$confirm" =~ ^[sS]$ ]] || log_fatal "Deploy cancelado. Faça commit ou stash antes de continuar."
    fi

    # garante que está na branch correta
    local current_branch
    current_branch=$(git rev-parse --abbrev-ref HEAD)
    if [[ "$current_branch" != "$BRANCH" ]]; then
        log_warn "Branch atual: '${current_branch}'. Branch alvo: '${BRANCH}'."
        read -rp "Fazer checkout para '${BRANCH}'? [s/N]: " confirm
        if [[ "$confirm" =~ ^[sS]$ ]]; then
            git checkout "$BRANCH" || log_fatal "Falha ao fazer checkout para '${BRANCH}'"
        else
            log_fatal "Deploy cancelado. Mude para a branch correta manualmente."
        fi
    fi

    log_info "Executando git pull origin ${BRANCH}..."
    if ! git pull origin "$BRANCH"; then
        log_fatal "git pull local falhou. Verifique conflitos ou conexão com o remote."
    fi

    log_ok "Git local: atualizado (branch: ${BRANCH})"
}

_git_vps() {
    log_step "Git na VPS: ${VPS_PROJECT_PATH}"

    # verifica se o diretório existe na VPS
    if ! ssh "${VPS_USER}@${VPS_HOST}" "test -d '${VPS_PROJECT_PATH}'"; then
        log_info "Diretório não existe na VPS. Criando estrutura e clonando..."

        # pega a URL do remote
        local remote_url
        remote_url=$(git -C "$LOCAL_PROJECT_PATH" remote get-url origin 2>/dev/null)
        if [[ -z "$remote_url" ]]; then
            log_fatal "Não foi possível obter a URL do remote git. Configure o remote 'origin'."
        fi

        ssh "${VPS_USER}@${VPS_HOST}" "mkdir -p '$(dirname "${VPS_PROJECT_PATH}")' && git clone '${remote_url}' '${VPS_PROJECT_PATH}'" \
            || log_fatal "Falha ao clonar repositório na VPS."
    fi

    # verifica mudanças não commitadas na VPS
    local vps_status
    vps_status=$(ssh "${VPS_USER}@${VPS_HOST}" "git -C '${VPS_PROJECT_PATH}' status --porcelain 2>/dev/null")
    if [[ -n "$vps_status" ]]; then
        log_warn "Mudanças não commitadas na VPS:"
        echo "$vps_status"
        read -rp "Fazer stash na VPS e continuar? [s/N]: " confirm
        if [[ "$confirm" =~ ^[sS]$ ]]; then
            ssh "${VPS_USER}@${VPS_HOST}" "git -C '${VPS_PROJECT_PATH}' stash" \
                || log_fatal "Falha ao fazer stash na VPS."
        else
            log_fatal "Deploy cancelado. Resolva as mudanças na VPS manualmente."
        fi
    fi

    # pull na vps
    log_info "Executando git pull na VPS (branch: ${BRANCH})..."
    ssh "${VPS_USER}@${VPS_HOST}" \
        "git -C '${VPS_PROJECT_PATH}' fetch origin && git -C '${VPS_PROJECT_PATH}' checkout '${BRANCH}' && git -C '${VPS_PROJECT_PATH}' pull origin '${BRANCH}'" \
        || log_fatal "git pull na VPS falhou."

    log_ok "Git na VPS: atualizado"
}
