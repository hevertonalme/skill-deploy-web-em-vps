#!/bin/bash
# Etapa 03 — Verifica Dockerfile na VPS

stage_dockerfile() {
    log_section "ETAPA 03 — DOCKERFILE"
    state_save_stage "03-dockerfile"

    if ssh "${VPS_USER}@${VPS_HOST}" "test -f '${VPS_PROJECT_PATH}/Dockerfile'"; then
        log_ok "Dockerfile encontrado em ${VPS_PROJECT_PATH}/Dockerfile"
        return
    fi

    log_warn "Dockerfile NÃO encontrado no projeto '${PROJECT_NAME}'."
    echo ""
    echo "Para containerizar a aplicação, o projeto precisa de um Dockerfile na raiz."
    echo ""
    echo "Exemplos por tipo de projeto:"
    echo ""
    echo "  ── Python (Flask/FastAPI) ──────────────────────────────────"
    echo "  FROM python:3.11-slim"
    echo "  WORKDIR /app"
    echo "  COPY requirements.txt ."
    echo "  RUN pip install -r requirements.txt"
    echo "  COPY . ."
    echo "  EXPOSE 8000"
    echo "  CMD [\"uvicorn\", \"main:app\", \"--host\", \"0.0.0.0\", \"--port\", \"8000\"]"
    echo ""
    echo "  ── Node.js ─────────────────────────────────────────────────"
    echo "  FROM node:20-alpine"
    echo "  WORKDIR /app"
    echo "  COPY package*.json ."
    echo "  RUN npm ci --only=production"
    echo "  COPY . ."
    echo "  EXPOSE 3000"
    echo "  CMD [\"node\", \"server.js\"]"
    echo ""
    echo "  ── Java (JAR) ──────────────────────────────────────────────"
    echo "  FROM eclipse-temurin:21-jre-alpine"
    echo "  WORKDIR /app"
    echo "  COPY target/*.jar app.jar"
    echo "  EXPOSE 8080"
    echo "  CMD [\"java\", \"-jar\", \"app.jar\"]"
    echo ""
    echo "  ── PHP ─────────────────────────────────────────────────────"
    echo "  FROM php:8.2-apache"
    echo "  COPY . /var/www/html/"
    echo "  EXPOSE 80"
    echo ""
    echo "Crie o Dockerfile na raiz do projeto: ${LOCAL_PROJECT_PATH}/Dockerfile"
    echo "Depois faça commit, push e execute o deploy novamente."
    echo ""
    log_fatal "Deploy interrompido. Crie o Dockerfile e reinicie o deploy."
}
