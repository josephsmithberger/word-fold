# AGENTS.md

Instructions for AI agents working in `word-fold` (Xogot Jam 5, theme: **Foldable**).

## Preferences & Guardrails

- Use **default Godot UI styling** only. Do not create custom themes, shaders, fancy styling, or decorative animations unless explicitly asked.
- Keep responses concise. Avoid unnecessary tagging and explanations beyond what is asked.
- Use Godot's built-in adaptive layout tools (`Control` anchors, containers, `AspectRatioContainer`, `canvas_items` + `expand`, safe area insets) so UI adapts across TVs, desktop/itch.io embeds, tablets, and phones (portrait and landscape).
- Do not build unrequested features or frameworks. Follow `PLAN.md`.

## Xogot (`xo`) Workflow

- This is a Godot 4.7.2 project open in Xogot. Always check `/Applications/Xogot.app/Contents/MacOS/xo list` and act on project files through `xo` (per the `xogot-game-design` skill) instead of calling `godot` or editing `.tscn`/`.tres`/`project.godot` directly while Xogot is running.
- Build fixed scene structure in `.tscn` / `.tres` files, not procedurally in `_ready()`.
- Do not overwrite existing user scenes (e.g. `res://scenes/title_screen.tscn`) without explicit instruction.
- Keep `server/.gdignore` intact so Godot never indexes `server/` or `server/node_modules/`.
- After script changes, verify with `xo script check`, `xo editor state`, and `xo test run` (when tests exist).

## Project Layout & Conventions

| Path | Purpose |
| --- | --- |
| `scenes/` | `title_screen.tscn` (entry), `host/`, `player/`, `solo/`, `shared/` |
| `scripts/` | `autoload/`, `core/`, `net/`, `ui/` |
| `data/` | `dictionaries/`, `resources/` |
| `assets/` | `audio/`, `textures/` |
| `tests/` | `test_*.gd` suites |
| `server/` | Node.js 24 (`ws` + `pg`) backend & `deploy/winnie/` config (ignored by Godot) |

- Use typed GDScript for public methods, fields, and data classes.
- Direct calls down to owned children; signals up to parents/peers.

## Hosting, Web Export & Privacy Rules

- Web export uses `gl_compatibility` renderer, single-threaded (`threads = false`, no `SharedArrayBuffer`).
- Production URLs:
  - Direct web client (for QR auto-join, hosted on Cloudflare Pages / GitHub Pages — zero home bandwidth): `https://wordfold.josephsmithberger.com`
  - WebSocket endpoint on `winnie` (API/WS only, shared by `wordfold.josephsmithberger.com` and itch.io builds): `wss://wordfold-api.josephsmithberger.com/ws`
- Never serve static `.wasm`/`.pck` files from `winnie`.
- Generate QR codes locally in GDScript. Do not call third-party QR APIs.
- No user accounts or PII. Ephemeral display names and session reconnect tokens only.
- On `winnie`, `word-fold` runs as an isolated Compose stack (`name: word-fold`) joined to `webump_edge`. Never modify `weBump`'s database, containers, or secrets.
