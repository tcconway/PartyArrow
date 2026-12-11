-- PartyArrow
-- Copyright (c) 2026 TC Conway. Licensed under GPLv3 (see LICENSE).
-- Based on PlayerArrow by Jayama; substantially modified by TC Conway.
-- Changes: Updated for WoW Midnight (12.x), WoW Forever and Classic,
-- world-position distances, class arrows, distance formatting, party-only
-- visibility, throttled updates, UI improvements.


-- Core state
-- ## SavedVariables: PartyArrowDB
if not PartyArrowDB then PartyArrowDB = {} end
local f = CreateFrame("Frame")

SLASH_PARTYARROW1 = "/partyarrow"
SLASH_PARTYARROW2 = "/pa"

local arrowBox = nil
local arrowFrames = {}
local partyMembers = {}
-- Where each member's body is, by name: saved while they lie dead, cleared once
-- they're alive
local corpsePositions = {}
-- /pa demo: pretend party members; not saved, so /reload turns it off
local demoMode = false
local demoMembers = {}
local arrowBoxLocked = PartyArrowDB.locked or false
local paTitle = "|cffffff78PartyArrow|r"
-- Arrow and icon images: a folder per style (default, modern), with the same
-- file names in each
local IMAGES = "Interface\\AddOns\\PartyArrow\\images\\"
local L = PartyArrowLocals or {}
local function Loc(key, fallback)
    return L[key] or fallback or key
end
local function IsArrowsVisiblePreference()
    return PartyArrowDB.visible ~= false
end


-- Distance formatting
-- WoW measures distance in yards. By default distances stay in those game
-- units, labeled the way the client labels spell ranges (yd in English, m in
-- French), so they match spell ranges. The "real meters" option converts to
-- actual meters instead.
-- Returns: multiplier from yards, small unit, large unit, small units per large
-- unit
local function GetDistanceUnits()
    if PartyArrowDB.realMeters then
        return 0.9144, "m", "km", 1000
    end
    if Loc("DISTANCE_UNITS", "yards") == "meters" then
        return 1, "m", "km", 1000
    end
    return 1, "yd", "mi", 1760
end

-- Returns the text to show and a key that changes only when that text would
-- change. Whole small units below one large unit, then large units to 2
-- decimals. Lowercase units, no space: 350yd, 1.42mi, 36m, 2.29km.
local function DistanceKey(yards)
    local scale, _, _, perLarge = GetDistanceUnits()
    local value = yards * scale
    if value < perLarge then
        return math.floor(value)
    end
    return 1000000 + math.floor(value / perLarge * 100 + 0.5)
end

local function FormatDistance(yards)
    local scale, small, large, perLarge = GetDistanceUnits()
    local value = yards * scale
    if value < perLarge then
        return string.format("%d%s", math.floor(value), small)
    end
    return string.format("%.2f%s", math.floor(value / perLarge * 100 + 0.5) / 100, large)
end


-- World positions
-- UnitPosition gives world coordinates in yards on every supported client and
-- works across zone borders, so no map sizes are needed.
local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

-- Returns north, west, instanceID in yards, or nil where the game doesn't share
-- positions (instances). UnitPosition's first value grows to the north and its
-- second to the west.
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
    local point, _, relativePoint, xOfs, yOfs = arrowBox:GetPoint()
    PartyArrowDB.point = point
    PartyArrowDB.relativePoint = relativePoint
    PartyArrowDB.xOfs = xOfs or 0
    PartyArrowDB.yOfs = yOfs or 0
end

-- Starting spot (and where Reset puts it): bottom right of the screen, above
-- the menu bar. Anchored by its bottom-right corner, so it grows left and up as
-- members join.
local DEFAULT_POSITION = { point = "BOTTOMRIGHT", x = -20, y = 78 }

local function RestoreArrowBoxPosition()
    if not arrowBox then return end
    local db = PartyArrowDB
    local point = db.point or DEFAULT_POSITION.point
    local relativePoint = db.relativePoint or DEFAULT_POSITION.point
    -- Offsets are in the box's own scale, so the default spot is divided by it
    -- to stay put on screen
    local scale = arrowBox:GetScale()
    local xOfs = db.xOfs or DEFAULT_POSITION.x / scale
    local yOfs = db.yOfs or DEFAULT_POSITION.y / scale
    arrowBox:ClearAllPoints()
    arrowBox:SetPoint(point, UIParent, relativePoint, xOfs, yOfs)
end

-- Background opacity and fading (set in the options panel)
local DEFAULT_BG_ALPHA = 0.4
local DEFAULT_FADE_AMOUNT = 0.75
local FADE_IN_TIME = 0.15 -- seconds to go from faded to full strength
local FADE_OUT_TIME = 0.4 -- seconds to go from full strength to faded
local FADE_OUT_DELAY = 1 -- seconds after the mouse leaves before fading starts
local boxAlpha = 1
local sinceMouseLeft = 0

