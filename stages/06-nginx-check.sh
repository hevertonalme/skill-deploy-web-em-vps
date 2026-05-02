#!/bin/bash
# Etapa 06 — Validação do Nginx: estado atual, conflitos de domínio e porta

stage_nginx_check() {
    log_section "ETAPA 06 — VALIDAÇÃO NGINX"
    state_save_stage "06-nginx-check"

    _check_nginx_running
    _check_nginx_config_valid
    _check_domain_conflict
    _check_port_conflict

    log_ok "Nginx validado — sem conflitos detectados."
}

_check_nginx_running() {
    local status
    status=$(ssh "${VPS_USER}@${VPS_HOST}" "sudo systemctl is-active nginx 2>/dev/null")

    if [[ "$status" != "active" ]]; then
        log_warn "Nginx não está ativo (status: ${status}). Tentando iniciar..."
        ssh "${VPS_USER}@${VPS_HOST}" "sudo systemctl start nginx 2>/dev/null" \
            || log_fatal "Não foi possível iniciar o Nginx."
        log_ok "Nginx iniciado."
    else
        log_ok "Nginx: ativo"
    fi
}

_check_nginx_config_valid() {
    log_info "Testando configuração atual do Nginx..."
    local result
    result=$(ssh "${VPS_USER}@${VPS_HOST}" "sudo nginx -t 2>&1")

    if echo "$result" | grep -q "syntax is ok"; then
        log_ok "Configuração Nginx atual: válida"
    else
        log_error "Configuração atual do Nginx está com erro:"
        echo "$result"
        log_fatal "Corrija a configuração do Nginx antes de continuar."
    fi
}

_check_domain_conflict() {
    log_info "Verificando se '${DOMAIN}' já tem configuração Nginx..."

    local existing_files
    existing_files=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "grep -rl 'server_name.*${DOMAIN}' /etc/nginx/sites-available/ 2>/dev/null")

    if [[ -n "$existing_files" ]]; then
        log_warn "Domínio '${DOMAIN}' já referenciado nos seguintes arquivos:"
        echo "$existing_files"

        # verifica se é do mesmo projeto (update) ou de outro (conflito)
        local same_project
        same_project=$(echo "$existing_files" | grep -c "${DOMAIN}$" || true)

        if [[ "$same_project" -gt 0 ]]; then
            log_info "O arquivo pertence a este projeto — será sobrescrito no update."
            state_set "NGINX_EXISTING_CONF" "true"
        else
            log_error "O domínio '${DOMAIN}' está configurado em outro arquivo!"
            log_error "Arquivo conflitante: ${existing_files}"
            log_fatal "Não é possível continuar: o domínio já pertence a outro projeto."
        fi
    else
        log_ok "Domínio '${DOMAIN}': livre para uso"
        state_set "NGINX_EXISTING_CONF" "false"
    fi
}

_check_port_conflict() {
    log_info "Verificando se porta ${CONTAINER_PORT} já está referenciada no Nginx..."

    local port_in_use
    port_in_use=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "grep -rl 'proxy_pass.*:${CONTAINER_PORT}' /etc/nginx/sites-available/ 2>/dev/null")

    if [[ -n "$port_in_use" ]]; then
        log_error "Porta ${CONTAINER_PORT} já usada no Nginx pelo arquivo: ${port_in_use}"
        log_fatal "Conflito de porta no Nginx. A etapa 04 deve retornar uma porta diferente."
    else
        log_ok "Porta ${CONTAINER_PORT}: não referenciada em nenhuma config Nginx"
    fi
}
