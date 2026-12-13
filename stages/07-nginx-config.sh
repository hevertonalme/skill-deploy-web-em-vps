#!/bin/bash
# Etapa 07 — Gera e aplica a configuração Nginx do domínio
# Domínio novo: aplica primeiro a config só HTTP (o certificado ainda não existe);
# a etapa 08 emite o certificado e reaplica a config completa com HTTPS.

NGINX_TEMPLATE_SSL="${SKILL_ROOT}/templates/nginx-site.conf"
NGINX_TEMPLATE_HTTP="${SKILL_ROOT}/templates/nginx-site-http.conf"
NGINX_BACKUP_DIR="/etc/nginx/deploy-backups"
CLIENT_MAX_BODY_SIZE="${CLIENT_MAX_BODY_SIZE:-20m}"

stage_nginx_config() {
    log_section "ETAPA 07 — CONFIGURAÇÃO NGINX"
    state_save_stage "07-nginx-config"

    _nginx_detect_features
    _nginx_install_shared_snippets

    if vps "sudo -n test -f '/etc/letsencrypt/live/${DOMAIN}/fullchain.pem'"; then
        log_info "Certificado já existe — aplicando config completa (HTTPS)."
        nginx_apply_template "$NGINX_TEMPLATE_SSL"
    else
        log_info "Ainda sem certificado — aplicando config HTTP (o HTTPS entra na etapa 08)."
        nginx_apply_template "$NGINX_TEMPLATE_HTTP"
    fi

    log_ok "Nginx configurado para '${DOMAIN}' → 127.0.0.1:${CONTAINER_PORT}"
}

# nomes do server_name (com ou sem www)
server_names() {
    if [[ "$INCLUDE_WWW" == "true" ]]; then echo "${DOMAIN} www.${DOMAIN}"; else echo "$DOMAIN"; fi
}

