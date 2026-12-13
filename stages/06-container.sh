#!/bin/bash
# Etapa 06 — Container Docker: build ANTES de parar o antigo, troca rápida e rollback automático

DOCKER_NETWORK="${DOCKER_NETWORK:-deploy-net}"
HEALTH_TIMEOUT="${HEALTH_TIMEOUT:-40}"

stage_container() {
    log_section "ETAPA 06 — CONTAINER DOCKER"
    state_save_stage "06-container"

    _ensure_docker_network
    _check_existing_container
    _build_image          # o site antigo continua no ar durante o build
    _swap_container       # para o antigo, sobe o novo, testa; se falhar, volta o antigo

    log_ok "Container '${CONTAINER_NAME}' em execução: 127.0.0.1:${CONTAINER_PORT} → ${CONTAINER_INTERNAL_PORT}"
    state_set "CONTAINER_RUNNING" "true"
}

_ensure_docker_network() {
    if vps "docker network inspect '${DOCKER_NETWORK}' >/dev/null 2>&1"; then
        log_ok "Rede Docker '${DOCKER_NETWORK}': ok"
    else
        log_info "Criando rede Docker '${DOCKER_NETWORK}'..."
        vps "docker network create '${DOCKER_NETWORK}' >/dev/null" || log_fatal "Falha ao criar rede Docker."
    fi
}

_check_existing_container() {
    local status
    status=$(vps "docker inspect '${CONTAINER_NAME}' --format '{{.State.Status}}' 2>/dev/null" || true)
    export EXISTING_CONTAINER_STATUS="$status"

    case "$status" in
        "")
            log_info "Nenhum container '${CONTAINER_NAME}' existente. Criando novo." ;;
        running)
            log_warn "Container '${CONTAINER_NAME}' está ATIVO. Será feito UPDATE (com rollback se falhar)."
            vps "docker inspect '${CONTAINER_NAME}' --format 'Imagem: {{.Config.Image}} | Commit: {{index .Config.Labels \"deploy.sha\"}} | Criado: {{.Created}}' 2>/dev/null" || true
            confirm "Confirmar update do container?" || log_fatal "Deploy cancelado pelo usuário." ;;
        *)
            log_warn "Container '${CONTAINER_NAME}' existe mas está '${status}'. Será recriado." ;;
    esac
}

_build_image() {
    local sha_tag="${CONTAINER_NAME}:${DEPLOY_SHA:0:12}"
    log_step "Build da imagem: ${sha_tag} (o site atual continua no ar)"

    if ! vps "docker build --pull -t '${sha_tag}' -t '${CONTAINER_NAME}:latest' \
            --label 'deploy.sha=${DEPLOY_SHA}' '${VPS_PROJECT_PATH}'"; then
        log_fatal "Falha no build da imagem Docker. Nada foi alterado no site atual."
    fi
    export IMAGE_TAG="$sha_tag"
    log_ok "Imagem '${sha_tag}' construída."
}

_run_new_container() {
    local env_flag=""
    if vps "test -f '${VPS_PROJECT_PATH}/.env'"; then
        env_flag="--env-file '${VPS_PROJECT_PATH}/.env'"
        log_info "Arquivo .env encontrado — será carregado no container."
    fi

    # 127.0.0.1: o app só é acessível pelo nginx (o Docker ignora o firewall ufw em 0.0.0.0)
    vps "docker run -d \
        --name '${CONTAINER_NAME}' \
        --network '${DOCKER_NETWORK}' \
        --restart unless-stopped \
        --label 'deploy.sha=${DEPLOY_SHA}' \
        --label 'deploy.domain=${DOMAIN}' \
        -p '127.0.0.1:${CONTAINER_PORT}:${CONTAINER_INTERNAL_PORT}' \
        ${env_flag} \
        '${IMAGE_TAG}' >/dev/null"
}

