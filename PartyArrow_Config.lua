-- Settings page under Options → AddOns → PartyArrow, built with Blizzard's
-- settings rows: label on the left, control on the right, help on mouse-over,
-- and the Defaults button.
local L = PartyArrowLocals or {}
local function Loc(key, fallback)
    return L[key] or fallback or key
end

local categoryID = nil
local LOGO = "|TInterface\\AddOns\\PartyArrow\\images\\logo:32:32|t"

local function GetAddOnVersion()
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return getMetadata and getMetadata("PartyArrow", "Version") or "?"
end

-- About row: the logo, then gold labels with white values, like other addons'
-- About sections. The frame comes from PartyArrowSettingsAboutTemplate
-- (PartyArrow_Settings.xml).
local ABOUT_ROW_HEIGHT = 80

local function AboutText()
    local function Line(label, value)
        return "|cffffd200" .. label .. "|r " .. value
    end
    return table.concat({
        Line(Loc("OPTIONS_VERSION", "Version:"), GetAddOnVersion()),
        Line(Loc("OPTIONS_AUTHOR", "Author:"), "TCConway"),
        Line(Loc("OPTIONS_LOCALIZATION", "Localization:"), "Lira"),
    }, "\n")
end

PartyArrowSettingsAboutMixin = {}

function PartyArrowSettingsAboutMixin:Init(initializer)
    self.Text:SetText(AboutText())
end

function PartyArrowSettingsAboutMixin:Release()
end

local function CreateAboutRow()
    local row = CreateFromMixins(SettingsListElementInitializer)
    row:Init("PartyArrowSettingsAboutTemplate", {})
    function row:GetExtent()
        return ABOUT_ROW_HEIGHT
    end
    return row
end

local function Percent(fraction)
    return math.floor(fraction * 100 + 0.5)
end

local function PREVIEW_TIP()
    return Loc("OPTIONS_PREVIEW_TIP", "Show four pretend party members (one dead, one offline, one on another continent) so you can see your settings without a party. Click again to stop.")
end

-- The button says "Show", or "Hide" while the demo is up. Called whenever the
-- demo starts or stops, from the button or from /pa.
local previewButton = nil
function PartyArrow_UpdatePreviewButton()
    if not previewButton then return end
    previewButton:SetText(PartyArrow_IsDemoOn() and Loc("OPTIONS_PREVIEW_HIDE", "Hide")
        or Loc("OPTIONS_PREVIEW_SHOW", "Show"))
end

