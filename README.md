# Carta

Games and reading tools for e-ink, built as [KOReader](https://github.com/koreader/koreader)
plugins and tested on a Kobo Libra 2.

So far: a **reading planner** with a Dropbox inbox, and **Carta chess**, a pure-Lua engine
that plays at roughly 2,200 Elo. Every screen follows the fast, minimal style of the
[television](https://github.com/alexpasmantier/television) fuzzy finder.

| The launcher | Selecting a piece | Searching moves (`b`) |
|---|---|---|
| ![Carta launcher: apps grouped by section, upcoming ones with their dates](docs/images/hub.png) | ![A pawn selected, its two moves shown as chips](docs/images/piece-selected.png) | ![Searching "b": nine matching moves, cursor on Ba6](docs/images/search-preview.png) |

## Reading planner

- **Shelves:** now (at most 3), next, someday, let go, done. Books on the device are found and
  placed automatically: half-read books on next, finished ones on done.
- **Time left at your pace:** KOReader's reading statistics give seconds per page for each book.
- **Finish by a date:** pick this week, 2 weeks, end of month or next month; the planner turns it
  into minutes a day and shows tonight's plan first. Tap it to start reading.
- **Dropbox inbox:** books dropped into a Dropbox app folder arrive on the Kobo and land on next,
  also on models where Kobo doesn't offer Dropbox. Setup: [docs/dropbox-setup.md](docs/dropbox-setup.md).

![Reading planner: Now shelf with time left and minutes a day](docs/images/planner-now.png)

## Carta chess

- **Engine:** iterative deepening alpha-beta with a transposition table, null-move pruning,
  late move reductions and quiescence search; PeSTO evaluation tables. One Lua file, no
  dependencies beyond LuaJIT. Details and measurements: [docs/engine.md](docs/engine.md).
- **Strength:** about 2,200–2,400 Elo against Stockfish's strength-limited mode, also at a
  speed that stands in for the Kobo. These are 40-game estimates; see the caveats in the engine notes.
- **Interface:** a `>` prompt, a board, a results panel and a hint bar. Tap a piece and its moves
  appear as chips; tap the prompt and type `nf3`, `exd5` or `o-o` to find a move. Page buttons
  browse moves and undo.
- **E-ink first:** each tap refreshes only the part of the screen that changed, with a full
  refresh every 10 moves to clear ghosting. The computer thinks in 120 ms slices, so taps are
  never blocked.
- Play as white or black, or two players. Four strengths, from instant to 10 seconds a move.
  The game saves after every move.

## Install

You need a Kobo (or any device) running KOReader. On a Kobo, that means firmware 4.x with
KOReader and NickelMenu; [docs/kobo-setup.md](docs/kobo-setup.md) walks through it.

- **From the Kobo:** install the [AppStore plugin](https://github.com/omer-faruq/appstore.koplugin),
  search for Carta and tap Install. AppStore also offers each new release as an update.
- **By hand:** download `carta.koplugin.zip` from Releases, unzip it and copy the
  `carta.koplugin` folder into `.adds/koreader/plugins/` on the Kobo.
- **From a clone:** `scripts/install.sh` copies over USB, or `scripts/install.sh <kobo-ip>`
  over Wi-Fi with KOReader's SSH server on. Both check every file
  ([docs/kobo-setup.md](docs/kobo-setup.md)).

Then restart KOReader and open **Tools → More tools → Carta**.

To release: set `version` in `plugins/carta.koplugin/_meta.lua`, commit, and push a tag
of the same version (`v0.2.0`). CI runs the tests and publishes `carta.koplugin.zip`.

## Development

```
plugins/carta.koplugin/   the plugin; one menu entry (Tools → Carta) opens the launcher
  carta/hub.lua           television-style launcher; carta/apps.lua lists every app
  carta/ui/               shared kits: drawing (kit), screen layout (screen),
                          boards on squares or intersections (board), background work (thinker)
  carta/games/chess/      engine and chess screen
  carta/planner/          reading planner and Dropbox inbox; carta/net/ holds the Dropbox client
  carta/store.lua         saved state, one file per app in settings/carta/
  carta/dev/              self-test and board gallery, never installed or packaged
tests/                    move generation (perft), notation and planner rules tests
tools/                    UCI front end, Stockfish match runner, fake Dropbox for tests
scripts/                  test, install, package and screenshot scripts
docs/                     engine notes, Kobo setup, roadmap, product notes
```

- `scripts/test.sh` runs the checks that need only LuaJIT (also run on every push by GitHub Actions).
- `scripts/screenshots.sh` runs the real KOReader for macOS without a window, plays a scripted
  game and saves a screenshot after each step.
- `tools/engine/match.py` plays the engine against Stockfish and estimates its Elo
  (`pip install -r tools/engine/requirements.txt`, plus `luajit` and `stockfish`).

## What's next

Fourteen days of e-ink, November 1–14, 2026: Sudoku, cờ tướng and caro, Tiến lên and Texas
Hold'em with no real money, a party game, Claude while reading and as a Claude Code remote,
and calendar, sleep-screen agenda and smart-home tools. See [docs/roadmap.md](docs/roadmap.md).

## Credits and license

- Evaluation tables from Ronald Friederich's PeSTO.
- Chess glyphs from GNU FreeFont's FreeSerif, which ships with KOReader.
- Interface ideas from television by Alexandre Pasmantier.

Licensed under the GNU AGPL v3, the same license as KOReader. See [LICENSE](LICENSE).

Not affiliated with Rakuten Kobo or the KOReader project.
