-- SkyPlates: a small icon on the plates of mobs you need for a quest.
--
-- A plate only has a name, and the client cannot be asked "is this mob a
-- quest mob?". So QuestData.lua (built from the realm's database) lists, for
-- each quest objective, the names of the creatures that count for it: the
-- ones to kill, or the ones that drop the item. This file reads the quest
-- log, keeps the objectives that are not finished, and gives the plates a
-- name -> what-you-need table.

local ADDON, ns = ...

local pairs = pairs

local KILL_ICON = "Interface\\CURSOR\\Attack"
local LOOT_ICON = "Interface\\CURSOR\\Pickup"
local FONT = "Fonts\\ARIALN.TTF"

local needed = {}      -- mob name -> { kind = "K" or "L", text = "3/8" }
local pool = {}        -- spare entries, reused between rebuilds
local parsed = {}      -- quest id -> { n = count, [objective] = { kind, names... } }
local dirty = true

ns.questNeeded = needed

local function Parse(questID)
    local p = parsed[questID]
    if p ~= nil then return p end
    local raw = ns.questMobs and ns.questMobs[questID]
    if not raw then
        parsed[questID] = false
        return false
    end
    p = { n = raw.n }
    for number, text in pairs(raw) do
        if number ~= "n" then
            local list = { kind = text:sub(1, 1) }
            for name in text:sub(3):gmatch("[^|]+") do
                list[#list + 1] = name
            end
            p[number] = list
        end
    end
    parsed[questID] = p
    return p
end

local function Add(list, progress)
    for i = 1, #list do
        local name = list[i]
        local e = needed[name]
        if not e then
            e = table.remove(pool) or {}
            e.kind, e.text = list.kind, progress
            needed[name] = e
        elseif e.kind == "L" and list.kind == "K" then
            e.kind, e.text = "K", progress   -- a mob to kill and to loot shows as a kill
        end
    end
end

local function Rebuild()
    dirty = false
    for name, e in pairs(needed) do
        pool[#pool + 1] = e
        needed[name] = nil
    end
    if not ns.db.questIcons then return end

    for q = 1, GetNumQuestLogEntries() do
        local _, _, _, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(q)
        local data = not isHeader and not isComplete and questID and Parse(questID)
        if data then
            local count = GetNumQuestLeaderBoards(q)
            for i = 1, count do
                local text, kind, finished = GetQuestLogLeaderBoard(i, q)
                if not finished then
                    local progress = text and text:match("(%d+/%d+)") or ""
                    if count == data.n then
                        -- Same objectives as the database: use this one's own list.
                        if data[i] then Add(data[i], progress) end
                    else
                        -- The log shows them differently: fall back to every
                        -- list of the same sort (kill or loot) for this quest.
                        local want = kind == "monster" and "K" or (kind == "item" and "L")
                        for number, list in pairs(data) do
                            if number ~= "n" and list.kind == want then Add(list, progress) end
                        end
                    end
                end
            end
        end
    end
end

function ns.BuildQuestIcon(v)
    local icon = v.health:CreateTexture(nil, "OVERLAY")
    icon:SetPoint("LEFT", v, "RIGHT", 4, 0)
    icon:Hide()
    v.questIcon = icon
    local text = v.health:CreateFontString(nil, "OVERLAY")
    text:SetFont(FONT, 9, "OUTLINE")
    text:SetTextColor(1, 0.82, 0)
    text:SetPoint("LEFT", icon, "RIGHT", 1, 0)
    text:Hide()
    v.questText = text
end

function ns.StyleQuestIcon(v)
    local size = ns.db.height + 8
    v.questIcon:SetWidth(size)
    v.questIcon:SetHeight(size)
    v.questText:SetFont(FONT, math.max(7, ns.db.fontSize - 1), "OUTLINE")
    v.questKind, v.questProgress = nil, nil
    ns.HideQuestIcon(v)
end

function ns.HideQuestIcon(v)
    if v.questKind then
        v.questKind, v.questProgress = nil, nil
        v.questIcon:Hide()
        v.questText:Hide()
        ns.PlaceRaidIcon(v)
    end
end

-- Called from the plate's slow update with the unit's name.
function ns.UpdateQuestIcon(v, name)
    if dirty then Rebuild() end
    local e = needed[name]
    if not e then
        ns.HideQuestIcon(v)
        return
    end
    if e.kind ~= v.questKind then
        v.questKind = e.kind
        v.questIcon:SetTexture(e.kind == "K" and KILL_ICON or LOOT_ICON)
        v.questIcon:Show()
        v.questText:Show()
        ns.PlaceRaidIcon(v)
    end
    if e.text ~= v.questProgress then
        v.questProgress = e.text
        v.questText:SetText(e.text)
    end
end

function ns.QuestsChanged()
    dirty = true
end

function ns.InitQuests()
    local f = CreateFrame("Frame")
    f:RegisterEvent("QUEST_LOG_UPDATE")
    f:RegisterEvent("UNIT_QUEST_LOG_CHANGED")
    f:SetScript("OnEvent", ns.QuestsChanged)
end
