-- SkyPlates: the options panel (Interface > AddOns > SkyPlates) and the
-- /skyplates command.

local ADDON, ns = ...

local floor = math.floor
local controls = {}

local function Check(panel, key, label, tip, x, y)
    local cb = CreateFrame("CheckButton", "SkyPlatesOpt_" .. key, panel, "InterfaceOptionsCheckButtonTemplate")
    cb:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
    _G[cb:GetName() .. "Text"]:SetText(label)
    cb.tooltipText = tip
    cb:SetScript("OnClick", function(self)
        ns.db[key] = self:GetChecked() and true or false
        ns.Apply()
    end)
    cb.Refresh = function() cb:SetChecked(ns.db[key]) end
    controls[#controls + 1] = cb
    return cb
end

local function Slider(panel, key, label, tip, x, y, low, high, step, fmt)
    local name = "SkyPlatesOpt_" .. key
    local s = CreateFrame("Slider", name, panel, "OptionsSliderTemplate")
    s:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
    s:SetWidth(180)
    s:SetMinMaxValues(low, high)
    s:SetValueStep(step)
    s.tooltipText = tip
    _G[name .. "Low"]:SetText(low)
    _G[name .. "High"]:SetText(high)
    local function Show(value)
        _G[name .. "Text"]:SetText(label .. ": " .. string.format(fmt or "%d", value))
    end
    s:SetScript("OnValueChanged", function(self, value)
        value = floor(value / step + 0.5) * step
        Show(value)
        if ns.db[key] ~= value then
            ns.db[key] = value
            ns.Apply()
        end
    end)
    s.Refresh = function()
        s:SetValue(ns.db[key])
        Show(ns.db[key])
    end
    controls[#controls + 1] = s
    return s
end

local function Refresh()
    for i = 1, #controls do controls[i].Refresh() end
end

local function Reset()
    for k, v in pairs(ns.defaults) do ns.db[k] = v end
    ns.Apply()
    Refresh()
end

function ns.InitOptions()
    local panel = CreateFrame("Frame", "SkyPlatesOptions", UIParent)
    panel.name = "SkyPlates"
    panel.refresh = Refresh
    panel.default = Reset
    panel:Hide()

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    title:SetText("SkyPlates")
    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("Nameplates for the 5.4.8 client. Changes apply straight away.")

    -- Two pages: the plate itself here, stacking and distance on a page under
    -- it. Each has a column of ticks and buttons and a column of sliders.
    local page2 = CreateFrame("Frame", "SkyPlatesOptionsStacking", UIParent)
    page2.name = "Stacking and distance"
    page2.parent = "SkyPlates"
    page2.refresh = Refresh
    page2.default = Reset
    page2:Hide()
    local title2 = page2:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title2:SetPoint("TOPLEFT", page2, "TOPLEFT", 16, -16)
    title2:SetText("SkyPlates: stacking and distance")
    local sub2 = page2:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub2:SetPoint("TOPLEFT", title2, "BOTTOMLEFT", 0, -6)
    sub2:SetText("How plates spread apart, and which plates show at what distance.")

    local x1, x2 = 16, 330
    local x, y, sy
    local function row(step) y = y - (step or 28) return y + (step or 28) end
    local function srow() sy = sy - 46 return sy + 46 end
    local function Heading(page, text, hx, hy)
        local h = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        h:SetPoint("TOPLEFT", page, "TOPLEFT", hx, hy)
        h:SetText(text)
    end

    ---- Page 1: the plate ----
    y, sy = -62, -62
    Heading(panel, "Show", x1, row(22))
    Check(panel, "bossIcon", "Boss skull",
        "Shows the level and a skull before the name of a dungeon or raid boss (?? for a raid boss, which has no level), also with Level off. Which mobs are dungeon bosses comes from the realm's instance data.", x1, row())
    Check(panel, "showLevel", "Level", "Shows the level before the name, with + for elites.", x1, row())
    Check(panel, "castBar", "Cast bars",
        "Shows a cast bar under every plate. Grey means the cast cannot be interrupted.", x1, row())
    Check(panel, "auras", "My debuffs",
        "Shows your debuffs above a plate. Started from the realm's launcher they show on every plate at once; otherwise the game only tells add-ons which plate is which for your target and your mouseover, so a mob's debuffs appear after you have targeted or moused over it.", x1, row())
    Check(panel, "questIcons", "Quest icons",
        "Shows a sword (kill) or bag (loot) with your progress next to mobs you need for a quest. Quests under a collapsed heading in the quest log are not counted.", x1, row())

    row(10)
    Heading(panel, "Colours and bar", x1, row(22))
    Check(panel, "classColors", "Class colours",
        "Enemy players' bars take their class colour, and so do friendly players in your group.", x1, row())
    Check(panel, "threatColors", "Threat colours",
        "In combat, in a group or with a pet: as a tank, mobs on you turn blue and mobs you are losing turn yellow; otherwise mobs on you turn orange and mobs you are close to pulling turn yellow.", x1, row())
    Check(panel, "smoothHealth", "Animated health", "The bar slides to its new value instead of jumping.", x1, row())
    x = x1
    local tex = CreateFrame("Button", "SkyPlatesOpt_texture", panel, "UIPanelButtonTemplate")
    tex:SetPoint("TOPLEFT", panel, "TOPLEFT", x + 4, y - 6)
    tex:SetWidth(170)
    tex:SetHeight(22)
    tex.Refresh = function()
        tex:SetText("Bar texture: " .. (ns.textures[ns.db.texture] or ns.textures[1])[1])
    end
    tex:SetScript("OnClick", function()
        ns.db.texture = ns.db.texture % #ns.textures + 1
        tex.Refresh()
        ns.Apply()
    end)
    controls[#controls + 1] = tex

    local hp = CreateFrame("Button", "SkyPlatesOpt_healthText", panel, "UIPanelButtonTemplate")
    hp:SetPoint("TOPLEFT", tex, "BOTTOMLEFT", 0, -8)
    hp:SetWidth(230)
    hp:SetHeight(22)
    hp.Refresh = function()
        hp:SetText("Health text: " .. (ns.healthTexts[ns.db.healthText] or ns.healthTexts[1]))
    end
    hp:SetScript("OnClick", function()
        ns.db.healthText = ns.db.healthText % #ns.healthTexts + 1
        hp.Refresh()
        ns.Apply()
    end)
    controls[#controls + 1] = hp


    Heading(panel, "Size", x2, -62)
    sy = -98
    Slider(panel, "scale", "Scale", "Size of every plate.", x2, srow(), 0.6, 2, 0.05, "%.2f")
    Slider(panel, "width", "Width", "Width of the health bar.", x2, srow(), 60, 200, 2)
    Slider(panel, "height", "Height", "Height of the health bar.", x2, srow(), 6, 30, 1)
    Slider(panel, "fontSize", "Text size", "Size of the name text.", x2, srow(), 7, 18, 1)
    Slider(panel, "targetScale", "Target size", "How much bigger your target's plate is.", x2, srow(), 1, 1.5, 0.05, "%.2f")
    Slider(panel, "auraSize", "Debuff size", "Width of a debuff icon.", x2, srow(), 12, 36, 1)
    Slider(panel, "nonTargetAlpha", "Other plates' opacity", "How solid the other plates are while you have a target.", x2, srow(), 0.2, 1, 0.05, "%.2f")

    ---- Page 2: stacking and distance ----
    y, sy = -62, -62
    x = x1
    Heading(page2, "Stacking", x1, row(22))
    local st = CreateFrame("Button", "SkyPlatesOpt_stackMode", page2, "UIPanelButtonTemplate")
    st:SetPoint("TOPLEFT", page2, "TOPLEFT", x + 4, row() - 2)
    st:SetWidth(240)
    st:SetHeight(22)
    st.Refresh = function()
        local name = ns.stackModes[ns.db.stackMode] or ns.stackModes[1]
        if ns.db.stackMode == 1 then
            name = name .. (ns.unprotected and " (clickable)" or " (click lower)")
        end
        st:SetText("Stacking: " .. name)
    end
    st:SetScript("OnClick", function()
        ns.db.stackAuto = false
        ns.db.stackMode = ns.db.stackMode % #ns.stackModes + 1
        st.Refresh()
        ns.Apply()
    end)
    st:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Smooth, add-on: the add-on spreads the plates into a neat stack and your target's plate stays put. Started from the realm's launcher (1.10 or newer), every plate is clicked where you see it. Without it, the game does not let an add-on move a plate's click area in combat, so a pushed-up plate is clicked lower down, where the game has it.\n\nSmooth, game stacking: the game spreads the plates and the add-on softens how they move; always clickable where you see them.\n\nOff: plates overlap.\n\nUntil you click this button the add-on picks for you.", nil, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    st:SetScript("OnLeave", function() GameTooltip:Hide() end)
    controls[#controls + 1] = st
    Check(page2, "stackFriendly", "Stack friendly plates too",
        "Add-on stacking only. Off: only enemy and neutral plates push each other apart.", x1, row())
    Check(page2, "casterPriority", "Casters first",
        "Caster mobs keep their place at the bottom of a stack, where the mob is, and other plates are pushed up around them; their plates are also drawn in front of the others. Which mobs are casters comes from the realm's creature data.", x1, row())
    sy = y - 30
    Slider(page2, "stackSpeed", "Stacking speed", "How fast plates slide apart. Lower is smoother and slower.", x1 + 6, srow(), 2, 30, 1)
    Slider(page2, "stackSpacing", "Stacking gap", "Extra room between stacked plates.", x1 + 6, srow(), 0, 20, 1)

    Heading(page2, "Distance", x2, -62)
    sy = -98
    Slider(page2, "plateRange", "Nameplate range (yards)", "How far away a mob still gets a nameplate. The game's own range is 41 yards. Needs the game started from the realm's launcher (1.12 or newer); otherwise it stays 41. Takes effect once a nameplate is on screen.", x2, srow(), 10, 60, 1)
    Slider(page2, "fadeDistance", "Fade beyond (yards)", "Plates of mobs further away than this are faded. Needs the game started from the realm's launcher (1.11 or newer), which tells add-ons how far each plate's mob is; otherwise nothing is faded. At 60 nothing is faded.", x2, srow(), 10, 60, 1)
    Slider(page2, "hideDistance", "Hide beyond (yards)", "Plates of mobs further away than this are not shown and cannot be clicked. The game itself shows no plates past the nameplate range above. At 60 nothing is hidden.", x2, srow(), 10, 60, 1)
    Slider(page2, "hideHeight", "Hide above/below (yards)", "Plates of mobs more than this far above or below you (on another floor) are not shown and cannot be clicked. Needs the realm's launcher, like the two above. At 31 nothing is hidden.", x2, srow(), 3, 31, 1)
    Slider(page2, "farAlpha", "Far plates' opacity", "How solid a faded far plate is.", x2, srow(), 0.1, 1, 0.05, "%.2f")

    InterfaceOptions_AddCategory(panel)
    InterfaceOptions_AddCategory(page2)
    ns.panel = panel

    SLASH_SKYPLATES1 = "/skyplates"
    SLASH_SKYPLATES2 = "/splates"
    SlashCmdList["SKYPLATES"] = function(msg)
        msg = (msg or ""):lower()
        if msg == "dump" then
            local lines = ns.Dump()
            DEFAULT_CHAT_FRAME:AddMessage("SkyPlates: wrote " .. lines .. " lines about the game's nameplates. Type /reload to save them.")
        elseif msg == "reset" then
            Reset()
            DEFAULT_CHAT_FRAME:AddMessage("SkyPlates: settings reset.")
        else
            -- Twice: the first call on a fresh session only opens the window.
            InterfaceOptionsFrame_OpenToCategory(panel)
            InterfaceOptionsFrame_OpenToCategory(panel)
        end
    end
end
