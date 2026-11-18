# Afterword for KOReader

Games and reading tools for e-ink: a reading planner with a Dropbox inbox, chess, xiangqi,
sudoku, gomoku, Othello, Hold'em and party games. Screens are laid out like television (tv):
a `>` prompt, a main panel, a results panel and one hint bar.

## Install on a Kobo

1. The Kobo needs firmware 4.x, with KOReader and NickelMenu installed
   (NiLuJe's One-Click Package from MobileRead).
2. Copy this whole `afterword.koplugin` folder into `/mnt/onboard/.adds/koreader/plugins/`:
   - over USB: connect the Kobo, open `.adds/koreader/plugins/` (hidden folder:
     Cmd+Shift+. in Finder) and drag the folder in; or
   - over Wi-Fi, from a clone of the repository with KOReader's SSH server on
     (Settings → Network → SSH server): `scripts/install.sh <KOBO_IP>`; or
   - from the Kobo itself, with the AppStore plugin (search for Afterword).
3. Restart KOReader. Open it from Tools → More tools → Afterword.

To uninstall, delete the folder and `koreader/settings/afterword/` (saved games and settings). Afterword's menu → "Delete Afterword's saved data" removes that folder for you.

## Reading planner

- Shelves: now (at most 3), next, someday, let go, done. Tap a book to select it, tap it
  again (or **read**) to open it. **finish by…** sets a date; the prompt shows tonight's plan.
- Dropbox inbox: see `docs/dropbox-setup.md` in the repository. **sync** checks for new books.

## Playing chess

- Tap a piece: its moves appear as chips and as dots on the board. Tap a dot or a chip to play.
- Tap the prompt (or "search") and type a move: `nf3`, `exd5`, `o-o` or `e2e4`.
  An exact match plays straight away; otherwise the matches are listed.
- Page buttons: forward browses all legal moves, back undoes.
  In a list, both move the cursor; the board previews the move under it.
- Menu: new game as white, black or two players; strength easy, medium, hard (3 s a move) or max (10 s).
- The game saves after every move and resumes where you left off.

The `afterword/dev/` folder is for development only. It runs only when KOReader starts
with `AFTERWORD_AUTOTEST` set.
