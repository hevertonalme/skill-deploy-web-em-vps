---
name: deploy-web-em-vps
description: Publica um app web com Dockerfile numa VPS Linux própria (git → docker → nginx → HTTPS com Let's Encrypt), com rollback automático se o novo container falhar. Use quando o usuário pedir para fazer deploy, publicar, subir ou atualizar um site/app numa VPS via SSH, ou para voltar uma versão (rollback). Não use para Vercel, Netlify, Kubernetes ou serviços gerenciados.
---

# Deploy web em VPS

Scripts em bash que rodam **na máquina local** e controlam a VPS por SSH.
O build acontece na VPS, a partir do que já está no `origin` (GitHub/GitLab).

## Antes de rodar

1. Confirme com o usuário: domínio, nome do projeto, branch, caminho local, usuário@host da VPS e email para o SSL.
2. O projeto precisa de um `Dockerfile` na raiz, com `EXPOSE <porta>`. Se não tiver, crie um (veja os exemplos que `stages/03-dockerfile.sh` mostra), faça commit e **push**.
3. O DNS do domínio (registro A) precisa apontar para o IP da VPS. Sem isso, o HTTPS é pulado.
4. Segredos do app ficam em `.env` **dentro da VPS**, no diretório do projeto. Nunca peça para commitar o `.env`.

## Como rodar (agente de IA: sempre sem perguntas)

```bash
cp deploy.conf.example meu-site.conf   # preencha os valores
./deploy.sh --config meu-site.conf --dry-run --yes   # valida tudo, não muda nada
./deploy.sh --config meu-site.conf --yes             # deploy de verdade
```

- `--dry-run` primeiro em deploys novos: confere SSH, Docker, nginx, sudo, DNS, porta e conflitos.
- `--yes` responde "sim" às confirmações. Sem terminal e sem `--yes`, o script para em vez de travar.
- Saída: código 0 = sucesso. Qualquer outro = falhou; a última linha `[FATAL]` diz o motivo e o log fica em `logs/`.

## Voltar uma versão

```bash
./rollback.sh --config meu-site.conf --list          # versões disponíveis (tag = commit)
./rollback.sh --config meu-site.conf --yes           # volta para a anterior
./rollback.sh --config meu-site.conf --to <tag> --yes
```

## O que o script faz sozinho (não repita à mão)

| Situação | Comportamento |
|---|---|
| Build falhou | Site antigo continua no ar, nada muda |
| Novo container não responde HTTP | Rollback automático para o container anterior |
| Domínio novo | Nginx em HTTP → certbot → nginx com HTTPS |
| Update | Reaproveita a mesma porta e o mesmo certificado |
| `www` | Incluído só se o DNS de `www.<domínio>` apontar para a VPS (ou `--www`) |
| Config nginx inválida | Reverte para o backup em `/etc/nginx/deploy-backups/` |

## Erros comuns

| Mensagem | O que fazer |
|---|---|
| `Não foi possível conectar à VPS via SSH` | `ssh-copy-id usuario@host` |
| `não acessa o Docker` | Na VPS: `sudo usermod -aG docker usuario` e reconectar |
| `precisa de sudo sem senha` | Ver "sudo sem senha" no README |
| `Clone na VPS falhou` | Repositório privado: criar deploy key na VPS |
| `App não respondeu ... após 40s` | O app precisa escutar em `0.0.0.0`; confira `EXPOSE`/`--port` e `docker logs` |
| `o domínio já pertence a outro site` | Outro arquivo do nginx usa esse `server_name`; peça ao usuário antes de mexer |

Nunca apague configs do nginx, certificados ou containers de outros projetos para "resolver" um conflito: pare e pergunte ao usuário.