local function GetBackgroundAlpha()
    local alpha = PartyArrowDB.bgAlpha
    return type(alpha) == "number" and alpha or DEFAULT_BG_ALPHA
end

local function GetFadeAmount()
    local amount = PartyArrowDB.fadeAmount
    return type(amount) == "number" and amount or DEFAULT_FADE_AMOUNT
end

-- The border is the backdrop's edge; hiding it just makes it fully transparent
local function ApplyBorder()
    if not arrowBox or not arrowBox.SetBackdropBorderColor then return end
    arrowBox:SetBackdropBorderColor(1, 1, 1, PartyArrowDB.showBorder == false and 0 or 1)
end

local function ApplyBackgroundAlpha()
    if not arrowBox then return end
    local alpha = GetBackgroundAlpha()
    if arrowBox.bg then
        arrowBox.bg:SetColorTexture(0, 0, 0, alpha)
    else
        arrowBox:SetBackdropColor(0, 0, 0, alpha)
    end
end

-- Moves the whole box's alpha toward where it should be; runs every frame while
-- the box is up
local function UpdateBoxFade(elapsed)
    local target
    if arrowBox.noPosition then
        target = 0
    elseif PartyArrowDB.hoverFade and not arrowBox:IsMouseOver() then
        -- Mouse checked by position, so the faded box never has to catch clicks
        sinceMouseLeft = sinceMouseLeft + elapsed
        target = sinceMouseLeft >= FADE_OUT_DELAY and (1 - GetFadeAmount()) or 1
    else
        sinceMouseLeft = 0
        target = 1
    end
    if boxAlpha == target then return end
    if target > boxAlpha then
        boxAlpha = math.min(target, boxAlpha + elapsed / FADE_IN_TIME)
    else
        boxAlpha = math.max(target, boxAlpha - elapsed / FADE_OUT_TIME)
    end
    arrowBox:SetAlpha(boxAlpha)
end

-- Called by the options panel
function PartyArrow_GetBoxSettings()
    return GetBackgroundAlpha(), PartyArrowDB.hoverFade and true or false, GetFadeAmount()
end

function PartyArrow_GetShowBorder()
    return PartyArrowDB.showBorder ~= false
end

function PartyArrow_SetShowBorder(show)
    PartyArrowDB.showBorder = show and true or false
    ApplyBorder()
end

function PartyArrow_SetBackgroundAlpha(alpha)
    PartyArrowDB.bgAlpha = alpha
    ApplyBackgroundAlpha()
end

function PartyArrow_SetHoverFade(enabled)
    PartyArrowDB.hoverFade = enabled and true or false
    -- Stay at full strength for a moment, then fade, so the change is easy to
    -- see
    sinceMouseLeft = 0
end

function PartyArrow_SetFadeAmount(amount)
    PartyArrowDB.fadeAmount = amount
end

-- Box size and layout (set in the options panel)
local function GetBoxScale()
    local scale = PartyArrowDB.scale
    return type(scale) == "number" and scale or 1
end

local function GetArrowStyle()
    return PartyArrowDB.arrowStyle == "modern" and "modern" or "default"
end

local function IsVertical()
    return PartyArrowDB.vertical == true
end

-- Resizes the box without moving it on screen: its offsets are in its own
-- scale, so they're converted to the new one
local function ApplyScale()
    if not arrowBox then return end
    local scale = GetBoxScale()
    local old = arrowBox:GetScale()
    if math.abs(old - scale) < 0.001 then return end
    local point, _, relativePoint, xOfs, yOfs = arrowBox:GetPoint()
    arrowBox:SetScale(scale)
    if point then
        arrowBox:ClearAllPoints()
        arrowBox:SetPoint(point, UIParent, relativePoint, (xOfs or 0) * old / scale, (yOfs or 0) * old / scale)
        -- Only remember the spot if it was already saved, so an untouched box
        -- keeps the default
        if PartyArrowDB.point then
            SaveArrowBoxPosition()
        end
    end
end

function PartyArrow_GetBoxScale()
    return GetBoxScale()
end

function PartyArrow_SetBoxScale(scale)
    PartyArrowDB.scale = scale
    ApplyScale()
end

local function CreateArrowBox()
    if arrowBox then return end
    arrowBox = CreateFrame("Frame", "PartyArrowBox", UIParent, BackdropTemplateMixin and "BackdropTemplate")
    arrowBox:SetSize(400, 100)
    arrowBox:SetMovable(true)
    -- Keep the whole box on screen, both when dragging and when it grows for a
    -- new member
    arrowBox:SetClampedToScreen(true)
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
    else
        -- fallback: add a texture if SetBackdrop is unavailable
        arrowBox.bg = arrowBox:CreateTexture(nil, "BACKGROUND")
        arrowBox.bg:SetAllPoints()
    end
    ApplyBackgroundAlpha()
    ApplyBorder()
    arrowBox:SetScale(GetBoxScale())
    RestoreArrowBoxPosition() -- Only restore position once, on creation
    arrowBox:Hide()
