#!/bin/bash
# skill-deploy-web-em-vps — volta o container para uma imagem anterior (sem rebuild)
#
#   ./rollback.sh --config deploy.conf            # volta para a versão anterior
#   ./rollback.sh --config deploy.conf --list     # lista versões disponíveis
#   ./rollback.sh --config deploy.conf --to a1b2c3d4e5f6
#   ./rollback.sh <projeto> <vps-user> <vps-host> [--yes]
set -Eeuo pipefail

SKILL_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export SKILL_ROOT

PROJECT_NAME="${PROJECT_NAME:-}"; VPS_USER="${VPS_USER:-}"; VPS_HOST="${VPS_HOST:-}"
ASSUME_YES=false; TARGET_TAG=""; LIST_ONLY=false; _pos=()

# shellcheck disable=SC1090
while [[ $# -gt 0 ]]; do
    case "$1" in
        -c|--config) source "${2:?}"; shift 2 ;;
        -y|--yes)    ASSUME_YES=true; shift ;;
        --to)        TARGET_TAG="${2:?}"; shift 2 ;;
        --list)      LIST_ONLY=true; shift ;;
        -h|--help)   sed -n '2,8p' "$0"; exit 0 ;;
        *)           _pos+=("$1"); shift ;;
    esac
done
[[ -n "${_pos[0]:-}" ]] && PROJECT_NAME="${_pos[0]}"
[[ -n "${_pos[1]:-}" ]] && VPS_USER="${_pos[1]}"
[[ -n "${_pos[2]:-}" ]] && VPS_HOST="${_pos[2]}"
export ASSUME_YES

source "${SKILL_ROOT}/lib/logger.sh"
source "${SKILL_ROOT}/lib/common.sh"
source "${SKILL_ROOT}/lib/state.sh"
trap 'vps_close' EXIT

[[ "$PROJECT_NAME" =~ ^[a-z0-9][a-z0-9_.-]*$ ]] || log_fatal "Projeto inválido ou ausente: '${PROJECT_NAME}'"
[[ -n "$VPS_USER" && -n "$VPS_HOST" ]] || log_fatal "Informe VPS_USER e VPS_HOST (argumentos ou --config)."
[[ -z "$TARGET_TAG" || "$TARGET_TAG" =~ ^[a-zA-Z0-9_.-]+$ ]] || log_fatal "Tag inválida: '${TARGET_TAG}'"

log_section "ROLLBACK — ${PROJECT_NAME}"

# versões (tags = commit) do mais novo para o mais antigo
tags=$(vps "docker images '${PROJECT_NAME}' --format '{{.Tag}} {{.CreatedSince}}' | grep -v '^latest '" || true)
[[ -n "$tags" ]] || log_fatal "Nenhuma imagem de '${PROJECT_NAME}' encontrada na VPS."

current=$(vps "docker inspect '${PROJECT_NAME}' --format '{{.Config.Image}}' 2>/dev/null" | cut -d: -f2 || true)
log_info "Versões disponíveis (atual: ${current:-nenhuma}):"
echo "$tags" | sed 's/^/  /'
$LIST_ONLY && exit 0

if [[ -z "$TARGET_TAG" ]]; then
    TARGET_TAG=$(awk -v cur="$current" '$1 != cur {print $1; exit}' <<<"$tags")
    [[ -n "$TARGET_TAG" ]] || log_fatal "Não há versão anterior à atual."
fi
grep -q "^${TARGET_TAG} " <<<"$tags" || log_fatal "Versão '${TARGET_TAG}' não existe na VPS."

# reaproveita porta, rede, labels e .env do container atual
read -r host_port inner_port network domain <<<"$(vps "docker inspect '${PROJECT_NAME}' --format \
    '{{range \$p, \$b := .HostConfig.PortBindings}}{{range \$b}}{{.HostPort}}{{end}} {{\$p}}{{end}} {{.HostConfig.NetworkMode}} {{index .Config.Labels \"deploy.domain\"}}'" 2>/dev/null || true)"
inner_port="${inner_port%/tcp}"
[[ "$host_port" =~ ^[0-9]+$ && "$inner_port" =~ ^[0-9]+$ ]] \
    || log_fatal "Não consegui ler a porta do container atual. Faça o rollback rodando o deploy de um commit anterior."

confirm "Trocar '${PROJECT_NAME}' de ${current:-?} para ${TARGET_TAG}?" || log_fatal "Rollback cancelado."

env_path="/home/${VPS_USER}/projetos/${PROJECT_NAME}/.env"
vps "bash -s" <<REMOTE || log_fatal "Rollback falhou. Verifique: docker ps -a | grep ${PROJECT_NAME}"
set -e
env_flag=""; [ -f '${env_path}' ] && env_flag="--env-file ${env_path}"
docker rm -f '${PROJECT_NAME}' >/dev/null
docker run -d --name '${PROJECT_NAME}' --network '${network:-deploy-net}' --restart unless-stopped \
    --label 'deploy.sha=${TARGET_TAG}' --label 'deploy.domain=${domain}' \
    -p '127.0.0.1:${host_port}:${inner_port}' \$env_flag '${PROJECT_NAME}:${TARGET_TAG}' >/dev/null
REMOTE

sleep 3
status=$(vps "docker inspect '${PROJECT_NAME}' --format '{{.State.Status}}'" || true)
[[ "$status" == "running" ]] || log_fatal "Container em '${status}' após o rollback. Veja: docker logs ${PROJECT_NAME}"
log_ok "Rollback concluído: '${PROJECT_NAME}' rodando a versão ${TARGET_TAG}."
log_warn "O código na VPS (git) continua no commit novo. O próximo deploy publica o que estiver na branch."
