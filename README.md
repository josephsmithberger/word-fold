# Word Fold

Xogot Jam 5 entry (theme: **Foldable**). Boggle Party-style word game with a host screen, phone controllers, and solo mode. Built with Godot 4.7.2 / Xogot and a Node.js + PostgreSQL WebSocket server.

See [PLAN.md](PLAN.md) for architecture and milestones, and [AGENTS.md](AGENTS.md) for repo conventions.

## Structure

- `scenes/` — Godot scenes (`title_screen.tscn`, `host/`, `player/`, `solo/`, `shared/`)
- `scripts/` — GDScript (`autoload/`, `core/`, `net/`, `ui/`)
- `data/` — Dictionaries and Resources
- `assets/` — Audio and textures
- `tests/` — Godot test suites
- `server/` — Node 24 (`ws` + `pg`) backend and `deploy/winnie/` files

## Open in Xogot

Open `/Users/josephsmithberger/Documents/GitHub/word-fold` in Xogot (main scene: `res://scenes/title_screen.tscn`).

## Run Server Locally

```sh
cd server
npm install
npm test
npm run dev
```

With local PostgreSQL:

```sh
cd server
docker compose -f docker-compose.local.yml up --build
```

For `winnie` deployment steps, see [server/deploy/winnie/README.md](server/deploy/winnie/README.md).

## GitHub Remote (Optional)

No remote is configured yet. To create and push a repo:

```sh
gh repo create word-fold --private --source=. --remote=origin --push
```