end

local function SetArrowBoxLocked(locked)
    arrowBoxLocked = locked and true or false
    PartyArrowDB.locked = arrowBoxLocked
    if not arrowBox then return end
    arrowBox:EnableMouse(not arrowBoxLocked and not arrowBox.noPosition)
    if arrowBoxLocked then
        arrowBox:RegisterForDrag()
    else
        arrowBox:RegisterForDrag("LeftButton")
    end
end

-- Changes the slot's arrow/icon image only when it's different. Takes the
-- image's name, without the style folder.
local function SetSlotTexture(frame, image)
    if frame.image ~= image then
        frame.image = image
        frame.texture:SetTexture(IMAGES .. GetArrowStyle() .. "\\" .. image)
    end
end

local function CreateArrowForMember(index, playerName)
    if arrowFrames[index] then return arrowFrames[index] end
    local frame = CreateFrame("Frame", "PartyArrowFrame"..index, arrowBox)
    frame:SetSize(64, 64)
    frame:SetPoint("TOPLEFT", arrowBox, "TOPLEFT", (index-1)*70, -4)
    -- Create a subframe for the arrow with even inset so it stays square
    local arrowMargin = 6
    frame.arrow = CreateFrame("Frame", nil, frame)
    frame.arrow:SetPoint("TOPLEFT", frame, "TOPLEFT", arrowMargin, -arrowMargin)
    frame.arrow:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -arrowMargin, arrowMargin)
    frame.texture = frame.arrow:CreateTexture(nil, "ARTWORK")
    frame.texture:SetAllPoints()
    SetSlotTexture(frame, "arrow-default")
    frame.texture:SetBlendMode("BLEND")
    -- Skull (raid target icon 8) just above the name for the dead and ghosts;
    -- it doesn't rotate. On the arrow frame so it draws on top of the arrow.
    frame.ghostIcon = frame.arrow:CreateTexture(nil, "OVERLAY")
    frame.ghostIcon:SetSize(15, 15)
    -- The name starts at 4
    frame.ghostIcon:SetPoint("BOTTOM", frame, "BOTTOM", 0, 5)
    frame.ghostIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_8")
    frame.ghostIcon:Hide()
    -- Blizzard's disconnect bolt, centered over the offline icon. Its 64px
    -- image is mostly empty: the bolt and glow sit in pixels 15-47 across and
    -- 11-50 down, so only that part is drawn (SetTexCoord), sized so the red
    -- bolt is a little taller than the skull.
    frame.disconnectIcon = frame.arrow:CreateTexture(nil, "OVERLAY")
    frame.disconnectIcon:SetSize(25, 30)
    frame.disconnectIcon:SetPoint("CENTER", frame, "CENTER", 0, 0)
    frame.disconnectIcon:SetTexture("Interface\\CharacterFrame\\Disconnect-Icon")
    frame.disconnectIcon:SetTexCoord(15/64, 48/64, 11/64, 51/64)
    frame.disconnectIcon:Hide()
    -- Name, then distance, stacked below the arrow. The name starts 4px inside
    -- the frame, in the arrow's empty margin, to keep the box short.
    frame.nameText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.nameText:SetPoint("TOP", frame, "BOTTOM", 0, 4)
    -- One line, about the slot's width: long names get cut off with "..."
    -- instead of spilling into the next slot (slots are 64px wide with 6px
    -- between them)
    frame.nameText:SetWidth(66)
    frame.nameText:SetWordWrap(false)
    frame.nameText:SetText(playerName)
    frame.distanceText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.distanceText:SetPoint("TOP", frame.nameText, "BOTTOM", 0, -1)
    frame.distanceText:SetText("")
    -- OFFLINE or the zone name, in the distance's spot
    frame.statusText = frame.arrow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.statusText:SetPoint("TOP", frame.nameText, "BOTTOM", 0, -1)
    -- Zone names wrap onto a second line; anything longer is cut off with "..."
    frame.statusText:SetWidth(66)
    if frame.statusText.SetMaxLines then frame.statusText:SetMaxLines(2) end
    frame.statusText:SetText("")
    frame.statusText:Hide()
    frame:Show()
    arrowFrames[index] = frame
    return frame
end

local function GetClassArrowTexture(unit)
    local classFile = select(2, UnitClass(unit))
    if not classFile then
        return "arrow-default"
    end
    local className = string.lower(classFile)
    return "arrow-" .. className
end

