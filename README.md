# Carta

Games and reading tools for e-ink, built as [KOReader](https://github.com/koreader/koreader)
plugins and tested on a Kobo Libra 2.

The first one is **Carta chess**: a chess engine written in pure Lua that plays at roughly
2,200 Elo, with a fast, minimal interface inspired by the
[television](https://github.com/alexpasmantier/television) fuzzy finder.

| Selecting a piece | Searching moves (`b`), board previews the highlighted one |
|---|---|
| ![A pawn selected, its two moves shown as chips](docs/images/piece-selected.png) | ![Searching "b": nine matching moves, cursor on Ba6](docs/images/search-preview.png) |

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

1. Download `carta.koplugin.zip` from Releases and unzip it, or clone this repository.
2. Copy the `carta.koplugin` folder into `.adds/koreader/plugins/` on the Kobo.
   With the Kobo connected over USB, `scripts/install.sh` does the copy and checks every file.
3. Restart KOReader and open **Tools → More tools → Chess**.

## Development

```
plugins/carta.koplugin/   the plugin: engine, screen, menu entry, self-test
tests/                    move generation (perft) and notation tests
tools/engine/             UCI front end and a match runner against Stockfish
scripts/                  test, install, package and screenshot scripts
docs/                     engine notes, Kobo setup, roadmap, product notes
```

- `scripts/test.sh` runs the checks that need only LuaJIT (also run on every push by GitHub Actions).
- `scripts/screenshots.sh` runs the real KOReader for macOS without a window, plays a scripted
  game and saves a screenshot after each step.
- `tools/engine/match.py` plays the engine against Stockfish and estimates its Elo
  (`pip install -r tools/engine/requirements.txt`, plus `luajit` and `stockfish`).

## What's next

Thirty builds over a month: poker, Go, a Tetris speed test, vocabulary flashcards, a sleep-screen
agenda and more. See [docs/roadmap.md](docs/roadmap.md).

## Credits and license

- Evaluation tables from Ronald Friederich's PeSTO.
- Chess glyphs from GNU FreeFont's FreeSerif, which ships with KOReader.
- Interface ideas from television by Alexandre Pasmantier.

Licensed under the GNU AGPL v3, the same license as KOReader. See [LICENSE](LICENSE).

Not affiliated with Rakuten Kobo or the KOReader project.
