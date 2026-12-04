-- PartyArrow
-- Copyright (c) 2026 TC Conway. Licensed under GPLv3 (see LICENSE).
-- Based on PlayerArrow by Jayama; substantially modified by TC Conway.
-- Changes: Updated for WoW Midnight (12.x), WoW Forever and Classic, world-position distances,
-- class arrows, distance formatting, party-only visibility, throttled updates, UI improvements.


-- Core state
-- ## SavedVariables: PartyArrowDB
if not PartyArrowDB then PartyArrowDB = {} end
local f = CreateFrame("Frame")

SLASH_PARTYARROW1 = "/partyarrow"
SLASH_PARTYARROW2 = "/pa"

local arrowBox = nil
local arrowFrames = {}
local partyMembers = {}
-- Where each member's body is, by name: saved while they lie dead, cleared once they're alive
local corpsePositions = {}
local arrowBoxLocked = PartyArrowDB and PartyArrowDB.locked or false
local paTitle = "|cffffff78PartyArrow|r"
local L = PartyArrowLocals or {}
local function Loc(key, fallback)
    return L[key] or fallback or key
end
local function IsArrowsVisiblePreference()
    return PartyArrowDB and PartyArrowDB.visible ~= false
end


-- Distance formatting
local function yardsToMeters(yards)
    return yards * 0.9144
end

local function formatDistanceMeters(distanceYards)
    local meters = yardsToMeters(distanceYards)
    if meters < 1000 then
        return string.format("%dm", math.floor(meters))
    else
        return string.format("%.2f KM", meters / 1000)
    end
end


-- World positions
-- UnitPosition gives world coordinates in yards on every supported client and works across
-- zone borders, so no map sizes are needed.
local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

-- Returns north, west, instanceID in yards, or nil where the game doesn't share positions
-- (instances). UnitPosition's first value grows to the north and its second to the west.
local function GetWorldPosition(unit)
    local north, west, _, instanceID = UnitPosition(unit)
    if not north or not west or IsSecret(north) or IsSecret(west) or IsSecret(instanceID) then
        return nil
    end
    return north, west, instanceID
end

local function GetUnitZoneName(unit)
    local mapID = C_Map.GetBestMapForUnit(unit)
    local mapInfo = mapID and C_Map.GetMapInfo(mapID)
    return mapInfo and mapInfo.name
end


-- UI layout and persistence
local function SaveArrowBoxPosition()
    if not arrowBox then return end
    local point, relativeTo, relativePoint, xOfs, yOfs = arrowBox:GetPoint()
    PartyArrowDB.point = point
    PartyArrowDB.relativePoint = relativePoint
    PartyArrowDB.xOfs = xOfs or 0
    PartyArrowDB.yOfs = yOfs or 0
end

local function RestoreArrowBoxPosition()
    if not arrowBox then return end
    local db = PartyArrowDB or {}
    local point = db.point or "CENTER"
    local relativePoint = db.relativePoint or "CENTER"
    local xOfs = db.xOfs or 0
    local yOfs = db.yOfs or 100
    arrowBox:ClearAllPoints()
    arrowBox:SetPoint(point, UIParent, relativePoint, xOfs, yOfs)
end

local function CreateArrowBox()
    if arrowBox then return end
    arrowBox = CreateFrame("Frame", "PartyArrowBox", UIParent, BackdropTemplateMixin and "BackdropTemplate")
    arrowBox:SetSize(400, 100)
    arrowBox:SetMovable(true)
    arrowBox:EnableMouse(not arrowBoxLocked)
    if arrowBoxLocked then
        arrowBox:RegisterForDrag()
    else
        arrowBox:RegisterForDrag("LeftButton")
    end
    arrowBox:SetScript("OnDragStart", function(self) self:StartMoving() end)
    arrowBox:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveArrowBoxPosition()
    end)
    -- Add a visible background
    if arrowBox.SetBackdrop then
        arrowBox:SetBackdrop({
            bgFile = "Interface/Tooltips/UI-Tooltip-Background",
            edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 }
        })
        arrowBox:SetBackdropColor(0, 0, 0, 0.7)
    else
        -- fallback: add a texture if SetBackdrop is unavailable
        local bg = arrowBox:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.7)
    end
    RestoreArrowBoxPosition() -- Only restore position once, on creation
    arrowBox:Hide()
