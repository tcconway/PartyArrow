-- Options panel
local optionsPanel = nil
local L = PartyArrowLocals or {}
local function Loc(key, fallback)
    return L[key] or fallback or key
end

local function RoundToStep(value)
    return math.floor(value * 20 + 0.5) / 20 -- 5% steps
end

-- A 0-100% slider. Uses OptionsSliderTemplate where the client has it, else builds one,
-- since that template isn't guaranteed on every client.
local function CreatePercentSlider(name, parent)
    local ok, slider = pcall(CreateFrame, "Slider", name, parent, "OptionsSliderTemplate")
    if ok and slider and _G[name .. "Text"] then
        slider.label = _G[name .. "Text"]
        slider.low = _G[name .. "Low"]
        slider.high = _G[name .. "High"]
    else
        slider = CreateFrame("Slider", name, parent, BackdropTemplateMixin and "BackdropTemplate")
        slider:SetOrientation("HORIZONTAL")
        slider:SetHeight(17)
        slider:SetHitRectInsets(0, 0, -10, -10)
        if slider.SetBackdrop then
            slider:SetBackdrop({
                bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
                edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
                tile = true, tileSize = 8, edgeSize = 8,
                insets = { left = 3, right = 3, top = 6, bottom = 6 }
            })
        end
        slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
        slider.label = slider:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        slider.label:SetPoint("BOTTOM", slider, "TOP", 0, 0)
        slider.low = slider:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        slider.low:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 2, 3)
        slider.high = slider:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        slider.high:SetPoint("TOPRIGHT", slider, "BOTTOMRIGHT", -2, 3)
    end
    slider:SetWidth(200)
    slider:SetMinMaxValues(0, 1)
    slider:SetValueStep(0.05)
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
    slider.low:SetText("0%")
    slider.high:SetText("100%")
    return slider
end

local function SetSliderEnabled(slider, enabled)
    if enabled then
        slider:Enable()
        slider.label:SetFontObject("GameFontNormalSmall")
    else
        slider:Disable()
        slider.label:SetFontObject("GameFontDisableSmall")
    end
end

