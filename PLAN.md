# Word Fold — Plan

Xogot Jam 5 (theme: **Foldable**). Boggle Party-style word game with a TV/desktop host screen, phone controllers, and a solo mode.

## Gameplay (Netflix Boggle Party Reference)

- **Modes:**
  - **Host (TV / desktop):** Displays shared board, timer, room code + QR code, player roster, live per-player word counts (without spoiling words), end-of-round word reveal, unique-word scoring, and multi-round scoreboard. Supports 1–8 players.
  - **Player (phone / browser):** Touch/swipe or tap letter pathing, live word preview, accept/reject feedback, own found-word list, and corner-fold controls.
  - **Solo:** Single-player offline play with optional daily board seed.
- **Core Rules:**
  - 4×4 grid (configurable 5×5).
  - Connect adjacent tiles horizontally, vertically, or diagonally; each tile used at most once per word.
  - `Qu` tile counts as two letters.
  - Minimum 3 letters; longer words score more.
  - End-of-round reveal highlights duplicate vs. unique words (standard party scoring: unique words score full/bonus, duplicates score reduced or zero — configurable).
  - Mid-session joiners enter for the next round (or wait in lobby if a round is active).

## Theme Mechanic — Corner Folding

Each of the 4 board corners can fold over to unveil alternate letters underneath.

### Open Design Decisions

Keep these configurable in a `BoardConfig` Resource and room settings so both can be playtested:

1. **Permanent vs. Unlimited folding (`fold_permanent: bool`):**
   - Permanent: once folded, a corner stays flipped for the round (risk/reward commitment).
   - Unlimited: corners can be folded and unfolded freely (tactile puzzle exploration).
2. **Personal vs. Shared folds (`fold_scope`):**
   - Personal (default for prototype): each player controls their own folds on their phone (matches solo parity and avoids griefing).
   - Shared: folding changes the TV board for everyone.
3. **Fold size (`fold_size`):**
   - 1×1 single corner tile vs. 2×2 corner flap.

## Adaptive UI Architecture

- Project settings: `stretch/mode = "canvas_items"`, `stretch/aspect = "expand"`, `handheld/orientation = 6` (`SCREEN_SENSOR`).
- Square board wrapped in `AspectRatioContainer` so it never clips or distorts.
- Layout switches between portrait (stacked: timer/header → board → word list/controls) and landscape (split: board left, roster/QR/words right) using Godot's built-in containers and anchors.
- Apply safe area insets via `DisplayServer.get_display_safe_area()` for notched phones.
- Default Godot UI styling only unless explicitly requested.

## Hosting, Privacy & QR Auto-Join

### Why itch.io alone breaks QR auto-join

Itch.io renders HTML5 exports inside a cross-origin `itch.zone` iframe, which blocks reading `window.parent.location.search` and puts mobile visitors behind an interstitial "Run game" button.

### Approach

- Host the static exported Godot Web build externally on Cloudflare Pages (`https://wordfold.josephsmithberger.com`) or GitHub Pages (`https://josephsmithberger.com/word-fold/`) **and** upload it to itch.io for the jam. This keeps `.wasm`/`.pck` downloads completely off home internet.
- Both builds connect only to `wss://wordfold-api.josephsmithberger.com/ws` on `winnie` (`http://word-fold:8080` via Cloudflare Tunnel), exchanging tiny JSON messages with ~30s `ping`/`pong` keepalives to stay under Cloudflare's ~100s WS idle timeout.
- Host screen QR code encodes `https://wordfold.josephsmithberger.com/?room=<CODE>`. Scanning opens directly, reads `?room=` via `JavaScriptBridge`, and auto-joins.
- Manual 4-character room code entry (alphabet excludes `I`, `O`, `0`, `1`) works on all platforms including itch.io.
- Generate QR codes locally in pure GDScript (no third-party QR image services).
- Single-threaded Web export (`gl_compatibility`, `threads = false`, no `SharedArrayBuffer`).

### Privacy & Security

- Zero accounts, emails, or persistent PII. Ephemeral display names and per-session reconnect tokens (`sessionStorage` on web).
- Cloudflare Tunnel terminates TLS and hides home IP; no router port forwards.
- Isolated `word-fold` Compose stack on `winnie` (`postgres:17.6-bookworm` on internal network + `node:24-alpine` on `webump_edge`). Active rooms live in RAM; Postgres is optional/lightweight and only used for `daily_boards`, `match_history`, and `solo_scores`.
- Server enforces origin allowlist (`josephsmithberger.com`, `*.itch.zone`, `*.itch.io`, localhost), `maxPayload`, and per-IP (`CF-Connecting-IP`) rate limits (to be added with room logic).
- Inactive rooms expire automatically in memory. Only aggregate/anonymous data (`daily_boards`, `match_history`, `solo_scores`) lives in Postgres.

