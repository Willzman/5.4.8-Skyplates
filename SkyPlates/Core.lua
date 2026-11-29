-- SkyPlates: flat, modern-style nameplates for the 5.4.8 (18414) client.
--
-- The 5.4.8 client has no nameplate API: a nameplate is an unnamed-unit frame
-- under WorldFrame that the client moves, shows and fills in by itself. So
-- this add-on finds those frames, makes the client's own art invisible, and
-- draws its own plate that copies what the client's plate says (health, name,
-- level, cast, threat glow, raid mark).
--
-- Our plate is not a child of the client's plate: it is a WorldFrame child we
-- place every frame at the client plate's position plus a stacking offset.
-- That is what makes smooth stacking possible, since the client's plate
-- cannot be moved. The clickable area stays where the client put it.
--
-- Licence: GPL v3 (see LICENSE in the repository).

local ADDON, ns = ...

local abs, floor, min, max = math.abs, math.floor, math.min, math.max
local format, sort, pairs, select = string.format, table.sort, pairs, select

local FONT = "Fonts\\ARIALN.TTF"

ns.textures = {
    { "Flat",     "Interface\\Buttons\\WHITE8X8" },
    { "Blizzard", "Interface\\TargetingFrame\\UI-StatusBar" },
    { "Raid",     "Interface\\RaidFrame\\Raid-Bar-Hp-Fill" },
    { "Skills",   "Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar" },
}

-- 1: the add-on spreads the plates itself; a pushed-up plate is still
--    clicked where the game put it (the game blocks add-ons from moving a
--    nameplate's clickable area in combat).
-- 2: the game spreads its own plates, so every plate is clicked where it
--    is, and we ease our plate towards the game's.
-- 3: plates overlap.
ns.stackModes = { "Smooth, add-on", "Smooth, game stacking", "Off (overlap)" }
local STACK_SMOOTH, STACK_GAME = 1, 2

-- What the text on the health bar says.
ns.healthTexts = { "Percent", "Current", "Current / Max", "Current and percent", "None" }
local HEALTH_NONE = 5

ns.defaults = {
    scale = 1,
    width = 112,
    height = 12,
    fontSize = 10,
    texture = 1,
    healthText = 1,          -- index into ns.healthTexts
    showLevel = false,
    classColors = true,
    threatColors = true,
    smoothHealth = true,
    castBar = true,
    castHeight = 10,
    questIcons = true,
    casterPriority = true,
    bossIcon = true,
    plateRange = 41,         -- yards; the game's own nameplate range
    fadeDistance = 30,
    hideDistance = 60,
    hideHeight = 10,
    farAlpha = 0.35,
    auras = true,
    auraSize = 20,
    maxAuras = 5,
    stackMode = 2,           -- index into ns.stackModes
    stackAuto = true,        -- pick the mode from what the client allows, until the player picks one
    stackFriendly = false,
    stackSpeed = 10,
    stackSpacing = 4,
    nonTargetAlpha = 0.7,
    targetScale = 1.1,
}

local COLORS = {
    hostile        = { 0.86, 0.22, 0.20 },
    neutral        = { 0.90, 0.78, 0.20 },
    friendly       = { 0.25, 0.75, 0.25 },
    friendlyPlayer = { 0.25, 0.50, 0.95 },
    tapped         = { 0.55, 0.55, 0.55 },
    -- threat
    tankAggro      = { 0.30, 0.60, 1.00 },
    tankLosing     = { 1.00, 0.80, 0.10 },
    aggro          = { 1.00, 0.50, 0.00 },
    highThreat     = { 1.00, 0.90, 0.20 },
    -- cast
    cast           = { 1.00, 0.70, 0.00 },
    castShield     = { 0.55, 0.55, 0.55 },
}

local db
local plates = {}      -- client plate -> our plate
local ours = {}        -- our WorldFrame children, so the scan skips them
local active = {}      -- our plates shown this frame (reused array)
local plateCount = 0
local worldChildren = 0

local hasTarget, targetName
local targetSettle = 0  -- frames to wait after a target change before trusting alpha
local useThreat, isTank, inCombat = false, false, false
local rosterClass = {}  -- group member name -> class token

ns.plates = plates

------------------------------------------------------------------------
-- Small drawing helpers
------------------------------------------------------------------------

-- A one-unit-thick rectangle outline around `anchor`, `o` units away from it.
local function Ring(parent, anchor, o, layer, r, g, b, a)
    local t = {}
    for i = 1, 4 do
        t[i] = parent:CreateTexture(nil, layer)
        t[i]:SetTexture(r, g, b, a)
    end
    t[1]:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", -(o + 1), o)
    t[1]:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", o + 1, o)
    t[1]:SetHeight(1)
    t[2]:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -(o + 1), -o)
    t[2]:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", o + 1, -o)
    t[2]:SetHeight(1)
    t[3]:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -o, o)
    t[3]:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMLEFT", -o, -o)
    t[3]:SetWidth(1)
    t[4]:SetPoint("TOPLEFT", anchor, "TOPRIGHT", o, o)
    t[4]:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", o, -o)
    t[4]:SetWidth(1)
    return t
end

local function RingColor(t, r, g, b, a)
    for i = 1, 4 do t[i]:SetTexture(r, g, b, a) end
end

local function RingShown(t, shown)
    for i = 1, 4 do
        if shown then t[i]:Show() else t[i]:Hide() end
    end
end

local function Text(parent, size)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, size, "OUTLINE")
    fs:SetTextColor(1, 1, 1)
    return fs
end

local function IsType(obj, kind)
    return obj and obj.GetObjectType and obj:GetObjectType() == kind
end

------------------------------------------------------------------------
-- Building our plate
------------------------------------------------------------------------