function PartyArrow_CreateOptionsPanel()
    if optionsPanel then return optionsPanel end
    optionsPanel = CreateFrame("Frame", "PartyArrowOptionsPanel", UIParent)
    optionsPanel.name = Loc("OPTIONS_TITLE", "PartyArrow")
    local bg = optionsPanel:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.35)

    local logo = optionsPanel:CreateTexture(nil, "ARTWORK")
    logo:SetPoint("TOPLEFT", 16, -16)
    logo:SetSize(128, 128)
    logo:SetTexture("Interface\\AddOns\\PartyArrow\\images\\logo")

    local title = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 16, -8)
    title:SetText(Loc("OPTIONS_TITLE", "PartyArrow"))
    title:SetTextColor(1, 0.82, 0)
    local subtitle = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    subtitle:SetText(Loc("OPTIONS_SUBTITLE", "Copyright (c) 2026 TC Conway. Licensed under GPLv3."))

    local creditsBody = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    creditsBody:SetPoint("TOPLEFT", logo, "BOTTOMLEFT", 0, -24)
    creditsBody:SetPoint("RIGHT", optionsPanel, "RIGHT", -16, 0)
    creditsBody:SetJustifyH("LEFT")
    creditsBody:SetText(Loc("OPTIONS_CREDITS", "|cffffd200Author:|r TCConway\n\n|cffffd200Special Thanks:|r\nThe WoW addon community and Blizzard\n\n|cffffd200Localization:|r\nLira"))

    local settingsDivider = optionsPanel:CreateTexture(nil, "ARTWORK")
    settingsDivider:SetPoint("TOPLEFT", creditsBody, "BOTTOMLEFT", 0, -12)
    settingsDivider:SetPoint("RIGHT", optionsPanel, "RIGHT", -16, 0)
    settingsDivider:SetHeight(1)
    settingsDivider:SetColorTexture(1, 1, 1, 0.15)

    local controlsHeader = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    controlsHeader:SetPoint("TOPLEFT", settingsDivider, "BOTTOMLEFT", 0, -12)
    controlsHeader:SetText(Loc("OPTIONS_SETTINGS_HEADER", "Settings"))

    local showCheck = CreateFrame("CheckButton", "PartyArrowOptionsShowCheck", optionsPanel, "UICheckButtonTemplate")
    showCheck:SetPoint("TOPLEFT", controlsHeader, "BOTTOMLEFT", 0, -6)
    showCheck.text = _G[showCheck:GetName() .. "Text"]
    showCheck.text:SetText(Loc("OPTIONS_SHOW_ARROWS", "Show arrows while in a party"))
    showCheck:SetScript("OnClick", function(self)
        if SlashCmdList and SlashCmdList["PARTYARROW"] then
            SlashCmdList["PARTYARROW"](self:GetChecked() and "show" or "hide")
        end
    end)

    local lockCheck = CreateFrame("CheckButton", "PartyArrowOptionsLockCheck", optionsPanel, "UICheckButtonTemplate")
    lockCheck:SetPoint("TOPLEFT", showCheck, "BOTTOMLEFT", 0, -2)
    lockCheck.text = _G[lockCheck:GetName() .. "Text"]
    lockCheck.text:SetText(Loc("OPTIONS_LOCK_FRAME", "Lock arrow box"))
    lockCheck:SetScript("OnClick", function(self)
        if SlashCmdList and SlashCmdList["PARTYARROW"] then
            if self:GetChecked() then
                SlashCmdList["PARTYARROW"]("lock")
            else
                SlashCmdList["PARTYARROW"]("unlock")
            end
        end
    end)

    local bgSlider = CreatePercentSlider("PartyArrowOptionsBackgroundSlider", optionsPanel)
    bgSlider:SetPoint("TOPLEFT", lockCheck, "BOTTOMLEFT", 4, -20)
    bgSlider:SetScript("OnValueChanged", function(self, value)
        value = RoundToStep(value)
        self.label:SetText(string.format("%s: %d%%", Loc("OPTIONS_BG_TRANSPARENCY", "Background transparency"), math.floor(value * 100 + 0.5)))
        -- The slider shows transparency; the box stores opacity
        if PartyArrow_SetBackgroundAlpha then PartyArrow_SetBackgroundAlpha(1 - value) end
    end)

    local fadeCheck = CreateFrame("CheckButton", "PartyArrowOptionsFadeCheck", optionsPanel, "UICheckButtonTemplate")
    fadeCheck:SetPoint("TOPLEFT", bgSlider, "BOTTOMLEFT", -4, -18)
    fadeCheck.text = _G[fadeCheck:GetName() .. "Text"]
    fadeCheck.text:SetText(Loc("OPTIONS_HOVER_FADE", "Fade the arrow box unless the mouse is over it"))

    local fadeSlider = CreatePercentSlider("PartyArrowOptionsFadeSlider", optionsPanel)
    fadeSlider:SetPoint("TOPLEFT", fadeCheck, "BOTTOMLEFT", 4, -20)
    fadeSlider:SetScript("OnValueChanged", function(self, value)
        value = RoundToStep(value)
        self.label:SetText(string.format("%s: %d%%", Loc("OPTIONS_FADE_AMOUNT", "Fade amount"), math.floor(value * 100 + 0.5)))
        if PartyArrow_SetFadeAmount then PartyArrow_SetFadeAmount(value) end
    end)

    fadeCheck:SetScript("OnClick", function(self)
        local enabled = self:GetChecked() and true or false
        if PartyArrow_SetHoverFade then PartyArrow_SetHoverFade(enabled) end
        SetSliderEnabled(fadeSlider, enabled)
    end)

    local resetButton = CreateFrame("Button", "PartyArrowOptionsResetButton", optionsPanel, "UIPanelButtonTemplate")
    resetButton:SetPoint("TOPLEFT", fadeSlider, "BOTTOMLEFT", -4, -24)
    resetButton:SetSize(140, 24)
    resetButton:SetText(Loc("OPTIONS_RESET_POSITION", "Reset Position"))
    resetButton:SetScript("OnClick", function()
        SlashCmdList["PARTYARROW"]("reset")
    end)

    local function RefreshControls()
        local db = PartyArrowDB or {}
        showCheck:SetChecked(db.visible ~= false)
        lockCheck:SetChecked(db.locked and true or false)
        if PartyArrow_GetBoxSettings then
            local bgAlpha, hoverFade, fadeAmount = PartyArrow_GetBoxSettings()
            bgSlider:SetValue(1 - bgAlpha)
            fadeCheck:SetChecked(hoverFade)
            fadeSlider:SetValue(fadeAmount)
            -- SetValue skips OnValueChanged when the value doesn't change, so set the labels here too
            bgSlider:GetScript("OnValueChanged")(bgSlider, bgSlider:GetValue())
            fadeSlider:GetScript("OnValueChanged")(fadeSlider, fadeSlider:GetValue())
            SetSliderEnabled(fadeSlider, hoverFade)
        end
        -- Locking only means something while the box exists, i.e. in a party
        local inParty = PartyArrow_IsInParty and PartyArrow_IsInParty()
        if inParty then
            lockCheck:Enable()
            lockCheck.text:SetFontObject("GameFontNormalSmall")
        else
            lockCheck:Disable()
            lockCheck.text:SetFontObject("GameFontDisableSmall")
        end
    end

    function PartyArrow_RefreshOptionsPanel()
        if optionsPanel:IsShown() then
            RefreshControls()
        end
    end

    optionsPanel:SetScript("OnShow", RefreshControls)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(optionsPanel, "PartyArrow")
        Settings.RegisterAddOnCategory(category)
        optionsPanel.categoryID = category.ID
    else
        InterfaceOptions_AddCategory(optionsPanel)
    end
    return optionsPanel
end

function PartyArrow_ShowOptionsPanel()
    local panel = PartyArrow_CreateOptionsPanel()
    if Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(panel.categoryID or "PartyArrow")
    else
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end
