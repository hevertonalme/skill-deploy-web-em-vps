#!/bin/bash
# Etapa 02 — Git: confere o repositório local e atualiza o código na VPS
# O build acontece na VPS, a partir do que está no remote (origin/<branch>).

stage_git() {
    log_section "ETAPA 02 — GIT"
    state_save_stage "02-git"

    _git_local
    _git_vps
}

_git_local() {
    log_step "Git local: ${LOCAL_PROJECT_PATH}"
    local g=(git -C "$LOCAL_PROJECT_PATH")

    if ! "${g[@]}" rev-parse --is-inside-work-tree &>/dev/null; then
        log_fatal "O diretório '${LOCAL_PROJECT_PATH}' não é um repositório git."
    fi

    REMOTE_URL=$("${g[@]}" remote get-url origin 2>/dev/null || true)
    [[ -n "$REMOTE_URL" ]] || log_fatal "O repositório local não tem o remote 'origin'."

    log_info "Buscando atualizações do origin..."
    "${g[@]}" fetch --quiet origin "$BRANCH" \
        || log_fatal "Não foi possível buscar a branch '${BRANCH}' no origin. Ela existe e foi enviada (git push)?"

    DEPLOY_SHA=$("${g[@]}" rev-parse "origin/${BRANCH}")
    export DEPLOY_SHA REMOTE_URL

    # avisos: o que está só na máquina local NÃO vai para a VPS
    if [[ -n "$("${g[@]}" status --porcelain 2>/dev/null)" ]]; then
        log_warn "Há mudanças não commitadas localmente — elas NÃO entram no deploy:"
        "${g[@]}" status --short | head -20
    fi

    if "${g[@]}" rev-parse --verify --quiet "refs/heads/${BRANCH}" >/dev/null; then
        local ahead
        ahead=$("${g[@]}" rev-list --count "origin/${BRANCH}..${BRANCH}" 2>/dev/null || echo 0)
        if [[ "$ahead" -gt 0 ]]; then
            log_warn "A branch local '${BRANCH}' tem ${ahead} commit(s) que não foram enviados (git push)."
            confirm "Fazer deploy só do que já está no origin?" \
                || log_fatal "Deploy cancelado. Rode 'git push origin ${BRANCH}' e tente de novo."
        fi
    fi

    log_ok "Commit que será publicado: ${DEPLOY_SHA:0:7} — $("${g[@]}" log -1 --format='%s' "$DEPLOY_SHA")"
}

_git_vps() {
    log_step "Git na VPS: ${VPS_PROJECT_PATH}"

    if ! vps "test -d '${VPS_PROJECT_PATH}/.git'"; then
        if [[ "$DRY_RUN" == "true" ]]; then
            log_info "[dry-run] O repositório seria clonado em ${VPS_PROJECT_PATH}."
            return 0
        fi
        log_info "Repositório não existe na VPS. Clonando..."
        if ! vps "mkdir -p '$(dirname "${VPS_PROJECT_PATH}")' && git clone --quiet '${REMOTE_URL}' '${VPS_PROJECT_PATH}'"; then
            log_error "Falha ao clonar '${REMOTE_URL}' na VPS."
            log_info "Repositório privado? A VPS precisa de acesso próprio: crie uma deploy key"
            log_info "(ssh-keygen na VPS + adicionar em Settings → Deploy keys no GitHub) e use a URL SSH."
            log_fatal "Clone na VPS falhou."
        fi
    fi

    # mudanças locais na VPS (alguém editou direto no servidor?)
    local vps_status
    vps_status=$(vps "git -C '${VPS_PROJECT_PATH}' status --porcelain --untracked-files=no 2>/dev/null" || true)
    if [[ -n "$vps_status" ]]; then
        log_warn "Mudanças não commitadas na VPS:"
        echo "$vps_status"
        if [[ "$DRY_RUN" == "true" ]]; then
            log_info "[dry-run] Seria pedido para fazer stash dessas mudanças."
        else
            confirm "Fazer stash na VPS e continuar?" \
                || log_fatal "Deploy cancelado. Resolva as mudanças na VPS manualmente."
            vps "git -C '${VPS_PROJECT_PATH}' stash push -m 'deploy $(date +%Y%m%d-%H%M%S)'" \
                || log_fatal "Falha ao fazer stash na VPS."
        fi
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "[dry-run] A VPS seria atualizada para ${DEPLOY_SHA:0:7}."
        return 0
    fi

    log_info "Atualizando código na VPS (branch: ${BRANCH})..."
    if ! vps "bash -s -- '${VPS_PROJECT_PATH}' '${BRANCH}'" <<'REMOTE'
set -e
cd "$1"
git fetch --quiet origin "$2"
if git rev-parse --verify --quiet "refs/heads/$2" >/dev/null; then
    git checkout --quiet "$2"
else
    git checkout --quiet -b "$2" "origin/$2"
fi
git merge --ff-only --quiet "origin/$2"
REMOTE
    then
        log_fatal "Não foi possível atualizar a VPS (o histórico divergiu?). Veja ${VPS_PROJECT_PATH} na VPS."
    fi

    local vps_sha
    vps_sha=$(vps "git -C '${VPS_PROJECT_PATH}' rev-parse HEAD")
    if [[ "$vps_sha" != "$DEPLOY_SHA" ]]; then
        log_warn "A VPS está em ${vps_sha:0:7}, mas o origin local aponta para ${DEPLOY_SHA:0:7}."
        log_warn "Os remotes podem ser diferentes. Será publicado o que está na VPS."
        DEPLOY_SHA="$vps_sha"
    fi
    state_set "DEPLOY_SHA" "$DEPLOY_SHA"
    log_ok "Git na VPS: atualizado (${DEPLOY_SHA:0:7})"
}