-- A "Preview" label and its Show/Hide button to the left of Blizzard's Defaults
-- button, shown only on PartyArrow's page.
-- Returns false if the settings window doesn't have that header.
local function AddPreviewButton(category)
    local list = SettingsPanel and SettingsPanel.GetSettingsList and SettingsPanel:GetSettingsList()
    local defaults = list and list.Header and list.Header.DefaultsButton
    if not defaults or not hooksecurefunc then return false end

    local button = CreateFrame("Button", nil, list.Header, "UIPanelButtonTemplate")
    previewButton = button
    PartyArrow_UpdatePreviewButton()
    button:SetPoint("RIGHT", defaults, "LEFT", -8, 0)
    -- Part of the button, so it shows and hides with it
    local label = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("RIGHT", button, "LEFT", -8, 0)
    label:SetText(Loc("OPTIONS_PREVIEW", "Preview"))
    button:SetScript("OnClick", function() PartyArrow_ToggleDemo() end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Loc("OPTIONS_PREVIEW", "Preview"), 1, 1, 1)
        GameTooltip:AddLine(PREVIEW_TIP(), nil, nil, nil, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:Hide()

    hooksecurefunc(SettingsPanel, "DisplayCategory", function(_, shown)
        local ours = shown == category
        if ours then
            -- Same size as Defaults, read now because it's only laid out once
            -- the window is open
            local width, height = defaults:GetSize()
            button:SetSize(width > 0 and width or 120, height > 0 and height or 22)
        end
        button:SetShown(ours)
    end)
    return true
end

function PartyArrow_CreateOptionsPanel()
    if categoryID or not (Settings and Settings.RegisterVerticalLayoutCategory) then return end
    local category = Settings.RegisterVerticalLayoutCategory(Loc("OPTIONS_TITLE", "PartyArrow"))

    -- Rows go in through Settings.RegisterInitializer rather than
    -- layout:AddInitializer, which would run from our code and taint the page
    -- for Blizzard's settings search.
    local function Add(initializer)
        Settings.RegisterInitializer(category, initializer)
        return initializer
    end
    local function Header(text)
        Add(CreateSettingsListSectionHeaderInitializer(text))
    end
    local function Button(name, buttonText, onClick, tooltip)
        Add(CreateSettingsButtonInitializer(name, buttonText, onClick, tooltip, false))
    end
    -- Settings read and write through PartyArrow's own functions, so changes
    -- apply right away and the Defaults button resets them the same way
    local function Setting(key, name, default, getValue, setValue)
        return Settings.RegisterProxySetting(category, "PartyArrow_" .. key, type(default), name, default, getValue, setValue)
    end
    local function Checkbox(key, name, tooltip, default, getValue, setValue)
        local setting = Setting(key, name, default, getValue, setValue)
        return Add(Settings.CreateCheckboxInitializer(setting, nil, tooltip)), setting
    end
    local function PercentSlider(key, name, tooltip, default, getValue, setValue, minValue, maxValue)
        local setting = Setting(key, name, default, getValue, setValue)
        local options = Settings.CreateSliderOptions(minValue or 0, maxValue or 100, 5)
        options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
            return string.format("%d %%", value)
        end)
        return Add(Settings.CreateSliderInitializer(setting, options, tooltip))
    end

    -- General
    Header(Loc("OPTIONS_SECTION_GENERAL", "General"))
    Checkbox("visible", Loc("OPTIONS_SHOW_ARROWS", "Show arrows when in a party"),
        Loc("OPTIONS_SHOW_ARROWS_TIP", "Show the arrow box while you're in a party. It's always hidden when you're solo or in a raid."),
        true, PartyArrow_IsArrowsVisible, PartyArrow_SetArrowsVisible)
    Checkbox("locked", Loc("OPTIONS_LOCK_FRAME", "Lock arrow box"),
        Loc("OPTIONS_LOCK_FRAME_TIP", "Stop the arrow box from being dragged. A locked box never catches your clicks."),
        false, PartyArrow_IsLocked, PartyArrow_SetLocked)
    local unitsSetting = Setting("units", Loc("OPTIONS_UNITS", "Distance units"), "game",
        function() return PartyArrow_GetRealMeters() and "meters" or "game" end,
        function(value) PartyArrow_SetRealMeters(value == "meters") end)
    Add(Settings.CreateDropdownInitializer(unitsSetting, function()
        local container = Settings.CreateControlTextContainer()
        container:Add("game", Loc("OPTIONS_UNITS_GAME", "Yards"))
        container:Add("meters", Loc("OPTIONS_UNITS_REAL", "Meters"))
        return container:GetData()
    end, Loc("OPTIONS_UNITS_TIP", "Yards match spell ranges: a member at 40-yard spell range shows 40yd. Meters converts them, so 40yd shows as 36m.")))
    local sortSetting = Setting("sortBy", Loc("OPTIONS_SORT_BY", "Sort by"), "join",
        PartyArrow_GetSortBy, PartyArrow_SetSortBy)
    Add(Settings.CreateDropdownInitializer(sortSetting, function()
        local container = Settings.CreateControlTextContainer()
        container:Add("join", Loc("OPTIONS_SORT_JOIN", "Join order"))
        container:Add("class", Loc("OPTIONS_SORT_CLASS", "Class"))
        container:Add("name", Loc("OPTIONS_SORT_NAME", "Name"))
        return container:GetData()
    end, Loc("OPTIONS_SORT_BY_TIP", "Join order matches the game's party order. Class uses the game's own class order, the same as raid frames. Name sorts A to Z.")))
    Checkbox("ghostOnHover", Loc("OPTIONS_GHOST_ON_HOVER", "Point to ghost on mouse-over"),
        Loc("OPTIONS_GHOST_ON_HOVER_TIP", "A dead member's arrow points to their body. Mouse over it to point to their ghost instead, once they've released."),
        true, PartyArrow_GetGhostOnHover, PartyArrow_SetGhostOnHover)
    Button(Loc("OPTIONS_POSITION", "Arrow box position"), Loc("OPTIONS_RESET_POSITION", "Reset"),
        PartyArrow_ResetPosition,
        Loc("OPTIONS_POSITION_TIP", "Move the arrow box back to its starting spot: bottom right of the screen, above the menu bar."))
    -- Preview goes next to the Defaults button at the top; as a row only if
    -- that isn't possible
    if not AddPreviewButton(category) then
        Button(Loc("OPTIONS_PREVIEW", "Preview"), Loc("OPTIONS_PREVIEW", "Preview"),
            PartyArrow_ToggleDemo, PREVIEW_TIP())
    end

    -- Appearance
    Header(Loc("OPTIONS_SECTION_APPEARANCE", "Appearance"))
    local styleSetting = Setting("arrowStyle", Loc("OPTIONS_ARROW_STYLE", "Arrow style"), "default",
        PartyArrow_GetArrowStyle, PartyArrow_SetArrowStyle)
    Add(Settings.CreateDropdownInitializer(styleSetting, function()
        local container = Settings.CreateControlTextContainer()
        container:Add("default", Loc("OPTIONS_ARROW_STYLE_DEFAULT", "Default"))
        container:Add("modern", Loc("OPTIONS_ARROW_STYLE_MODERN", "Modern"))
        return container:GetData()
    end, Loc("OPTIONS_ARROW_STYLE_TIP", "Default uses ornate metal arrows and icons. Modern uses simple, flat ones.")))
    PercentSlider("boxSize", Loc("OPTIONS_BOX_SIZE", "Box size"),
        Loc("OPTIONS_BOX_SIZE_TIP", "Make the whole arrow box bigger or smaller. 100% is the normal size."),
        100,
        function() return Percent(PartyArrow_GetBoxScale()) end,
        function(value) PartyArrow_SetBoxScale(value / 100) end,
        50, 150)
    local layoutSetting = Setting("layout", Loc("OPTIONS_LAYOUT", "Layout"), "horizontal",
        function() return PartyArrow_IsVertical() and "vertical" or "horizontal" end,
        function(value) PartyArrow_SetVertical(value == "vertical") end)
    Add(Settings.CreateDropdownInitializer(layoutSetting, function()
        local container = Settings.CreateControlTextContainer()
        container:Add("horizontal", Loc("OPTIONS_LAYOUT_HORIZONTAL", "Horizontal"))
        container:Add("vertical", Loc("OPTIONS_LAYOUT_VERTICAL", "Vertical"))
        return container:GetData()
    end, Loc("OPTIONS_LAYOUT_TIP", "Horizontal puts party members side by side. Vertical stacks them top to bottom.")))
    PercentSlider("transparency", Loc("OPTIONS_BG_TRANSPARENCY", "Background transparency"),
        Loc("OPTIONS_BG_TRANSPARENCY_TIP", "How much of the game shows through the arrow box's background. 0% is solid black, 100% is fully clear."),
        60,
        -- The page shows transparency; the box stores opacity
        function() return Percent(1 - (PartyArrow_GetBoxSettings())) end,
        function(value) PartyArrow_SetBackgroundAlpha(1 - value / 100) end)
    Checkbox("showBorder", Loc("OPTIONS_SHOW_BORDER", "Show border"),
        Loc("OPTIONS_SHOW_BORDER_TIP", "Show the border around the arrow box. Turn it off for just the background."),
        true, PartyArrow_GetShowBorder, PartyArrow_SetShowBorder)
    local fadeInitializer, fadeSetting = Checkbox("hoverFade", Loc("OPTIONS_HOVER_FADE", "Fade when not moused over"),
        Loc("OPTIONS_HOVER_FADE_TIP", "Fade the whole arrow box when your mouse isn't over it. Mouse over it to bring it back to full strength."),
        false,
        function() return select(2, PartyArrow_GetBoxSettings()) end,
        PartyArrow_SetHoverFade)
    local amountInitializer = PercentSlider("fadeAmount", Loc("OPTIONS_FADE_AMOUNT", "Fade amount"),
        Loc("OPTIONS_FADE_AMOUNT_TIP", "How much the arrow box fades when your mouse isn't over it. 100% hides it completely."),
        75,
        function() return Percent(select(3, PartyArrow_GetBoxSettings())) end,
        function(value) PartyArrow_SetFadeAmount(value / 100) end)
    -- Indented under the checkbox, and greyed out while it's off
    amountInitializer:SetParentInitializer(fadeInitializer, function() return fadeSetting:GetValue() end)

    -- About
    Header(Loc("OPTIONS_SECTION_ABOUT", "About"))
    if SettingsListElementInitializer and CreateFromMixins then
        Add(CreateAboutRow())
    else
        Header(string.format("%s %s %s · TCConway · %s Lira", LOGO, Loc("OPTIONS_VERSION", "Version:"),
            GetAddOnVersion(), Loc("OPTIONS_LOCALIZATION", "Localization:")))
    end

    Settings.RegisterAddOnCategory(category)
    categoryID = category.GetID and category:GetID() or category.ID
end

function PartyArrow_ShowOptionsPanel()
    PartyArrow_CreateOptionsPanel()
    if categoryID then
        Settings.OpenToCategory(categoryID)
    end
end
