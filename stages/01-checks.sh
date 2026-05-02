#!/bin/bash
# Etapa 01 — Pré-checks: nginx, docker, ssh, dns

stage_checks() {
    log_section "ETAPA 01 — PRÉ-CHECKS"
    state_save_stage "01-checks"

    local errors=0

    # docker local
    if ! command -v docker &>/dev/null; then
        log_error "Docker não encontrado localmente."
        ((errors++))
    else
        if ! docker info &>/dev/null; then
            log_error "Docker não está rodando localmente."
            ((errors++))
        else
            log_ok "Docker local: ok"
        fi
    fi

    # git local
    if ! command -v git &>/dev/null; then
        log_error "Git não encontrado localmente."
        ((errors++))
    else
        log_ok "Git local: ok"
    fi

    # ssh para vps
    if ! ssh -o ConnectTimeout=10 -o BatchMode=yes "${VPS_USER}@${VPS_HOST}" "exit" 2>/dev/null; then
        log_error "Não foi possível conectar à VPS via SSH (${VPS_USER}@${VPS_HOST})."
        log_warn "Verifique se a chave SSH está configurada."
        ((errors++))
    else
        log_ok "SSH para VPS: ok"
    fi

    # nginx na vps
    if ! ssh "${VPS_USER}@${VPS_HOST}" "command -v nginx" &>/dev/null; then
        log_error "Nginx não encontrado na VPS."
        ((errors++))
    else
        local nginx_status
        nginx_status=$(ssh "${VPS_USER}@${VPS_HOST}" "sudo systemctl is-active nginx 2>/dev/null")
        if [[ "$nginx_status" != "active" ]]; then
            log_warn "Nginx instalado mas não está ativo na VPS (status: ${nginx_status})."
        else
            log_ok "Nginx na VPS: ativo"
        fi
    fi

    # docker na vps
    if ! ssh "${VPS_USER}@${VPS_HOST}" "command -v docker" &>/dev/null; then
        log_error "Docker não encontrado na VPS."
        ((errors++))
    else
        log_ok "Docker na VPS: ok"
    fi

    # dns — avisa mas não bloqueia (pode ainda não estar propagado)
    _check_dns

    [[ $errors -gt 0 ]] && log_fatal "${errors} erro(s) encontrado(s) nos pré-checks. Corrija antes de continuar."
    log_ok "Todos os pré-checks passaram."
}

_check_dns() {
    if ! command -v dig &>/dev/null && ! command -v nslookup &>/dev/null; then
        log_warn "dig/nslookup não disponível — pulando verificação de DNS."
        return
    fi

    local resolved_ip
    if command -v dig &>/dev/null; then
        resolved_ip=$(dig +short "$DOMAIN" 2>/dev/null | head -1)
    else
        resolved_ip=$(nslookup "$DOMAIN" 2>/dev/null | awk '/^Address: / { print $2 }' | tail -1)
    fi

    if [[ -z "$resolved_ip" ]]; then
        log_warn "DNS: '${DOMAIN}' não resolve para nenhum IP. O certificado SSL pode falhar."
    elif [[ "$resolved_ip" == "$VPS_HOST" ]]; then
        log_ok "DNS: '${DOMAIN}' → ${resolved_ip} (aponta para a VPS)"
    else
        log_warn "DNS: '${DOMAIN}' resolve para ${resolved_ip}, mas a VPS é ${VPS_HOST}."
        log_warn "O certificado SSL falhará se o DNS não estiver propagado."
    fi
}
