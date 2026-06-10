-- HotWatch -- resto druid multi-target HoT tracker
-- ===========================================================================
-- Up to 5 movable widgets, each locked to a player BY NAME (so it follows them
-- wherever they sit in the raid). Each widget shows:
--   * name + class color, two buff squares (MotW/GotW, Thorns), health %
--   * three HoT bars cast BY YOU: Lifebloom (with stack dots), Rejuvenation, Regrowth
--
-- Assign:  /hots unlock  -> drag widgets where you want, then /hots lock.
--          When LOCKED, target a player and LEFT-CLICK a widget to lock it to them;
--          RIGHT-CLICK clears it.
-- Built for TBC (Anniversary, Interface 20505). HoT timing comes from UnitAura,
-- filtered to auras you cast -- only you refresh your own HoTs, so that's the set
-- you care about. The squares accept any caster (a buff is a buff).
-- ===========================================================================

-- --- tuning -------------------------------------------------------------------
local MAX_WIDGETS = 5
local WIDTH       = 220
local PAD         = 3
local NAME_H      = 14
local BAR_H       = 13
local BAR_GAP     = 2
local SQ          = 13
local HEIGHT      = PAD + NAME_H + 3 * (BAR_H + BAR_GAP) + PAD
local THROTTLE    = 0.1

-- HoT bar colors (statusbar fill).
local COL_LB   = { 0.40, 0.90, 0.30 }   -- Lifebloom  : green
local COL_REJ  = { 0.75, 0.50, 1.00 }   -- Rejuvenation: purple
local COL_REG  = { 1.00, 0.60, 0.20 }   -- Regrowth   : orange

-- Spell IDs used only to look up the LOCALIZED name + icon at login (rank-agnostic;
-- the buff name is the same across ranks, so we match auras by name).
local SID = {
    lifebloom = 33763,
    rejuv     = 774,
    regrowth  = 8936,
    motw      = 1126,
    gotw      = 21849,
    thorns    = 467,
}
local NAME, ICON = {}, {}   -- filled in Init()

-- --- state --------------------------------------------------------------------
local db                 -- HotWatchDB
local widgets = {}        -- [i] = frame
local unlocked = false
local built = false
local pendingSecure = {}  -- [i]=true: secure /target macro needs (re)applying once out of combat

local function msg(s)
    DEFAULT_CHAT_FRAME:AddMessage("|cff66ff99HotWatch:|r " .. tostring(s))
end

-- --- helpers ------------------------------------------------------------------
local function shortName(n) return n and (n:match("^[^%-]+") or n) or nil end

-- Resolve a stored player name to a live unit token we can scan auras on.
local function resolveUnit(name)
    if not name then return nil end
    local lc = name:lower()
    local function hit(u) local un = UnitName(u); return un and un:lower() == lc end
    if hit("player") then return "player" end
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local u = "raid" .. i
            if UnitExists(u) and hit(u) then return u end
        end
    else
        for i = 1, 4 do
            local u = "party" .. i
            if UnitExists(u) and hit(u) then return u end
        end
    end
    if UnitExists("target") and hit("target") then return "target" end
    return nil
end

-- Scan a unit's auras for an exact (localized) spell name under `filter`.
-- Returns name, count, duration, expirationTime (or nil).
local function findAura(unit, spellName, filter)
    if not unit or not spellName then return nil end
    for i = 1, 40 do
        local n, _, count, _, dur, exp = UnitAura(unit, i, filter)
        if not n then return nil end
        if n == spellName then return n, count, dur, exp end
    end
    return nil
end

local function hasAura(unit, spellName, filter)
    return (findAura(unit, spellName, filter)) ~= nil
end

local function fmtTime(t)
    if t >= 60 then return ("%dm"):format(math.floor(t / 60)) end
    if t >= 10 then return ("%d"):format(t + 0.5) end
    return ("%.1f"):format(t)
end

local function stackDots(count)
    count = count or 0
    if count <= 0 then return "" end
    -- Black dots: high contrast against the green Lifebloom bar fill (and the
    -- white "LB" label), so the stack count reads at a glance.
    return "  " .. string.rep("|cff000000*|r", count)
end

local function setSquare(tex, present)
    if present then
        tex:SetDesaturated(false); tex:SetAlpha(1.0)
    else
        tex:SetDesaturated(true);  tex:SetAlpha(0.20)
    end
end