local function Style(v)
    local w, h = db.width, db.height
    local tex = (ns.textures[db.texture] or ns.textures[1])[2]

    v:SetWidth(w)
    v:SetHeight(h)
    v.health:SetStatusBarTexture(tex)

    v.name:SetFont(FONT, db.fontSize, "OUTLINE")
    v.name:SetWidth(w + 50)
    v.name:SetHeight(db.fontSize + 2)
    v.pct:SetFont(FONT, max(7, db.fontSize - 1), "OUTLINE")
    if db.healthText ~= HEALTH_NONE then v.pct:Show() else v.pct:Hide() end

    v.cast:SetHeight(db.castHeight)
    v.cast:SetStatusBarTexture(tex)
    v.castText:SetFont(FONT, max(7, db.castHeight - 1), "OUTLINE")
    v.castTime:SetFont(FONT, max(7, db.castHeight - 1), "OUTLINE")
    v.castText:SetWidth(max(10, w - 30))
    v.castText:SetHeight(db.castHeight)
    local iconSize = h + db.castHeight + 3
    v.castIcon:SetWidth(iconSize)
    v.castIcon:SetHeight(iconSize)

    if v.r.raid then
        v.r.raid:SetWidth(h + 6)
        v.r.raid:SetHeight(h + 6)
    end
    ns.StyleQuestIcon(v)

    -- Make the next update redo everything that is cached.
    v.pctVal, v.label, v.colorKey, v.isTarget, v.hpNow = nil, nil, nil, nil, nil
    v.nextSlow = 0
    ns.StyleAuras(v)
end

-- The raid mark sits right of the bar, after the quest icon when there is one.
function ns.PlaceRaidIcon(v)
    local raid = v.r.raid
    if not raid then return end
    raid:ClearAllPoints()
    if v.questKind then
        raid:SetPoint("LEFT", v.questText, "RIGHT", 3, 0)
    else
        raid:SetPoint("LEFT", v, "RIGHT", 4, 0)
    end
end

local function Build(plate, bHealth, bCast, r, barFrame, nameFrame)
    local v = CreateFrame("Frame", nil, WorldFrame)
    ours[v] = true
    plateCount = plateCount + 1
    v.id = plateCount
    v.plate, v.bHealth, v.bCast, v.r = plate, bHealth, bCast, r
    v.barFrame, v.nameFrame = barFrame, nameFrame
    v:SetFrameStrata("BACKGROUND")
    v:SetFrameLevel(5)
    v:Hide()

    -- Target glow (two faint rings) and the border.
    v.glow1 = Ring(v, v, 1, "BACKGROUND", 1, 1, 1, 0.45)
    v.glow2 = Ring(v, v, 2, "BACKGROUND", 1, 1, 1, 0.18)
    RingShown(v.glow1, false)
    RingShown(v.glow2, false)
    v.border = Ring(v, v, 0, "BORDER", 0, 0, 0, 1)

    local health = CreateFrame("StatusBar", nil, v)
    health:SetAllPoints(v)
    health:SetMinMaxValues(0, 1)
    v.health = health

    local bg = health:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(health)
    bg:SetTexture(0.08, 0.08, 0.08, 0.85)

    local hl = health:CreateTexture(nil, "OVERLAY")
    hl:SetAllPoints(health)
    hl:SetTexture(1, 1, 1, 0.18)
    hl:SetBlendMode("ADD")
    hl:Hide()
    v.highlight = hl

    v.name = Text(health, db.fontSize)
    v.name:SetPoint("BOTTOM", v, "TOP", 0, 3)
    v.name:SetJustifyH("CENTER")
    if v.name.SetWordWrap then v.name:SetWordWrap(false) end

    v.pct = Text(health, db.fontSize - 1)
    v.pct:SetPoint("RIGHT", health, "RIGHT", -2, 0)

    -- Cast bar under the health bar, icon to the left of both.
    local cast = CreateFrame("StatusBar", nil, v)
    cast:SetPoint("TOPLEFT", v, "BOTTOMLEFT", 0, -3)
    cast:SetPoint("TOPRIGHT", v, "BOTTOMRIGHT", 0, -3)
    cast:Hide()
    v.cast = cast

    local cbg = cast:CreateTexture(nil, "BACKGROUND")
    cbg:SetAllPoints(cast)
    cbg:SetTexture(0.08, 0.08, 0.08, 0.85)
    v.castBorder = Ring(cast, cast, 0, "BORDER", 0, 0, 0, 1)

    v.castIcon = cast:CreateTexture(nil, "ARTWORK")
    v.castIcon:SetPoint("BOTTOMRIGHT", cast, "BOTTOMLEFT", -3, 0)
    v.castIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    v.castIconBorder = Ring(cast, v.castIcon, 0, "BORDER", 0, 0, 0, 1)

    v.castText = Text(cast, 9)
    v.castText:SetPoint("LEFT", cast, "LEFT", 3, 0)
    v.castText:SetJustifyH("LEFT")
    if v.castText.SetWordWrap then v.castText:SetWordWrap(false) end
    v.castTime = Text(cast, 9)
    v.castTime:SetPoint("RIGHT", cast, "RIGHT", -2, 0)

    -- The raid mark is the client's own texture, moved onto our plate.
    if r.raid then r.raid:SetParent(health) end
    ns.BuildQuestIcon(v)
    ns.PlaceRaidIcon(v)

    ns.BuildAuras(v)
    Style(v)
    return v
end

------------------------------------------------------------------------
-- Finding the client's plates
------------------------------------------------------------------------

