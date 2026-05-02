#!/bin/bash
# Etapa 00 — Coleta de inputs, validação e verificação de fila

stage_input() {
    log_section "ETAPA 00 — INPUT"
    state_save_stage "00-input"

    # verifica lock órfão antes de tudo
    lock_cleanup_stale "${PROJECT_NAME:-unknown}"

    # mostra fila ativa
    queue_show

    # domínio — pergunta antes do git
    if [[ -z "$DOMAIN" ]]; then
        echo ""
        read -rp "Domínio do projeto (ex: meusite.com.br): " DOMAIN
    fi

    if [[ -z "$PROJECT_NAME" ]]; then
        read -rp "Nome do projeto (será o nome do container): " PROJECT_NAME
    fi

    if [[ -z "$BRANCH" ]]; then
        read -rp "Branch para deploy [main]: " BRANCH
        BRANCH="${BRANCH:-main}"
    fi

    if [[ -z "$VPS_USER" ]]; then
        read -rp "Usuário da VPS: " VPS_USER
    fi

    if [[ -z "$VPS_HOST" ]]; then
        read -rp "IP ou host da VPS: " VPS_HOST
    fi

    if [[ -z "$LOCAL_PROJECT_PATH" ]]; then
        read -rp "Caminho local do projeto: " LOCAL_PROJECT_PATH
    fi

    if [[ -z "$SSL_EMAIL" ]]; then
        read -rp "Email para certificado SSL: " SSL_EMAIL
    fi

    # valida inputs
    _validate_inputs

    # exporta para uso nas próximas etapas
    export DOMAIN PROJECT_NAME BRANCH VPS_USER VPS_HOST LOCAL_PROJECT_PATH SSL_EMAIL
    export VPS_PROJECT_PATH="/home/${VPS_USER}/projetos/${PROJECT_NAME}"
    export CONTAINER_NAME="${PROJECT_NAME}"
    export NGINX_CONF="/etc/nginx/sites-available/${DOMAIN}"
    export NGINX_ENABLED="/etc/nginx/sites-enabled/${DOMAIN}"

    # salva no estado
    state_set "DOMAIN"             "$DOMAIN"
    state_set "PROJECT_NAME"       "$PROJECT_NAME"
    state_set "BRANCH"             "$BRANCH"
    state_set "VPS_USER"           "$VPS_USER"
    state_set "VPS_HOST"           "$VPS_HOST"
    state_set "LOCAL_PROJECT_PATH" "$LOCAL_PROJECT_PATH"
    state_set "VPS_PROJECT_PATH"   "$VPS_PROJECT_PATH"
    state_set "CONTAINER_NAME"     "$CONTAINER_NAME"

    log_ok "Inputs coletados e validados."
    echo ""
    log_info "Resumo:"
    echo "  Projeto:   ${PROJECT_NAME}"
    echo "  Domínio:   ${DOMAIN}"
    echo "  Branch:    ${BRANCH}"
    echo "  VPS:       ${VPS_USER}@${VPS_HOST}"
    echo "  Container: ${CONTAINER_NAME}"
    echo ""
    read -rp "Confirmar e continuar? [s/N]: " confirm
    [[ "$confirm" =~ ^[sS]$ ]] || log_fatal "Deploy cancelado pelo usuário."
}

_validate_inputs() {
    # domínio: apenas letras, números, hífen e ponto
    if ! echo "$DOMAIN" | grep -qE '^([a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}$'; then
        log_fatal "Domínio inválido: '${DOMAIN}'"
    fi

    # nome do projeto: apenas letras, números e hífen (evita injeção)
    if ! echo "$PROJECT_NAME" | grep -qE '^[a-zA-Z0-9_-]+$'; then
        log_fatal "Nome de projeto inválido: '${PROJECT_NAME}'. Use apenas letras, números, _ e -"
    fi

    # branch: sem espaços ou caracteres especiais perigosos
    if ! echo "$BRANCH" | grep -qE '^[a-zA-Z0-9/_.-]+$'; then
        log_fatal "Branch inválida: '${BRANCH}'"
    fi

    # caminho local deve existir
    if [[ ! -d "$LOCAL_PROJECT_PATH" ]]; then
        log_fatal "Caminho local não encontrado: '${LOCAL_PROJECT_PATH}'"
    fi

    log_ok "Validação de inputs concluída."
}
