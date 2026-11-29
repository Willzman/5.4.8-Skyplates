-- Runs SkyPlates against a small imitation of the 5.4.8 client's UI API, to
-- catch Lua errors and check the stacking maths without starting the game.
--
--   lua5.1 tests/run.lua        (from the repository root)
--
-- The imitation only has the methods the client really has in 5.4.8 as far
-- as the author knows them; a call to anything else fails the run.

local clock = 100
local frames = {}
local unpack = unpack

------------------------------------------------------------------------
-- Imitation widgets
------------------------------------------------------------------------

local Region = {}
function Region:Show() self.shown = true end
function Region:Hide() self.shown = false end
function Region:IsShown() return self.shown end
function Region:SetAlpha(a) self.alpha = a end
function Region:GetAlpha() return self.alpha end
function Region:SetPoint(...) self.point = { ... } end
function Region:ClearAllPoints() self.point = nil end
function Region:SetAllPoints() end
function Region:SetWidth(w) self.width = w end
function Region:SetHeight(h) self.height = h end
function Region:GetObjectType() return self.kind end
function Region:GetName() return self.name end
function Region:SetParent(p) self.parent = p end

local Texture = setmetatable({}, { __index = Region })
function Texture:SetTexture(a) self.tex = a end
function Texture:GetTexture() return self.tex end
function Texture:SetTexCoord() end
function Texture:SetBlendMode() end
function Texture:SetVertexColor(r, g, b) self.vc = { r, g, b } end
function Texture:GetVertexColor() return unpack(self.vc or { 1, 1, 1, 1 }) end
function Texture:GetDrawLayer() return self.layer end

local FontString = setmetatable({}, { __index = Region })
function FontString:SetFont(path, size, flags) assert(path and size, "SetFont needs a path and a size") end
function FontString:SetText(t) self.text = t ~= nil and tostring(t) or nil end
function FontString:GetText() return self.text end
function FontString:SetTextColor(r, g, b) self.tc = { r, g, b } end
function FontString:GetTextColor() return unpack(self.tc or { 1, 1, 1, 1 }) end
function FontString:SetJustifyH() end
function FontString:SetWordWrap() end