-- 5.4.8 layout: plate -> barFrame (health bar, cast bar, art) + nameFrame
-- (name text). The older flat layout (bars and art straight on the plate) is
-- handled too, in case a client build differs.
local function Adopt(plate)
    local c1, c2 = plate:GetChildren()
    local r = {}
    local bHealth, bCast, barFrame, nameFrame

    if IsType(c1, "StatusBar") then
        bHealth, bCast = c1, c2
        r.threat, r.border, r.castBorder, r.shield, r.spellIcon, r.highlight,
            r.name, r.level, r.boss, r.raid, r.elite = plate:GetRegions()
    elseif c1 and c2 then
        barFrame, nameFrame = c1, c2
        bHealth, bCast = barFrame:GetChildren()
        r.threat, r.border, r.highlight, r.level, r.boss, r.raid, r.elite = barFrame:GetRegions()
        r.name = nameFrame:GetRegions()
        if bCast then
            local _
            _, r.castBorder, r.shield, r.spellIcon, r.spellName = bCast:GetRegions()
        end
    end

    if not IsType(bHealth, "StatusBar") then return end
    if not IsType(bCast, "StatusBar") then bCast = nil end

    -- Drop anything that is not what the layout says it should be, so a
    -- different build degrades (a missing level, say) instead of erroring.
    if not IsType(r.name, "FontString") then r.name = nil end
    if not IsType(r.level, "FontString") then r.level = nil end
    if not IsType(r.spellName, "FontString") then r.spellName = nil end
    for _, key in pairs({ "threat", "highlight", "boss", "raid", "elite", "shield", "spellIcon" }) do
        if not IsType(r[key], "Texture") then r[key] = nil end
    end

    local v = Build(plate, bHealth, bCast, r, barFrame, nameFrame)
    plates[plate] = v

    -- The stock client makes nameplates protected, so an add-on may not
    -- touch them in combat. The realm's launcher starts the game with that
    -- taken out; then a plate's clickable area can follow the plate we draw.
    v.free = not plate:IsProtected()
    if ns.unprotected == nil then
        ns.unprotected = v.free
        ns.AutoStack()
    end
end

local function LooksLikePlate(f)
    local name = f:GetName()
    if name then
        return name:find("^NamePlate%d") ~= nil
    end
    local c1 = f:GetChildren()
    if not c1 then return false end
    if IsType(c1, "StatusBar") then
        return f:GetNumRegions() >= 8
    end
    return f:GetNumChildren() == 2 and IsType((c1:GetChildren()), "StatusBar")
end

local function ScanWorld(...)
    for i = 1, select("#", ...) do
        local f = select(i, ...)
        if not plates[f] and not ours[f] and LooksLikePlate(f) then
            Adopt(f)
        end
    end
end

-- The client redraws its plate whenever it likes, so this runs every frame.
local function HideClientArt(v)
    if v.barFrame then
        v.barFrame:SetAlpha(0)
        v.nameFrame:SetAlpha(0)
    else
        v.bHealth:SetAlpha(0)
        if v.bCast then v.bCast:SetAlpha(0) end
        for key, region in pairs(v.r) do
            if key ~= "raid" then region:SetAlpha(0) end
        end
    end
end

------------------------------------------------------------------------
-- Updating one plate
------------------------------------------------------------------------

local function Reset(v)
    if v.free and v.insL and (v.insL ~= 0 or v.insR ~= 0 or v.insT ~= 0 or v.insB ~= 0) then
        v.plate:SetHitRectInsets(0, 0, 0, 0)
    end
    v.insX, v.insY = nil, nil
    v.insL, v.insR, v.insT, v.insB = nil, nil, nil, nil
    v.lastBx = nil
    v.guid, v.low, v.off, v.offX, v.hpNow, v.unitName, v.label, v.alphaNow = nil, nil, nil, nil, nil, nil, nil
    v.isTarget, v.colorKey, v.pctVal, v.kind = nil, nil, nil, nil
    v.casting, v.channel, v.lastCast, v.castSpell, v.castIconTex = nil, nil, nil, nil, nil
    v.nextSlow = 0
    v.cast:Hide()
    v.highlight:Hide()
    ns.HideAuras(v)
    ns.HideQuestIcon(v)
end

local function SetBarColor(v, key, r, g, b)
    if v.colorKey ~= key then
        v.colorKey = key
        v.health:SetStatusBarColor(r, g, b)
    end
end

local function ThreatState(v)
    local glow = v.r.threat
    if not glow or not glow:IsShown() then return 0 end
    local _, g = glow:GetVertexColor()
    if g < 0.3 then return 3 end   -- red: it is attacking you
    if g < 0.8 then return 2 end   -- orange: attacking you, about to lose it
    return 1                       -- yellow: high threat, not on you
end

-- Names of the creatures the world database marks as casters (Casters.lua),
-- turned into a lookup the first time it is needed.
local casters
local function IsCaster(name)
    if not casters then
        casters = {}
        for n in (ns.casterNames or ""):gmatch("[^\r\n]+") do casters[n] = true end
        ns.casterNames = nil
    end
    return casters[name] or false
end

-- Names of the dungeon and raid bosses (Bosses.lua), the same way.
local bosses
local function IsBoss(name)
    if not bosses then
        bosses = {}
        for n in (ns.bossNames or ""):gmatch("[^\r\n]+") do bosses[n] = true end
        ns.bossNames = nil
    end
    return bosses[name] or false
end

local BOSS_ICON = "|TInterface\\TargetingFrame\\UI-TargetingFrame-Skull:%d:%d:0:0|t "