end

local function SetArrowBoxLocked(locked)
    arrowBoxLocked = locked and true or false
    PartyArrowDB.locked = arrowBoxLocked
    if not arrowBox then return end
    arrowBox:EnableMouse(not arrowBoxLocked and not arrowBox.faded)
    if arrowBoxLocked then
        arrowBox:RegisterForDrag()
    else
        arrowBox:RegisterForDrag("LeftButton")
    end
end

local function CreateArrowForMember(index, playerName)
    if arrowFrames[index] then return arrowFrames[index] end
    local frame = CreateFrame("Frame", "PartyArrowFrame"..index, arrowBox)
    frame:SetSize(64, 64)
    frame:SetPoint("LEFT", arrowBox, "LEFT", (index-1)*70, 0)
    -- Create a subframe for the arrow with even inset so it stays square
    local arrowMargin = 6
    frame.arrow = CreateFrame("Frame", nil, frame)
    frame.arrow:SetPoint("TOPLEFT", frame, "TOPLEFT", arrowMargin, -arrowMargin)
    frame.arrow:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -arrowMargin, arrowMargin)
    frame.texture = frame.arrow:CreateTexture(nil, "ARTWORK")
    frame.texture:SetAllPoints()
    frame.texture:SetTexture("Interface\\AddOns\\PartyArrow\\images\\arrows\\arrow-default")
    frame.texture:SetBlendMode("BLEND")
    -- Skull (raid target icon 8) in the center of the slot for the dead and ghosts; it doesn't rotate.
    -- On the arrow frame so it draws on top of the arrow.
    frame.ghostIcon = frame.arrow:CreateTexture(nil, "OVERLAY")
    frame.ghostIcon:SetSize(24, 24)
    frame.ghostIcon:SetPoint("CENTER", frame, "CENTER", 0, 0)
    frame.ghostIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_8")
    frame.ghostIcon:Hide()
    -- Anchor name and distance text to the frame bounds
    frame.nameText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.nameText:SetPoint("BOTTOM", frame, "TOP", 0, 5)
    frame.nameText:SetText(playerName)
    frame.distanceText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.distanceText:SetPoint("TOP", frame, "BOTTOM", 0, -5)
    frame.distanceText:SetText("")
    -- Add a font string for DEAD/OFFLINE status
    frame.statusText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.statusText:SetPoint("TOP", frame, "BOTTOM", 0, -5)
    frame.statusText:SetText("")
    frame.statusText:Hide()
    frame:Show()
    arrowFrames[index] = frame
    return frame
end

local function GetClassArrowTexture(unit)
    local classFile = select(2, UnitClass(unit))
    if not classFile then
        return "Interface\\AddOns\\PartyArrow\\images\\arrows\\arrow-default"
    end
    local className = string.lower(classFile)
    return "Interface\\AddOns\\PartyArrow\\images\\arrows\\arrow-" .. className
end


-- Party data
local function GatherPartyMembers()
    wipe(partyMembers)
    if IsInRaid() then return end
    for i = 1, GetNumSubgroupMembers() do
        local unit = "party" .. i
        local name = UnitName(unit)
        if name then
            table.insert(partyMembers, {name = name, unit = unit})
        end
    end
end


-- Arrow layout (only changes with the roster)
local function LayoutArrows()
    local arrowCount = #partyMembers
    local arrowWidth = 64
    local arrowSpacing = 6
    local boxWidth = arrowCount > 0 and (arrowCount * arrowWidth + (arrowCount - 1) * arrowSpacing) or 64
    arrowBox:SetSize(boxWidth, 110)
    -- Hide unused arrow frames if party shrinks
    for i = #partyMembers + 1, #arrowFrames do
        if arrowFrames[i] then arrowFrames[i]:Hide() end
    end
    for i, member in ipairs(partyMembers) do
        local frame = CreateArrowForMember(i, member.name)
        frame:ClearAllPoints()
        frame:SetPoint("LEFT", arrowBox, "LEFT", (i-1)*(arrowWidth+arrowSpacing), 0)
        frame.nameText:SetText(member.name)
    end
end