-- --- per-widget update --------------------------------------------------------
local function updateBar(bar, unit, spellName, showStacks)
    local n, count, dur, exp = findAura(unit, spellName, "HELPFUL PLAYER")
    if n and exp and exp > 0 then
        local rem = exp - GetTime()
        if rem < 0 then rem = 0 end
        bar:SetMinMaxValues(0, (dur and dur > 0) and dur or rem)
        bar:SetValue(rem)
        bar.time:SetText(fmtTime(rem))
        bar.bg:SetAlpha(0.30)
        bar.label:SetTextColor(1, 1, 1)
        bar.label:SetText(showStacks and (bar.short .. stackDots(count)) or bar.short)
    else
        bar:SetValue(0)
        bar.time:SetText("")
        bar.bg:SetAlpha(0.12)
        bar.label:SetTextColor(0.5, 0.5, 0.5)
        bar.label:SetText(bar.short)
    end
end

local function updateWidget(i)
    local w = widgets[i]; if not w or not w:IsShown() then return end
    local conf = db.widgets[i] or {}
    local name = conf.name

    if not name then
        w.name:SetText(unlocked and ("|cffffcc00Widget " .. i .. "|r  (L-click: assign target)")
                                 or  ("|cff808080Widget " .. i .. "|r"))
        w.hp:SetText("")
        setSquare(w.motw, false); setSquare(w.thorns, false)
        updateBar(w.bars[1], nil, NAME.lifebloom, true)
        updateBar(w.bars[2], nil, NAME.rejuv,     false)
        updateBar(w.bars[3], nil, NAME.regrowth,  false)
        return
    end

    local unit = resolveUnit(name)
    if not unit then                       -- assigned, but not in group / out of range
        w.name:SetText("|cff808080" .. name .. " (?)|r")
        w.hp:SetText("")
        setSquare(w.motw, false); setSquare(w.thorns, false)
        for _, b in ipairs(w.bars) do updateBar(b, nil, b.spell, b == w.bars[1]) end
        return
    end

    -- name + class color
    local _, class = UnitClass(unit)
    local c = class and RAID_CLASS_COLORS[class]
    w.name:SetText(name)
    if c then w.name:SetTextColor(c.r, c.g, c.b) else w.name:SetTextColor(1, 1, 1) end

    -- health
    if UnitIsDeadOrGhost(unit) then
        w.hp:SetText("|cffff4040dead|r")
    else
        local hp, hpm = UnitHealth(unit), UnitHealthMax(unit)
        w.hp:SetText(hpm > 0 and ("%d%%"):format(hp / hpm * 100 + 0.5) or "")
    end

    -- buff squares (any caster)
    setSquare(w.motw, hasAura(unit, NAME.motw, "HELPFUL") or hasAura(unit, NAME.gotw, "HELPFUL"))
    setSquare(w.thorns, hasAura(unit, NAME.thorns, "HELPFUL"))

    -- HoT bars (mine only)
    updateBar(w.bars[1], unit, NAME.lifebloom, true)
    updateBar(w.bars[2], unit, NAME.rejuv,     false)
    updateBar(w.bars[3], unit, NAME.regrowth,  false)
end

-- --- assignment ---------------------------------------------------------------
-- Left-click targets the assigned player. Targeting is a PROTECTED action, so it
-- runs through a secure /target macro on the button. SetAttribute is itself
-- blocked in combat, so if the assignment changes mid-fight we defer the macro
-- update until PLAYER_REGEN_ENABLED (the bars keep updating regardless).
local function applySecure(i)
    local f = widgets[i]; if not f then return end
    if InCombatLockdown() then pendingSecure[i] = true; return end
    local name = db.widgets[i] and db.widgets[i].name
    if name then
        f:SetAttribute("type1", "macro")
        f:SetAttribute("macrotext1", "/target " .. name)
    else
        f:SetAttribute("type1", nil)
        f:SetAttribute("macrotext1", nil)
    end
end

local function assignFromTarget(i)
    if not (UnitExists("target") and UnitIsPlayer("target")) then
        msg("target a player first, then right-click the widget."); return
    end
    local n = shortName(UnitName("target"))
    db.widgets[i] = db.widgets[i] or {}
    db.widgets[i].name = n
    msg("widget " .. i .. " -> |cffffff00" .. n .. "|r  (left-click to target them)")
    applySecure(i)
    updateWidget(i)
end

local function clearWidget(i)
    if db.widgets[i] then db.widgets[i].name = nil end
    msg("widget " .. i .. " cleared.")
    applySecure(i)
    updateWidget(i)
end