-- Things that change rarely: name, level, kind, colour, unit GUID, debuffs.
local function Slow(v, now)
    local r = v.r
    local name = r.name and r.name:GetText() or ""
    if name ~= v.unitName then
        v.unitName = name
        v.guid = nil
        v.label = nil
    end
    v.caster = db.casterPriority and IsCaster(name)

    local cr, cg, cb = v.bHealth:GetStatusBarColor()
    local kind
    if cr > 0.9 and cg < 0.1 and cb < 0.1 then kind = "hostile"
    elseif cr > 0.9 and cg > 0.9 and cb < 0.1 then kind = "neutral"
    elseif cr < 0.1 and cg > 0.9 and cb < 0.1 then kind = "friendly"
    elseif cr < 0.1 and cg < 0.1 and cb > 0.9 then kind = "friendlyPlayer"
    elseif abs(cr - cg) < 0.05 and abs(cg - cb) < 0.05 then kind = "tapped"
    else kind = "enemyPlayer" end
    v.kind = kind
    v.stackable = not v.hiddenFar and (db.stackFriendly or (kind ~= "friendly" and kind ~= "friendlyPlayer"))

    local threat = (useThreat and kind == "hostile") and ThreatState(v) or 0
    if kind == "enemyPlayer" then
        -- The client already painted its bar in the class colour.
        v.colorKey = nil
        v.health:SetStatusBarColor(cr, cg, cb)
    elseif threat > 0 then
        local key
        if isTank then
            key = threat == 3 and "tankAggro" or (threat == 2 and "tankLosing" or "hostile")
        else
            key = threat >= 2 and "aggro" or "highThreat"
        end
        local c = COLORS[key]
        SetBarColor(v, key, c[1], c[2], c[3])
    else
        local class = kind == "friendlyPlayer" and db.classColors and rosterClass[name]
        local c = class and RAID_CLASS_COLORS[class]
        if c then
            SetBarColor(v, class, c.r, c.g, c.b)
        else
            c = COLORS[kind]
            SetBarColor(v, kind, c[1], c[2], c[3])
        end
    end

    -- A boss: a unit the game itself gives a skull instead of a level (raid
    -- and world bosses), or an enemy with the name of a dungeon or raid
    -- encounter's boss. Its plate reads level, skull, name, also with the
    -- level option off: "87+" for a dungeon boss, "??" for a raid boss.
    local skull = r.boss and r.boss:IsShown()
    local boss = db.bossIcon and (skull
        or (kind ~= "friendly" and kind ~= "friendlyPlayer" and IsBoss(name))) or false
    v.boss = boss

    local label = name
    if boss then
        local size = db.fontSize + 4
        label = format(BOSS_ICON, size, size) .. label
    end
    if db.showLevel or boss then
        local level = r.level and r.level:GetText()
        local lr, lg, lb = 1, 1, 1
        if skull then
            level, lr, lg, lb = "??", 1, 0.1, 0.1
        elseif r.level then
            lr, lg, lb = r.level:GetTextColor()
        end
        if level then
            if not skull and r.elite and r.elite:IsShown() then level = level .. "+" end
            label = format("|cff%02x%02x%02x%s|r %s", lr * 255, lg * 255, lb * 255, level, label)
        end
    end
    if label ~= v.label then
        v.label = label
        v.name:SetText(label)
    end

    -- Which unit is this? A game started by the realm's launcher (1.11 or
    -- newer) puts the end of the unit's GUID in the plate's ID (see the
    -- distance code in Fast), which settles it for every plate. Otherwise it
    -- is only knowable for the target, the mouseover, and players seen in
    -- the combat log (their names are unique).
    local low = floor((v.plate:GetID() or 0) / 2048)
    if low > 0 then
        if low ~= v.low then
            v.low, v.guid = low, nil
        end
        if not v.guid then
            local target, mouse = UnitGUID("target"), UnitGUID("mouseover")
            if target and ns.GuidLow(target) == low then v.guid = target
            elseif mouse and ns.GuidLow(mouse) == low then v.guid = mouse
            else v.guid = ns.guidByLow[low] end
        end
    elseif v.isTarget and targetSettle == 0 then
        v.guid = UnitGUID("target")
    elseif r.highlight and r.highlight:IsShown() and UnitExists("mouseover")
        and UnitName("mouseover") == name then
        v.guid = UnitGUID("mouseover")
    elseif not v.guid and (kind == "enemyPlayer" or kind == "friendlyPlayer") then
        v.guid = ns.guidByName[name]
    end

    if kind == "friendly" or kind == "friendlyPlayer" then
        ns.HideQuestIcon(v)
    else
        ns.UpdateQuestIcon(v, name)
    end
    ns.UpdateAuras(v, now)
end

local function UpdateCast(v)
    local bc = v.bCast
    if not (db.castBar and bc and bc:IsShown()) then
        if v.casting then
            v.casting, v.channel, v.lastCast, v.castSpell, v.castIconTex = nil, nil, nil, nil, nil
            v.cast:Hide()
        end
        return
    end

    local r = v.r
    local mn, mx = bc:GetMinMaxValues()
    local val = bc:GetValue()
    if not v.casting then
        v.casting = true
        v.channel = false
        v.castShield = nil
        v.cast:Show()
    elseif v.lastCast and val < v.lastCast then
        v.channel = true   -- a channel's bar empties instead of filling
    end
    v.lastCast = val
    v.cast:SetMinMaxValues(mn, mx)
    v.cast:SetValue(val)

    local shield = r.shield and r.shield:IsShown() and true or false
    if shield ~= v.castShield then
        v.castShield = shield
        local c = shield and COLORS.castShield or COLORS.cast
        v.cast:SetStatusBarColor(c[1], c[2], c[3])
    end

    local icon = r.spellIcon and r.spellIcon:GetTexture()
    if icon ~= v.castIconTex then
        v.castIconTex = icon
        v.castIcon:SetTexture(icon)
    end

    local spell = r.spellName and r.spellName:GetText()
    if not spell and v.isTarget then
        spell = UnitCastingInfo("target") or UnitChannelInfo("target")
    end
    if spell ~= v.castSpell then
        v.castSpell = spell
        v.castText:SetText(spell or "")
    end

    local left = v.channel and (val - mn) or (mx - val)
    local tenths = floor(left * 10 + 0.5)
    if tenths ~= v.castTenths then
        v.castTenths = tenths
        v.castTime:SetText(format("%.1f", tenths / 10))
    end