-- Arrow updates
local UPDATE_INTERVAL = 0.05 -- seconds between updates (~20 per second)
local sinceLastUpdate = 0

local function UpdateArrows()
    if not arrowBox or not arrowBox:IsShown() then return end
    -- Fade out instead of hiding when there's no position (instances, zone transitions),
    -- so the IsShown check above doesn't stop updates for good
    local playerNorth, playerWest, playerInstance = GetWorldPosition("player")
    if not playerNorth then
        if not arrowBox.faded then
            arrowBox.faded = true
            arrowBox:SetAlpha(0)
            -- Don't let an invisible box catch clicks or drags
            arrowBox:EnableMouse(false)
        end
        return
    end
    if arrowBox.faded then
        arrowBox.faded = false
        arrowBox:SetAlpha(1)
        arrowBox:EnableMouse(not arrowBoxLocked)
    end
    -- Same for every member this tick
    local facing = GetPlayerFacing() or 0
    if IsSecret(facing) then
        facing = 0
    end
    local playerMapID = C_Map.GetBestMapForUnit("player")
    for i, member in ipairs(partyMembers) do
        local unit = member.unit
        local frame = arrowFrames[i]
        if not frame then
            frame = CreateArrowForMember(i, member.name)
        end
        -- The skull: shown below for dead members (lying dead or released)
        frame.ghostIcon:Hide()
        if not unit or not UnitIsConnected(unit) then
            frame.statusText:ClearAllPoints()
            frame.statusText:SetPoint("TOP", frame, "BOTTOM", 0, -5)
            frame.statusText:SetFontObject("GameFontNormal")
            frame.texture:Hide()
            frame.distanceText:Hide()
            frame.statusText:SetText(Loc("STATUS_OFFLINE", PLAYER_OFFLINE or "OFFLINE"))
            frame.statusText:SetTextColor(0.5, 0.5, 0.5)
            frame.statusText:Show()
            frame:Show()
        else
            frame.texture:Show()
            frame.distanceText:Show()
            frame.statusText:Hide()
            local isGhost = UnitIsGhost(unit)
            local isDead = isGhost or UnitIsDeadOrGhost(unit)
            -- Dead members (lying dead or released) get a faded grey arrow and dark grey distance
            frame.texture:SetDesaturated(isDead)
            frame.texture:SetAlpha(isDead and 0.45 or 1)
            if isDead then
                frame.distanceText:SetTextColor(0.4, 0.4, 0.4)
            else
                frame.distanceText:SetTextColor(1, 0.82, 0)
            end
            local texturePath = GetClassArrowTexture(unit)
            if frame.texturePath ~= texturePath then
                frame.texturePath = texturePath
                frame.texture:SetTexture(texturePath)
            end
            local unitNorth, unitWest, unitInstance = GetWorldPosition(unit)
            -- Dead members point at their body. While they lie dead their position is the body,
            -- so remember it; once they release the game only reports the ghost, so use the saved spot.
            if isDead then
                if not isGhost and unitNorth then
                    corpsePositions[member.name] = {unitNorth, unitWest, unitInstance}
                end
                if isGhost then
                    local corpse = corpsePositions[member.name]
                    if corpse then
                        unitNorth, unitWest, unitInstance = corpse[1], corpse[2], corpse[3]
                    else
                        unitNorth = nil
                    end
                end
            else
                corpsePositions[member.name] = nil
            end
            if isDead and (not unitNorth or unitInstance ~= playerInstance) then
                -- Body location unknown or not reachable from here: just the skull
                frame.texture:Hide()
                frame.distanceText:Hide()
                frame.ghostIcon:Show()
                frame:Show()
            elseif not unitNorth or unitInstance ~= playerInstance then
                -- No shared position (another continent or an instance): show their zone if we know it
                local unitMapID = C_Map.GetBestMapForUnit(unit)
                if unitMapID and unitMapID ~= playerMapID then
                    local zoneName = GetUnitZoneName(unit) or Loc("UNKNOWN_ZONE", "Unknown Zone")
                    frame.texture:Hide()
                    frame.distanceText:Hide()
                    frame.statusText:ClearAllPoints()
                    frame.statusText:SetPoint("CENTER", frame, "CENTER", 0, 0)
                    -- Full slot width so single long words like "Stormwind" fit before wrapping
                    frame.statusText:SetWidth(frame:GetWidth())
                    frame.statusText:SetWordWrap(true)
                    frame.statusText:SetJustifyH("CENTER")
                    frame.statusText:SetText(zoneName)
                    frame.statusText:SetFontObject("GameFontHighlightSmall")
                    frame.statusText:SetTextColor(0.7, 0.7, 0.7)
                    frame.statusText:Show()
                    frame:Show()
                else
                    -- Same zone but no position reported: show "?" instead of leaving a gap
                    frame.texture:Hide()
                    frame.distanceText:Hide()
                    frame.statusText:ClearAllPoints()
                    frame.statusText:SetPoint("CENTER", frame, "CENTER", 0, 0)
                    frame.statusText:SetFontObject("GameFontNormalHuge")
                    frame.statusText:SetText("?")
                    frame.statusText:SetTextColor(0.7, 0.7, 0.7)
                    frame.statusText:Show()
                    frame:Show()
                end
            else
                -- Offset to the member in yards, as east and south like map coordinates
                local east = playerWest - unitWest
                local south = playerNorth - unitNorth
                local angle = math.atan2(east, south)
                local rotation = angle - facing + math.pi
                if frame.texture and frame.texture.SetRotation then
                    frame.texture:SetRotation(rotation)
                    if isDead then
                        frame.ghostIcon:Show()
                    end
                    frame:Show()
                end
                local distanceYards = math.sqrt(east*east + south*south)
                frame.distanceText:SetText(formatDistanceMeters(distanceYards))
            end
        end
    end