local Frame = setmetatable({}, { __index = Region })
local function new(class, kind, name, parent)
    local o = setmetatable({ kind = kind, name = name, parent = parent, shown = true, alpha = 1,
        scale = 1, children = {}, regions = {}, events = {}, scripts = {} }, { __index = class })
    if parent and parent.children then parent.children[#parent.children + 1] = o end
    return o
end
function Frame:CreateTexture(name, layer)
    local t = new(Texture, "Texture", name)
    t.layer, t.parent = layer, self
    self.regions[#self.regions + 1] = t
    return t
end
function Frame:CreateFontString(name, layer, inherits)
    local t = new(FontString, "FontString", name)
    t.parent = self
    self.regions[#self.regions + 1] = t
    return t
end
function Frame:GetChildren() return unpack(self.children) end
function Frame:GetRegions() return unpack(self.regions) end
function Frame:GetNumChildren() return #self.children end
function Frame:GetNumRegions() return #self.regions end
function Frame:SetFrameStrata() end
function Frame:SetFrameLevel(l) self.level = l end
function Frame:SetScale(s) self.scale = s end
function Frame:GetScale() return self.scale end
function Frame:GetEffectiveScale()
    return self.scale * (self.parent and self.parent.GetEffectiveScale and self.parent:GetEffectiveScale() or 1)
end
function Frame:GetWidth() return self.width end
function Frame:GetHeight() return self.height end
function Frame:GetCenter() return self.cx, self.cy end
function Frame:RegisterEvent(e) self.events[e] = true end
function Frame:UnregisterEvent(e) self.events[e] = nil end
function Frame:SetScript(k, f) self.scripts[k] = f end
function Frame:GetHitRectInsets() local i = self.insets or { 0, 0, 0, 0 } return i[1], i[2], i[3], i[4] end
function Frame:IsMouseEnabled() return 1 end
function Frame:GetID() return self.id or 0 end
function Frame:SetID(id) self.id = id end
function Frame:GetFrameLevel() return self.level or 1 end
function Frame:IsProtected() return self.protected and 1 or nil, self.protected and 1 or nil end
function Frame:SetHitRectInsets(l, r, t, b)
    assert(not self.protected, "blocked: SetHitRectInsets on a protected frame")
    self.insets = { l, r, t, b }
end

local StatusBar = setmetatable({}, { __index = Frame })
function StatusBar:SetStatusBarTexture(t) self.sbtex = t end
function StatusBar:SetStatusBarColor(r, g, b) self.color = { r, g, b } end
function StatusBar:GetStatusBarColor() return unpack(self.color or { 1, 1, 1 }) end
function StatusBar:SetMinMaxValues(a, b) self.min, self.max = a, b end
function StatusBar:GetMinMaxValues() return self.min or 0, self.max or 1 end
function StatusBar:SetValue(v) self.value = v end
function StatusBar:GetValue() return self.value or 0 end

local CheckButton = setmetatable({}, { __index = Frame })
function CheckButton:SetChecked(c) self.checked = c and 1 or nil end
function CheckButton:GetChecked() return self.checked end

local Slider = setmetatable({}, { __index = Frame })
function Slider:SetMinMaxValues(a, b) self.min, self.max = a, b end
function Slider:SetValueStep(s) self.step = s end
function Slider:SetValue(v)
    self.value = v
    if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, v) end
end

local Button = setmetatable({}, { __index = Frame })
function Button:SetText(t) self.text = t end

local classes = { Frame = Frame, StatusBar = StatusBar, CheckButton = CheckButton, Slider = Slider, Button = Button }

WorldFrame = new(Frame, "Frame", "WorldFrame")
UIParent = new(Frame, "Frame", "UIParent")
WorldFrame.width, WorldFrame.height = 1820, 768

function CreateFrame(kind, name, parent, template)
    local class = assert(classes[kind], "unknown frame type " .. tostring(kind))
    local f = new(class, kind, name, parent)
    frames[#frames + 1] = f
    if name then
        _G[name] = f
        if template == "InterfaceOptionsCheckButtonTemplate" then
            _G[name .. "Text"] = f:CreateFontString()
        elseif template == "OptionsSliderTemplate" then
            _G[name .. "Text"], _G[name .. "Low"], _G[name .. "High"] =
                f:CreateFontString(), f:CreateFontString(), f:CreateFontString()
        end
    end
    return f
end

------------------------------------------------------------------------
-- Imitation game state
------------------------------------------------------------------------

local cvars = { nameplateMotion = "1", ShowClassColorInNameplate = "0", ShowVKeyCastbar = "0",
    showVKeyCastbarOnlyOnTarget = "1", showVKeyCastbarSpellName = "0" }
local units = { player = { name = "Me", guid = "P1", class = "MAGE" } }
local unitAuras = {}

function GetTime() return clock end
function GetCVar(n) if cvars[n] == nil then error("Couldn't find CVar named '" .. n .. "'") end return cvars[n] end
function SetCVar(n, v) if cvars[n] == nil then error("Couldn't find CVar named '" .. n .. "'") end cvars[n] = tostring(v) end
function UnitExists(u) return units[u] and 1 or nil end
function UnitName(u) return units[u] and units[u].name end
function UnitGUID(u) return units[u] and units[u].guid end
function UnitClass(u) if units[u] then return "x", units[u].class end end
function UnitAura(u, i, filter)
    local a = unitAuras[u] and unitAuras[u][i]
    if a then return a.name, "", a.icon, a.count, nil, a.duration, a.expires, "player", nil, nil, a.id end
end
function UnitCastingInfo() return nil end
function UnitChannelInfo() return nil end
function InCombatLockdown() return nil end
function IsInGroup() return 1 end
function IsInRaid() return nil end
function GetNumGroupMembers() return 0 end
function GetNumSubgroupMembers() return 0 end
function GetSpecialization() return 1 end
function GetSpecializationRole() return "DAMAGER" end
function GetSpellInfo(id) return "Spell" .. id, "", "Interface\\Icons\\Spell_" .. id end
local questLog = {}
function GetNumQuestLogEntries() return #questLog end
function GetQuestLogTitle(i)
    local q = questLog[i]
    return q.title, 14, nil, 0, q.header, nil, q.complete, nil, q.id
end
function GetNumQuestLeaderBoards(i) return questLog[i].objectives and #questLog[i].objectives or 0 end
function GetQuestLogLeaderBoard(n, i)
    local o = questLog[i].objectives[n]
    return o[1], o[2], o[3]
end
function InterfaceOptions_AddCategory(p) assert(p.name) end
function InterfaceOptionsFrame_OpenToCategory(p) assert(p.name) end
RAID_CLASS_COLORS = { MAGE = { r = 0.41, g = 0.8, b = 0.94 } }
SlashCmdList = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(self, m) print("  chat: " .. m) end }
bit = { band = function(a, b)
    local r, p = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then r = r + p end
        a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
    end
    return r
end }

local function fire(event, ...)
    for i = 1, #frames do
        local f = frames[i]
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end

local function tick(n, dt)
    for _ = 1, n or 1 do
        clock = clock + (dt or 0.016)
        for i = 1, #frames do
            local f = frames[i]
            if f.scripts.OnUpdate then f.scripts.OnUpdate(f, dt or 0.016) end
        end
    end
end

-- A client nameplate with the 5.4.8 layout.
local plateNo = 0
local platesProtected = true   -- the stock client; false imitates the launcher's patch
local function makePlate(name, x, y, r, g, b)
    plateNo = plateNo + 1
    local plate = new(Frame, "Frame", "NamePlate" .. plateNo, WorldFrame)
    plate.cx, plate.cy = x, y
    plate.width, plate.height = 179, 50         -- as measured in game
    plate.protected = platesProtected
    local bar = new(Frame, "Frame", nil, plate)
    local nameFrame = new(Frame, "Frame", nil, plate)
    local health = new(StatusBar, "StatusBar", nil, bar)
    local cast = new(StatusBar, "StatusBar", nil, bar)
    health:SetMinMaxValues(0, 1000)
    health:SetValue(1000)
    health:SetStatusBarColor(r, g, b)
    cast.shown = false
    local threat = bar:CreateTexture() threat.shown = false
    bar:CreateTexture()                                   -- border
    local highlight = bar:CreateTexture() highlight.shown = false
    local level = bar:CreateFontString() level:SetText("90")
    local boss = bar:CreateTexture() boss.shown = false
    local raid = bar:CreateTexture() raid.shown = false
    local elite = bar:CreateTexture() elite.shown = false
    nameFrame:CreateFontString():SetText(name)
    cast:CreateTexture()                                  -- bar texture
    cast:CreateTexture()                                  -- border
    local shield = cast:CreateTexture() shield.shown = false
    local icon = cast:CreateTexture()
    local spell = cast:CreateFontString()
    cast:CreateFontString()                               -- shadow
    return { plate = plate, bar = bar, nameFrame = nameFrame, health = health, cast = cast,
        threat = threat, highlight = highlight, elite = elite, boss = boss, icon = icon, spell = spell, shield = shield }
end

------------------------------------------------------------------------
-- The run
------------------------------------------------------------------------

local ns = {}
for _, file in ipairs({ "Core.lua", "Auras.lua", "Casters.lua", "Bosses.lua", "QuestData.lua", "Quests.lua", "Options.lua" }) do
    assert(loadfile("SkyPlates/" .. file))("SkyPlates", ns)
end

local checks = 0
local function check(cond, what)
    checks = checks + 1
    if not cond then error("FAILED: " .. what, 2) end
end

SkyPlatesDB = { stackMode = 1, stackAuto = false }   -- most of the run tests the add-on's own stacking
fire("ADDON_LOADED", "SkyPlates")
fire("PLAYER_LOGIN")
check(cvars.nameplateMotion == "0", "stacking sets nameplateMotion to overlapping")
check(cvars.showVKeyCastbarOnlyOnTarget == "0", "cast bars on every plate")

-- Five hostile mobs on top of each other, one friendly NPC, one far away.
local mobs = {}
for i = 1, 5 do mobs[i] = makePlate("Mob" .. i, 500 + i, 400 + i, 1, 0, 0) end
local friend = makePlate("Guard", 500, 401, 0, 1, 0)
local far = makePlate("Loner", 900, 400, 1, 1, 0)
tick(1)

local function ours(p) return ns.plates[p.plate] end
local function drawnY(p) local v = ours(p) return v.point[5] * v:GetEffectiveScale() end
for i = 1, 5 do
    check(ours(mobs[i]), "plate adopted")
    check(ours(mobs[i]).shown, "our plate is shown")
    check(mobs[i].bar.alpha == 0 and mobs[i].nameFrame.alpha == 0, "client art hidden")
end
tick(120)

-- No two stacked hostile plates may overlap vertically.
local ys = {}
for i = 1, 5 do ys[i] = drawnY(mobs[i]) end
table.sort(ys)
for i = 2, 5 do check(ys[i] - ys[i - 1] >= 26, "stacked plates are apart (gap " .. (ys[i] - ys[i - 1]) .. ")") end
check(math.abs(drawnY(friend) - 401) < 0.01, "friendly plate is not stacked")
check(math.abs(drawnY(far) - 400) < 0.01, "a plate with no neighbours stays put")
check(ours(mobs[1]).health.color[1] > 0.8, "hostile bar is red")
check(ours(friend).health.color[2] > 0.7, "friendly bar is green")
check(ours(far).name.text == "Loner", "name copied")
check(ours(far).pct.text == "100%", "percent shown")

-- Smoothness: a plate that has to move does it over several frames.
mobs[1].plate.cy = 460
tick(1)
local before = {}
for i = 1, 5 do before[i] = ours(mobs[i]).off end
tick(1)
local moved, jumped = false, false
for i = 1, 5 do
    local v = ours(mobs[i])
    if math.abs(v.off - before[i]) > 0.01 then moved = true end
    if math.abs(v.off - v.want) > 1 then jumped = true end
end
check(moved and jumped, "offsets ease towards their goal instead of jumping")
tick(200)
for i = 1, 5 do check(math.abs(ours(mobs[i]).off - ours(mobs[i]).want) < 0.01, "offsets settle") end

-- Target: full alpha plate with the target's name.
units.target = { name = "Mob3", guid = "M3" }
for i = 1, 5 do mobs[i].plate.alpha = i == 3 and 1 or 0.6 end
friend.plate.alpha, far.plate.alpha = 0.6, 0.6
unitAuras.target = { { name = "Burn", icon = "icon_burn", count = 3, duration = 12, expires = clock + 12, id = 77 } }
fire("PLAYER_TARGET_CHANGED")
tick(30)
local t = ours(mobs[3])
check(t.isTarget, "target found")
check(math.abs(t.off) < 0.01, "the target plate does not move")
check(t.alpha == 1 and ours(mobs[1]).alpha == SkyPlatesDB.nonTargetAlpha, "other plates are faded")
check(t.guid == "M3", "target plate knows its GUID")
check(t.aurasShown and t.auraIcons[1].shown and t.auraIcons[1].stack.text == "3", "debuff shown on the target")

-- Debuff kept up to date from the combat log after the target is dropped.
units.target = nil
for i = 1, 5 do mobs[i].plate.alpha = 1 end
fire("PLAYER_TARGET_CHANGED")
tick(10)
check(not t.isTarget and t.aurasShown, "debuff stays after dropping the target")
fire("COMBAT_LOG_EVENT_UNFILTERED", 1, "SPELL_AURA_REFRESH", false, "P1", "Me", 0x511, 0, "M3", "Mob3", 0xa48, 0, 77, "Burn", 4, "DEBUFF")
fire("COMBAT_LOG_EVENT_UNFILTERED", 1, "SPELL_AURA_APPLIED", false, "P1", "Me", 0x511, 0, "M3", "Mob3", 0xa48, 0, 88, "Chill", 16, "DEBUFF")
tick(10)
check(t.auraIcons[2] and t.auraIcons[2].shown, "second debuff added from the combat log")
fire("COMBAT_LOG_EVENT_UNFILTERED", 1, "SPELL_AURA_REMOVED", false, "P1", "Me", 0x511, 0, "M3", "Mob3", 0xa48, 0, 77, "Burn", 4, "DEBUFF")
fire("COMBAT_LOG_EVENT_UNFILTERED", 1, "SPELL_AURA_REMOVED", false, "P1", "Me", 0x511, 0, "M3", "Mob3", 0xa48, 0, 88, "Chill", 16, "DEBUFF")
tick(10)
check(not t.aurasShown, "debuffs removed from the combat log")
fire("COMBAT_LOG_EVENT_UNFILTERED", 1, "UNIT_DIED", false, nil, nil, nil, 0, "M3", "Mob3", 0xa48, 0)

-- Cast bar, then a channel (the bar runs down), then an uninterruptible cast.
local c = mobs[2]
c.cast.shown = true
c.cast:SetMinMaxValues(0, 2)
c.cast:SetValue(0.5)
c.icon:SetTexture("icon_fireball")
c.spell:SetText("Fireball")
tick(2)
local v2 = ours(c)
check(v2.cast.shown and v2.castText.text == "Fireball" and v2.castIcon.tex == "icon_fireball", "cast bar copied")
check(v2.castTime.text == "1.5", "cast time left (" .. tostring(v2.castTime.text) .. ")")
c.cast:SetValue(0.4)
tick(1)
check(v2.channel and v2.castTime.text == "0.4", "channel counts down")
c.cast.shown = false
tick(1)
check(not v2.cast.shown, "cast bar hidden when the cast ends")
c.shield.shown = true
c.cast.shown = true
tick(1)
check(v2.cast.color[1] < 0.6, "uninterruptible cast is grey")
c.cast.shown = false

-- Threat colours: in combat, in a group, glow red = on you.
fire("PLAYER_REGEN_DISABLED")
mobs[4].threat.shown = true
mobs[4].threat:SetVertexColor(1, 0, 0)
tick(10)
check(ours(mobs[4]).colorKey == "aggro", "mob on a non-tank is orange")
fire("PLAYER_REGEN_ENABLED")
tick(10)
check(ours(mobs[4]).colorKey == "hostile", "threat colour ends with combat")

-- Health animation and percent.
mobs[5].health:SetValue(250)
tick(1)
local v5 = ours(mobs[5])
check(v5.pct.text == "25%" and v5.health.value > 250, "health eases down, percent is exact")
tick(120)
check(v5.health.value == 250, "health settles")

-- Enemy player: class-coloured bar, GUID from the combat log.
local mage = makePlate("Jaina", 100, 100, 0.41, 0.8, 0.94)
fire("COMBAT_LOG_EVENT_UNFILTERED", 1, "SPELL_AURA_APPLIED", false, "P1", "Me", 0x511, 0, "PL9", "Jaina", 0x548, 0, 88, "Chill", 16, "DEBUFF")
tick(10)
check(ours(mage).kind == "enemyPlayer" and ours(mage).guid == "PL9", "player plate matched by name")
check(ours(mage).aurasShown, "debuff shown on a player without targeting")

-- A plate going away and coming back as another unit.
mage.plate.shown = false
tick(2)
check(not ours(mage).shown and not ours(mage).guid, "hidden plate is cleared")
mage.nameFrame.regions[1]:SetText("Thrall")
mage.plate.shown = true
tick(10)
check(ours(mage).shown and ours(mage).name.text == "Thrall" and not ours(mage).aurasShown, "reused plate starts clean")

-- Quest icons: quest 26858 wants three kinds of cultist killed and an item
-- from Taragaman; quest 14 is under way with its second objective done.
check(ns.questMobs[26858].n == 4, "quest data loaded")
local cultist = makePlate("Searing Blade Cultist", 1200, 600, 1, 0, 0)
local tara = makePlate("Taragaman the Hungerer", 1200, 500, 1, 0, 0)
local path = makePlate("Defias Pathstalker", 1200, 400, 1, 0, 0)
local knuckle = makePlate("Defias Knuckleduster", 1200, 300, 1, 0, 0)
tick(10)
check(not ours(cultist).questKind, "no quest, no icon")
questLog = {
    { title = "Zone", header = 1 },
    { title = "Searing Blade", id = 26858, objectives = {
        { "Searing Blade Cultist slain: 3/8", "monster", nil }, { "Searing Blade Enforcer slain: 0/5", "monster", nil },
        { "Searing Blade Warlock slain: 0/5", "monster", nil }, { "Taragaman's Heart: 0/1", "item", nil } } },
    { title = "Defias", id = 14, objectives = {
        { "Defias Highwayman slain: 1/15", "monster", nil }, { "Defias Pathstalker slain: 5/5", "monster", 1 },
        { "Defias Knuckleduster slain: 2/5", "monster", nil } } },
}
fire("QUEST_LOG_UPDATE")
tick(10)
check(ours(cultist).questKind == "K" and ours(cultist).questText.text == "3/8" and ours(cultist).questIcon.shown, "kill icon with progress")
check(ours(tara).questKind == "L" and ours(tara).questText.text == "0/1", "loot icon with progress")
check(not ours(path).questKind, "finished objective has no icon")
check(ours(knuckle).questKind == "K", "unfinished objective of the same quest has one")
check(not ours(mobs[1]).questKind, "other mobs have none")
questLog[2].complete = 1
fire("QUEST_LOG_UPDATE")
tick(10)
check(not ours(cultist).questKind and not ours(cultist).questIcon.shown, "icon goes when the quest is complete")
questLog[2].complete = nil

-- A pull too big for one column: twenty-five mobs on one spot near the top of
-- the screen. Nothing may be drawn above the top edge, and none may overlap.
local horde = {}
for i = 1, 25 do horde[i] = makePlate("Add" .. i, 900, 560 + (i % 3), 1, 0, 0) end
tick(200)
local spots, columns = {}, {}
for i = 1, 25 do
    local v = ours(horde[i])
    local x, y = v.point[4] * v:GetEffectiveScale(), v.point[5] * v:GetEffectiveScale()
    check(y <= 768 - 20, "plate " .. i .. " is below the top of the screen (y " .. y .. ")")
    check(x > 0 and x < 1820, "plate " .. i .. " is on the screen (x " .. x .. ")")
    columns[math.floor(x + 0.5)] = true
    for _, s in ipairs(spots) do
        check(math.abs(s[1] - x) >= 100 or math.abs(s[2] - y) >= 26, "plates " .. i .. " and " .. s[3] .. " do not overlap")
    end
    spots[#spots + 1] = { x, y, i }
end
local ncol = 0
for _ in pairs(columns) do ncol = ncol + 1 end
check(ncol >= 3, "the overflow went into side columns (" .. ncol .. " columns)")
for i = 1, 25 do horde[i].plate.shown = false end
tick(2)

-- A client started by the launcher: nameplates are not protected, so in the
-- add-on's own stacking the clickable area follows each drawn plate.
check(ns.unprotected == false, "stock client noticed: plates are protected")
check(mobs[1].plate.insets == nil, "and their click areas are never touched")
platesProtected = false
local free = {}
for i = 1, 6 do free[i] = makePlate("Free" .. i, 300, 200 + i, 1, 0, 0) end
tick(200)
local shifted, boxes = 0, {}
for i = 1, 6 do
    local v, ins = ours(free[i]), free[i].plate.insets
    if math.floor(v.off + 0.5) ~= 0 then shifted = shifted + 1 end
    -- The click area the client would use: the plate's box moved in by the insets.
    local p = free[i].plate
    local left, right = p.cx - p.width / 2 + ins[1], p.cx + p.width / 2 - ins[2]
    local top, bottom = p.cy + p.height / 2 - ins[3], p.cy - p.height / 2 + ins[4]
    local s = v:GetEffectiveScale()
    local x, y = v.point[4] * s, v.point[5] * s
    local d = SkyPlatesDB
    local u = WorldFrame:GetEffectiveScale() * d.scale
    check(math.abs((left + right) / 2 - x) <= 1 and math.abs(right - left - d.width * u) <= 1,
        "click area of plate " .. i .. " is as wide as its bar and under it")
    check(math.abs(bottom - (y - (d.height / 2 + 1) * u)) <= 1 and math.abs(top - (y + (d.height / 2 + d.fontSize + 4) * u)) <= 1,
        "click area of plate " .. i .. " covers its bar and name")
    boxes[i] = { bottom, top }
end
for i = 1, 6 do
    for j = i + 1, 6 do
        check(boxes[i][2] <= boxes[j][1] or boxes[j][2] <= boxes[i][1],
            "click areas of plates " .. i .. " and " .. j .. " do not overlap")
    end
end
check(shifted == 5, "five of the six were pushed up (" .. shifted .. ")")
free[6].plate.shown = false
tick(2)
local ins = free[6].plate.insets
check(ins[1] == 0 and ins[2] == 0 and ins[3] == 0 and ins[4] == 0, "a plate that goes away gets its click area back")
for i = 1, 5 do free[i].plate.shown = false end
tick(2)

-- Casters first: a caster keeps its place in a stack even when it is not the
-- lowest plate, the others move around it, and it is drawn in front.
local melee1 = makePlate("Twilight Enforcer", 900, 300, 1, 0, 0)
local caster = makePlate("Twilight Firecatcher", 900, 304, 1, 0, 0)
local melee2 = makePlate("Crimsonborne Guardian", 900, 308, 1, 0, 0)
tick(200)
check(ours(caster).caster == true and ours(melee1).caster == false, "the caster is told from the others")
check(math.abs(ours(caster).off) < 0.5, "the caster stays where its mob is (" .. ours(caster).off .. ")")
check(ours(melee1).off > 10 and ours(melee2).off > 10, "the others are pushed up around it")
check(ours(caster).level == 10 and ours(melee1).level == 5, "and it is drawn in front of them")
SkyPlatesDB.casterPriority = false
tick(200)
check(math.abs(ours(melee1).off) < 0.5 and ours(caster).off > 10, "with the option off the lowest plate stays put")
check(ours(caster).level == 5, "and nothing is drawn in front")
SkyPlatesDB.casterPriority = true
melee1.plate.shown, caster.plate.shown, melee2.plate.shown = false, false, false
tick(2)

-- Distance: a launcher client keeps each plate's squared distance in its ID.
-- Far plates are faded and stack after near ones; very far ones are hidden,
-- unstacked and unclickable. Without the number nothing changes.
local near = makePlate("Near Mob", 1650, 560, 1, 0, 0)
local farMob = makePlate("Far Mob", 1650, 556, 1, 0, 0)
local unknown = makePlate("Unknown Mob", 150, 620, 1, 0, 0)
near.plate.id, farMob.plate.id = 1 * 2048 + 20, 2 * 2048 + 35
tick(200)
local base = ours(unknown).alpha
check(ours(near).alpha == base, "a plate 20 yards away is not faded")
check(math.abs(ours(farMob).alpha - base * SkyPlatesDB.farAlpha) < 0.001, "a plate 35 yards away is faded (" .. ours(farMob).alpha .. ")")
check(math.abs(ours(near).off) < 0.5 and ours(farMob).off > 10, "the near plate keeps its place; the far one moves")
SkyPlatesDB.hideDistance = 32
tick(200)
check(ours(farMob).alpha == 0, "past the hide distance it is not drawn")
check(farMob.plate.insets[1] + farMob.plate.insets[2] > farMob.plate.width, "and has no click area")
check(ours(unknown).alpha == base, "a plate with no distance is left alone")
farMob.plate.id = 2 * 2048 + 20
tick(200)
check(ours(farMob).alpha == base and farMob.plate.insets[1] + farMob.plate.insets[2] < farMob.plate.width, "coming closer brings it back")
check(ours(farMob).off > 10 or ours(near).off > 10, "and it stacks again")
farMob.plate.id = 2 * 2048 + 15 * 64 + 20
tick(1)
check(ours(farMob).alpha < base and ours(farMob).alpha > 0, "a plate fades out over a moment, not at once")
tick(200)
check(ours(farMob).alpha == 0, "a mob 15 yards above or below is not drawn")
SkyPlatesDB.hideHeight = 31
tick(200)
check(ours(farMob).alpha == base, "unless hiding by height is off")
SkyPlatesDB.hideHeight = 10
farMob.plate.id = 2 * 2048 + 4 * 64 + 20
tick(200)
check(ours(farMob).alpha == base, "a few yards up a slope is still shown")
SkyPlatesDB.hideDistance = 60

-- The same number says which unit a plate is, so a debuff from the combat
-- log lands on the right one of two mobs with the same name, untargeted.
local twinA = makePlate("Twin", 400, 650, 1, 0, 0)
local twinB = makePlate("Twin", 700, 650, 1, 0, 0)
twinA.plate.id, twinB.plate.id = 0x1B2C3 * 2048 + 12, 0x1B2C4 * 2048 + 14
fire("COMBAT_LOG_EVENT_UNFILTERED", 1, "SPELL_AURA_APPLIED", false, "P1", "Me", 0x511, 0, "0xF130AAAA00A1B2C4", "Twin", 0xa48, 0, 88, "Chill", 16, "DEBUFF")
tick(20)
check(ours(twinB).guid == "0xF130AAAA00A1B2C4" and ours(twinB).aurasShown, "debuff shown on the mob it is on, never targeted")
check(not ours(twinA).aurasShown, "and not on its twin")
fire("COMBAT_LOG_EVENT_UNFILTERED", 1, "SPELL_AURA_APPLIED", false, "P1", "Me", 0x511, 0, "0xF130AAAA00A1B2C3", "Twin", 0xa48, 0, 88, "Chill", 16, "DEBUFF")
tick(20)
check(ours(twinA).aurasShown and ours(twinB).aurasShown, "an area debuff shows on both")
fire("COMBAT_LOG_EVENT_UNFILTERED", 1, "SPELL_AURA_REMOVED", false, "P1", "Me", 0x511, 0, "0xF130AAAA00A1B2C4", "Twin", 0xa48, 0, 88, "Chill", 16, "DEBUFF")
tick(20)
check(ours(twinA).aurasShown and not ours(twinB).aurasShown, "and goes from the one it ends on")
fire("COMBAT_LOG_EVENT_UNFILTERED", 1, "UNIT_DIED", false, nil, nil, nil, 0, "0xF130AAAA00A1B2C3", "Twin", 0xa48, 0)
twinA.plate.shown, twinB.plate.shown = false, false
near.plate.shown, farMob.plate.shown, unknown.plate.shown = false, false, false
tick(2)
-- Automatic mode follows what the client allows.
SkyPlatesDB.stackAuto = true
ns.unprotected = true
ns.AutoStack()
check(SkyPlatesDB.stackMode == 1 and cvars.nameplateMotion == "0", "automatic: add-on stacking on a launcher client")
ns.unprotected = false
ns.AutoStack()
check(SkyPlatesDB.stackMode == 2 and cvars.nameplateMotion == "1", "automatic: game stacking on a stock client")
SkyPlatesDB.stackAuto, SkyPlatesDB.stackMode = false, 1
ns.Apply()
platesProtected = true

-- Options: every control, the slash command, the dump, a reset.
check(SkyPlatesOptions and SkyPlatesOptions.refresh, "options panel exists")
SkyPlatesOptions.refresh()
for _, key in ipairs({ "stackFriendly", "classColors", "threatColors", "castBar", "auras", "questIcons", "showLevel", "smoothHealth" }) do
    local cb = _G["SkyPlatesOpt_" .. key]
    cb:SetChecked(not SkyPlatesDB[key])
    cb.scripts.OnClick(cb)
    tick(8)
end
-- Stacking modes: smooth and clickable (the game stacks, we ease), off, add-on again.
SkyPlatesOpt_stackMode.scripts.OnClick(SkyPlatesOpt_stackMode)
tick(60)
check(SkyPlatesDB.stackMode == 2 and cvars.nameplateMotion == "1", "clickable mode asks the game to stack")
local function drawn(p) local v = ours(p) local s = v:GetEffectiveScale() return v.point[4] * s, v.point[5] * s end
for i = 1, 5 do
    local x, y = drawn(mobs[i])
    check(math.abs(x - mobs[i].plate.cx) < 0.01 and math.abs(y - mobs[i].plate.cy) < 0.01, "clickable mode: at rest, drawn exactly on the game's plate")
end
-- The game shoves one plate up 40: ours does not jump, then arrives.
local _, y0 = drawn(mobs[2])
mobs[2].plate.cy = mobs[2].plate.cy + 40
tick(1)
local _, y1 = drawn(mobs[2])
check(y1 - y0 > 0.5 and y1 - y0 < 15, "a shoved plate eases instead of jumping (moved " .. (y1 - y0) .. ")")
local _, other = drawn(mobs[4])
check(math.abs(other - mobs[4].plate.cy) < 0.01, "the others stay where they are")
tick(120)
_, y1 = drawn(mobs[2])
check(math.abs(y1 - mobs[2].plate.cy) < 0.01, "and ends exactly on the game's plate")
-- The camera turns: every plate moves 60 sideways and ours follow at once.
for _, p in ipairs({ mobs[1], mobs[2], mobs[3], mobs[4], mobs[5], far, friend }) do p.plate.cx = p.plate.cx + 60 end
tick(1)
for i = 1, 5 do
    local x = drawn(mobs[i])
    check(math.abs(x - mobs[i].plate.cx) < 0.01, "a camera turn is followed without lag")
end
-- The game stacks three plates off the top of the screen: ours stay in view,
-- side by side along the top edge, and return when the game brings them back.
local home = {}
for i = 1, 3 do home[i] = mobs[i].plate.cy mobs[i].plate.cy = 800 + i * 30 end
tick(120)
local xs = {}
for i = 1, 3 do
    local x, y = drawn(mobs[i])
    check(y <= 768 - 20 and y > 700, "a plate the game put off screen is drawn at the top edge (y " .. y .. ")")
    xs[i] = x
end
table.sort(xs)
check(xs[2] - xs[1] >= 150 and xs[3] - xs[2] >= 150, "plates along the top edge are side by side")
local _, onscreen = drawn(mobs[4])
check(math.abs(onscreen - mobs[4].plate.cy) < 0.01, "plates still on screen are untouched")
for i = 1, 3 do mobs[i].plate.cy = home[i] end
tick(1)
local _, back = drawn(mobs[1])
check(back > home[1] + 50, "coming back on screen, it glides down rather than jumping")
tick(150)
for i = 1, 3 do
    local x, y = drawn(mobs[i])
    check(math.abs(x - mobs[i].plate.cx) < 0.01 and math.abs(y - mobs[i].plate.cy) < 0.01, "and ends exactly on the game's plate")
end
SkyPlatesOpt_stackMode.scripts.OnClick(SkyPlatesOpt_stackMode)
tick(60)
check(SkyPlatesDB.stackMode == 3 and cvars.nameplateMotion == "0", "off lets plates overlap")
for i = 1, 5 do check(math.abs(ours(mobs[i]).off) < 0.01, "off: no offsets") end
SkyPlatesOpt_stackMode.scripts.OnClick(SkyPlatesOpt_stackMode)
tick(60)
check(SkyPlatesDB.stackMode == 1 and cvars.nameplateMotion == "0", "back to add-on stacking")
check(ours(far).name.text:find("90") ~= nil, "level shown when enabled (" .. ours(far).name.text .. ")")
for _, key in ipairs({ "scale", "width", "height", "fontSize", "targetScale", "nonTargetAlpha", "fadeDistance", "hideDistance", "hideHeight", "farAlpha", "stackSpeed", "stackSpacing", "auraSize" }) do
    local s = _G["SkyPlatesOpt_" .. key]
    s:SetValue(s.max)
    tick(4)
    s:SetValue(s.min)
    tick(4)
end
for _ = 1, 5 do SkyPlatesOpt_texture.scripts.OnClick(SkyPlatesOpt_texture) tick(2) end
-- Health text: each format in turn, on a mob at 250 of 1000 and a boss-sized one.
local boss = makePlate("Boss", 1500, 300, 1, 0, 0)
boss.health:SetMinMaxValues(0, 87400000)
boss.health:SetValue(43700000)
local seen = {}
for _ = 1, 5 do
    SkyPlatesOpt_healthText.scripts.OnClick(SkyPlatesOpt_healthText)
    tick(3)
    seen[SkyPlatesDB.healthText] = { v5.pct.text, ours(boss).pct.text, v5.pct.shown }
end
check(seen[1][1] == "25%" and seen[1][2] == "50%", "health text: percent")
check(seen[2][1] == "250" and seen[2][2] == "43.70M", "health text: current (" .. seen[2][2] .. ")")
check(seen[3][1] == "250 / 1000" and seen[3][2] == "43.70M / 87.40M", "health text: current / max")
check(seen[4][1] == "250  25%", "health text: current and percent")
check(seen[5][3] == false and seen[1][3] == true, "health text: none hides it")
SlashCmdList.SKYPLATES("")
SlashCmdList.SKYPLATES("dump")
check(#SkyPlatesDB.dump > 20, "dump written")
SlashCmdList.SKYPLATES("reset")
tick(60)
check(SkyPlatesDB.width == 112 and SkyPlatesDB.stackMode == 2 and cvars.nameplateMotion == "1", "reset restores defaults")

-- Bosses: a skull before the name of a dungeon boss (by name, from the
-- realm's instance data) and of anything the game itself gives a skull.
local umbriss = makePlate("General Umbriss", 300, 650, 1, 0, 0)
local trash = makePlate("Twilight Drake", 500, 650, 1, 0, 0)
local raidBoss = makePlate("Some Raid Boss", 700, 650, 1, 0, 0)
local friend = makePlate("General Umbriss", 1100, 650, 0, 1, 0)
raidBoss.boss.shown, raidBoss.elite.shown = true, true
tick(60)
check(ours(umbriss).name.text:find("Skull", 1, true) ~= nil and ours(umbriss).name.text:find("General Umbriss", 1, true) ~= nil,
    "a dungeon boss gets a skull before its name (" .. ours(umbriss).name.text .. ")")
check(ours(trash).name.text == "Twilight Drake", "other mobs do not")
check(ours(umbriss).name.text:find("^|cff%x+90|r |T") ~= nil, "its level comes first, with the level option off (" .. ours(umbriss).name.text .. ")")
check(ours(raidBoss).name.text:find("^|cff%x+%?%?|r |T") ~= nil, "a raid boss reads ?? then the skull (" .. ours(raidBoss).name.text .. ")")
check(ours(raidBoss).name.text:find("Skull", 1, true) ~= nil, "a unit the game gives a skull gets one")
check(ours(friend).name.text == "General Umbriss", "a friendly unit with a boss's name does not")
SkyPlatesDB.bossIcon = false
ns.Apply()
tick(60)
check(ours(umbriss).name.text == "General Umbriss", "with the option off there is no skull")
SkyPlatesDB.bossIcon = true

-- Nameplate range: handed to the game through WorldFrame's ID.
ns.Apply()
check(WorldFrame:GetID() == 41, "the game's own range by default (" .. WorldFrame:GetID() .. ")")
SkyPlatesDB.plateRange = 55
ns.Apply()
check(WorldFrame:GetID() == 55, "the chosen range is handed to the game")
SkyPlatesDB.plateRange = 500
ns.Apply()
check(WorldFrame:GetID() == 41, "a range the game would not take is not handed over")
SkyPlatesDB.plateRange = 41

print(("ok: %d checks passed, %d client plates"):format(checks, plateNo))