end

-- 1234 -> "1234", 45600 -> "45.6k", 1234000 -> "1.23M"
local function Short(n)
    if n >= 1e6 then return format("%.2fM", n / 1e6) end
    if n >= 1e4 then return format("%.1fk", n / 1e3) end
    return format("%d", n)
end

local function HealthText(mode, cur, total)
    local pct = total > 0 and floor(cur / total * 100 + 0.5) or 0
    if mode == 2 then return Short(cur) end
    if mode == 3 then return Short(cur) .. " / " .. Short(total) end
    if mode == 4 then return Short(cur) .. "  " .. pct .. "%" end
    return pct .. "%"
end

-- Things that must follow every frame: health, target state, cast bar.
local function Fast(v, dt, now)
    local hb = v.bHealth
    local mn, mx = hb:GetMinMaxValues()
    local val = hb:GetValue()
    if mn ~= v.min or mx ~= v.max then
        v.min, v.max = mn, mx
        v.health:SetMinMaxValues(mn, mx)
        v.hpNow = nil
    end
    local cur = v.hpNow
    if not cur or not db.smoothHealth then
        cur = val
    else
        local d = val - cur
        if abs(d) <= (mx - mn) * 0.003 then
            cur = val
        else
            cur = cur + d * min(1, dt * 10)
        end
    end
    if cur ~= v.hpNow then
        v.hpNow = cur
        v.health:SetValue(cur)
    end
    local mode = db.healthText
    if mode ~= HEALTH_NONE and val ~= v.pctVal then
        v.pctVal = val
        v.pct:SetText(HealthText(mode, val - mn, mx - mn))
    end

    -- With a target, the client fades every other plate; the target's plate
    -- is the one left at full alpha.
    local isTarget = hasTarget and v.unitName == targetName and v.plate:GetAlpha() >= 0.99 or false
    if isTarget ~= v.isTarget or hasTarget ~= v.hadTarget then
        v.isTarget, v.hadTarget = isTarget, hasTarget
        v:SetScale(db.scale * (isTarget and db.targetScale or 1))
        RingShown(v.glow1, isTarget)
        RingShown(v.glow2, isTarget)
        RingColor(v.border, isTarget and 1 or 0, isTarget and 1 or 0, isTarget and 1 or 0, 1)
        v.nextSlow = 0
    end

    -- How far away the unit is. A game started by the realm's launcher
    -- (1.11 or newer) keeps it in the plate's ID: the distance in whole
    -- yards in the low 6 bits, then 5 bits of how far the unit is above or
    -- below you (the rest says which unit it is). Any other game leaves the
    -- ID 0 and nothing is faded. Far plates are faded,
    -- very far ones hidden (and not stacked or clicked); never the target.
    local id = v.plate:GetID() or 0
    local far = 0
    if id > 0 and not isTarget then
        local yards, height = id % 64, floor(id / 64) % 32
        if db.hideDistance < 60 and yards > db.hideDistance then far = 2
        elseif db.hideHeight < 31 and height > db.hideHeight then far = 2
        elseif db.fadeDistance < 60 and yards > db.fadeDistance then far = 1 end
    end
    v.far, v.hiddenFar = far ~= 0, far == 2
    local alpha = (hasTarget and not isTarget) and db.nonTargetAlpha or 1
    if far == 2 then alpha = 0 elseif far == 1 then alpha = alpha * db.farAlpha end
    -- Eased, so a plate fades in and out instead of switching; a plate
    -- that has just appeared starts where it should be.
    local cur = v.alphaNow
    if cur ~= alpha then
        if not cur or abs(alpha - cur) < 0.02 then
            cur = alpha
        else
            cur = cur + (alpha - cur) * min(1, dt * 6)
        end
        v.alphaNow = cur
        v:SetAlpha(cur)
    end

    -- Drawn in front: the target, then casters, then the rest.
    local level = isTarget and 20 or (v.caster and 10 or 5)
    if level ~= v.drawLevel then
        v.drawLevel = level
        v:SetFrameLevel(level)
    end

    local over = v.r.highlight and v.r.highlight:IsShown() and true or false
    if over ~= v.over then
        v.over = over
        if over then v.highlight:Show() else v.highlight:Hide() end
        v.nextSlow = 0
    end

    UpdateCast(v)

    if now >= (v.nextSlow or 0) then
        v.nextSlow = now + 0.1
        Slow(v, now)
    end
end

------------------------------------------------------------------------
-- Stacking and placement
------------------------------------------------------------------------

local function ByHeight(a, b)
    if a.isTarget ~= b.isTarget then return a.isTarget end
    if (a.far or false) ~= (b.far or false) then return b.far or false end
    if a.caster ~= b.caster then return a.caster end
    if a.by ~= b.by then return a.by < b.by end
    return a.id < b.id
end

-- Works in screen units. Plates are placed lowest first (the target before
-- all others, so it never moves); each later plate is pushed up until it is
-- clear of every plate already placed. The result is only a wanted offset:
-- the offset actually drawn eases towards it, which is what makes it smooth.
-- How far plate p must be pushed up to be clear of every plate placed before
-- it (active[1..i-1]) when p stands in the column at screen x.
local function Fit(p, i, x, w, base, castExtra, auraExtra)
    local off = 0
    local moved, guard = true, 0
    while moved and guard < 40 do
        moved, guard = false, guard + 1
        for j = 1, i - 1 do
            local q = active[j]
            if q.stackable and abs(x - q.px) < w then
                local need = base + (p.casting and castExtra or 0) + (q.aurasShown and auraExtra or 0)
                local qy = q.by + q.want
                local py = p.by + off
                if py < qy + need and py > qy - need then
                    off = qy + need - p.by
                    moved = true
                end
            end
        end
    end
    return off
