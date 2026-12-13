#!/bin/bash
# Etapa 01 — Pré-checks: ferramentas locais, ssh, docker/nginx/sudo na VPS, dns

stage_checks() {
    log_section "ETAPA 01 — PRÉ-CHECKS"
    state_save_stage "01-checks"

    local errors=0

    # ferramentas locais (docker local não é necessário: o build acontece na VPS)
    local tool
    for tool in git ssh scp curl; do
        if command -v "$tool" &>/dev/null; then
            log_ok "${tool} local: ok"
        else
            log_error "${tool} não encontrado localmente."
            errors=$((errors + 1))
        fi
    done

    # ssh para vps (abre a conexão compartilhada usada no resto do deploy)
    if ! vps -o BatchMode=yes "exit" 2>/dev/null; then
        log_error "Não foi possível conectar à VPS via SSH (${VPS_USER}@${VPS_HOST})."
        log_warn "Verifique se a chave SSH está configurada (ssh-copy-id ${VPS_USER}@${VPS_HOST})."
        log_fatal "Sem SSH não é possível continuar."
    fi
    log_ok "SSH para VPS: ok"

    # tudo que precisa ser checado na VPS, numa só ida
    local report
    report=$(vps 'bash -s' <<'REMOTE'
command -v docker  >/dev/null && echo "docker=ok"  || echo "docker=missing"
docker info >/dev/null 2>&1    && echo "docker_access=ok" || echo "docker_access=denied"
command -v nginx   >/dev/null && echo "nginx=ok"   || echo "nginx=missing"
command -v certbot >/dev/null && echo "certbot=ok" || echo "certbot=missing"
command -v git     >/dev/null && echo "git=ok"     || echo "git=missing"
# checa permissão sem executar (funciona com sudoers restrito a nginx/certbot)
sudo -n -l "$(command -v nginx || echo nginx)" >/dev/null 2>&1 && echo "sudo=ok" || echo "sudo=password"
echo "nginx_state=$(systemctl is-active nginx 2>/dev/null || true)"
REMOTE
) || true

    _remote_check "$report" docker        "ok" "Docker na VPS"         "Docker não encontrado na VPS." || errors=$((errors + 1))
    _remote_check "$report" docker_access "ok" "Docker sem sudo"       "O usuário '${VPS_USER}' não acessa o Docker. Rode na VPS: sudo usermod -aG docker ${VPS_USER} (e entre de novo)." || errors=$((errors + 1))
    _remote_check "$report" nginx         "ok" "Nginx na VPS"          "Nginx não encontrado na VPS (sudo apt install nginx)." || errors=$((errors + 1))
    _remote_check "$report" certbot       "ok" "Certbot na VPS"        "Certbot não encontrado (sudo apt install certbot python3-certbot-nginx)." || errors=$((errors + 1))
    _remote_check "$report" git           "ok" "Git na VPS"            "Git não encontrado na VPS." || errors=$((errors + 1))
    _remote_check "$report" sudo          "ok" "sudo sem senha na VPS" "O usuário '${VPS_USER}' precisa de sudo sem senha para nginx/certbot (veja o README)." || errors=$((errors + 1))

    local nginx_state
    nginx_state=$(grep '^nginx_state=' <<<"$report" | cut -d= -f2- || true)
    if [[ "$nginx_state" == "active" ]]; then
        log_ok "Nginx na VPS: ativo"
    else
        log_warn "Nginx instalado mas não está ativo na VPS (status: ${nginx_state:-desconhecido})."
    fi

    # dns — avisa mas não bloqueia (pode ainda não estar propagado)
    _check_dns

    if [[ $errors -gt 0 ]]; then
        log_fatal "${errors} erro(s) encontrado(s) nos pré-checks. Corrija antes de continuar."
    fi
    log_ok "Todos os pré-checks passaram."
}

# _remote_check <relatório> <chave> <valor esperado> <mensagem ok> <mensagem erro>
_remote_check() {
    local value
    value=$(grep "^$2=" <<<"$1" | cut -d= -f2- || true)
    if [[ "$value" == "$3" ]]; then
        log_ok "$4: ok"
        return 0
    fi
    log_error "$5"
    return 1
}

_check_dns() {
    local vps_ip domain_ip
    vps_ip=$(resolve_ipv4 "$VPS_HOST")
    domain_ip=$(resolve_ipv4 "$DOMAIN")
    export VPS_IP="${vps_ip:-$VPS_HOST}"

    if [[ -z "$domain_ip" ]]; then
        log_warn "DNS: '${DOMAIN}' não resolve para nenhum IP. O certificado SSL vai falhar."
    elif [[ "$domain_ip" == "$VPS_IP" ]]; then
        log_ok "DNS: '${DOMAIN}' → ${domain_ip} (aponta para a VPS)"
    else
        log_warn "DNS: '${DOMAIN}' resolve para ${domain_ip}, mas a VPS é ${VPS_IP}."
        log_warn "O certificado SSL falhará se o DNS não estiver propagado (ou se houver proxy, como Cloudflare)."
    fi

    # www automático: só entra se o DNS do www também apontar para a VPS
    if [[ "$INCLUDE_WWW" == "auto" ]]; then
        local www_ip
        www_ip=$(resolve_ipv4 "www.${DOMAIN}")
        if [[ -n "$www_ip" && "$www_ip" == "$VPS_IP" ]]; then
            INCLUDE_WWW=true
            log_ok "DNS: 'www.${DOMAIN}' também aponta para a VPS — será incluído."
        else
            INCLUDE_WWW=false
            log_info "DNS: 'www.${DOMAIN}' não aponta para a VPS — será ignorado (use --www para forçar)."
        fi
    fi
    export INCLUDE_WWW
}