-- Dead members' arrow, shown slightly faded (see ApplySlotState)
local GHOST_ARROW = "arrow-ghost"
-- Upright icons shown in the arrow's spot
local OFFLINE_ICON = "offline"
-- In another zone or on another continent, with the place name below
local GLOBE_ICON = "globe"
-- Something isn't known: no position, or a dead member's body spot
local UNKNOWN_ICON = "unknown"


-- Party data
local function GatherPartyMembers()
    wipe(partyMembers)
    if IsInRaid() then return end
    for i = 1, GetNumSubgroupMembers() do
        local unit = "party" .. i
        local name = UnitName(unit)
        if name then
            -- classFile is the game's class token (e.g. "WARRIOR"), used for
            -- sorting by class
            table.insert(partyMembers, {name = name, unit = unit, classFile = select(2, UnitClass(unit))})
        end
    end
end

-- Sort order (set in the options panel): "join" keeps the game's party order,
-- "class" uses the game's own class order (CLASS_SORT_ORDER, the same as raid
-- frames), "name" goes A to Z. Ties, and members whose class isn't known yet,
-- keep their join order.
local classRank = nil
local function GetClassRank(classFile)
    if not classRank then
        classRank = {}
        for i, token in ipairs(CLASS_SORT_ORDER or {}) do classRank[token] = i end
    end
    return classFile and classRank[classFile] or math.huge
end

local function GetSortBy()
    local sortBy = PartyArrowDB.sortBy
    return (sortBy == "class" or sortBy == "name") and sortBy or "join"
end

local function SortPartyMembers()
    local sortBy = GetSortBy()
    for i, member in ipairs(partyMembers) do member.joinIndex = i end
    if sortBy == "join" then return end
    table.sort(partyMembers, function(a, b)
        if sortBy == "class" then
            local rankA, rankB = GetClassRank(a.classFile), GetClassRank(b.classFile)
            if rankA ~= rankB then return rankA < rankB end
        else
            local nameA, nameB = string.lower(a.name), string.lower(b.name)
            if nameA ~= nameB then return nameA < nameB end
        end
        return a.joinIndex < b.joinIndex
    end)
end


-- Demo: four pretend party members (a full party with you) with set names in
-- random order, random classes, at spread-out distances around where you stood
-- when it started. One is dead, one is offline, one is on another continent and
-- one is normal.
local DEMO_COUNT = 4
-- One per pretend member, in random order
local DEMO_NAMES = { "Beardsley", "Frudin", "Lira", "Tabitha" }
local DEMO_CLASSES = { "warrior", "paladin", "hunter", "rogue", "priest", "deathknight", "shaman",
    "mage", "warlock", "monk", "druid", "demonhunter", "evoker" }
-- Yards; DEMO_COUNT of these are picked
local DEMO_DISTANCES = { 12, 45, 120, 350, 900, 2500 }

