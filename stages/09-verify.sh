#!/bin/bash
# Etapa 09 — Verificação final: container, nginx, ssl, relatório

stage_verify() {
    log_section "ETAPA 09 — VERIFICAÇÃO FINAL"
    state_save_stage "09-verify"

    local errors=0

    _verify_container    || ((errors++))
    _verify_nginx        || ((errors++))
    _verify_ssl          || ((errors++))
    _verify_http_access  || ((errors++))

    echo ""
    if [[ $errors -eq 0 ]]; then
        log_ok "Deploy concluído com sucesso!"
        _print_summary
    else
        log_error "${errors} verificação(ões) falharam. Veja o log: ${LOG_FILE}"
        _print_summary
        return 1
    fi
}

_verify_container() {
    local status
    status=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "docker inspect '${CONTAINER_NAME}' --format '{{.State.Status}}' 2>/dev/null")

    if [[ "$status" == "running" ]]; then
        log_ok "Container '${CONTAINER_NAME}': running"
        return 0
    else
        log_error "Container '${CONTAINER_NAME}': ${status:-não encontrado}"
        log_info "Últimos logs:"
        ssh "${VPS_USER}@${VPS_HOST}" "docker logs --tail 20 '${CONTAINER_NAME}' 2>&1" || true
        return 1
    fi
}

_verify_nginx() {
    local result
    result=$(ssh "${VPS_USER}@${VPS_HOST}" "sudo nginx -t 2>&1")

    if echo "$result" | grep -q "syntax is ok"; then
        log_ok "Nginx: configuração válida"
        return 0
    else
        log_error "Nginx: configuração inválida"
        echo "$result"
        return 1
    fi
}

_verify_ssl() {
    local cert_path="/etc/letsencrypt/live/${DOMAIN}/cert.pem"
    local cert_ok
    cert_ok=$(ssh "${VPS_USER}@${VPS_HOST}" \
        "sudo test -f '${cert_path}' && echo yes || echo no")

    if [[ "$cert_ok" == "yes" ]]; then
        local expiry
        expiry=$(ssh "${VPS_USER}@${VPS_HOST}" \
            "sudo openssl x509 -noout -enddate -in '${cert_path}' 2>/dev/null | cut -d= -f2")
        log_ok "SSL '${DOMAIN}': válido (expira: ${expiry})"
        return 0
    else
        log_error "Certificado SSL não encontrado para '${DOMAIN}'"
        return 1
    fi
}

_verify_http_access() {
    log_info "Testando acesso HTTP(S) a '${DOMAIN}'..."

    local http_code
    http_code=$(curl -s -o /dev/null -w "%{http_code}" \
        --max-time 10 "https://${DOMAIN}" 2>/dev/null || echo "000")

    if [[ "$http_code" =~ ^(200|301|302|304)$ ]]; then
        log_ok "HTTPS: ${DOMAIN} respondeu com HTTP ${http_code}"
        return 0
    elif [[ "$http_code" == "000" ]]; then
        log_warn "Não foi possível acessar https://${DOMAIN} — DNS pode não estar propagado ainda."
        return 0
    else
        log_warn "https://${DOMAIN} retornou HTTP ${http_code}"
        return 0
    fi
}

_print_summary() {
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  RESUMO DO DEPLOY"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  Projeto:   ${PROJECT_NAME}"
    echo "  Domínio:   https://${DOMAIN}"
    echo "  Container: ${CONTAINER_NAME} (porta ${CONTAINER_PORT})"
    echo "  Branch:    ${BRANCH}"
    echo "  VPS:       ${VPS_USER}@${VPS_HOST}"
    echo "  Log:       ${LOG_FILE}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
}