## WebSocket Protocol Contract (Draft)

| Direction | `type` | Payload (summary) |
| --- | --- | --- |
| S→C | `hello` | `serverTime`, `publicClientUrl` |
| C→S | `ping` | — |
| S→C | `pong` | `serverTime` |
| C→S | `create_room` | `config` (`gridSize`, `roundSeconds`, `foldPermanent`, `foldScope`, `foldSize`) |
| S→C | `room_created` | `roomCode`, `hostToken`, `joinUrl` |
| C→S | `join_room` | `roomCode`, `name`, `reconnectToken?` |
| S→C | `room_state` | `roomCode`, `phase`, `players`, `round`, `config`, `board?` |
| C→S | `start_round` | `hostToken` |
| S→C | `round_started` | `round`, `board`, `foldedFaces`, `endsAt` |
| C→S | `toggle_fold` | `corner` (`0..3`) |
| S→C | `fold_updated` | `corner`, `folded`, `playerId?` |
| C→S | `submit_word` | `word`, `path` |
| S→C | `word_result` | `word`, `accepted`, `reason?`, `score?` |
| S→C | `player_count_update` | `playerId`, `wordCount` |
| S→C | `round_results` | `wordsByPlayer`, `scores`, `totals` |
| S→C | `error` | `code`, `message?` |

## Milestones

### Phase 0 — Setup (Current)
- Project settings configured for adaptive UI and `title_screen.tscn`.
- Folder skeleton, `.gitignore`, `server/.gdignore`, `AGENTS.md`, `PLAN.md`, `README.md`.
- Boilerplate Node/WS/Postgres server + `winnie` Compose/systemd scaffold + passing health/WS tests.
- **Done when:** `npm test` passes and `xo editor state` reports 0 errors.

### Phase 1 — Core Local Board & Folding (Solo Vertical Slice)
- Word dictionary loader, board generator (front + folded corner faces), 8-way path validator, scorer.
- `BoardConfig` resource with `fold_permanent`, `fold_scope`, `fold_size`.
- Playable solo scene with default Godot UI and adaptive layout.
- **Done when:** Player can start a round, fold corners, swipe/tap words, and see final score offline.

### Phase 2 — Server Rooms & Sync
- Room registry, 4-char code generator, host/player reconnect tokens, rate limiting (`CF-Connecting-IP`), server-side dictionary validation, round timer, end-of-round scoring.
- Optional Postgres persistence for `daily_boards`, `match_history`, and `solo_scores`.
- **Done when:** Two browser tabs sync lobby → round → fold → word submit → results end-to-end.

### Phase 3 — Host & Player Scenes + QR Join
- Host TV/desktop scene with local GDScript QR generator (`?room=<CODE>`), live roster, timer, counts, results table.
- Player phone scene with adaptive portrait/landscape layout and `JavaScriptBridge` query-param auto-join.
- Wire `title_screen.tscn` buttons (Join / Create / How to Play + Solo).
- **Done when:** Phone scans QR on desktop, auto-joins, plays a full round, and results match.

### Phase 4 — Deployment & Exports
- Add `word-fold` stack to `~/Documents/GitHub/server/site.yml`, Vault secret, and Cloudflare Tunnel route `wordfold-api.josephsmithberger.com -> http://word-fold:8080`.
- Export single-threaded Godot Web build (`gl_compatibility`). Deploy static files to Cloudflare Pages (`wordfold.josephsmithberger.com`) or GitHub Pages (`josephsmithberger.com/word-fold/`), and upload zip to itch.io.
- **Done when:** Both `wordfold.josephsmithberger.com` and itch.io play multiplayer over `wss://wordfold-api.josephsmithberger.com/ws` with zero static assets served from `winnie`.

### Phase 5 — Playtest & Jam Polish
- Playtest `fold_permanent` (permanent vs. unlimited), `fold_scope` (personal vs. shared), and `fold_size` (1×1 vs. 2×2).
- Verify aspect ratios (TV 16:9, itch embed, portrait/landscape phones) and reconnect handling.
