#!/bin/bash
# Etapa 05 — Validação do Nginx: estado atual, conflitos de domínio e porta

stage_nginx_check() {
    log_section "ETAPA 05 — VALIDAÇÃO NGINX"
    state_save_stage "05-nginx-check"

    _check_nginx_running
    _check_nginx_config_valid
    _check_domain_conflict
    _check_port_conflict

    log_ok "Nginx validado — sem conflitos detectados."
}

_check_nginx_running() {
    local status
    status=$(vps "systemctl is-active nginx 2>/dev/null" || true)

    if [[ "$status" == "active" ]]; then
        log_ok "Nginx: ativo"
    elif [[ "$DRY_RUN" == "true" ]]; then
        log_warn "[dry-run] Nginx não está ativo (status: ${status}). Seria iniciado."
    else
        log_warn "Nginx não está ativo (status: ${status}). Tentando iniciar..."
        vps "sudo -n systemctl start nginx" || log_fatal "Não foi possível iniciar o Nginx."
        log_ok "Nginx iniciado."
    fi
}

_check_nginx_config_valid() {
    log_info "Testando configuração atual do Nginx..."
    local result
    if result=$(vps "sudo -n nginx -t 2>&1"); then
        log_ok "Configuração Nginx atual: válida"
    else
        log_error "Configuração atual do Nginx está com erro:"
        echo "$result"
        log_fatal "Corrija a configuração do Nginx antes de continuar."
    fi
}

# arquivos de config ativos que citam um padrão (ignora backups e o arquivo deste domínio)
_nginx_files_matching() {
    local pattern="$1"
    vps "bash -s -- '${DOMAIN}'" <<REMOTE || true
grep -rlE '${pattern}' /etc/nginx/sites-available/ /etc/nginx/sites-enabled/ /etc/nginx/conf.d/ 2>/dev/null \
    | xargs -r readlink -f | sort -u \
    | grep -vE '\.(bak|old|orig|save)([.-]|\$)|~\$' \
    | grep -vx "/etc/nginx/sites-available/\$1" || true
REMOTE
}

_check_domain_conflict() {
    log_info "Verificando se '${DOMAIN}' já tem configuração Nginx..."

    if vps "test -f '${NGINX_CONF}'"; then
        log_info "Já existe config deste domínio (${NGINX_CONF}) — será atualizada, com backup."
        state_set "NGINX_EXISTING_CONF" "true"
    else
        state_set "NGINX_EXISTING_CONF" "false"
    fi

    # o domínio (ou www.) como nome exato em server_name, em OUTRO arquivo = conflito
    local d="${DOMAIN//./\\.}"
    local others
    others=$(_nginx_files_matching "server_name[^;]*[[:space:]](www\\.)?${d}([[:space:];]|\$)")

    if [[ -n "$others" ]]; then
        log_error "O domínio '${DOMAIN}' já está configurado em outro(s) arquivo(s):"
        echo "$others" | sed 's/^/  /'
        log_fatal "Não é possível continuar: o domínio já pertence a outro site. Remova ou renomeie esse arquivo."
    fi
    log_ok "Domínio '${DOMAIN}': sem conflito com outros sites"
}

_check_port_conflict() {
    log_info "Verificando se a porta ${CONTAINER_PORT} já é usada por outro site no Nginx..."

    local others
    others=$(_nginx_files_matching "proxy_pass[[:space:]]+https?://[^;/]*:${CONTAINER_PORT}([/;[:space:]]|\$)")

    if [[ -n "$others" ]]; then
        log_error "Porta ${CONTAINER_PORT} já usada no Nginx por: ${others}"
        log_fatal "Conflito de porta no Nginx. Libere a porta ou remova a config antiga."
    fi
    log_ok "Porta ${CONTAINER_PORT}: livre no Nginx"
}