end

local function OnUpdate(self, elapsed)
    sinceLastUpdate = sinceLastUpdate + elapsed
    if sinceLastUpdate < UPDATE_INTERVAL then return end
    sinceLastUpdate = 0
    UpdateArrows()
end


-- Visibility control
local function HideArrows()
    if arrowBox then arrowBox:Hide() end
    for _, frame in ipairs(arrowFrames) do
        frame:Hide()
    end
    f:SetScript("OnUpdate", nil)
end

local function IsInParty()
    return IsInGroup() and not IsInRaid()
end

-- Exposed so the options panel can grey out party-only controls
function PartyArrow_IsInParty()
    return IsInParty()
end

local function RefreshOptionsPanel()
    if PartyArrow_RefreshOptionsPanel then
        PartyArrow_RefreshOptionsPanel()
    end
end

local function ShowArrows()
    -- Only shown while in a party; solo and raid never show the box
    if not IsArrowsVisiblePreference() or not IsInParty() then
        HideArrows()
        return
    end
    GatherPartyMembers()
    if #partyMembers == 0 then
        HideArrows()
        return
    end
    if not arrowBox then
        CreateArrowBox()
    end
    LayoutArrows()
    arrowBox:Show()
    -- Run the first update on the next frame instead of waiting a full interval
    sinceLastUpdate = UPDATE_INTERVAL
    f:SetScript("OnUpdate", OnUpdate)
end


-- Event wiring
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        arrowBoxLocked = PartyArrowDB.locked or false
        if PartyArrowDB.visible == nil then
            PartyArrowDB.visible = true
        end
        PartyArrow_CreateOptionsPanel()
        ShowArrows()
    elseif event == "GROUP_ROSTER_UPDATE" then
        ShowArrows()
    end
    RefreshOptionsPanel()
end)


