# Changelog

## 2.0.0 — 2026-12-13

### Correções (o deploy quebrava)
- **Primeiro deploy de um domínio sempre falhava:** o nginx apontava para o certificado antes de ele existir. Agora entra primeiro uma config só HTTP, o certbot emite e depois a config HTTPS é aplicada.
- **Script caía logo no início:** a etapa 00 gravava o estado antes de o arquivo de estado existir, e `SSL_EMAIL` sem valor quebrava com `set -u`.
- **`((errors++))` com `set -e`** encerrava o script no primeiro erro dos pré-checks e da verificação final.
- **Porta interna fixa em 80:** apps Node (3000), Python (8000) etc. ficavam inacessíveis. Agora usa o `EXPOSE` do Dockerfile ou `--port`.
- **`grep -c ... || echo 0`** devolvia "0 0" e quebrava comparações numéricas.
- **Falso conflito de domínio no 2º update:** os backups `.bak` ficavam em `sites-available` e eram lidos como outro site. Agora vão para `/etc/nginx/deploy-backups/`, e a busca de conflito usa o nome exato do domínio (antes `meusite.com` casava com `outromeusite.com`).
- **Renovava o certificado a cada deploy:** a conta da validade (`date -d -`) sempre dava 0. Agora usa `openssl x509 -checkend`.
- **`www` sem certificado:** o nginx respondia por `www.` mas o certificado não o incluía.
- Rollback da config nginx inválida falhava quando havia mais de um backup.
- Lock não era liberado após `log_fatal`; agora é liberado em qualquer saída e criado de forma atômica.

### Segurança
- Container publicado só em `127.0.0.1` (antes `0.0.0.0`, acessível pela internet sem passar pelo nginx e ignorando o `ufw`).
- Validação de usuário, host, email e porta antes de virarem comando remoto.
- `.gitignore` para logs, estado e arquivos `*.conf` locais.
- Cabeçalhos HSTS, `nosniff` e `Referrer-Policy` no HTTPS.

### Confiabilidade
- Build **antes** de parar o container antigo: se o build falha, o site segue no ar.
- Health check HTTP do novo container e **rollback automático** para o anterior.
- Imagens marcadas com o commit; novo `rollback.sh` para voltar versões sem rebuild.
- Update reaproveita a mesma porta (antes trocava a cada deploy).
- Git na VPS com `--ff-only` e aviso de commits locais não enviados (antes fazia `git pull`/checkout na sua máquina).
- Uma única conexão SSH reaproveitada (ControlMaster): deploy bem mais rápido.
- Config nginx se adapta à VPS: `http2` só no nginx ≥ 1.25.1, IPv6 só se existir.
- WebSocket com `map` (antes forçava `Connection: upgrade` em toda requisição).
- Verificação final confere o commit em produção e o redirect HTTP→HTTPS, usando o IP da VPS.
- Nomes de projeto só em minúsculas (exigência do Docker para nomes de imagem).

### Novidades
- `SKILL.md` para agentes de IA (Claude Code, OpenBot etc.).
- Modo não interativo: `--yes`, `--config`, `--dry-run`, `--email`, `--port`, `--www/--no-www`.
- `deploy.conf.example`.
