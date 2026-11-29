-- SkyPlates: your own debuffs, shown above a plate.
--
-- A 5.4.8 nameplate has no unit behind it, so debuffs cannot be read from
-- the plate. They are read from the units that can be asked ("target" and
-- "mouseover") and remembered by GUID; the combat log then keeps the
-- remembered list current (applied, refreshed, removed) after you look away,
-- and adds debuffs you put on units you never looked at.
-- A plate shows them once the add-on knows its GUID. A game started by the
-- realm's launcher says so for every plate (see Core.lua); otherwise it is
-- known after the unit has been your target or under your mouse, or straight
-- away for players.

local ADDON, ns = ...

local floor, max, pairs = math.floor, math.max, pairs
local band = bit.band

local FONT = "Fonts\\ARIALN.TTF"
local PLAYER_FLAG = COMBATLOG_OBJECT_TYPE_PLAYER or 0x00000400
local UNKNOWN_LIFETIME = 30   -- how long to show a debuff whose duration is not known yet

local auras = {}        -- guid -> array of { id, icon, count, duration, expires, drop }
local durations = {}    -- spell id -> duration last seen on a real unit
local guidByName = {}   -- player name -> guid, from the combat log
local guidByLow = {}    -- last 20 bits of a guid -> guid, for units carrying your debuffs
local playerGUID

ns.guidByName = guidByName
ns.guidByLow = guidByLow

-- The last 20 bits of a GUID ("0xF130...00A1B2C3" -> 0x1B2C3): what a
-- launcher-started game puts in a nameplate's ID to say whose plate it is.
local function GuidLow(guid)
    return tonumber(guid:sub(-5), 16) or 0
end
ns.GuidLow = GuidLow

local function Find(list, id)
    for i = 1, #list do
        if list[i].id == id then return list[i], i end
    end
end

-- The full, accurate list for a unit we can ask.
function ns.ScanAuras(unit)
    local guid = UnitGUID(unit)
    if not guid then return end
    local list = {}
    for i = 1, 40 do
        local name, _, icon, count, _, duration, expires, _, _, _, id = UnitAura(unit, i, "HARMFUL|PLAYER")
        if not name then break end
        id = id or name
        duration = duration or 0
        if duration > 0 then durations[id] = duration end
        list[#list + 1] = {
            id = id, icon = icon, count = count or 0, duration = duration,
            expires = (expires and expires > 0) and expires or 0,
            drop = duration > 0 and expires or (GetTime() + 600),
        }
    end
    auras[guid] = #list > 0 and list or nil
    guidByLow[GuidLow(guid)] = guid
end

local function OnCombatLog(_, sub, _, sGUID, sName, sFlags, _, dGUID, dName, dFlags, _, id, _, _, auraType, amount)
    if sName and sFlags and band(sFlags, PLAYER_FLAG) > 0 then guidByName[sName] = sGUID end
    if dName and dFlags and band(dFlags, PLAYER_FLAG) > 0 then guidByName[dName] = dGUID end

    if sub == "UNIT_DIED" or sub == "UNIT_DESTROYED" then
        auras[dGUID] = nil
        return
    end
    if sGUID ~= playerGUID or auraType ~= "DEBUFF" or not dGUID then return end

    local list = auras[dGUID]
    if sub == "SPELL_AURA_APPLIED" or sub == "SPELL_AURA_REFRESH" then
        if not list then
            list = {}
            auras[dGUID] = list
            guidByLow[GuidLow(dGUID)] = dGUID
        end
        local a = Find(list, id)
        if not a then
            local _, _, icon = GetSpellInfo(id)
            a = { id = id, icon = icon, count = 0 }
            list[#list + 1] = a
        end
        local now = GetTime()
        local duration = durations[id] or 0
        a.duration = duration
        a.expires = duration > 0 and (now + duration) or 0
        a.drop = duration > 0 and a.expires or (now + UNKNOWN_LIFETIME)
    elseif sub == "SPELL_AURA_APPLIED_DOSE" or sub == "SPELL_AURA_REMOVED_DOSE" then
        local a = list and Find(list, id)
        if a then a.count = amount or 0 end
    elseif sub == "SPELL_AURA_REMOVED" then
        local _, index = Find(list or {}, id)
        if index then
            table.remove(list, index)
            if #list == 0 then auras[dGUID] = nil end
        end
    end
end

-- Forget lists whose debuffs have all run out (units we never saw die).
local function Prune()
    local now = GetTime()
    for guid, list in pairs(auras) do
        local alive = false
        for i = 1, #list do
            if list[i].drop > now then alive = true break end
        end
        if not alive then auras[guid] = nil end
    end
    for low, guid in pairs(guidByLow) do
        if not auras[guid] then guidByLow[low] = nil end
    end
end

------------------------------------------------------------------------
-- Icons
------------------------------------------------------------------------

function ns.BuildAuras(v)
    v.auraIcons = {}
    v.auraHolder = CreateFrame("Frame", nil, v)
    v.auraHolder:SetPoint("BOTTOM", v.name, "TOP", 0, 2)
    v.auraHolder:SetWidth(1)
    v.auraHolder:SetHeight(1)
end

local function Icon(v, i)
    local icon = v.auraIcons[i]
    if icon then return icon end
    local db = ns.db
    icon = CreateFrame("Frame", nil, v.auraHolder)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints(icon)
    icon.tex:SetTexCoord(0.08, 0.92, 0.2, 0.8)   -- wide and short, cropped top and bottom
    icon.bg = icon:CreateTexture(nil, "BACKGROUND")
    icon.bg:SetPoint("TOPLEFT", icon, "TOPLEFT", -1, 1)
    icon.bg:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1, -1)
    icon.bg:SetTexture(0, 0, 0, 1)
    icon.time = icon:CreateFontString(nil, "OVERLAY")
    icon.time:SetPoint("CENTER", icon, "CENTER", 0, 0)
    icon.time:SetTextColor(1, 1, 1)
    icon.stack = icon:CreateFontString(nil, "OVERLAY")
    icon.stack:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 2, -2)
    icon.stack:SetTextColor(1, 0.9, 0.3)
    v.auraIcons[i] = icon
    ns.StyleAuras(v)
    return icon