local function savePoint(i)
    local f = widgets[i]
    local p, _, rp, x, y = f:GetPoint()
    db.widgets[i] = db.widgets[i] or {}
    db.widgets[i].point = { p, rp, x, y }
end

-- --- frame construction -------------------------------------------------------
local function makeSquare(parent, icon)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetSize(SQ, SQ)
    t:SetTexture(icon)
    t:SetTexCoord(0.08, 0.92, 0.08, 0.92)   -- trim the default icon border
    return t
end

local function makeBar(parent, yTop, color, short, spellName)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetSize(WIDTH - 2 * PAD, BAR_H)
    bar:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, yTop)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(color[1], color[2], color[3])
    bar.color, bar.short, bar.spell = color, short, spellName

    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()
    bar.bg:SetColorTexture(0, 0, 0, 0.3)

    bar.label = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.label:SetPoint("LEFT", 4, 0)
    bar.label:SetText(short)

    bar.time = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.time:SetPoint("RIGHT", -4, 0)
    return bar
end

local function buildWidget(i)
    -- Secure button so LEFT-click can /target the assigned player even in combat.
    local f = CreateFrame("Button", "HotWatchWidget" .. i, UIParent, "SecureActionButtonTemplate")
    f:SetSize(WIDTH, HEIGHT)
    f.id = i
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForClicks("AnyUp")
    f:RegisterForDrag("LeftButton")

    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0, 0, 0, 0.55)

    -- name row
    f.name = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.name:SetPoint("TOPLEFT", PAD + 2, -PAD)
    f.name:SetJustifyH("LEFT")

    f.hp = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.hp:SetPoint("TOPRIGHT", -(PAD + 2), -PAD)

    f.thorns = makeSquare(f, ICON.thorns)
    f.thorns:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(PAD + 42), -(PAD - 1))
    f.motw = makeSquare(f, ICON.motw)
    f.motw:SetPoint("RIGHT", f.thorns, "LEFT", -3, 0)

    -- HoT bars
    local y0 = -(PAD + NAME_H + 1)
    f.bars = {
        makeBar(f, y0,                       COL_LB,  "LB",      NAME.lifebloom),
        makeBar(f, y0 - (BAR_H + BAR_GAP),   COL_REJ, "Rejuv",   NAME.rejuv),
        makeBar(f, y0 - 2 * (BAR_H + BAR_GAP), COL_REG, "Regrwth", NAME.regrowth),
    }

    f:SetScript("OnDragStart", function(self)
        if unlocked and not InCombatLockdown() then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        savePoint(self.id)
    end)
    -- Left-click = target (handled by the secure macro attribute, set in applySecure).
    -- Right-click = assign current target; Shift+right-click = clear. Both are insecure
    -- data edits, safe to do in a PostClick after the secure handler runs.
    f:SetScript("PostClick", function(self, button)
        if button == "RightButton" then
            if IsShiftKeyDown() then clearWidget(self.id) else assignFromTarget(self.id) end
        end
    end)

    -- position
    local conf = db.widgets[i]
    if conf and conf.point then
        f:ClearAllPoints()
        f:SetPoint(conf.point[1], UIParent, conf.point[2], conf.point[3], conf.point[4])
    else
        f:SetPoint("CENTER", UIParent, "CENTER", -320, 160 - (i - 1) * (HEIGHT + 8))
    end

    widgets[i] = f
end

-- --- mode / count -------------------------------------------------------------
local function applyMode()
    for _, f in pairs(widgets) do
        -- a faint highlight tells you it's draggable while unlocked
        f.bg:SetColorTexture(0, 0, 0, unlocked and 0.75 or 0.55)
    end
end

local function applyCount()
    for i = 1, MAX_WIDGETS do
        if widgets[i] then
            if i <= db.count then widgets[i]:Show() else widgets[i]:Hide() end
        end
    end
end

-- --- update loop --------------------------------------------------------------
local driver = CreateFrame("Frame")
local acc = 0
driver:Hide()
driver:SetScript("OnUpdate", function(_, e)
    acc = acc + e
    if acc < THROTTLE then return end
    acc = 0
    for i = 1, db.count do updateWidget(i) end
end)

