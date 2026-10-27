--[[--
Every Carta app, in launcher order. `module` is the screen to open; apps without one are
on the roadmap and show their planned day instead.
--]]

local _ = require("gettext")

return {
    sections = {
        { id = "reading", title = _("reading") },
        { id = "board", title = _("board games") },
        { id = "cards", title = _("cards & casino") },
        { id = "party", title = _("party") },
        { id = "day", title = _("my day") },
        { id = "home", title = _("home") },
    },
    apps = {
        { id = "planner", section = "reading", title = _("Reading planner"), module = "carta/planner/screen" },
        { id = "chess", section = "board", title = _("Chess"), module = "carta/games/chess/screen" },
        { id = "caro", section = "board", title = "Cờ caro", soon = "nov 2" },
        { id = "xiangqi", section = "board", title = "Cờ tướng", soon = "nov 3" },
        { id = "cou", section = "board", title = "Cờ úp", soon = "nov 5" },
        { id = "ganh", section = "board", title = "Cờ gánh", soon = "nov 6" },
        { id = "go", section = "board", title = "Cờ vây", soon = "nov 7" },

        { id = "solitaire", section = "cards", title = _("Solitaire"), soon = "nov 8" },
        { id = "tienlen", section = "cards", title = "Tiến lên", soon = "nov 9" },
        { id = "holdem", section = "cards", title = _("Texas Hold'em"), soon = "nov 10" },
        { id = "blackjack", section = "cards", title = _("Blackjack · Xì dách"), soon = "nov 12" },
        { id = "roulette", section = "cards", title = _("Roulette"), soon = "nov 13" },
        { id = "baucua", section = "cards", title = "Bầu cua cá cọp", soon = "nov 14" },

        { id = "never", section = "party", title = _("Never have I ever"), soon = "nov 15" },
        { id = "truth", section = "party", title = _("Truth or dare"), soon = "nov 16" },
        { id = "kings", section = "party", title = _("Kings Cup"), soon = "nov 17" },
        { id = "likely", section = "party", title = _("Most likely to"), soon = "nov 18" },
        { id = "spin", section = "party", title = _("Spin the bottle"), soon = "nov 19" },
        { id = "headsup", section = "party", title = _("Heads up"), soon = "nov 20" },

        { id = "calendar", section = "day", title = _("Calendar"), soon = "nov 23" },
        { id = "todo", section = "day", title = _("To-do"), soon = "nov 24" },
        { id = "brief", section = "day", title = _("Morning brief"), soon = "nov 26" },

        { id = "lights", section = "home", title = _("Lights & scenes"), soon = "nov 27" },
        { id = "status", section = "home", title = _("Home status"), soon = "nov 28" },
    },
}
