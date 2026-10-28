--[[--
Every Carta app, in launcher order. `module` is the screen to open; apps with `soon` are
on the roadmap and show their planned date instead.
--]]

local _ = require("gettext")

return {
    sections = {
        { id = "reading", title = _("reading") },
        { id = "puzzles", title = _("puzzles & cờ") },
        { id = "cards", title = _("cards & party") },
        { id = "day", title = _("my day") },
        { id = "ai", title = _("ai") },
    },
    apps = {
        { id = "planner", section = "reading", title = _("Reading planner"), module = "carta/planner/screen" },

        { id = "chess", section = "puzzles", title = _("Chess"), module = "carta/games/chess/screen" },
        { id = "sudoku", section = "puzzles", title = _("Sudoku"), module = "carta/games/sudoku/screen" },
        { id = "xiangqi", section = "puzzles", title = "Cờ tướng", module = "carta/games/xiangqi/screen" },
        { id = "caro", section = "puzzles", title = "Cờ caro", module = "carta/games/caro/screen" },
        { id = "othello", section = "puzzles", title = "Cờ lật · Othello", module = "carta/games/othello/screen" },

        { id = "holdem", section = "cards", title = _("Texas Hold'em"), module = "carta/games/holdem/screen" },
        { id = "headsup", section = "cards", title = _("Heads up"), module = "carta/party/headsup/screen" },
        { id = "guess", section = "cards", title = _("Guess the link"), module = "carta/party/guess/screen" },

        { id = "calendar", section = "day", title = _("Family calendar"), soon = "nov 8" },
        { id = "top3", section = "day", title = _("Top 3 today"), soon = "nov 9" },
        { id = "today", section = "day", title = _("Today on the sleep screen"), soon = "nov 10" },

        { id = "claudecode", section = "ai", title = _("Claude Code remote"), soon = "nov 11" },
    },
}
