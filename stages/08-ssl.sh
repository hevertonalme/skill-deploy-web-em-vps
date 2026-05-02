#!/bin/bash
# Etapa 08 — SSL com Certbot: verifica cert existente, emite se necessário

stage_ssl() {
    log_section "ETAPA 08 — SSL / CERTBOT"
    state_save_stage "08-ssl"

    _check_certbot_installed
    _check_existing_cert
    _ensure_renewal_cron
}

_check_certbot_installed() {
    if ! ssh "${VPS_USER}@${VPS_HOST}" "command -v certbot" &>/dev/null; then
        log_error "Certbot não encontrado na VPS."
        log_info "Instale com: sudo apt install certbot python3-certbot-nginx"
        log_fatal "Certbot necessário para emissão de certificado SSL."
    fi
    log_ok "Certbot: disponível"
}

_check_existing_cert() {
    local cert_path="/etc/letsencrypt/live/${DOMAIN}"

    # verifica se cert existe
    local cert_exists
    cert_exists=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "sudo test -d '${cert_path}' && echo yes || echo no")

    if [[ "$cert_exists" == "yes" ]]; then
        log_info "Certificado existente encontrado para '${DOMAIN}'."
        _validate_existing_cert
    else
        log_info "Nenhum certificado para '${DOMAIN}'. Emitindo..."
        _issue_cert
    fi
}

_validate_existing_cert() {
    local cert_path="/etc/letsencrypt/live/${DOMAIN}"

    # verifica para qual domínio o cert foi emitido
    local cert_domain
    cert_domain=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "sudo openssl x509 -noout -subject -in '${cert_path}/cert.pem' 2>/dev/null | grep -oP 'CN=\K[^,]+'")

    if [[ "$cert_domain" != "$DOMAIN" ]]; then
        log_error "Certificado em '${cert_path}' foi emitido para '${cert_domain}', não para '${DOMAIN}'!"
        log_fatal "Conflito de certificado SSL. Não é possível sobrepor cert de outro domínio."
    fi

    # verifica validade
    local expiry
    expiry=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "sudo openssl x509 -noout -enddate -in '${cert_path}/cert.pem' 2>/dev/null | cut -d= -f2")

    local expiry_epoch
    expiry_epoch=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "sudo openssl x509 -noout -enddate -in '${cert_path}/cert.pem' 2>/dev/null | cut -d= -f2 | date -d - +%s 2>/dev/null || echo 0")

    local now_epoch
    now_epoch=$(date +%s)
    local days_left=$(( (expiry_epoch - now_epoch) / 86400 ))

    if [[ $days_left -lt 30 ]]; then
        log_warn "Certificado expira em ${days_left} dia(s) (${expiry}). Renovando..."
        ssh "${VPS_USER}@${VPS_HOST}" \
            "sudo certbot renew --cert-name '${DOMAIN}' --nginx --non-interactive 2>&1" \
            || log_fatal "Falha na renovação do certificado."
        log_ok "Certificado renovado."
    else
        log_ok "Certificado válido por mais ${days_left} dia(s) (expira: ${expiry})"
    fi
}

_issue_cert() {
    # verifica dns antes de chamar certbot (rate limit)
    local resolved_ip
    resolved_ip=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "dig +short '${DOMAIN}' 2>/dev/null | head -1 || nslookup '${DOMAIN}' 2>/dev/null | awk '/^Address: / { print \$2 }' | tail -1")

    if [[ "$resolved_ip" != "$VPS_HOST" ]]; then
        log_warn "DNS de '${DOMAIN}' resolve para '${resolved_ip}', VPS é '${VPS_HOST}'."
        log_warn "Se o DNS não propagar, o certbot falhará e pode consumir tentativas (rate limit)."
        read -rp "Continuar mesmo assim? [s/N]: " confirm
        [[ "$confirm" =~ ^[sS]$ ]] || log_fatal "SSL cancelado pelo usuário. Configure o DNS e rode novamente."
    fi

    log_info "Emitindo certificado para '${DOMAIN}'..."
    ssh "${VPS_USER}@${VPS_HOST}" \
        "sudo certbot --nginx -d '${DOMAIN}' --non-interactive --agree-tos -m '${SSL_EMAIL}' 2>&1" \
        || log_fatal "Certbot falhou ao emitir certificado para '${DOMAIN}'."

    log_ok "Certificado SSL emitido para '${DOMAIN}'."
}

_ensure_renewal_cron() {
    # verifica se o cron/timer do certbot está ativo
    local timer_status
    timer_status=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "sudo systemctl is-active certbot.timer 2>/dev/null || echo inactive")

    if [[ "$timer_status" == "active" ]]; then
        log_ok "Renovação automática (certbot.timer): ativa"
    else
        log_warn "certbot.timer não está ativo. Verificando cron..."

        local cron_entry
        cron_entry=$(ssh "${VPS_USER}@${VPS_HOST}" \
            "sudo crontab -l 2>/dev/null | grep -c certbot || echo 0")

        if [[ "$cron_entry" -gt 0 ]]; then
            log_ok "Renovação automática via cron: configurada"
        else
            log_warn "Renovação automática não configurada. Adicionando ao cron..."
            ssh "${VPS_USER}@${VPS_HOST}" \
                "(sudo crontab -l 2>/dev/null; echo '0 3 * * * certbot renew --quiet --nginx') | sudo crontab -" \
                || log_warn "Não foi possível adicionar ao cron. Configure manualmente."
            log_ok "Cron de renovação adicionado (diário às 03:00)."
        fi
    fi
}