-- Slash commands
SlashCmdList["PARTYARROW"] = function(msg)
    if not msg or msg:match("^%s*$") then
        PartyArrow_ShowOptionsPanel()
        return
    end
    if msg and msg:match("^%s*help%s*$") then
        print(paTitle, Loc("HELP_HEADER", "commands:"))
        print(paTitle, Loc("HELP_SHOW", "/pa show - show the arrow box"))
        print(paTitle, Loc("HELP_HIDE", "/pa hide - hide the arrow box"))
        print(paTitle, Loc("HELP_LOCK", "/pa lock - lock arrow box movement"))
        print(paTitle, Loc("HELP_UNLOCK", "/pa unlock - unlock arrow box movement"))
        print(paTitle, Loc("HELP_RESET", "/pa reset - reset arrow box position"))
        print(paTitle, Loc("HELP_DEBUG", "/pa debug - show position and party debug info"))
        return
    end
    if msg and msg:match("^%s*reset%s*$") then
        PartyArrowDB.point = nil
        PartyArrowDB.relativePoint = nil
        PartyArrowDB.xOfs = nil
        PartyArrowDB.yOfs = nil
        if arrowBox then
            RestoreArrowBoxPosition()
            ShowArrows()
        end
        print(paTitle, Loc("RESET_DONE", "reset."))
        return
    end
    if msg and msg:match("^%s*show%s*$") then
        PartyArrowDB.visible = true
        ShowArrows()
        RefreshOptionsPanel()
        print(paTitle, Loc("ARROWS_SHOWN", "arrow frame shown, when in a party."))
        return
    end
    if msg and msg:match("^%s*hide%s*$") then
        PartyArrowDB.visible = false
        HideArrows()
        RefreshOptionsPanel()
        print(paTitle, Loc("ARROWS_HIDDEN", "arrows hidden."))
        return
    end
    local isLock = msg:match("^%s*lock%s*$") ~= nil
    local isUnlock = msg:match("^%s*unlock%s*$") ~= nil
    if isLock or isUnlock then
        -- The box only exists in a party, so there's nothing to lock or move when solo
        if not IsInParty() then
            print(paTitle, Loc("LOCK_NEEDS_PARTY", "join a party to lock or unlock the arrow frame."))
            return
        end
        local locked = isLock
        SetArrowBoxLocked(locked)
        RefreshOptionsPanel()
        if locked then
            print(paTitle, Loc("ARROWS_LOCKED", "arrows locked."))
        else
            print(paTitle, Loc("ARROWS_UNLOCKED", "arrows unlocked."))
        end
        return
    end
    if msg and msg:match("^%s*debug%s*$") then
        local mapID = C_Map.GetBestMapForUnit("player")
        local mapInfo = mapID and C_Map.GetMapInfo(mapID)
        print(paTitle, string.format(Loc("DEBUG_MAP", "map=%s (%s)"), tostring(mapID), mapInfo and mapInfo.name or "unknown"))
        local playerNorth, playerWest, playerInstance = GetWorldPosition("player")
        if playerNorth then
            print(paTitle, string.format(Loc("DEBUG_POSITION", "position=%.1f, %.1f (instance %s)"), playerNorth, playerWest, tostring(playerInstance)))
        else
            print(paTitle, Loc("DEBUG_NO_PLAYER_POS", "no player position here (instance?)."))
        end
        local inRaid = IsInRaid()
        local inGroup = IsInGroup()
        print(paTitle, string.format(Loc("DEBUG_IN_RAID", "Raid=%s"), tostring(inRaid)))
        print(paTitle, string.format(Loc("DEBUG_IN_GROUP", "Group=%s"), tostring(inGroup)))
        if inGroup then
            local entries = {}
            local function addUnitDebugEntry(unit)
                local name, realm = UnitName(unit)
                if not name then return end
                if realm and realm ~= "" then
                    name = name .. "-" .. realm
                end
                local zoneName = GetUnitZoneName(unit) or "unknown"
                -- Distance from you, when both positions are shared
                if playerNorth and not UnitIsUnit(unit, "player") then
                    local unitNorth, unitWest, unitInstance = GetWorldPosition(unit)
                    if unitNorth and unitInstance == playerInstance then
                        local dn, dw = unitNorth - playerNorth, unitWest - playerWest
                        zoneName = zoneName .. " (" .. formatDistanceMeters(math.sqrt(dn*dn + dw*dw)) .. ")"
                    end
                end
                table.insert(entries, { name = name, zone = zoneName })
            end
            if inRaid then
                for i = 1, GetNumGroupMembers() do
                    addUnitDebugEntry("raid" .. i)
                end
            else
                addUnitDebugEntry("player")
                for i = 1, GetNumSubgroupMembers() do
                    addUnitDebugEntry("party" .. i)
                end
            end
            table.sort(entries, function(a, b)
                return string.lower(a.name) < string.lower(b.name)
            end)
            for _, entry in ipairs(entries) do
                print(paTitle, "   |cffffff00" .. entry.name .. "|r: " .. entry.zone)
            end
        end
        return
    end
    PartyArrow_ShowOptionsPanel()
end
