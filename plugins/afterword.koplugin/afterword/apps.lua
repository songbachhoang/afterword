--[[--
Every Afterword app, in launcher order. `module` is the screen to open; apps with `soon` are
on the roadmap and show their planned date instead.
--]]

local _ = require("gettext")

return {
    sections = {
        { id = "reading", title = _("reading") },
        { id = "puzzles", title = _("puzzles & board games") },
        { id = "cards", title = _("cards & party") },
        { id = "day", title = _("my day") },
        { id = "ai", title = _("ai") },
    },
    apps = {
        { id = "planner", section = "reading", title = _("Reading planner"), module = "afterword/planner/screen" },

        { id = "chess", section = "puzzles", title = _("Chess"), module = "afterword/games/chess/screen" },
        { id = "sudoku", section = "puzzles", title = _("Sudoku"), module = "afterword/games/sudoku/screen" },
        { id = "xiangqi", section = "puzzles", title = _("Xiangqi"), module = "afterword/games/xiangqi/screen" },
        { id = "caro", section = "puzzles", title = _("Gomoku"), module = "afterword/games/caro/screen" },
        { id = "othello", section = "puzzles", title = _("Othello"), module = "afterword/games/othello/screen" },

        { id = "holdem", section = "cards", title = _("Texas Hold'em"), module = "afterword/games/holdem/screen" },
        { id = "headsup", section = "cards", title = _("Heads up"), module = "afterword/party/headsup/screen" },
        { id = "guess", section = "cards", title = _("Guess the link"), module = "afterword/party/guess/screen" },

        { id = "calendar", section = "day", title = _("Family calendar"), module = "afterword/day/calendar_screen" },
        { id = "top3", section = "day", title = _("Top 3 today"), module = "afterword/day/top3_screen" },
        { id = "today", section = "day", title = _("Today on the sleep screen"), module = "afterword/day/today_screen" },

        { id = "claudecode", section = "ai", title = _("Claude Code remote"), soon = "nov 11" },
    },
}
