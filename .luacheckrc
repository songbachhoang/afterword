-- Lua linter settings (luacheck), matching KOReader's runtime: LuaJIT 2.1.
std = "luajit"
max_line_length = 130
-- KOReader globals a plugin may read.
read_globals = { "G_reader_settings", "G_defaults" }
-- Unused function arguments are common in widget callbacks; unused loop variables named _ too.
unused_args = false
ignore = {
    "212/self",   -- unused self
    "21./_.*",    -- unused variables starting with _ (loop indexes such as _i)
    "42./_.*",    -- nested loops reusing _i
}
