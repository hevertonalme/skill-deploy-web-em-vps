---
tags: [skill, deploy, docker, nginx, ssl, vps]
data: 2026-05-02
atualizado: 2026-12-13
status: active
---

# skill-deploy-web-em-vps

Skill de deploy automatizado: **git → docker → nginx → ssl**, com rollback automático.
Funciona para pessoas (modo interativo) e para agentes de IA (modo `--yes`, veja [SKILL.md](SKILL.md)).

```
local                                   VPS
─────                                   ───
deploy.sh ──ssh──▶ git pull ──▶ docker build ──▶ troca container ──▶ nginx ──▶ certbot
                                  (site antigo        (rollback se o
                                   segue no ar)        novo falhar)
```

## Uso

```bash
# interativo
./deploy.sh

# com arquivo de configuração (recomendado)
cp deploy.conf.example meu-site.conf
./deploy.sh --config meu-site.conf --dry-run   # só valida, não altera nada
./deploy.sh --config meu-site.conf --yes       # sem perguntas

# com argumentos (compatível com a versão anterior; o email agora é o 7º)
./deploy.sh <projeto> <dominio> <branch> <caminho-local> <vps-user> <vps-host> [email-ssl]

# voltar para a versão anterior
./rollback.sh --config meu-site.conf
```

| Opção | O que faz |
|---|---|
| `-c, --config ARQ` | Carrega variáveis de um arquivo (veja `deploy.conf.example`) |
| `-y, --yes` | Responde "sim" a tudo (CI, agentes de IA) |
| `-e, --email` | Email do certificado SSL |
| `-p, --port` | Porta interna do app (padrão: `EXPOSE` do Dockerfile) |
| `--www` / `--no-www` | Força incluir ou não `www.<domínio>` (padrão: automático pelo DNS) |
| `--dry-run` | Pré-checks, portas e conflitos, sem alterar a VPS |

## Etapas

| Etapa | Arquivo | O que faz |
|-------|---------|-----------|
| 00 | `stages/00-input.sh` | Coleta e valida inputs (argumentos, config ou perguntas) |
| 01 | `stages/01-checks.sh` | SSH, Docker (sem sudo), nginx, certbot, git, sudo, DNS e `www` |
| 02 | `stages/02-git.sh` | Confere o que foi enviado ao origin e atualiza a VPS (`--ff-only`) |
| 03 | `stages/03-dockerfile.sh` | Verifica o Dockerfile e lê a porta do `EXPOSE` |
| 04 | `stages/04-ports.sh` | Reaproveita a porta no update ou escolhe uma livre |
| 05 | `stages/05-nginx-check.sh` | Valida nginx e detecta conflito de domínio e porta com outros sites |
| 06 | `stages/06-container.sh` | Build com o site no ar → troca → health check → rollback se falhar |
| 07 | `stages/07-nginx-config.sh` | Gera config (HTTP se ainda não há certificado), `nginx -t`, reload |
| 08 | `stages/08-ssl.sh` | Emite/expande/renova o certificado e ativa o HTTPS |
| 09 | `stages/09-verify.sh` | Container (commit certo), nginx, SSL, HTTPS e redirect — relatório |

> Conflitos do nginx (05) são detectados antes de mexer no container (06).

## Pré-requisitos

**Local:** `git`, `ssh`, `scp`, `curl` e a branch já enviada ao remote (`git push`).

**VPS:**
- Docker, com o usuário no grupo `docker` (`sudo usermod -aG docker <usuario>`)
- Nginx (`sudo apt install nginx`) e Certbot (`sudo apt install certbot python3-certbot-nginx`)
- Acesso SSH por chave (`ssh-copy-id <usuario>@<host>`)
- Acesso de leitura ao repositório (público, ou deploy key para privado)
- Portas 80 e 443 abertas no firewall
- **sudo sem senha** (NOPASSWD) para o usuário de deploy. Use um usuário dedicado, por exemplo `deploy`:

```
# sudo visudo -f /etc/sudoers.d/deploy
deploy ALL=(ALL) NOPASSWD: ALL
```

> Quem está no grupo `docker` já tem, na prática, poder de root na VPS. Por isso, proteja a chave SSH desse usuário como se fosse a do root.

## Segurança

- O container escuta só em `127.0.0.1` — acesso externo apenas pelo nginx. (O Docker ignora o `ufw` para portas em `0.0.0.0`.)
- Segredos do app: `.env` no diretório do projeto **na VPS** (carregado automaticamente). Não commite.
- `*.conf` locais estão no `.gitignore` para o IP/usuário da VPS não irem para o GitHub.
- Inputs são validados antes de virar comando remoto.

## Notas

- Range de portas `8100–8999` (`PORT_RANGE_START`/`PORT_RANGE_END`).
- Imagens marcadas com o commit (`<projeto>:<sha>`); as 3 mais recentes ficam para rollback.
- Backups da config nginx em `/etc/nginx/deploy-backups/` (5 por domínio).
- Cada deploy gera um log em `logs/deploy-YYYYMMDD-HHMMSS.log`.
- A rede Docker `deploy-net` é criada automaticamente.

Veja o [CHANGELOG](CHANGELOG.md).
