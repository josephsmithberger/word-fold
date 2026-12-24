# Deploying Word Fold on `winnie`

Runs as an isolated Compose stack (`name: word-fold`) with its own PostgreSQL 17 database on a private internal network and the Node 24 API/WebSocket container joined to `webump_edge` as `word-fold`. Never touches the `weBump` database or secrets.

Static Godot Web assets (`.wasm`/`.pck`) are **not** served from `winnie` — host them externally on Cloudflare Pages (`wordfold.josephsmithberger.com`) or GitHub Pages (`josephsmithberger.com/word-fold/`), plus itch.io, to keep home upload bandwidth minimal.

## Steps

1. In `~/Documents/GitHub/server/inventory/group_vars/all/vault.yml` (encrypted):
   - Add `wordfold_db_password` (random strong password).
2. In `~/Documents/GitHub/server/inventory/group_vars/all/main.yml`:
   - Add `wordfold_deploy_enabled: true` and `wordfold_db_password: ""` default.
3. Wire into `~/Documents/GitHub/server/site.yml` (mirror the `playlist` tasks with tag `word-fold`):
   - Create `/opt/word-fold`, `/opt/word-fold/source` (`0750`, `jo:jo`), and `/etc/word-fold/secrets` (`0700`, `root:root`).
   - Copy `word-fold/server/` to `/opt/word-fold/source/`.
   - Copy `word-fold/server/deploy/winnie/compose.yml` to `/opt/word-fold/compose.yml`.
   - Write `/etc/word-fold/secrets/db_password` (`0400`, `jo:jo` or `1000:1000` so the non-root container can read it).
   - Install `word-fold-stack.service` into `/etc/systemd/system/word-fold-stack.service` and enable/start it.
4. Cloudflare Tunnel route (Zero Trust dashboard):
   - `wordfold-api.josephsmithberger.com` -> `http://word-fold:8080`
   - Ensure WebSockets are enabled (default on Cloudflare Tunnel).
5. Deploy from the `server` repo:
   ```sh
   ansible-playbook site.yml --check --diff --tags word-fold
   ansible-playbook site.yml --diff --tags word-fold
   ```
6. Verify:
   - `curl https://wordfold-api.josephsmithberger.com/health` returns `{"ok":true,"service":"word-fold","db":"ok"}`.
