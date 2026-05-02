#!/bin/bash
# Logging centralizado — cores + arquivo de log por deploy

LOG_DIR="${SKILL_ROOT}/logs"
LOG_FILE="${LOG_DIR}/deploy-$(date +%Y%m%d-%H%M%S).log"

mkdir -p "$LOG_DIR"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
RESET='\033[0m'

_log() {
    local level="$1"
    local color="$2"
    local msg="$3"
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo -e "${color}[${level}]${RESET} ${msg}"
    echo "[${timestamp}] [${level}] ${msg}" >> "$LOG_FILE"
}

log_info()    { _log "INFO"    "$CYAN"   "$1"; }
log_ok()      { _log "OK"      "$GREEN"  "$1"; }
log_warn()    { _log "WARN"    "$YELLOW" "$1"; }
log_error()   { _log "ERROR"   "$RED"    "$1"; }
log_step()    { _log "STEP"    "$BOLD"   "$1"; }
log_section() {
    echo -e "\n${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
    echo -e "${BOLD}  $1${RESET}"
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}\n"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [SECTION] $1" >> "$LOG_FILE"
}

log_fatal() {
    _log "FATAL" "$RED" "$1"
    echo -e "${RED}${BOLD}Deploy interrompido na etapa: $(state_get CURRENT_STAGE)${RESET}"
    echo -e "Log completo: ${LOG_FILE}"
    exit 1
}