-- --- slash --------------------------------------------------------------------
local function help()
    msg("commands:")
    msg("  |cffffff00/hots unlock|r / |cffffff00lock|r - drag widgets to position (unlock), then lock")
    msg("  |cffffff00/hots set <1-" .. MAX_WIDGETS .. "> <name>|r - assign a player by name")
    msg("  |cffffff00/hots clear <n>|r - clear a widget")
    msg("  |cffffff00/hots count <1-" .. MAX_WIDGETS .. ">|r - how many widgets to show")
    msg("  |cffffff00/hots reset|r - reset widget positions")
    msg("  Clicks on a widget:")
    msg("    |cffffff00LEFT-click|r        - target the assigned player")
    msg("    |cffffff00RIGHT-click|r       - set it to your current target")
    msg("    |cffffff00SHIFT+RIGHT-click|r - clear it")
    msg("  status: " .. (unlocked and "|cffffcc00UNLOCKED (drag to move)|r" or "locked") ..
        ", showing " .. db.count .. " widget(s).")
end

SLASH_HOTWATCH1 = "/hots"
SLASH_HOTWATCH2 = "/hotwatch"
SlashCmdList["HOTWATCH"] = function(raw)
    local cmd, rest = (raw or ""):match("^(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()

    if cmd == "" or cmd == "help" then
        help()
    elseif cmd == "unlock" then
        unlocked = true; applyMode(); msg("|cffffcc00unlocked|r -- drag widgets to position, then /hots lock.")
    elseif cmd == "lock" then
        unlocked = false; applyMode(); msg("locked -- right-click a widget to set its target.")
    elseif cmd == "count" then
        local n = tonumber(rest)
        if not n or n < 1 or n > MAX_WIDGETS then
            msg("usage: /hots count <1-" .. MAX_WIDGETS .. ">")
        elseif InCombatLockdown() then
            msg("can't change widget count in combat -- try again after the pull.")
        else
            db.count = n; applyCount(); msg("showing " .. n .. " widget(s).")
        end
    elseif cmd == "set" then
        local idx, name = rest:match("^(%d+)%s+(.+)$")
        idx = tonumber(idx)
        if idx and idx >= 1 and idx <= MAX_WIDGETS and name and name ~= "" then
            db.widgets[idx] = db.widgets[idx] or {}
            db.widgets[idx].name = shortName(name)
            msg("widget " .. idx .. " -> |cffffff00" .. shortName(name) .. "|r")
            applySecure(idx)
            updateWidget(idx)
        else
            msg("usage: /hots set <1-" .. MAX_WIDGETS .. "> <player name>")
        end
    elseif cmd == "clear" then
        local idx = tonumber(rest)
        if idx and widgets[idx] then clearWidget(idx) else msg("usage: /hots clear <n>") end
    elseif cmd == "reset" then
        if InCombatLockdown() then msg("can't move widgets in combat."); return end
        for i = 1, MAX_WIDGETS do
            if db.widgets[i] then db.widgets[i].point = nil end
            if widgets[i] then
                widgets[i]:ClearAllPoints()
                widgets[i]:SetPoint("CENTER", UIParent, "CENTER", -320, 160 - (i - 1) * (HEIGHT + 8))
            end
        end
        msg("positions reset.")
    else
        help()
    end
end

-- --- init ---------------------------------------------------------------------
local function Init()
    if built then return end
    built = true

    HotWatchDB = HotWatchDB or {}
    db = HotWatchDB
    db.widgets = db.widgets or {}
    db.count = db.count or 4
    if db.count < 1 then db.count = 1 elseif db.count > MAX_WIDGETS then db.count = MAX_WIDGETS end

    -- resolve localized spell names + icons (fallback to English if unavailable)
    local FALLBACK_NAME = {
        lifebloom = "Lifebloom", rejuv = "Rejuvenation", regrowth = "Regrowth",
        motw = "Mark of the Wild", gotw = "Gift of the Wild", thorns = "Thorns",
    }
    for k, id in pairs(SID) do
        local n, _, icon = GetSpellInfo(id)
        NAME[k] = n or FALLBACK_NAME[k]
        ICON[k] = icon or "Interface\\Icons\\INV_Misc_QuestionMark"
    end

    for i = 1, MAX_WIDGETS do buildWidget(i) end
    for i = 1, MAX_WIDGETS do applySecure(i) end   -- seed /target macros from saved names
    applyMode()
    applyCount()
    driver:Show()

    msg("loaded. |cffffff00/hots|r for help. Tip: |cffffff00/hots unlock|r to position, then lock + click to assign.")
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("PLAYER_REGEN_ENABLED")   -- combat ended: flush deferred /target macros
loader:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        Init()
    elseif event == "PLAYER_REGEN_ENABLED" then
        for i in pairs(pendingSecure) do
            pendingSecure[i] = nil
            applySecure(i)
        end
    end
end)