_swap_container() {
    local had_old=false
    if [[ -n "$EXISTING_CONTAINER_STATUS" ]]; then
        had_old=true
        log_info "Parando container antigo (guardado como '${CONTAINER_NAME}-old' para rollback)..."
        vps "docker rm -f '${CONTAINER_NAME}-old' >/dev/null 2>&1; \
             docker stop '${CONTAINER_NAME}' >/dev/null 2>&1; \
             docker rename '${CONTAINER_NAME}' '${CONTAINER_NAME}-old'" \
            || log_fatal "Não foi possível parar o container antigo."
    fi

    log_step "Iniciando container '${CONTAINER_NAME}' (127.0.0.1:${CONTAINER_PORT} → ${CONTAINER_INTERNAL_PORT})..."
    if _run_new_container && _wait_healthy; then
        if [[ "$had_old" == true ]]; then
            vps "docker rm '${CONTAINER_NAME}-old' >/dev/null 2>&1" || true
            log_ok "Container antigo removido."
        fi
        # limpa imagens antigas deste projeto, mantendo as 3 mais recentes para rollback manual
        vps "docker images '${CONTAINER_NAME}' --format '{{.Tag}}' | grep -vx latest | tail -n +4 \
             | xargs -r -I{} docker rmi '${CONTAINER_NAME}:{}' >/dev/null 2>&1" || true
        return 0
    fi

    # falhou: mostra o motivo e restaura a versão anterior
    log_error "O novo container não ficou saudável."
    log_info "Últimos logs do novo container:"
    vps "docker logs --tail 30 '${CONTAINER_NAME}' 2>&1" || true
    vps "docker rm -f '${CONTAINER_NAME}' >/dev/null 2>&1" || true

    if [[ "$had_old" == true ]]; then
        log_warn "Fazendo ROLLBACK para a versão anterior..."
        if vps "docker rename '${CONTAINER_NAME}-old' '${CONTAINER_NAME}' && docker start '${CONTAINER_NAME}' >/dev/null"; then
            log_ok "Rollback concluído: a versão anterior voltou ao ar."
        else
            log_error "Rollback falhou! Verifique na VPS: docker ps -a | grep ${CONTAINER_NAME}"
        fi
    fi
    log_fatal "Container falhou ao iniciar."
}

# código HTTP visto de dentro da VPS (curl ou wget); "no-client" se nenhum existir
_remote_http_code() {
    vps "bash -s -- '$1'" <<'REMOTE' || true
if command -v curl >/dev/null; then
    curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$1" 2>/dev/null || true
elif command -v wget >/dev/null; then
    wget -q -S -O /dev/null -T 3 -t 1 "$1" 2>&1 | awk '/HTTP\//{c=$2} END{print c}'
else
    echo no-client
fi
REMOTE
}

# espera o container ficar "running" E responder HTTP na porta (qualquer código conta)
_wait_healthy() {
    local waited=0 status code
    while (( waited < HEALTH_TIMEOUT )); do
        sleep 2
        waited=$((waited + 2))
        status=$(vps "docker inspect '${CONTAINER_NAME}' --format '{{.State.Status}}' 2>/dev/null" || true)
        if [[ "$status" == "exited" || "$status" == "dead" ]]; then
            log_error "Container parou (status: ${status})."
            return 1
        fi
        [[ "$status" == "running" ]] || continue
        code=$(_remote_http_code "http://127.0.0.1:${CONTAINER_PORT}/")
        if [[ "$code" =~ ^[1-5][0-9][0-9]$ ]]; then
            log_ok "App respondeu HTTP ${code} em ${waited}s."
            return 0
        fi
        if [[ "$code" == "no-client" ]]; then
            log_warn "VPS sem curl/wget: só foi possível checar que o container está 'running'."
            return 0
        fi
    done
    log_error "App não respondeu em 127.0.0.1:${CONTAINER_PORT} após ${HEALTH_TIMEOUT}s."
    log_info "Confira se o app escuta em 0.0.0.0:${CONTAINER_INTERNAL_PORT} dentro do container (ou use --port)."
    return 1
}