end

function ns.StyleAuras(v)
    local db = ns.db
    if not v.auraIcons then return end
    local w, h = db.auraSize, floor(db.auraSize * 0.7 + 0.5)
    for i = 1, #v.auraIcons do
        local icon = v.auraIcons[i]
        icon:SetWidth(w)
        icon:SetHeight(h)
        icon.time:SetFont(FONT, max(7, floor(db.auraSize * 0.5)), "OUTLINE")
        icon.stack:SetFont(FONT, max(7, floor(db.auraSize * 0.42)), "OUTLINE")
        icon.shownIcon = nil
    end
    v.auraLayout = nil
end

function ns.HideAuras(v)
    for i = 1, #v.auraIcons do v.auraIcons[i]:Hide() end
    v.aurasShown = false
    v.auraLayout = nil
end

function ns.UpdateAuras(v, now)
    local db = ns.db
    local list = db.auras and v.guid and auras[v.guid]
    local shown = 0
    if list then
        for i = 1, #list do
            local a = list[i]
            if a.drop > now and shown < db.maxAuras then
                shown = shown + 1
                local icon = Icon(v, shown)
                if icon.shownIcon ~= a.icon then
                    icon.shownIcon = a.icon
                    icon.tex:SetTexture(a.icon)
                end
                if a.expires > 0 then
                    local left = a.expires - now
                    if left >= 60 then
                        icon.time:SetText(floor(left / 60 + 0.5) .. "m")
                    elseif left >= 3 then
                        icon.time:SetText(floor(left + 0.5))
                    else
                        icon.time:SetText(floor(left * 10 + 0.5) / 10)
                    end
                else
                    icon.time:SetText("")
                end
                icon.stack:SetText(a.count and a.count > 1 and a.count or "")
                icon:Show()
            end
        end
    end
    for i = shown + 1, #v.auraIcons do v.auraIcons[i]:Hide() end
    v.aurasShown = shown > 0

    -- Centre the row over the plate.
    if shown > 0 and v.auraLayout ~= shown then
        v.auraLayout = shown
        local w = db.auraSize
        local total = shown * w + (shown - 1) * 3
        for i = 1, shown do
            local icon = v.auraIcons[i]
            icon:ClearAllPoints()
            icon:SetPoint("BOTTOMLEFT", v.auraHolder, "BOTTOM", -total / 2 + (i - 1) * (w + 3), 0)
        end
    end
end

function ns.InitAuras()
    playerGUID = UnitGUID("player")
    local f = CreateFrame("Frame")
    f:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
    f:RegisterEvent("UNIT_AURA")
    f:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
    f:RegisterEvent("PLAYER_REGEN_ENABLED")
    f:SetScript("OnEvent", function(self, event, ...)
        if event == "COMBAT_LOG_EVENT_UNFILTERED" then
            OnCombatLog(...)
        elseif event == "UNIT_AURA" then
            local unit = ...
            if unit == "target" or unit == "mouseover" then ns.ScanAuras(unit) end
        elseif event == "UPDATE_MOUSEOVER_UNIT" then
            ns.ScanAuras("mouseover")
        else
            Prune()
        end
    end)
end
