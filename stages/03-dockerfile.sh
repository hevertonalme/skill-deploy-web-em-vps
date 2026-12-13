#!/bin/bash
# Etapa 03 — Verifica o Dockerfile e descobre a porta interna do app (EXPOSE)

stage_dockerfile() {
    log_section "ETAPA 03 — DOCKERFILE"
    state_save_stage "03-dockerfile"

    local dockerfile
    dockerfile=$(_read_dockerfile)

    if [[ -z "$dockerfile" ]]; then
        _explain_missing_dockerfile
        log_fatal "Deploy interrompido. Crie o Dockerfile e reinicie o deploy."
    fi
    log_ok "Dockerfile encontrado."

    # porta interna: argumento/config > EXPOSE do Dockerfile > 80
    if [[ -n "$CONTAINER_INTERNAL_PORT" ]]; then
        log_ok "Porta interna do app (informada): ${CONTAINER_INTERNAL_PORT}"
    else
        CONTAINER_INTERNAL_PORT=$(grep -iE '^[[:space:]]*EXPOSE[[:space:]]+' <<<"$dockerfile" \
            | tail -1 | grep -oE '[0-9]+' | head -1 || true)
        if [[ -n "$CONTAINER_INTERNAL_PORT" ]]; then
            log_ok "Porta interna do app (EXPOSE do Dockerfile): ${CONTAINER_INTERNAL_PORT}"
        else
            CONTAINER_INTERNAL_PORT=80
            log_warn "Dockerfile sem EXPOSE. Usando a porta interna 80 (mude com --port)."
        fi
    fi
    export CONTAINER_INTERNAL_PORT
    state_set "CONTAINER_INTERNAL_PORT" "$CONTAINER_INTERNAL_PORT"
}

# lê o Dockerfile da VPS; se o repositório ainda não está lá (dry-run), lê do origin local
_read_dockerfile() {
    if vps "test -f '${VPS_PROJECT_PATH}/Dockerfile'" 2>/dev/null && [[ "$DRY_RUN" != "true" ]]; then
        vps "cat '${VPS_PROJECT_PATH}/Dockerfile'"
    else
        git -C "$LOCAL_PROJECT_PATH" show "${DEPLOY_SHA}:Dockerfile" 2>/dev/null || true
    fi
}

_explain_missing_dockerfile() {
    log_warn "Dockerfile NÃO encontrado no projeto '${PROJECT_NAME}' (branch ${BRANCH})."
    cat <<EOF

Para containerizar a aplicação, o projeto precisa de um Dockerfile na raiz.
O EXPOSE indica a porta em que o app escuta — a skill usa esse valor.

Exemplos por tipo de projeto:

  ── Python (Flask/FastAPI) ──────────────────────────────────
  FROM python:3.12-slim
  WORKDIR /app
  COPY requirements.txt .
  RUN pip install --no-cache-dir -r requirements.txt
  COPY . .
  EXPOSE 8000
  CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]

  ── Node.js ─────────────────────────────────────────────────
  FROM node:22-alpine
  WORKDIR /app
  COPY package*.json .
  RUN npm ci --omit=dev
  COPY . .
  EXPOSE 3000
  CMD ["node", "server.js"]

  ── Java (JAR) ──────────────────────────────────────────────
  FROM eclipse-temurin:21-jre-alpine
  WORKDIR /app
  COPY target/*.jar app.jar
  EXPOSE 8080
  CMD ["java", "-jar", "app.jar"]

  ── PHP ─────────────────────────────────────────────────────
  FROM php:8.3-apache
  COPY . /var/www/html/
  EXPOSE 80

  ── Site estático (HTML/CSS/JS) ─────────────────────────────
  FROM nginx:alpine
  COPY . /usr/share/nginx/html
  EXPOSE 80

Crie o Dockerfile na raiz do projeto: ${LOCAL_PROJECT_PATH}/Dockerfile
Depois faça commit, push e execute o deploy novamente.

EOF
}