# descobre o que a VPS suporta, para gerar config que o nginx dela aceita
_nginx_detect_features() {
    local report
    report=$(vps 'bash -s' <<'REMOTE' || true
v=$(nginx -v 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
echo "version=${v}"
[ -f /proc/net/if_inet6 ] && echo "ipv6=yes" || echo "ipv6=no"
[ -f /etc/letsencrypt/options-ssl-nginx.conf ] && [ -f /etc/letsencrypt/ssl-dhparams.pem ] \
    && echo "le_opts=yes" || echo "le_opts=no"
REMOTE
)
    local version
    version=$(grep '^version=' <<<"$report" | cut -d= -f2)
    # "http2 on;" existe a partir do nginx 1.25.1
    if [[ -n "$version" ]] && [[ "$(printf '%s\n1.25.1\n' "$version" | sort -V | head -1)" == "1.25.1" ]]; then
        NGINX_HTTP2=yes
    else
        NGINX_HTTP2=no
    fi
    NGINX_IPV6=$(grep '^ipv6=' <<<"$report" | cut -d= -f2)
    NGINX_LE_OPTS=$(grep '^le_opts=' <<<"$report" | cut -d= -f2)
    log_info "Nginx ${version:-?} | http2: ${NGINX_HTTP2} | ipv6: ${NGINX_IPV6:-no}"
}

# snippet de proxy + map de WebSocket, compartilhados por todos os sites (idempotente)
_nginx_install_shared_snippets() {
    vps_copy "${SKILL_ROOT}/templates/deploy-proxy.conf"         "/tmp/deploy-proxy.conf" \
        && vps_copy "${SKILL_ROOT}/templates/deploy-websocket-map.conf" "/tmp/deploy-websocket-map.conf" \
        || log_fatal "Falha ao enviar snippets do nginx para a VPS."
    vps "sudo -n install -D -m 644 /tmp/deploy-proxy.conf /etc/nginx/snippets/deploy-proxy.conf \
      && sudo -n install -D -m 644 /tmp/deploy-websocket-map.conf /etc/nginx/conf.d/deploy-websocket-map.conf \
      && rm -f /tmp/deploy-proxy.conf /tmp/deploy-websocket-map.conf" \
        || log_fatal "Falha ao instalar snippets do nginx."
}

# renderiza o template, aplica com backup, testa (nginx -t) e recarrega; reverte se falhar
nginx_apply_template() {
    local template="$1"
    [[ -f "$template" ]] || log_fatal "Template Nginx não encontrado: ${template}"
    log_step "Gerando config Nginx a partir de $(basename "$template")..."

    local tmp_conf
    tmp_conf=$(mktemp "${TMPDIR:-/tmp}/nginx-XXXXXX.conf")

    local strip=()
    [[ "$NGINX_HTTP2"   == "yes" ]] || strip+=(-e '/# @http2/d')
    [[ "$NGINX_IPV6"    == "yes" ]] || strip+=(-e '/# @ipv6/d')
    [[ "$NGINX_LE_OPTS" == "yes" ]] || strip+=(-e '/# @optional/d')

    sed \
        -e "s|{{DOMAIN}}|${DOMAIN}|g" \
        -e "s|{{SERVER_NAMES}}|$(server_names)|g" \
        -e "s|{{CONTAINER_PORT}}|${CONTAINER_PORT}|g" \
        -e "s|{{PROJECT_NAME}}|${PROJECT_NAME}|g" \
        -e "s|{{DEPLOY_SHA}}|${DEPLOY_SHA:0:12}|g" \
        -e "s|{{CLIENT_MAX_BODY_SIZE}}|${CLIENT_MAX_BODY_SIZE}|g" \
        "${strip[@]}" \
        -e 's/[[:space:]]*# @[a-z0-9]*$//' \
        "$template" > "$tmp_conf"

    if grep -q '{{' "$tmp_conf"; then
        rm -f "$tmp_conf"
        log_fatal "Template com variável não substituída: $(grep -o '{{[A-Z_]*}}' "$template" | sort -u | tr '\n' ' ')"
    fi

    local remote_tmp="/tmp/deploy-nginx-${DOMAIN}.conf"
    vps_copy "$tmp_conf" "$remote_tmp" || { rm -f "$tmp_conf"; log_fatal "Falha ao enviar config para VPS."; }
    rm -f "$tmp_conf"

    local output
    if ! output=$(vps "bash -s -- '${DOMAIN}' '${remote_tmp}' '${NGINX_BACKUP_DIR}'" <<'REMOTE' 2>&1
set -u
domain="$1"; new="$2"; backup_dir="$3"
target="/etc/nginx/sites-available/${domain}"
link="/etc/nginx/sites-enabled/${domain}"
backup=""

if [ -f "$target" ]; then
    sudo -n mkdir -p "$backup_dir"
    backup="${backup_dir}/${domain}.$(date +%Y%m%d-%H%M%S-%N)"
    sudo -n cp -p "$target" "$backup"
    # mantém só os 5 backups mais recentes deste domínio
    ls -1t "${backup_dir}/${domain}".* 2>/dev/null | tail -n +6 | xargs -r sudo -n rm -f
    echo "backup: ${backup}"
fi

had_link=no; [ -L "$link" ] && had_link=yes
sudo -n install -m 644 "$new" "$target" && rm -f "$new"
sudo -n ln -sfn "$target" "$link"

if ! sudo -n nginx -t 2>&1; then
    echo "nginx -t falhou — revertendo"
    if [ -n "$backup" ]; then
        sudo -n cp -p "$backup" "$target"
    else
        sudo -n rm -f "$target"
        [ "$had_link" = no ] && sudo -n rm -f "$link"
    fi
    exit 1
fi
sudo -n systemctl reload nginx
REMOTE
    ); then
        log_error "Configuração gerada inválida. Saída da VPS:"
        echo "$output"
        log_fatal "Config revertida. O Nginx continua com a configuração anterior."
    fi

    local backup
    backup=$(grep '^backup:' <<<"$output" | cut -d' ' -f2- || true)
    [[ -n "$backup" ]] && log_info "Backup da config anterior: ${backup}"
    NGINX_APPLIED_TEMPLATE="$template"
    log_ok "Config validada (nginx -t) e Nginx recarregado."
}
