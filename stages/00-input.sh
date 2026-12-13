#!/bin/bash
# Etapa 00 — Coleta de inputs, validação e verificação de fila

stage_input() {
    log_section "ETAPA 00 — INPUT"
    state_save_stage "00-input"

    # mostra fila ativa
    queue_show

    echo ""
    ask_if_empty DOMAIN             "Domínio do projeto (ex: meusite.com.br)"
    ask_if_empty PROJECT_NAME       "Nome do projeto (será o nome do container)"
    ask_if_empty BRANCH             "Branch para deploy" "main"
    ask_if_empty VPS_USER           "Usuário da VPS"
    ask_if_empty VPS_HOST           "IP ou host da VPS"
    ask_if_empty LOCAL_PROJECT_PATH "Caminho local do projeto" "$PWD"
    ask_if_empty SSL_EMAIL          "Email para certificado SSL"

    # valida inputs
    _validate_inputs

    # exporta para uso nas próximas etapas
    export DOMAIN PROJECT_NAME BRANCH VPS_USER VPS_HOST LOCAL_PROJECT_PATH SSL_EMAIL
    export CONTAINER_INTERNAL_PORT INCLUDE_WWW
    export VPS_PROJECT_PATH="${VPS_PROJECT_PATH:-/home/${VPS_USER}/projetos/${PROJECT_NAME}}"
    export CONTAINER_NAME="${PROJECT_NAME}"
    export NGINX_CONF="/etc/nginx/sites-available/${DOMAIN}"
    export NGINX_ENABLED="/etc/nginx/sites-enabled/${DOMAIN}"

    log_ok "Inputs coletados e validados."
    echo ""
    log_info "Resumo:"
    echo "  Projeto:   ${PROJECT_NAME}"
    echo "  Domínio:   ${DOMAIN} (www: ${INCLUDE_WWW})"
    echo "  Branch:    ${BRANCH}"
    echo "  VPS:       ${VPS_USER}@${VPS_HOST}:${VPS_PROJECT_PATH}"
    echo "  Container: ${CONTAINER_NAME}"
    echo "  Email SSL: ${SSL_EMAIL}"
    [[ "$DRY_RUN" == "true" ]] && echo "  Modo:      DRY-RUN (nada será alterado)"
    echo ""
    confirm "Confirmar e continuar?" || log_fatal "Deploy cancelado pelo usuário."
}

_validate_inputs() {
    # domínio: apenas letras, números, hífen e ponto (sem www — ele é tratado à parte)
    if [[ ! "$DOMAIN" =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?\.)+[a-zA-Z]{2,}$ ]]; then
        log_fatal "Domínio inválido: '${DOMAIN}'"
    fi
    if [[ "$DOMAIN" == www.* ]]; then
        log_warn "O domínio começa com 'www.'. Use o domínio raiz e a opção --www, se quiser os dois."
    fi

    # nome do projeto: vira nome de container, de pasta e de imagem (evita injeção)
    if [[ ! "$PROJECT_NAME" =~ ^[a-z0-9][a-z0-9_.-]*$ ]]; then
        log_fatal "Nome de projeto inválido: '${PROJECT_NAME}'. Use letras minúsculas, números, '.', '_' e '-'"
    fi

    # branch: sem espaços ou caracteres especiais perigosos
    if [[ ! "$BRANCH" =~ ^[a-zA-Z0-9/_.-]+$ ]]; then
        log_fatal "Branch inválida: '${BRANCH}'"
    fi

    # usuário e host: evita que virem opções do ssh ou injeção de comandos
    if [[ ! "$VPS_USER" =~ ^[a-z_][a-z0-9_-]*$ ]]; then
        log_fatal "Usuário da VPS inválido: '${VPS_USER}'"
    fi
    if [[ ! "$VPS_HOST" =~ ^[a-zA-Z0-9.:-]+$ || "$VPS_HOST" == -* ]]; then
        log_fatal "Host da VPS inválido: '${VPS_HOST}'"
    fi

    if [[ ! "$SSL_EMAIL" =~ ^[^@[:space:]\']+@[^@[:space:]\']+\.[^@[:space:]\']+$ ]]; then
        log_fatal "Email SSL inválido: '${SSL_EMAIL}'"
    fi

    if [[ -n "$CONTAINER_INTERNAL_PORT" && ! "$CONTAINER_INTERNAL_PORT" =~ ^[0-9]{1,5}$ ]]; then
        log_fatal "Porta interna inválida: '${CONTAINER_INTERNAL_PORT}'"
    fi

    if [[ ! "$INCLUDE_WWW" =~ ^(auto|true|false)$ ]]; then
        log_fatal "INCLUDE_WWW deve ser auto, true ou false (recebido: '${INCLUDE_WWW}')"
    fi

    # caminho local deve existir
    if [[ ! -d "$LOCAL_PROJECT_PATH" ]]; then
        log_fatal "Caminho local não encontrado: '${LOCAL_PROJECT_PATH}'"
    fi
    LOCAL_PROJECT_PATH="$(cd "$LOCAL_PROJECT_PATH" && pwd)"

    log_ok "Validação de inputs concluída."
}
