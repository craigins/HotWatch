-- luacheck config for the HotWatch WoW addon (Lua 5.1 runtime).
std = "lua51"
max_line_length = false
self = false

globals = {
    "HotWatchDB",
    "SlashCmdList",
    "SLASH_HOTWATCH1", "SLASH_HOTWATCH2",
}

ignore = {
    "113",  -- accessing an undefined global (WoW API)
    "143",  -- accessing an undefined field of a global
}
