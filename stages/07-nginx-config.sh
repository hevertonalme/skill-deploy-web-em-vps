#!/bin/bash
# Etapa 07 — Gera e aplica configuração Nginx para o domínio

NGINX_TEMPLATE="${SKILL_ROOT}/templates/nginx-site.conf"
NGINX_SITES_AVAILABLE="/etc/nginx/sites-available"
NGINX_SITES_ENABLED="/etc/nginx/sites-enabled"

stage_nginx_config() {
    log_section "ETAPA 07 — CONFIGURAÇÃO NGINX"
    state_save_stage "07-nginx-config"

    _generate_nginx_conf
    _apply_nginx_conf
    _enable_nginx_site
    _reload_nginx

    log_ok "Nginx configurado para '${DOMAIN}' → porta ${CONTAINER_PORT}"
}

_generate_nginx_conf() {
    log_step "Gerando config Nginx para '${DOMAIN}'..."

    if [[ ! -f "$NGINX_TEMPLATE" ]]; then
        log_fatal "Template Nginx não encontrado: ${NGINX_TEMPLATE}"
    fi

    # gera config localmente a partir do template
    local tmp_conf
    tmp_conf=$(mktemp /tmp/nginx-XXXXXX.conf)

    sed \
        -e "s|{{DOMAIN}}|${DOMAIN}|g" \
        -e "s|{{CONTAINER_PORT}}|${CONTAINER_PORT}|g" \
        -e "s|{{PROJECT_NAME}}|${PROJECT_NAME}|g" \
        "$NGINX_TEMPLATE" > "$tmp_conf"

    log_info "Config gerada localmente em: ${tmp_conf}"

    # copia para a VPS
    scp "$tmp_conf" "${VPS_USER}@${VPS_HOST}:/tmp/nginx-${DOMAIN}.conf" \
        || log_fatal "Falha ao enviar config para VPS."

    rm -f "$tmp_conf"
    log_ok "Config enviada para VPS."
}

_apply_nginx_conf() {
    local target="${NGINX_SITES_AVAILABLE}/${DOMAIN}"

    # se já existia config do mesmo domínio, faz backup
    local existing
    existing=$(state_get "NGINX_EXISTING_CONF")
    if [[ "$existing" == "true" ]]; then
        log_info "Fazendo backup da config anterior..."
        ssh "${VPS_USER}@${VPS_HOST}" \
            "sudo cp '${target}' '${target}.bak.$(date +%Y%m%d%H%M%S)' 2>/dev/null || true"
    fi

    # move config para sites-available
    ssh "${VPS_USER}@${VPS_HOST}" \
        "sudo mv '/tmp/nginx-${DOMAIN}.conf' '${target}'" \
        || log_fatal "Falha ao mover config para sites-available."

    # testa sintaxe ANTES de qualquer reload
    log_info "Validando nova config com nginx -t..."
    local result
    result=$(ssh "${VPS_USER}@${VPS_HOST}" "sudo nginx -t 2>&1")

    if ! echo "$result" | grep -q "syntax is ok"; then
        log_error "Configuração gerada inválida:"
        echo "$result"
        # restaura backup se existir
        ssh "${VPS_USER}@${VPS_HOST}" \
            "sudo mv '${target}.bak.'* '${target}' 2>/dev/null || sudo rm -f '${target}'" || true
        log_fatal "Config inválida revertida. Nginx não foi alterado."
    fi

    log_ok "Config validada pelo Nginx."
}

_enable_nginx_site() {
    local src="${NGINX_SITES_AVAILABLE}/${DOMAIN}"
    local dst="${NGINX_SITES_ENABLED}/${DOMAIN}"

    # remove symlink antigo se existir
    ssh "${VPS_USER}@${VPS_HOST}" "sudo rm -f '${dst}' 2>/dev/null || true"

    # cria symlink
    ssh "${VPS_USER}@${VPS_HOST}" "sudo ln -s '${src}' '${dst}'" \
        || log_fatal "Falha ao criar symlink em sites-enabled."

    log_ok "Site habilitado: ${DOMAIN}"
}

_reload_nginx() {
    log_info "Recarregando Nginx..."
    ssh "${VPS_USER}@${VPS_HOST}" "sudo systemctl reload nginx" \
        || log_fatal "Falha ao recarregar Nginx."
    log_ok "Nginx recarregado com sucesso."
}