-- Picks count different entries from list at random
local function PickRandom(list, count)
    local pool = {}
    for i, value in ipairs(list) do pool[i] = value end
    local picked = {}
    for i = 1, count do
        table.insert(picked, table.remove(pool, math.random(#pool)))
    end
    return picked
end

-- The continent shown for the demo member who's far away: Eastern Kingdoms
-- while you're on Kalimdor (instance ID 1), Kalimdor anywhere else
local function GetOtherContinentName(playerInstance)
    if playerInstance == 1 then
        return Loc("CONTINENT_EASTERN_KINGDOMS", "Eastern Kingdoms")
    end
    return Loc("CONTINENT_KALIMDOR", "Kalimdor")
end

-- Returns false when there's no player position to place them around
-- (instances)
local function BuildDemoMembers()
    local playerNorth, playerWest, playerInstance = GetWorldPosition("player")
    if not playerNorth then return false end
    wipe(demoMembers)
    local names = PickRandom(DEMO_NAMES, DEMO_COUNT) -- all four, shuffled
    local classes = PickRandom(DEMO_CLASSES, DEMO_COUNT)
    local distances = PickRandom(DEMO_DISTANCES, DEMO_COUNT)
    -- Three different members get a special state; the fourth is normal
    local special = PickRandom({ 1, 2, 3, 4 }, 3)
    local deadIndex, offlineIndex, farIndex = special[1], special[2], special[3]
    for i = 1, DEMO_COUNT do
        local angle = math.random() * 2 * math.pi
        table.insert(demoMembers, {
            name = names[i],
            demo = true,
            -- Same token as UnitClass gives, for sorting
            classFile = string.upper(classes[i]),
            image = "arrow-" .. classes[i],
            north = playerNorth + distances[i] * math.cos(angle),
            west = playerWest + distances[i] * math.sin(angle),
            instance = playerInstance,
            dead = (i == deadIndex),
            -- The dead one's ghost, somewhere else, for pointing at the ghost
            -- on mouse-over
            ghostNorth = playerNorth + distances[i] * 0.5 * math.cos(angle + 2),
            ghostWest = playerWest + distances[i] * 0.5 * math.sin(angle + 2),
            offline = (i == offlineIndex),
            otherContinent = (i == farIndex),
        })
    end
    return true
end


-- Arrow layout (only changes with the roster or the layout setting)
local SLOT_SIZE = 64 -- arrow slot, square
local SLOT_SPACING = 6 -- between slots side by side
-- From one slot to the next when stacked: arrow, name, distance and a gap
local ROW_HEIGHT = 92
-- One row: 4px above the slot, the slot, name and distance (or a two-line zone
-- name), padding
local BOX_HEIGHT = 104
-- Side by side: room at the left and right ends, so the outer names don't touch
-- the edge
local SIDE_PADDING = 8
-- Stacked: wider than a slot, so names and distances have room at the sides
local VERTICAL_WIDTH = 84
local function LayoutArrows()
    local arrowCount = math.max(#partyMembers, 1)
    local vertical = IsVertical()
    if vertical then
        arrowBox:SetSize(VERTICAL_WIDTH, BOX_HEIGHT + (arrowCount - 1) * ROW_HEIGHT)
    else
        arrowBox:SetSize(arrowCount * SLOT_SIZE + (arrowCount - 1) * SLOT_SPACING + 2 * SIDE_PADDING, BOX_HEIGHT)
    end
    -- Hide unused arrow frames if party shrinks
    for i = #partyMembers + 1, #arrowFrames do
        if arrowFrames[i] then arrowFrames[i]:Hide() end
    end
    for i, member in ipairs(partyMembers) do
        local frame = CreateArrowForMember(i, member.name)
        frame:ClearAllPoints()
        -- Hang the first slot 4px below the top edge; the arrow's own margin
        -- adds the rest. Then side by side, or stacked top to bottom.
        if vertical then
            -- Centered across the box's width
            frame:SetPoint("TOPLEFT", arrowBox, "TOPLEFT", (VERTICAL_WIDTH - SLOT_SIZE) / 2, -4 - (i - 1) * ROW_HEIGHT)
        else
            frame:SetPoint("TOPLEFT", arrowBox, "TOPLEFT", SIDE_PADDING + (i - 1) * (SLOT_SIZE + SLOT_SPACING), -4)
        end
        frame.nameText:SetText(member.name)
        -- Shown here once, since updates no longer re-show every slot
        frame:Show()
    end
end


-- Arrow updates
local UPDATE_INTERVAL = 0.05 -- seconds between updates (~20 per second)
-- While there's no position for you, once a second is plenty
local NO_POSITION_UPDATE_INTERVAL = 1
local sinceLastUpdate = 0

-- Sets a font string's text only when it's different
local function SetTextIfChanged(fontString, text)
    if fontString.shownText ~= text then
        fontString.shownText = text
        fontString:SetText(text)
    end
end

-- Updates the distance text only when the value it shows would change
local function SetDistance(frame, yards)
    local key = DistanceKey(yards)
    if frame.distanceKey ~= key then
        frame.distanceKey = key
        frame.distanceText:SetText(FormatDistance(yards))
    end
end

-- Called by the options panel
function PartyArrow_GetRealMeters()
    return PartyArrowDB.realMeters and true or false
end

function PartyArrow_SetRealMeters(enabled)
    PartyArrowDB.realMeters = enabled and true or false
    -- Keys from the old units could match new ones by chance, so redraw every
    -- distance
    for _, frame in ipairs(arrowFrames) do
        frame.distanceKey = nil
    end
end

-- Called by the options panel
function PartyArrow_GetGhostOnHover()
    return PartyArrowDB.ghostOnHover ~= false
end

function PartyArrow_SetGhostOnHover(enabled)
    PartyArrowDB.ghostOnHover = enabled and true or false
end

-- Points the slot's arrow at a spot in the world and shows the distance to it
local function PointSlotAt(frame, north, west, playerNorth, playerWest, facing)
    -- Offset in yards, as east and south like map coordinates
    local east = playerWest - west
    local south = playerNorth - north
    frame.texture:SetRotation(math.atan2(east, south) - facing + math.pi)
    SetDistance(frame, math.sqrt(east*east + south*south))
end

-- How each slot state looks. Applied only when a slot's state changes, so most
-- updates just turn the arrow and, now and then, change the distance.
--   alive:       class arrow pointing at the member, white distance
--   dead:        ghost arrow pointing at the body, skull, normal name color
--   ghost:       ghost arrow pointing at the released ghost itself (slot moused
--                over), tinted pale blue, no skull
--   deadUnknown: dead, but the body spot isn't known here: unknown icon, normal
--                name color
--   offline:     upright offline icon with Blizzard's disconnect bolt, grey
--                name, "OFFLINE" in the distance's spot
--   zone:        faint plain globe, the member's zone name in the distance's
--                spot
--   unknown:     unknown icon (globe with a question mark), position not
--                available
local function ApplySlotState(frame, state)
    if frame.state == state then return end
    frame.state = state
    if state == "offline" then
        -- Grey name for offline members only; dead members keep the normal
        -- color
        frame.nameText:SetTextColor(0.6, 0.6, 0.6)
    else
        frame.nameText:SetTextColor(1, 0.82, 0)
    end
    if state == "dead" then
        frame.ghostIcon:Show()
    else
        frame.ghostIcon:Hide()
    end
    if state == "offline" then
        frame.disconnectIcon:Show()
    else
        frame.disconnectIcon:Hide()
    end
    if state == "alive" or state == "dead" or state == "ghost" then
        frame.texture:Show()
        frame.distanceText:Show()
        -- Same white for everyone, dead included
        frame.distanceText:SetTextColor(1, 1, 1)
    else
        frame.distanceText:Hide()
    end
    if state == "offline" or state == "unknown" or state == "deadUnknown" or state == "zone" then
        local icon = (state == "offline" and OFFLINE_ICON) or (state == "zone" and GLOBE_ICON)
            or UNKNOWN_ICON
        SetSlotTexture(frame, icon)
        frame.texture:SetRotation(0)
        frame.texture:Show()
    end
    -- The image files are solid; transparency is set here: faint globe,
    -- half-strength offline icon, slightly faded ghost arrow, full strength
    -- otherwise
    local alpha = 1
    if state == "zone" then
        alpha = 0.35
    elseif state == "offline" then
        alpha = 0.5
    elseif state == "dead" or state == "ghost" then
        alpha = 0.8
    end
    frame.texture:SetAlpha(alpha)
    -- Pale blue while pointing at the ghost, so it's easy to tell from the body
    -- arrow; no tint otherwise
    if state == "ghost" then
        frame.texture:SetVertexColor(0.75, 0.9, 1)
    else
        frame.texture:SetVertexColor(1, 1, 1)
    end
    local status = frame.statusText
    if state == "offline" then
        -- Same font and white as the distance it replaces
        status:SetFontObject("GameFontNormal")
        status:SetTextColor(1, 1, 1)
        SetTextIfChanged(status, Loc("STATUS_OFFLINE", PLAYER_OFFLINE or "OFFLINE"))
        status:Show()
    elseif state == "zone" then
        -- Smaller, so names like "Eastern Kingdoms" fit on two lines (the
        -- caller sets the text)
        status:SetFontObject("GameFontHighlightSmall")
        status:SetTextColor(1, 1, 1)
        status:Show()
    else
        status:Hide()
    end
end

local function UpdateArrows()
    if not arrowBox or not arrowBox:IsShown() then return end
    -- Fade out instead of hiding when there's no position (instances, zone
    -- transitions), so the IsShown check above doesn't stop updates for good
    local playerNorth, playerWest, playerInstance = GetWorldPosition("player")
    if not playerNorth then
        if not arrowBox.noPosition then
            arrowBox.noPosition = true
            -- Hide at once; coming back fades in through UpdateBoxFade
            boxAlpha = 0
            arrowBox:SetAlpha(0)
            -- Don't let an invisible box catch clicks or drags
            arrowBox:EnableMouse(false)
        end
        return
    end
    if arrowBox.noPosition then
        arrowBox.noPosition = false
        arrowBox:EnableMouse(not arrowBoxLocked)
    end
    -- Same for every member this tick
    local facing = GetPlayerFacing() or 0
    if IsSecret(facing) then
        facing = 0
    end
    local playerMapID -- looked up only if a member has no position
    -- Mousing over a released member's slot points at their ghost instead of
    -- their body
    local ghostOnHover = PartyArrowDB.ghostOnHover ~= false
    for i, member in ipairs(partyMembers) do
        local unit = member.unit
        local frame = arrowFrames[i] or CreateArrowForMember(i, member.name)
        if member.offline or (not member.demo and (not unit or not UnitIsConnected(unit))) then
            -- Offline (the demo has one pretend offline member)
            ApplySlotState(frame, "offline")
        elseif member.demo then
            -- Pretend member: fixed spot in the world; the dead one's spot is
            -- its body
            if member.otherContinent then
                ApplySlotState(frame, "zone")
                SetTextIfChanged(frame.statusText, GetOtherContinentName(playerInstance))
            elseif member.instance ~= playerInstance then
                -- You changed continent or instance since the demo started:
                -- position not available
                ApplySlotState(frame, "unknown")
            elseif member.dead and ghostOnHover and frame:IsMouseOver() then
                ApplySlotState(frame, "ghost")
                SetSlotTexture(frame, GHOST_ARROW)
                PointSlotAt(frame, member.ghostNorth, member.ghostWest, playerNorth, playerWest, facing)
            else
                ApplySlotState(frame, member.dead and "dead" or "alive")
                SetSlotTexture(frame, member.dead and GHOST_ARROW or member.image)
                PointSlotAt(frame, member.north, member.west, playerNorth, playerWest, facing)
            end
        else
            local isGhost = UnitIsGhost(unit)
            local isDead = isGhost or UnitIsDeadOrGhost(unit)
            local unitNorth, unitWest, unitInstance = GetWorldPosition(unit)
            local showGhost = false
            -- Dead members point at their body. While they lie dead their
            -- position is the body, so remember it; once they release the game
            -- only reports the ghost, so use the saved spot.
            if isDead then
                if not isGhost and unitNorth then
                    -- Reuse the member's saved spot instead of making a new
                    -- table every update
                    local corpse = corpsePositions[member.name]
                    if corpse then
                        corpse[1], corpse[2], corpse[3] = unitNorth, unitWest, unitInstance
                    else
                        corpsePositions[member.name] = {unitNorth, unitWest, unitInstance}
                    end
                end
                -- With the setting on, mousing over the slot keeps the ghost's
                -- own position instead
                showGhost = isGhost and unitNorth and ghostOnHover and frame:IsMouseOver()
                if isGhost and not showGhost then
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
            if not unitNorth or unitInstance ~= playerInstance then
                if isDead then
                    -- Body location unknown or not reachable from here: unknown
                    -- icon
                    ApplySlotState(frame, "deadUnknown")
                else
                    -- No shared position (another continent or an instance):
                    -- show their zone if we know it
                    local unitMapID = C_Map.GetBestMapForUnit(unit)
                    playerMapID = playerMapID or C_Map.GetBestMapForUnit("player")
                    if unitMapID and unitMapID ~= playerMapID then
                        ApplySlotState(frame, "zone")
                        SetTextIfChanged(frame.statusText, GetUnitZoneName(unit) or Loc("UNKNOWN_ZONE", "Unknown Zone"))
                    else
                        -- Same zone but no position reported: show the unknown
                        -- icon instead of a gap
                        ApplySlotState(frame, "unknown")
                    end
                end
            else
                ApplySlotState(frame, (showGhost and "ghost") or (isDead and "dead") or "alive")
                -- Remember the class arrow once the game knows the class,
                -- instead of building its name every update
                member.image = member.image or (UnitClass(unit) and GetClassArrowTexture(unit))
                SetSlotTexture(frame, isDead and GHOST_ARROW or member.image or GetClassArrowTexture(unit))
                PointSlotAt(frame, unitNorth, unitWest, playerNorth, playerWest, facing)
            end
        end
    end
end

local function OnUpdate(self, elapsed)
    UpdateBoxFade(elapsed)
    sinceLastUpdate = sinceLastUpdate + elapsed
    local interval = (arrowBox and arrowBox.noPosition) and NO_POSITION_UPDATE_INTERVAL or UPDATE_INTERVAL
    if sinceLastUpdate < interval then return end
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

local function ShowArrows()
    if demoMode then
        -- The demo shows its pretend members in place of the real party, even
        -- when solo
        wipe(partyMembers)
        for i, member in ipairs(demoMembers) do partyMembers[i] = member end
    elseif not IsArrowsVisiblePreference() or not IsInParty() then
        -- Only shown while in a party; solo and raid never show the box
        HideArrows()
        return
    else
        GatherPartyMembers()
    end
    SortPartyMembers()
    if #partyMembers == 0 then
        HideArrows()
        return
    end
    if not arrowBox then
        CreateArrowBox()
    end
    LayoutArrows()
    if not arrowBox:IsShown() then
        -- Show at full strength for a moment before any fade
        sinceMouseLeft = 0
    end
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
end)


-- Actions shared by the slash commands and the settings page
-- Turns the demo flag on or off and keeps the settings page's Preview button in
-- step
local function SetDemoMode(on)
    demoMode = on
    PartyArrow_UpdatePreviewButton()
end

local function ResetArrowBoxPosition()
    PartyArrowDB.point = nil
    PartyArrowDB.relativePoint = nil
    PartyArrowDB.xOfs = nil
    PartyArrowDB.yOfs = nil
    if arrowBox then
        RestoreArrowBoxPosition()
        ShowArrows()
    end
end

local function SetArrowsVisible(visible)
    PartyArrowDB.visible = visible and true or false
    if visible then
        ShowArrows()
    else
        SetDemoMode(false)
        HideArrows()
    end
end

-- Returns false (after saying why) when the demo can't start
local function ToggleDemo()
    if demoMode then
        SetDemoMode(false)
        print(paTitle, Loc("DEMO_OFF", "demo off."))
    elseif BuildDemoMembers() then
        SetDemoMode(true)
        print(paTitle, Loc("DEMO_ON", "demo on: four pretend party members: one normal, one dead, one offline and one on another continent. /pa demo or /reload to stop."))
    else
        print(paTitle, Loc("DEMO_NO_POSITION", "the demo needs your position, which the game doesn't share here (instance?)."))
        return false
    end
    ShowArrows()
    return true
end

-- Called by the settings page
function PartyArrow_IsArrowsVisible() return IsArrowsVisiblePreference() end
function PartyArrow_SetArrowsVisible(visible) SetArrowsVisible(visible) end
function PartyArrow_IsLocked() return arrowBoxLocked end
function PartyArrow_SetLocked(locked) SetArrowBoxLocked(locked) end
function PartyArrow_ResetPosition() ResetArrowBoxPosition() end
function PartyArrow_ToggleDemo() ToggleDemo() end
function PartyArrow_IsDemoOn() return demoMode end
function PartyArrow_GetArrowStyle() return GetArrowStyle() end
function PartyArrow_SetArrowStyle(style)
    PartyArrowDB.arrowStyle = style
    -- Reload each slot's current image from the new style's folder
    for _, frame in pairs(arrowFrames) do
        local image = frame.image
        frame.image = nil
        SetSlotTexture(frame, image)
    end
end
function PartyArrow_IsVertical() return IsVertical() end
function PartyArrow_GetSortBy() return GetSortBy() end
function PartyArrow_SetSortBy(sortBy)
    PartyArrowDB.sortBy = sortBy
    if arrowBox and arrowBox:IsShown() then
        ShowArrows()
    end
end
function PartyArrow_SetVertical(vertical)
    PartyArrowDB.vertical = vertical and true or false
    -- Re-lay out the box if it's up; otherwise it's laid out the next time it
    -- shows
    if arrowBox and arrowBox:IsShown() then
        ShowArrows()
    end
end


-- Slash commands
SlashCmdList["PARTYARROW"] = function(msg)
    -- One word, any case: "/pa Show" works like "/pa show"
    local cmd = string.lower(string.match(msg or "", "^%s*(.-)%s*$"))
    if cmd == "" then
        PartyArrow_ShowOptionsPanel()
        return
    end
    if cmd == "help" then
        print(paTitle, Loc("HELP_HEADER", "commands:"))
        print(paTitle, Loc("HELP_SHOW", "/pa show - show the arrow box"))
        print(paTitle, Loc("HELP_HIDE", "/pa hide - hide the arrow box"))
        print(paTitle, Loc("HELP_LOCK", "/pa lock - lock arrow box movement"))
        print(paTitle, Loc("HELP_UNLOCK", "/pa unlock - unlock arrow box movement"))
        print(paTitle, Loc("HELP_RESET", "/pa reset - reset arrow box position"))
        print(paTitle, Loc("HELP_DEBUG", "/pa debug - show position and party debug info"))
        print(paTitle, Loc("HELP_DEMO", "/pa demo - show four pretend party members: one normal, one dead, one offline, one on another continent (again or /reload to stop)"))
        return
    end
    if cmd == "reset" then
        ResetArrowBoxPosition()
        print(paTitle, Loc("RESET_DONE", "reset."))
        return
    end
    if cmd == "show" then
        SetArrowsVisible(true)
        print(paTitle, Loc("ARROWS_SHOWN", "arrow frame shown, when in a party."))
        return
    end
    if cmd == "demo" then
        ToggleDemo()
        return
    end
    if cmd == "hide" then
        SetArrowsVisible(false)
        print(paTitle, Loc("ARROWS_HIDDEN", "arrows hidden."))
        return
    end
    -- Works solo too, like the checkbox on the settings page; it applies next
    -- time the box shows
    if cmd == "lock" or cmd == "unlock" then
        local locked = cmd == "lock"
        SetArrowBoxLocked(locked)
        if locked then
            print(paTitle, Loc("ARROWS_LOCKED", "arrows locked."))
        else
            print(paTitle, Loc("ARROWS_UNLOCKED", "arrows unlocked."))
        end
        return
    end
    if cmd == "debug" then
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
            -- WoW Forever (interface 16xxx) returns a last name where other
            -- clients return the realm
            local interfaceVersion = select(4, GetBuildInfo()) or 0
            local nameJoin = (interfaceVersion >= 16000 and interfaceVersion < 17000) and " " or "-"
            local function addUnitDebugEntry(unit)
                local name, realm = UnitName(unit)
                if not name then return end
                if realm and realm ~= "" then
                    name = name .. nameJoin .. realm
                end
                local zoneName = GetUnitZoneName(unit) or "unknown"
                -- Distance from you, when both positions are shared
                if playerNorth and not UnitIsUnit(unit, "player") then
                    local unitNorth, unitWest, unitInstance = GetWorldPosition(unit)
                    if unitNorth and unitInstance == playerInstance then
                        local dn, dw = unitNorth - playerNorth, unitWest - playerWest
                        zoneName = zoneName .. " (" .. FormatDistance(math.sqrt(dn*dn + dw*dw)) .. ")"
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