end

local function Stack(n, unit)
    sort(active, ByHeight)
    local w = db.width * 0.92 * unit
    local base = (db.height + db.fontSize + 5 + db.stackSpacing) * unit
    local castExtra = (db.castHeight + 3) * unit
    local auraExtra = (db.auraSize * 0.7 + 3) * unit

    -- A stack may not climb off the top of the screen: a plate that would
    -- starts a new column beside the stack instead (right, then left, up to
    -- three columns each way), and is held at the top edge if none has room.
    local scale = WorldFrame:GetEffectiveScale()
    local screenW = WorldFrame:GetWidth() * scale
    local top = WorldFrame:GetHeight() * scale - (db.fontSize + db.auraSize * 0.7 + 12) * unit
    local column = (db.width + 44) * unit

    for i = 1, n do
        local p = active[i]
        local off, dx = 0, 0
        if p.stackable and not p.isTarget then
            off = Fit(p, i, p.bx, w, base, castExtra, auraExtra)
            if off > 0 and p.by + off > top then
                local found = false
                for k = 1, 3 do
                    for side = 1, -1, -2 do
                        local x = p.bx + side * k * column
                        if not found and x > column / 2 and x < screenW - column / 2 then
                            local o = Fit(p, i, x, w, base, castExtra, auraExtra)
                            if p.by + o <= top then
                                off, dx, found = o, side * k * column, true
                            end
                        end
                    end
                end
                if not found then off = max(0, top - p.by) end
            end
        end
        p.want, p.wantX, p.px = off, dx, p.bx + dx
    end
end

-- "Smooth and clickable": the game stacks its own plates, so each one is
-- clicked where it is; we only soften how they get there. A plate's movement
-- since the last frame is split in two: the part every plate shares (the
-- camera turning, taken as the median movement) is followed at once, and the
-- rest (the game shoving this one plate) is eased in over a few frames.
-- Moves the game plate's clickable area by the same amount as the plate we
-- draw (screen units), so a stacked plate is clicked where it is seen. Only
-- on a client that lets add-ons do this in combat (see Adopt).
-- With unit (screen units per plate unit of ours) the area is also shrunk to
-- the row we draw, the bar with the name above it: the game's own plate is
-- taller than a row of the stack, so shifted whole it would cover part of
-- the plate above. Without unit the game's own area is put back.
local function ClickArea(v, x, y, unit)
    if not v.free then return end
    local l, r, t, b = 0, 0, 0, 0
    if v.hiddenFar then
        -- Nothing to click: the area is turned inside out.
        l, r = floor(v.plate:GetWidth() or 0) + 1, floor(v.plate:GetWidth() or 0) + 1
    elseif unit then
        local plate, es = v.plate, v.es
        local pw, ph = (plate:GetWidth() or 0) / 2, (plate:GetHeight() or 0) / 2
        local hw = db.width * unit / 2
        local up = (db.height / 2 + db.fontSize + 4) * unit
        local down = (db.height / 2 + 1) * unit
        l = floor(pw + (x - hw) / es + 0.5)
        r = floor(pw - (x + hw) / es + 0.5)
        t = floor(ph - (y + up) / es + 0.5)
        b = floor(ph + (y - down) / es + 0.5)
    end
    if l ~= v.insL or r ~= v.insR or t ~= v.insT or b ~= v.insB then
        v.insL, v.insR, v.insT, v.insB = l, r, t, b
        v.insX, v.insY = x, y
        v.plate:SetHitRectInsets(l, r, t, b)
    end
end

local moveX, moveY, overTop = {}, {}, {}

local function ByScreenX(a, b)
    if a.bx ~= b.bx then return a.bx < b.bx end
    return a.id < b.id
end

local function Median(t, m)
    for i = #t, m + 1, -1 do t[i] = nil end
    if m == 0 then return 0 end
    sort(t)
    local h = floor((m + 1) / 2)
    if m % 2 == 0 then return (t[h] + t[h + 1]) / 2 end
    return t[h]
end

local function Follow(n, ease, unit)
    local m = 0
    for i = 1, n do
        local v = active[i]
        if v.lastBx then
            m = m + 1
            moveX[m], moveY[m] = v.bx - v.lastBx, v.by - v.lastBy
        end
    end
    local sharedX, sharedY = Median(moveX, m), Median(moveY, m)

    -- The game happily stacks plates off the top of the screen. Those cannot
    -- be clicked wherever we draw them, so they are at least kept in view:
    -- lined up along the top edge, left to right in the order the game has them.
    local scale = WorldFrame:GetEffectiveScale()
    local top = WorldFrame:GetHeight() * scale - (db.fontSize + db.auraSize * 0.7 + 12) * unit
    local column = (db.width + 44) * unit
    local screenW = WorldFrame:GetWidth() * scale
    local over = 0

    for i = 1, n do
        local v = active[i]
        if v.by > top then
            over = over + 1
            overTop[over] = v
        else
            local ex, ey = v.offX or 0, v.off or 0
            if v.lastBx then
                ex = ex - (v.bx - v.lastBx - sharedX)
                ey = ey - (v.by - v.lastBy - sharedY)
            end
            ex = abs(ex) < 0.3 and 0 or max(-200, min(200, ex * (1 - ease)))
            ey = abs(ey) < 0.3 and 0 or max(-200, min(200, ey * (1 - ease)))
            v.offX, v.off = ex, ey
        end
    end

    for i = #overTop, over + 1, -1 do overTop[i] = nil end
    if over > 0 then
        sort(overTop, ByScreenX)
        local nextX = column / 2
        for i = 1, over do
            local v = overTop[i]
            local x = min(max(v.bx, nextX), screenW - column / 2)
            nextX = x + column
            if v.lastBx then
                -- Glide from where it was drawn last frame.
                local wasX, wasY = v.lastBx + (v.offX or 0), v.lastBy + (v.off or 0)
                x = abs(x - wasX) < 0.3 and x or wasX + (x - wasX) * ease
                local y = abs(top - wasY) < 0.3 and top or wasY + (top - wasY) * ease
                v.offX, v.off = x - v.bx, y - v.by
            else
                v.offX, v.off = x - v.bx, top - v.by
            end
        end
    end

    for i = 1, n do
        local v = active[i]
        v.lastBx, v.lastBy = v.bx, v.by
        ClickArea(v, 0, 0)
        local s = v:GetEffectiveScale()
        v:SetPoint("CENTER", WorldFrame, "BOTTOMLEFT", (v.bx + v.offX) / s, (v.by + v.off) / s)
    end
