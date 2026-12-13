#!/bin/bash
# Etapa 08 — SSL com Certbot: emite/expande/renova o certificado e ativa o HTTPS no nginx

stage_ssl() {
    log_section "ETAPA 08 — SSL / CERTBOT"
    state_save_stage "08-ssl"

    local cert="/etc/letsencrypt/live/${DOMAIN}/cert.pem"

    if vps "sudo -n test -f '${cert}'"; then
        log_info "Certificado existente encontrado para '${DOMAIN}'."
        _ssl_check_existing "$cert" || return 0
    else
        log_info "Nenhum certificado para '${DOMAIN}'. Emitindo..."
        _ssl_issue || return 0
    fi

    # com o certificado garantido, ativa a config completa (HTTPS + redirect),
    # a não ser que a etapa 07 já tenha aplicado essa config e nada mudou no certificado
    if [[ "${NGINX_APPLIED_TEMPLATE:-}" != "$NGINX_TEMPLATE_SSL" || "${CERT_CHANGED:-false}" == "true" ]]; then
        nginx_apply_template "$NGINX_TEMPLATE_SSL"
    else
        log_ok "Config HTTPS já aplicada na etapa 07."
    fi
    _ensure_renewal
    state_set "SSL_OK" "true"
}

# confere se o certificado cobre todos os nomes e se não está perto de vencer
_ssl_check_existing() {
    local cert="$1"
    local sans missing=()
    sans=$(vps "sudo -n openssl x509 -noout -text -in '${cert}'" 2>/dev/null \
        | grep -oE 'DNS:[^,[:space:]]+' | cut -d: -f2 || true)

    local name
    for name in $(server_names); do
        grep -qx "$name" <<<"$sans" || missing+=("$name")
    done

    if [[ ${#missing[@]} -gt 0 ]]; then
        log_warn "O certificado não cobre: ${missing[*]} (cobre: $(echo "$sans" | tr '\n' ' '))"
        log_info "Expandindo o certificado para incluir todos os nomes..."
        _ssl_issue --expand || return 1
        return 0
    fi

    # -checkend: falha se vence nos próximos 30 dias
    if vps "sudo -n openssl x509 -noout -checkend 2592000 -in '${cert}'" >/dev/null 2>&1; then
        local expiry
        expiry=$(vps "sudo -n openssl x509 -noout -enddate -in '${cert}'" | cut -d= -f2)
        log_ok "Certificado válido (expira: ${expiry}) e cobre: $(server_names)"
    else
        log_warn "Certificado vence em menos de 30 dias. Renovando..."
        vps "sudo -n certbot renew --cert-name '${DOMAIN}' --non-interactive --quiet \
             --deploy-hook 'systemctl reload nginx'" \
            || log_fatal "Falha na renovação do certificado."
        log_ok "Certificado renovado."
    fi
}

# emite o certificado (sem mexer na config do nginx: --certonly). Retorna 1 se foi pulado.
_ssl_issue() {
    local extra=("$@")

    # DNS errado = desafio falha e gasta tentativa no limite do Let's Encrypt
    local name ip bad=()
    for name in $(server_names); do
        ip=$(resolve_ipv4 "$name")
        [[ "$ip" == "${VPS_IP:-$VPS_HOST}" ]] || bad+=("${name}→${ip:-sem DNS}")
    done
    if [[ ${#bad[@]} -gt 0 ]]; then
        log_warn "DNS não aponta para a VPS (${VPS_IP:-$VPS_HOST}): ${bad[*]}"
        log_warn "O certbot vai falhar e consumir tentativas do limite do Let's Encrypt."
        if [[ "$ASSUME_YES" == "true" ]]; then
            log_warn "Modo --yes: SSL PULADO. O site fica só em HTTP até o DNS propagar; rode o deploy de novo depois."
            state_set "SSL_SKIPPED" "true"
            return 1
        fi
        confirm "Tentar emitir mesmo assim?" || {
            log_warn "SSL pulado. O site fica só em HTTP. Configure o DNS e rode o deploy de novo."
            state_set "SSL_SKIPPED" "true"
            return 1
        }
    fi

    local domains=()
    for name in $(server_names); do domains+=(-d "$name"); done

    log_info "Emitindo certificado para: $(server_names)"
    if ! vps "sudo -n certbot certonly --nginx --non-interactive --agree-tos \
            -m '${SSL_EMAIL}' --cert-name '${DOMAIN}' ${domains[*]} ${extra[*]} \
            --deploy-hook 'systemctl reload nginx' 2>&1"; then
        log_error "Certbot falhou ao emitir o certificado."
        log_info "Causas comuns: DNS não propagado, porta 80 bloqueada no firewall, proxy (Cloudflare) ativo."
        log_fatal "Sem certificado. O site continua no ar em HTTP."
    fi
    CERT_CHANGED=true
    log_ok "Certificado SSL emitido para: $(server_names)"
}

_ensure_renewal() {
    if vps "systemctl is-active --quiet certbot.timer || systemctl is-active --quiet snap.certbot.renew.timer"; then
        log_ok "Renovação automática (timer do certbot): ativa"
        return
    fi
    if vps "test -f /etc/cron.d/certbot || test -f /etc/cron.d/certbot-deploy"; then
        log_ok "Renovação automática via cron: configurada"
        return
    fi
    log_warn "Renovação automática não configurada. Criando /etc/cron.d/certbot-deploy..."
    if vps "echo '0 3 * * * root certbot renew --quiet --deploy-hook \"systemctl reload nginx\"' \
            | sudo -n tee /etc/cron.d/certbot-deploy >/dev/null"; then
        log_ok "Cron de renovação adicionado (diário às 03:00)."
    else
        log_warn "Não foi possível criar o cron. Configure a renovação manualmente."
    fi
}
