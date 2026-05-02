---
tags: [skill, deploy, docker, nginx, ssl, vps]
data: 2026-05-02
status: active
---

# skill-deploy-web-em-vps

Skill de deploy automatizado: git → docker → nginx → ssl.

## Uso

```bash
# interativo (recomendado)
./deploy.sh

# com argumentos
./deploy.sh <projeto> <dominio> <branch> <caminho-local> <vps-user> <vps-host>
```

## Etapas

| Etapa | Arquivo | O que faz |
|-------|---------|-----------|
| 00 | `stages/00-input.sh` | Coleta domínio, projeto, branch — valida inputs — verifica fila |
| 01 | `stages/01-checks.sh` | Nginx, Docker, SSH, DNS |
| 02 | `stages/02-git.sh` | git pull local + VPS |
| 03 | `stages/03-dockerfile.sh` | Verifica Dockerfile — para e explica se não existir |
| 04 | `stages/04-ports.sh` | Porta livre (ativos + inativos + sistema) |
| 05 | `stages/05-container.sh` | Build + run — avisa se for update |
| 06 | `stages/06-nginx-check.sh` | Valida nginx atual — detecta conflitos de domínio e porta |
| 07 | `stages/07-nginx-config.sh` | Gera config, nginx -t, reload |
| 08 | `stages/08-ssl.sh` | Certbot — não sobrepõe cert de outro domínio |
| 09 | `stages/09-verify.sh` | Container + nginx + ssl + HTTP — relatório final |

## Pré-requisitos

**Local:**
- Docker
- Git com SSH key configurada para o repositório remoto

**VPS:**
- Docker
- Nginx instalado e rodando
- Certbot (`sudo apt install certbot python3-certbot-nginx`)
- Acesso SSH sem senha (chave pública configurada)
- Usuário com sudo sem senha para nginx/certbot (ou configurar sudoers)

## Range de portas

Containers alocados no range `8100–8999`. Configurável em `stages/04-ports.sh`.

## Logs

Cada deploy gera um log em `logs/deploy-YYYYMMDD-HHMMSS.log`.

## Notas

- O container é nomeado com o nome do projeto.
- A rede Docker `deploy-net` é criada automaticamente.
- O arquivo `.env` na raiz do projeto é carregado automaticamente se existir.
- Backups de configs nginx anteriores ficam em `sites-available/<dominio>.bak.*`.