end

local function OnUpdate(self, dt)
    local now = GetTime()

    local count = WorldFrame:GetNumChildren()
    if count ~= worldChildren then
        worldChildren = count
        ScanWorld(WorldFrame:GetChildren())
        worldChildren = WorldFrame:GetNumChildren()
    end

    hasTarget = UnitExists("target") and true or false
    targetName = hasTarget and UnitName("target") or nil
    if targetSettle > 0 then targetSettle = targetSettle - 1 end

    local n = 0
    for plate, v in pairs(plates) do
        if plate:IsShown() then
            local x, y = plate:GetCenter()
            if x then
                local es = plate:GetEffectiveScale()
                v.es = es
                v.bx, v.by = x * es, y * es
                HideClientArt(v)
                if not v:IsShown() then
                    Reset(v)
                    v:Show()
                end
                Fast(v, dt, now)
                n = n + 1
                active[n] = v
            end
        elseif v:IsShown() then
            v:Hide()
            Reset(v)
        end
    end
    for i = #active, n + 1, -1 do active[i] = nil end
    if n == 0 then return end

    local unit = WorldFrame:GetEffectiveScale() * db.scale
    local stacking = db.stackMode == STACK_SMOOTH
    if stacking then
        Stack(n, unit)
    end
    local ease = min(1, dt * db.stackSpeed)
    if db.stackMode == STACK_GAME then
        Follow(n, ease, unit)
        return
    end
    for i = 1, n do
        local v = active[i]
        v.lastBx = nil
        local want = stacking and v.want or 0
        local wantX = stacking and v.wantX or 0
        local off, offX = v.off, v.offX
        if not off then
            off, offX = want, wantX         -- a plate that just appeared starts in place
        else
            if abs(want - off) < 0.3 then off = want else off = off + (want - off) * ease end
            if abs(wantX - offX) < 0.3 then offX = wantX else offX = offX + (wantX - offX) * ease end
        end
        v.off, v.offX = off, offX
        ClickArea(v, wantX, want, stacking and unit or nil)
        local s = v:GetEffectiveScale()
        v:SetPoint("CENTER", WorldFrame, "BOTTOMLEFT", (v.bx + offX) / s, (v.by + off) / s)
    end
end

------------------------------------------------------------------------
-- Settings, events
------------------------------------------------------------------------

local function TrySetCVar(name, value)
    pcall(SetCVar, name, value)
end

-- The add-on needs a few client settings: the game's nameplate motion is
-- Overlapping unless the game is asked to do the stacking, enemy players need class-coloured bars, and cast
-- bars must be on for every plate, not only the target's.
function ns.ApplyCVars()
    TrySetCVar("nameplateMotion", db.stackMode == STACK_GAME and "1" or "0")
    if db.classColors then TrySetCVar("ShowClassColorInNameplate", "1") end
    if db.castBar then
        TrySetCVar("ShowVKeyCastbar", "1")
        TrySetCVar("showVKeyCastbarOnlyOnTarget", "0")
        TrySetCVar("showVKeyCastbarSpellName", "1")
    end
end

-- Until the player chooses a stacking mode: the add-on's own stacking where
-- the client lets plates stay clickable under it, the game's otherwise.
function ns.AutoStack()
    if not db.stackAuto or ns.unprotected == nil then return end
    local mode = ns.unprotected and STACK_SMOOTH or STACK_GAME
    if db.stackMode ~= mode then
        db.stackMode = mode
        ns.ApplyCVars()
    end
end

-- How far away a unit still gets a nameplate. A game started by the realm's
-- launcher (1.12 or newer) takes that from WorldFrame's ID, the one number an
-- add-on can set that the game's own code can read; any other game ignores it.
function ns.ApplyRange()
    local yards = floor(db.plateRange or 41)
    if yards < 10 or yards > 60 then yards = 41 end
    if WorldFrame:GetID() ~= yards then pcall(WorldFrame.SetID, WorldFrame, yards) end
end

function ns.Apply()
    ns.AutoStack()
    ns.ApplyCVars()
    ns.ApplyRange()
    ns.QuestsChanged()
    for _, v in pairs(plates) do
        Style(v)
    end
end

local function UpdateRole()
    local spec = GetSpecialization and GetSpecialization()
    isTank = spec and GetSpecializationRole(spec) == "TANK" or false
end

local function UpdateThreatUse()
    useThreat = db.threatColors and inCombat
        and (isTank or IsInGroup() or UnitExists("pet")) and true or false
end

