#!/bin/bash
# Etapa 05 — Container Docker: verifica existência, avisa update, build e run

DOCKER_NETWORK="deploy-net"

stage_container() {
    log_section "ETAPA 05 — CONTAINER DOCKER"
    state_save_stage "05-container"

    _ensure_docker_network
    _check_existing_container
    _build_image
    _run_container

    log_ok "Container '${CONTAINER_NAME}' em execução na porta ${CONTAINER_PORT}"
    state_set "CONTAINER_RUNNING" "true"
}

_ensure_docker_network() {
    local net_exists
    net_exists=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "docker network ls --format '{{.Name}}' | grep -cx '${DOCKER_NETWORK}' 2>/dev/null || echo 0")

    if [[ "$net_exists" -eq 0 ]]; then
        log_info "Criando rede Docker '${DOCKER_NETWORK}'..."
        ssh "${VPS_USER}@${VPS_HOST}" "docker network create '${DOCKER_NETWORK}'" \
            || log_fatal "Falha ao criar rede Docker."
    else
        log_ok "Rede Docker '${DOCKER_NETWORK}': ok"
    fi
}

_check_existing_container() {
    # verifica container ATIVO
    local active
    active=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "docker ps --format '{{.Names}}' | grep -cx '^${CONTAINER_NAME}$' 2>/dev/null || echo 0")

    # verifica container INATIVO (parado ou criado)
    local inactive
    inactive=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "docker ps -a --format '{{.Names}}' | grep -cx '^${CONTAINER_NAME}$' 2>/dev/null || echo 0")

    if [[ "$active" -gt 0 ]]; then
        log_warn "Container '${CONTAINER_NAME}' está ATIVO. Será feito UPDATE."
        _show_container_info
        read -rp "Confirmar update do container? [s/N]: " confirm
        [[ "$confirm" =~ ^[sS]$ ]] || log_fatal "Deploy cancelado pelo usuário."
        _stop_and_remove_container
    elif [[ "$inactive" -gt 0 ]]; then
        log_warn "Container '${CONTAINER_NAME}' existe mas está INATIVO. Removendo para recriar."
        _stop_and_remove_container
    else
        log_info "Nenhum container '${CONTAINER_NAME}' existente. Criando novo."
    fi
}

_show_container_info() {
    log_info "Info do container atual:"
    ssh "${VPS_USER}@${VPS_HOST}" \
        "docker inspect '${CONTAINER_NAME}' --format 'Imagem: {{.Config.Image}} | Status: {{.State.Status}} | Criado: {{.Created}}' 2>/dev/null" || true
}

_stop_and_remove_container() {
    log_info "Parando container '${CONTAINER_NAME}'..."
    ssh "${VPS_USER}@${VPS_HOST}" "docker stop '${CONTAINER_NAME}' 2>/dev/null || true"

    log_info "Removendo container '${CONTAINER_NAME}'..."
    ssh "${VPS_USER}@${VPS_HOST}" "docker rm '${CONTAINER_NAME}' 2>/dev/null || true"
    log_ok "Container removido."
}

_build_image() {
    local image_tag="${CONTAINER_NAME}:latest"
    log_step "Build da imagem: ${image_tag}"

    ssh "${VPS_USER}@${VPS_HOST}" \
        "docker build -t '${image_tag}' '${VPS_PROJECT_PATH}'" \
        || log_fatal "Falha no build da imagem Docker. Verifique o Dockerfile."

    log_ok "Imagem '${image_tag}' construída."
}

_run_container() {
    local image_tag="${CONTAINER_NAME}:latest"
    local env_file="${VPS_PROJECT_PATH}/.env"
    local env_flag=""

    # verifica se existe .env no projeto
    if ssh "${VPS_USER}@${VPS_HOST}" "test -f '${env_file}'"; then
        env_flag="--env-file '${env_file}'"
        log_info "Arquivo .env encontrado — será carregado no container."
    fi

    log_step "Iniciando container '${CONTAINER_NAME}' na porta ${CONTAINER_PORT}..."

    ssh "${VPS_USER}@${VPS_HOST}" \
        "docker run -d \
            --name '${CONTAINER_NAME}' \
            --network '${DOCKER_NETWORK}' \
            --restart unless-stopped \
            -p '${CONTAINER_PORT}:$(state_get CONTAINER_INTERNAL_PORT || echo 80)' \
            ${env_flag} \
            '${image_tag}'" \
        || log_fatal "Falha ao iniciar o container '${CONTAINER_NAME}'."

    # aguarda container estabilizar
    sleep 3

    local status
    status=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "docker inspect '${CONTAINER_NAME}' --format '{{.State.Status}}' 2>/dev/null")

    if [[ "$status" != "running" ]]; then
        log_error "Container '${CONTAINER_NAME}' não está rodando (status: ${status})."
        log_info "Últimos logs do container:"
        ssh "${VPS_USER}@${VPS_HOST}" "docker logs --tail 30 '${CONTAINER_NAME}' 2>&1" || true
        log_fatal "Container falhou ao iniciar."
    fi
}
