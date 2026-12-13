#!/bin/bash
# Etapa 09 — Verificação final: container, nginx, ssl, acesso externo e relatório

stage_verify() {
    log_section "ETAPA 09 — VERIFICAÇÃO FINAL"
    state_save_stage "09-verify"

    local errors=0

    _verify_container   || errors=$((errors + 1))
    _verify_nginx       || errors=$((errors + 1))
    _verify_ssl         || errors=$((errors + 1))
    _verify_http_access || errors=$((errors + 1))

    echo ""
    if [[ $errors -eq 0 ]]; then
        log_ok "Deploy concluído com sucesso!"
        _print_summary
    else
        log_error "${errors} verificação(ões) falharam. Veja o log: ${LOG_FILE}"
        _print_summary
        exit 1
    fi
}

_verify_container() {
    local info status sha
    info=$(vps "docker inspect '${CONTAINER_NAME}' --format '{{.State.Status}} {{index .Config.Labels \"deploy.sha\"}}' 2>/dev/null" || true)
    read -r status sha <<<"$info"

    if [[ "$status" != "running" ]]; then
        log_error "Container '${CONTAINER_NAME}': ${status:-não encontrado}"
        log_info "Últimos logs:"
        vps "docker logs --tail 20 '${CONTAINER_NAME}' 2>&1" || true
        return 1
    fi
    if [[ "$sha" != "$DEPLOY_SHA" ]]; then
        log_error "Container rodando, mas com o commit ${sha:0:7} (esperado ${DEPLOY_SHA:0:7})."
        return 1
    fi
    log_ok "Container '${CONTAINER_NAME}': running (commit ${sha:0:7})"
}

_verify_nginx() {
    local result
    if result=$(vps "sudo -n nginx -t 2>&1"); then
        log_ok "Nginx: configuração válida"
        return 0
    fi
    log_error "Nginx: configuração inválida"
    echo "$result"
    return 1
}

_verify_ssl() {
    if [[ "$(state_get SSL_SKIPPED)" == "true" ]]; then
        log_warn "SSL: pulado nesta execução (DNS). O site está só em HTTP."
        return 0
    fi
    local cert_path="/etc/letsencrypt/live/${DOMAIN}/cert.pem"
    local expiry
    if expiry=$(vps "sudo -n openssl x509 -noout -enddate -in '${cert_path}' 2>/dev/null"); then
        log_ok "SSL '${DOMAIN}': válido (expira: ${expiry#notAfter=})"
        return 0
    fi
    log_error "Certificado SSL não encontrado para '${DOMAIN}'"
    return 1
}

# testa de fora, forçando o IP da VPS (funciona mesmo se o DNS local ainda não atualizou)
_verify_http_access() {
    local ip="${VPS_IP:-$VPS_HOST}"
    local scheme=https port=443
    if [[ "$(state_get SSL_SKIPPED)" == "true" ]]; then scheme=http; port=80; fi

    log_info "Testando ${scheme}://${DOMAIN} (via ${ip})..."
    local code
    code=$(curl -s -o /dev/null -w "%{http_code}" --max-time 15 \
        --resolve "${DOMAIN}:${port}:${ip}" "${scheme}://${DOMAIN}/" 2>/dev/null || true)

    case "$code" in
        2??|3??)
            log_ok "${scheme^^}: ${DOMAIN} respondeu HTTP ${code}" ;;
        000|"")
            log_error "Não foi possível acessar ${scheme}://${DOMAIN} (firewall nas portas 80/443?)"
            return 1 ;;
        5??)
            log_error "${scheme}://${DOMAIN} respondeu HTTP ${code} — o app está com erro (veja docker logs ${CONTAINER_NAME})."
            return 1 ;;
        *)
            log_warn "${scheme}://${DOMAIN} respondeu HTTP ${code} (o site está no ar, mas confira a rota /)." ;;
    esac

    # o HTTP deve redirecionar para HTTPS
    if [[ "$scheme" == "https" ]]; then
        local redirect
        redirect=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 \
            --resolve "${DOMAIN}:80:${ip}" "http://${DOMAIN}/" 2>/dev/null || true)
        if [[ "$redirect" == "301" ]]; then
            log_ok "HTTP → HTTPS: redirecionando"
        else
            log_warn "http://${DOMAIN} respondeu ${redirect:-nada} (esperado 301 para HTTPS)."
        fi
    fi
    return 0
}

_print_summary() {
    local scheme=https
    [[ "$(state_get SSL_SKIPPED)" == "true" ]] && scheme=http
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  RESUMO DO DEPLOY"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  Projeto:   ${PROJECT_NAME}"
    echo "  Endereço:  ${scheme}://${DOMAIN}$([[ "$INCLUDE_WWW" == "true" ]] && echo " (+ www)")"
    echo "  Commit:    ${DEPLOY_SHA:0:7} (branch ${BRANCH})"
    echo "  Container: ${CONTAINER_NAME} (127.0.0.1:${CONTAINER_PORT} → ${CONTAINER_INTERNAL_PORT})"
    echo "  VPS:       ${VPS_USER}@${VPS_HOST}"
    echo "  Log:       ${LOG_FILE}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  Voltar versão: ./rollback.sh ${PROJECT_NAME} ${VPS_USER} ${VPS_HOST}"
    echo ""
}