local function UpdateRoster()
    for k in pairs(rosterClass) do rosterClass[k] = nil end
    local prefix, count = "party", GetNumSubgroupMembers and GetNumSubgroupMembers() or 0
    if IsInRaid() then prefix, count = "raid", GetNumGroupMembers() end
    for i = 1, count do
        local unit = prefix .. i
        local name = UnitName(unit)
        local _, class = UnitClass(unit)
        if name and class then rosterClass[name] = class end
    end
end

-- Writes what the client's plates are made of into the saved variables, for
-- checking the layout this add-on assumes against a real client.
function ns.Dump()
    local out = {}
    local function describe(prefix, obj)
        local kind = obj:GetObjectType()
        local line = prefix .. kind
        if obj.GetName and obj:GetName() then line = line .. " name=" .. obj:GetName() end
        if kind == "Texture" then
            line = line .. " tex=" .. tostring(obj:GetTexture()) .. " layer=" .. tostring(obj:GetDrawLayer())
        elseif kind == "FontString" then
            line = line .. " text=" .. tostring(obj:GetText())
        end
        line = line .. " shown=" .. tostring(obj:IsShown() and 1 or 0)
        out[#out + 1] = line
    end
    local function walk(prefix, frame, depth)
        describe(prefix, frame)
        for i = 1, frame:GetNumRegions() do
            describe(prefix .. "  r" .. i .. " ", (select(i, frame:GetRegions())))
        end
        if depth < 3 then
            for i = 1, frame:GetNumChildren() do
                walk(prefix .. "  c" .. i .. " ", (select(i, frame:GetChildren())), depth + 1)
            end
        end
    end
    local done = 0
    for plate in pairs(plates) do
        if plate:IsShown() and done < 3 then
            done = done + 1
            out[#out + 1] = "-- plate " .. done .. " alpha=" .. tostring(plate:GetAlpha())
            walk("", plate, 0)
        end
    end
    -- Stacking and click areas: what the client allows and what was set.
    out[#out + 1] = "stackMode=" .. tostring(db.stackMode) .. " stackAuto=" .. tostring(db.stackAuto)
        .. " unprotected=" .. tostring(ns.unprotected) .. " combat=" .. tostring(inCombat)
    for plate, v in pairs(plates) do
        if plate:IsShown() then
            local isProt, explicit = plate:IsProtected()
            local l, r, t, b = plate:GetHitRectInsets()
            local x, y = plate:GetCenter()
            out[#out + 1] = format("click %s free=%s prot=%s/%s off=%.1f,%.1f ins=%s,%s rect=%s,%s,%s,%s at=%.0f,%.0f size=%.0fx%.0f es=%.3f mouse=%s lvl=%s id=%s yards=%s height=%s guid=%s name=%s caster=%s",
                tostring(plate:GetName()), tostring(v.free), tostring(isProt), tostring(explicit),
                v.offX or 0, v.off or 0, tostring(v.insX), tostring(v.insY),
                tostring(l), tostring(r), tostring(t), tostring(b), x or 0, y or 0,
                plate:GetWidth() or 0, plate:GetHeight() or 0, plate:GetEffectiveScale(),
                tostring(plate:IsMouseEnabled()), tostring(plate:GetFrameLevel()), tostring(plate:GetID()), tostring((plate:GetID() or 0) % 64), tostring(floor((plate:GetID() or 0) / 64) % 32), tostring(v.guid), tostring(v.unitName), tostring(v.caster))
        end
    end
    out[#out + 1] = "world children=" .. WorldFrame:GetNumChildren() .. " adopted=" .. plateCount
    out[#out + 1] = "nameplateMotion=" .. tostring(select(2, pcall(GetCVar, "nameplateMotion")))
    db.dump = out
    return #out
end

local driver = CreateFrame("Frame", nil, WorldFrame)
ours[driver] = true
ns.driver = driver

driver:RegisterEvent("ADDON_LOADED")
driver:SetScript("OnEvent", function(self, event, arg1, ...)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        SkyPlatesDB = SkyPlatesDB or {}
        db = SkyPlatesDB
        -- 1.0 had an on/off "showPercent" instead of a choice of texts.
        if db.showPercent == false and db.healthText == nil then db.healthText = HEALTH_NONE end
        db.showPercent = nil
        -- 1.2 and earlier had stacking on/off.
        if db.stacking == false and db.stackMode == nil then db.stackMode = 3 end
        db.stacking, db.savedMotion = nil, nil
        for k, val in pairs(ns.defaults) do
            if db[k] == nil then db[k] = val end
        end
        ns.db = db
        self:UnregisterEvent("ADDON_LOADED")
        self:RegisterEvent("PLAYER_LOGIN")
    elseif event == "PLAYER_LOGIN" then
        ns.ApplyCVars()
        ns.ApplyRange()
        UpdateRole()
        UpdateRoster()
        ns.InitAuras()
        ns.InitQuests()
        ns.InitOptions()
        self:RegisterEvent("PLAYER_TARGET_CHANGED")
        self:RegisterEvent("PLAYER_REGEN_DISABLED")
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        self:RegisterEvent("GROUP_ROSTER_UPDATE")
        self:RegisterEvent("UNIT_PET")
        self:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
        self:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
        self:SetScript("OnUpdate", OnUpdate)
    elseif event == "PLAYER_TARGET_CHANGED" then
        targetSettle = 3
        ns.ScanAuras("target")
    elseif event == "GROUP_ROSTER_UPDATE" then
        UpdateRoster()
        UpdateThreatUse()
    else
        -- InCombatLockdown() is still false while PLAYER_REGEN_DISABLED runs.
        if event == "PLAYER_REGEN_DISABLED" then inCombat = true
        elseif event == "PLAYER_REGEN_ENABLED" then inCombat = false end
        UpdateRole()
        UpdateThreatUse()
    end
end)
