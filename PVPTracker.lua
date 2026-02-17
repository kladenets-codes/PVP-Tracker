--[[
    PVP Tracker Addon
    Track nearby players, detect spells, show faction and class
    Author: Klad
    Version: 1.1
]]

-- Keybinding Labels
BINDING_HEADER_PVPTRACKER = "PVP Tracker"
_G["BINDING_NAME_CLICK PVPTrackerKeybindBtn:LeftButton"] = "Scan All Players"
BINDING_NAME_PVPTRACKER_TOGGLE = "Toggle Tracker"
BINDING_NAME_PVPTRACKER_SETTINGS = "Open Settings"

-- Saved Variables (defaults)
local defaults = {
    pos = { point = "CENTER", x = 300, y = 0 },
    size = { w = 320, h = 520 },
    locked = false,
    maxRows = 15,
    expireTime = 90,  -- seconds before removing unseen players
}

-- Tracked Spells Configuration
-- Format: { id = spellId, color = {r, g, b} or "faction" or "range", skulls = number }
local TRACKED_SPELLS = {
    [1004019]  = { name = "PVP Mode 1", colorMode = "range" },        -- range based: red/orange
    [1004119]  = { name = "PVP Mode 2", colorMode = "range" },        -- range based: red/orange
    [9931032]  = { name = "PVE Mode", colorMode = "faction" },        -- faction based: green/yellow
    [9930874]  = { name = "Danger", colorMode = "range", skulls = 2 }, -- 2 skulls at end
}

-- Class Icons
local CLASS_ICONS = {
    WARRIOR     = "Interface\\Icons\\ClassIcon_Warrior",
    MAGE        = "Interface\\Icons\\ClassIcon_Mage",
    ROGUE       = "Interface\\Icons\\ClassIcon_Rogue",
    DRUID       = "Interface\\Icons\\ClassIcon_Druid",
    HUNTER      = "Interface\\Icons\\ClassIcon_Hunter",
    SHAMAN      = "Interface\\Icons\\ClassIcon_Shaman",
    PRIEST      = "Interface\\Icons\\ClassIcon_Priest",
    WARLOCK     = "Interface\\Icons\\ClassIcon_Warlock",
    PALADIN     = "Interface\\Icons\\ClassIcon_Paladin",
    DEATHKNIGHT = "Interface\\Icons\\ClassIcon_DeathKnight",
}

-- Local references
local GetTime = GetTime
local UnitName = UnitName
local UnitClass = UnitClass
local UnitLevel = UnitLevel
local UnitExists = UnitExists
local UnitIsPlayer = UnitIsPlayer
local UnitFactionGroup = UnitFactionGroup
local UnitBuff = UnitBuff
local GetSpellInfo = GetSpellInfo
local InCombatLockdown = InCombatLockdown
local format = string.format

-- Addon state
local players = {}
local blacklist = {}
local pinnedPlayers = {}  -- Right-click to pin
local spellCache = {}  -- spellId -> {name, icon}
local frame = nil
local updateTimer = 0
local UPDATE_INTERVAL = 0.1
local scanIndex = 0  -- Cycle index for Scan All
local sortedList = {}  -- Current sorted player list

-------------------------------------------------
-- Initialize spell cache
-------------------------------------------------
local function InitSpellCache()
    for spellId, data in pairs(TRACKED_SPELLS) do
        local name, _, icon = GetSpellInfo(spellId)
        if name then
            spellCache[spellId] = { name = name, icon = icon, data = data }
            spellCache[name] = { id = spellId, icon = icon, data = data }
        end
    end
end

-------------------------------------------------
-- Create Main Frame
-------------------------------------------------
local function CreateMainFrame()
    local f = CreateFrame("Frame", "PVPTrackerFrame", UIParent)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    
    -- Load saved position/size
    local db = PVPTrackerDB
    f:SetSize(db.size.w, db.size.h)
    f:SetPoint(db.pos.point, UIParent, db.pos.point, db.pos.x, db.pos.y)
    
    -- Make movable
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not PVPTrackerDB.locked then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint()
        PVPTrackerDB.pos = { point = point, x = x, y = y }
    end)
    
    -- Make resizable
    f:SetResizable(true)
    f:SetMinResize(200, 200)
    f:SetMaxResize(600, 800)
    
    -- Background
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.85)
    f.bg = bg
    
    -- Border
    local border = CreateFrame("Frame", nil, f, "BackdropTemplate")
    border:SetAllPoints()
    border:SetBackdrop({edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14})
    border:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    f.border = border
    
    -- Title
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -10)
    title:SetText("|cff00ffffPVP Tracker|r")
    f.title = title
    
    -- Counter
    local counter = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    counter:SetPoint("TOP", title, "BOTTOM", 0, -2)
    counter:SetText("Total: 0 | Detected: 0")
    f.counter = counter
    
    -- Resize handle
    local resizeBtn = CreateFrame("Button", nil, f)
    resizeBtn:SetSize(16, 16)
    resizeBtn:SetPoint("BOTTOMRIGHT", -2, 2)
    resizeBtn:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    resizeBtn:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    resizeBtn:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    resizeBtn:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    resizeBtn:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        PVPTrackerDB.size = { w = f:GetWidth(), h = f:GetHeight() }
    end)
    f.resizeBtn = resizeBtn
    
    -- Scan All button (cycles through all players)
    local scanBtn = CreateFrame("Button", "PVPTrackerScanBtn", f, "SecureActionButtonTemplate")
    scanBtn:SetHeight(28)
    scanBtn:SetPoint("BOTTOMLEFT", 10, 10)
    scanBtn:SetPoint("BOTTOMRIGHT", -10, 10)
    scanBtn:SetAttribute("type", "macro")
    scanBtn:SetAttribute("macrotext", "/say No players")
    
    local scanBg = scanBtn:CreateTexture(nil, "BACKGROUND")
    scanBg:SetAllPoints()
    scanBg:SetColorTexture(0.2, 0.5, 0.2, 0.8)
    
    local scanText = scanBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    scanText:SetPoint("CENTER", 0, 0)
    scanText:SetText("|cffffffffScan All|r")
    scanBtn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    
    -- PreClick: Cycle to next player before secure action
    scanBtn:SetScript("PreClick", function()
        if #sortedList > 0 then
            scanIndex = scanIndex + 1
            if scanIndex > #sortedList then
                scanIndex = 1
            end
            local targetName = sortedList[scanIndex] and sortedList[scanIndex].name
            if targetName and not InCombatLockdown() then
                scanBtn:SetAttribute("macrotext", "/targetexact " .. targetName)
            end
        end
    end)
    
    f.scanBtn = scanBtn
    
    -- Scroll Frame for player list
    local scrollFrame = CreateFrame("ScrollFrame", "PVPTrackerScrollFrame", f, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", 10, -52)
    scrollFrame:SetPoint("BOTTOMRIGHT", -30, 45)
    f.scrollFrame = scrollFrame
    
    -- Content frame inside scroll
    local content = CreateFrame("Frame", "PVPTrackerContent", scrollFrame)
    content:SetSize(scrollFrame:GetWidth(), 1)  -- Height will be set dynamically
    scrollFrame:SetScrollChild(content)
    f.content = content
    
    -- Mouse wheel scrolling
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(self, delta)
        local current = scrollFrame:GetVerticalScroll()
        local maxScroll = content:GetHeight() - scrollFrame:GetHeight()
        if maxScroll < 0 then maxScroll = 0 end
        local newScroll = current - (delta * 30)  -- 30 pixels per scroll
        if newScroll < 0 then newScroll = 0 end
        if newScroll > maxScroll then newScroll = maxScroll end
        scrollFrame:SetVerticalScroll(newScroll)
    end)
    
    -- Player buttons (increased to 50 for scrolling)
    local MAX_BUTTONS = 50
    local BUTTON_HEIGHT = 26
    f.buttons = {}
    for i = 1, MAX_BUTTONS do
        local btn = CreateFrame("Button", "PVPTrackerBtn"..i, content, "SecureActionButtonTemplate")
        btn:SetHeight(BUTTON_HEIGHT)
        btn:SetPoint("TOPLEFT", 0, -(i-1)*BUTTON_HEIGHT)
        btn:SetPoint("RIGHT", 0, 0)
        btn:SetAttribute("type", "macro")
        btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        
        btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        btn.text:SetPoint("LEFT", 3, 0)
        btn.text:SetPoint("RIGHT", -3, 0)
        btn.text:SetJustifyH("LEFT")
        
        btn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        
        -- Right-click to pin/unpin
        btn:SetScript("PostClick", function(self, button)
            if button == "RightButton" and self.playerName then
                if pinnedPlayers[self.playerName] then
                    pinnedPlayers[self.playerName] = nil
                    print("|cff00ffff[PVP Tracker]|r Unpinned: " .. self.playerName)
                else
                    pinnedPlayers[self.playerName] = true
                    print("|cff00ffff[PVP Tracker]|r Pinned: " .. self.playerName)
                end
            end
        end)
        
        btn:Hide()
        
        f.buttons[i] = btn
    end
    
    -- Update content height when showing buttons
    f.UpdateContentHeight = function(self, visibleCount)
        local height = visibleCount * BUTTON_HEIGHT
        content:SetHeight(math.max(height, 1))
    end
    
    return f
end

-------------------------------------------------
-- Scan Units for Player Info
-------------------------------------------------
local function ScanUnits()
    local now = GetTime()
    
    -- Units to scan
    local units = {"target", "focus", "mouseover", "targettarget", "focustarget"}
    for i = 1, 40 do
        units[#units + 1] = "nameplate" .. i
    end
    
    for _, unit in ipairs(units) do
        if UnitExists(unit) then
            local name = UnitName(unit)
            if name and name ~= UnitName("player") and not blacklist[name] then
                local isPlayer = UnitIsPlayer(unit)
                local hasSpace = name:find(" ")
                
                if isPlayer and not hasSpace then
                    local _, class = UnitClass(unit)
                    local level = UnitLevel(unit)
                    local faction = UnitFactionGroup(unit)
                    
                    -- Buff scan for tracked spells
                    local detectedId, detectedIcon = nil, nil
                    for j = 1, 40 do
                        local buff = UnitBuff(unit, j)
                        if not buff then break end
                        if spellCache[buff] then
                            detectedId = spellCache[buff].id
                            detectedIcon = spellCache[buff].icon
                            break
                        end
                    end
                    
                    players[name] = players[name] or {}
                    players[name].class = class
                    players[name].level = level
                    players[name].faction = faction
                    players[name].seen = now
                    if detectedId then
                        players[name].spellId = detectedId
                        players[name].spellIcon = detectedIcon
                    end
                    
                elseif not isPlayer and players[name] then
                    -- NPC with player name - blacklist
                    blacklist[name] = true
                    players[name] = nil
                end
            end
        end
    end
end

-------------------------------------------------
-- Get Name Color based on spell and conditions
-------------------------------------------------
local function GetNameColor(data, myLevel)
    local lvl = data.level or 0
    local inRange = (lvl > 0 and math.abs(lvl - myLevel) <= 5)
    
    if data.spellId and spellCache[data.spellId] then
        local spellData = spellCache[data.spellId].data
        
        if spellData.colorMode == "faction" then
            -- PVE Mode: Horde=green, Alliance=yellow
            if data.faction == "Horde" then
                return "00ff00"
            elseif data.faction == "Alliance" then
                return "ffff00"
            else
                return "00ff00"
            end
        elseif spellData.colorMode == "range" then
            -- Range based: in range=red, out=orange
            if inRange then
                return "ff3333"
            else
                return "ff9900"
            end
        end
    end
    
    -- Default: class color
    local c = RAID_CLASS_COLORS[data.class]
    if c then
        return format("%02x%02x%02x", c.r*255, c.g*255, c.b*255)
    end
    return "aaaaaa"
end

-------------------------------------------------
-- Update Display
-------------------------------------------------
local function UpdateDisplay()
    if not frame then return end
    
    local now = GetTime()
    local myLevel = UnitLevel("player")
    local expireTime = PVPTrackerDB.expireTime
    
    -- Build sorted list (global for scan cycling)
    sortedList = {}
    local sorted = sortedList
    for name, data in pairs(players) do
        if not blacklist[name] and not name:find(" ") then
            local isPinned = pinnedPlayers[name]
            -- Keep pinned players even if expired
            if isPinned or (now - (data.seen or 0) < expireTime) then
                sorted[#sorted + 1] = {
                    name = name,
                    class = data.class or "UNKNOWN",
                    level = data.level or 0,
                    faction = data.faction,
                    spellId = data.spellId,
                    spellIcon = data.spellIcon,
                    seen = data.seen or now,
                    pinned = isPinned
                }
            else
                players[name] = nil
            end
        end
    end
    
    -- Also add pinned players that may have been cleared
    for name in pairs(pinnedPlayers) do
        if not players[name] and not blacklist[name] then
            sorted[#sorted + 1] = {
                name = name,
                class = "UNKNOWN",
                level = 0,
                faction = nil,
                spellId = nil,
                spellIcon = nil,
                seen = 0,
                pinned = true
            }
        end
    end
    
    -- Sort: pinned > color priority > time (recent on top)
    -- Priority: Kırmızı > Turuncu > Yeşil (PVE) > Gri (spell yok)
    local function getPlayerPriority(p, myLvl)
        local id = p.spellId
        
        -- Tehlikeli spell'ler (1004019, 1004119, 9930874)
        if id == 1004019 or id == 1004119 or id == 9930874 then
            local lvl = p.level or 0
            local inRange = (lvl > 0 and math.abs(lvl - myLvl) <= 5)
            if inRange then
                return 10  -- 🔴 Kırmızı = EN ÜSTTE
            else
                return 20  -- 🟠 Turuncu
            end
        end
        
        -- PVE Mode (9931032) = yeşiller
        if id == 9931032 then
            return 50  -- 🟢 Yeşil
        end
        
        -- Spell yok (gri) = EN ALTTA
        return 100  -- ⚪ Gri = EN ALTTA
    end
    
    table.sort(sorted, function(a, b)
        -- 1. Pinned always first
        if a.pinned and not b.pinned then return true end
        if b.pinned and not a.pinned then return false end
        
        -- 2. Priority karşılaştır
        local aPrio = getPlayerPriority(a, myLevel)
        local bPrio = getPlayerPriority(b, myLevel)
        
        if aPrio ~= bPrio then
            return aPrio < bPrio  -- Düşük sayı = üstte
        end
        
        -- 3. Aynı priority: yeni görülen üstte (büyük seen = yakın zamanda)
        local aTime = a.seen or 0
        local bTime = b.seen or 0
        return aTime > bTime
    end)
    
    -- Update counter
    local spellCount = 0
    for _, p in ipairs(sorted) do
        if p.spellId then spellCount = spellCount + 1 end
    end
    frame.counter:SetText("Total: " .. #sorted .. " | Detected: " .. spellCount)
    
    -- Update buttons (only out of combat)
    if not InCombatLockdown() then
        for i, btn in ipairs(frame.buttons) do
            local p = sorted[i]
            if p then
                -- Faction tag
                local factionTag = "|cff888888[?]|r "
                if p.faction == "Horde" then
                    factionTag = "|cffff3333[H]|r "
                elseif p.faction == "Alliance" then
                    factionTag = "|cffffcc00[A]|r "
                end
                
                -- Spell icon
                local spellIcon = ""
                if p.spellIcon then
                    spellIcon = "|T" .. p.spellIcon .. ":22:22:0:0|t "
                end
                
                -- Name color
                local nameHex = GetNameColor(p, myLevel)
                
                -- Level
                local lvl = p.level or 0
                local inRange = (lvl > 0 and math.abs(lvl - myLevel) <= 5)
                local lvlColor = inRange and "ff3333" or "ffffff"
                local lvlText = lvl > 0 and (" |cff" .. lvlColor .. "[" .. lvl .. "]|r") or " |cff888888[?]|r"
                
                -- Time ago
                local ago = math.floor(now - (p.seen or now))
                local agoText = ago > 0 and " |cff666666" .. ago .. "s|r" or ""
                
                -- Skulls
                local skullSuffix = ""
                if p.spellId and spellCache[p.spellId] then
                    local skulls = spellCache[p.spellId].data.skulls
                    if skulls and skulls > 0 then
                        for s = 1, skulls do
                            skullSuffix = skullSuffix .. " |TInterface\\TargetingFrame\\UI-RaidTargetingIcon_8:20|t"
                        end
                    end
                end
                
                -- Class icon
                local classIcon = ""
                if p.class and CLASS_ICONS[p.class] then
                    classIcon = " |T" .. CLASS_ICONS[p.class] .. ":22:22:0:0|t"
                end
                
                -- Pin indicator
                local pinIcon = p.pinned and "|TInterface\\BUTTONS\\UI-CheckBox-Check:18|t" or ""
                
                -- Set text
                btn.text:SetText(pinIcon .. factionTag .. spellIcon .. "|cff" .. nameHex .. p.name .. "|r" .. lvlText .. agoText .. skullSuffix .. classIcon)
                btn:SetAttribute("macrotext", "/targetexact " .. p.name)
                btn.playerName = p.name  -- Store for right-click
                btn:Show()
            else
                btn:Hide()
            end
        end
        
        -- Update scroll content height
        frame:UpdateContentHeight(#sorted)
        
        -- Update Scan All button text with count
        if #sorted > 0 then
            local idx = scanIndex > 0 and scanIndex or 1
            if idx > #sorted then idx = 1 end
            frame.scanBtn:SetAttribute("macrotext", "/targetexact " .. sorted[idx].name)
        else
            scanIndex = 0
            frame.scanBtn:SetAttribute("macrotext", "/script print('No players tracked')")
        end
    end
end

-------------------------------------------------
-- Combat Log Handler
-------------------------------------------------
local function OnCombatLogEvent(...)
    local timestamp, subevent, sourceGUID, sourceName, sourceFlags, destGUID, destName, destFlags, spellId, spellName = ...
    
    local now = GetTime()
    
    -- Source player check
    if sourceName and sourceName ~= UnitName("player") then
        if not sourceName:find(" ") and not blacklist[sourceName] then
            players[sourceName] = players[sourceName] or {}
            players[sourceName].seen = now
            
            -- Spell check
            if subevent == "SPELL_CAST_SUCCESS" or subevent == "SPELL_AURA_APPLIED" or subevent == "SPELL_DAMAGE" then
                if spellCache[spellId] then
                    players[sourceName].spellId = spellId
                    players[sourceName].spellIcon = spellCache[spellId].icon
                elseif spellName and spellCache[spellName] then
                    players[sourceName].spellId = spellCache[spellName].id
                    players[sourceName].spellIcon = spellCache[spellName].icon
                end
            end
        end
    end
    
    -- Dest player check
    if destName and destName ~= UnitName("player") and destName ~= sourceName then
        if not destName:find(" ") and not blacklist[destName] then
            players[destName] = players[destName] or {}
            players[destName].seen = now
        end
    end
end

-------------------------------------------------
-- OnUpdate Handler
-------------------------------------------------
local function OnUpdate(self, elapsed)
    updateTimer = updateTimer + elapsed
    if updateTimer >= UPDATE_INTERVAL then
        updateTimer = 0
        ScanUnits()
        UpdateDisplay()
    end
end

-------------------------------------------------
-- Settings Panel
-------------------------------------------------
local settingsFrame = nil

local function CreateCheckbox(parent, label, x, y, dbKey)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", x, y)
    cb.text = cb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    cb.text:SetPoint("LEFT", cb, "RIGHT", 5, 0)
    cb.text:SetText(label)
    cb:SetChecked(PVPTrackerDB[dbKey])
    cb:SetScript("OnClick", function(self)
        PVPTrackerDB[dbKey] = self:GetChecked()
    end)
    return cb
end

local function CreateSlider(parent, label, x, y, min, max, step, dbKey)
    local slider = CreateFrame("Slider", nil, parent, "OptionsSliderTemplate")
    slider:SetPoint("TOPLEFT", x, y)
    slider:SetWidth(200)
    slider:SetMinMaxValues(min, max)
    slider:SetValueStep(step)
    slider:SetValue(PVPTrackerDB[dbKey] or min)
    
    slider.Text = slider:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    slider.Text:SetPoint("BOTTOM", slider, "TOP", 0, 5)
    slider.Text:SetText(label .. ": " .. (PVPTrackerDB[dbKey] or min))
    
    slider.Low:SetText(min)
    slider.High:SetText(max)
    
    slider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value)
        PVPTrackerDB[dbKey] = value
        self.Text:SetText(label .. ": " .. value)
    end)
    return slider
end

local function CreateSettingsFrame()
    if settingsFrame then
        settingsFrame:Show()
        return
    end
    
    local f = CreateFrame("Frame", "PVPTrackerSettings", UIParent, "BackdropTemplate")
    f:SetSize(400, 450)
    f:SetPoint("CENTER")
    f:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 8, right = 8, top = 8, bottom = 8 }
    })
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetFrameStrata("DIALOG")
    
    -- Title
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -15)
    title:SetText("|cff00ffffPVP Tracker Settings|r")
    
    -- Close button
    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", -5, -5)
    
    -- General Settings Header
    local header1 = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    header1:SetPoint("TOPLEFT", 20, -50)
    header1:SetText("|cffffcc00General|r")
    
    -- Checkboxes
    CreateCheckbox(f, "Lock Frame Position", 20, -75, "locked")
    
    -- Sliders
    CreateSlider(f, "Expire Time (sec)", 20, -130, 30, 300, 10, "expireTime")
    CreateSlider(f, "Max Rows", 20, -190, 5, 25, 1, "maxRows")
    
    -- Tracked Spells Header
    local header2 = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    header2:SetPoint("TOPLEFT", 20, -240)
    header2:SetText("|cffffcc00Tracked Spells|r")
    
    -- Spell List
    local spellList = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    spellList:SetPoint("TOPLEFT", 20, -265)
    spellList:SetJustifyH("LEFT")
    spellList:SetWidth(360)
    
    local spellText = ""
    for id, data in pairs(TRACKED_SPELLS) do
        local name = GetSpellInfo(id) or "Unknown"
        local mode = data.colorMode or "default"
        local skulls = data.skulls and (" +" .. data.skulls .. " skulls") or ""
        spellText = spellText .. "|cffffffff" .. id .. "|r - " .. name .. " |cff888888(" .. mode .. skulls .. ")|r\n"
    end
    spellList:SetText(spellText)
    
    -- Buttons
    local resetBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    resetBtn:SetSize(120, 25)
    resetBtn:SetPoint("BOTTOMLEFT", 20, 20)
    resetBtn:SetText("Reset Position")
    resetBtn:SetScript("OnClick", function()
        PVPTrackerDB.pos = defaults.pos
        PVPTrackerDB.size = defaults.size
        if frame then
            frame:ClearAllPoints()
            frame:SetPoint(defaults.pos.point, UIParent, defaults.pos.point, defaults.pos.x, defaults.pos.y)
            frame:SetSize(defaults.size.w, defaults.size.h)
        end
        print("|cff00ffff[PVP Tracker]|r Position reset")
    end)
    
    local clearBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    clearBtn:SetSize(120, 25)
    clearBtn:SetPoint("BOTTOM", 0, 20)
    clearBtn:SetText("Clear Players")
    clearBtn:SetScript("OnClick", function()
        players = {}
        pinnedPlayers = {}
        sortedList = {}
        scanIndex = 0
        print("|cff00ffff[PVP Tracker]|r Player list and pins cleared")
    end)
    
    local toggleBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    toggleBtn:SetSize(120, 25)
    toggleBtn:SetPoint("BOTTOMRIGHT", -20, 20)
    toggleBtn:SetText("Toggle Tracker")
    toggleBtn:SetScript("OnClick", function()
        if frame then
            if frame:IsShown() then frame:Hide() else frame:Show() end
        end
    end)
    
    -- Instructions
    local instr = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    instr:SetPoint("BOTTOM", 0, 55)
    instr:SetText("|cff888888Edit PVPTracker.lua to add/remove tracked spells|r")
    
    settingsFrame = f
end

-------------------------------------------------
-- Slash Commands
-------------------------------------------------
local function SlashHandler(msg)
    local cmd = msg:lower():trim()
    
    if cmd == "lock" then
        PVPTrackerDB.locked = true
        print("|cff00ffff[PVP Tracker]|r Frame locked")
    elseif cmd == "unlock" then
        PVPTrackerDB.locked = false
        print("|cff00ffff[PVP Tracker]|r Frame unlocked - drag to move")
    elseif cmd == "reset" then
        PVPTrackerDB.pos = defaults.pos
        PVPTrackerDB.size = defaults.size
        if frame then
            frame:ClearAllPoints()
            frame:SetPoint(defaults.pos.point, UIParent, defaults.pos.point, defaults.pos.x, defaults.pos.y)
            frame:SetSize(defaults.size.w, defaults.size.h)
        end
        print("|cff00ffff[PVP Tracker]|r Position reset")
    elseif cmd == "clear" then
        players = {}
        pinnedPlayers = {}
        sortedList = {}
        scanIndex = 0
        print("|cff00ffff[PVP Tracker]|r Player list and pins cleared")
    elseif cmd == "show" then
        if frame then frame:Show() end
    elseif cmd == "hide" then
        if frame then frame:Hide() end
    elseif cmd == "toggle" then
        if frame then
            if frame:IsShown() then frame:Hide() else frame:Show() end
        end
    else
        -- No argument = open settings
        CreateSettingsFrame()
    end
end

SLASH_PVPTRACKER1 = "/pvptracker"
SLASH_PVPTRACKER2 = "/pvpt"
SlashCmdList["PVPTRACKER"] = SlashHandler

-------------------------------------------------
-- Global Functions for Keybindings
-------------------------------------------------
-- Keybind için ayrı secure button (taint olmaz)
local keybindBtn = CreateFrame("Button", "PVPTrackerKeybindBtn", UIParent, "SecureActionButtonTemplate")
keybindBtn:SetAttribute("type", "macro")
keybindBtn:SetAttribute("macrotext", "/say No target")
keybindBtn:RegisterForClicks("AnyUp")
keybindBtn:Hide()

-- PreClick ile macro'yu güncelle (secure context'te çalışır)
keybindBtn:SetScript("PreClick", function(self)
    if #sortedList > 0 and not InCombatLockdown() then
        scanIndex = scanIndex + 1
        if scanIndex > #sortedList then
            scanIndex = 1
        end
        local targetName = sortedList[scanIndex] and sortedList[scanIndex].name
        if targetName then
            self:SetAttribute("macrotext", "/targetexact " .. targetName)
        end
    end
end)

function PVPTracker_ScanAll()
    -- Bu fonksiyon artık sadece bilgi amaçlı
    -- Keybind direkt secure butona bağlı
    if #sortedList > 0 then
        print("|cff00ffff[PVP Tracker]|r Use keybind for Scan All (secure targeting)")
    else
        print("|cff00ffff[PVP Tracker]|r No players tracked")
    end
end

function PVPTracker_Toggle()
    if frame then
        if frame:IsShown() then 
            frame:Hide() 
        else 
            frame:Show() 
        end
    end
end

function PVPTracker_Settings()
    CreateSettingsFrame()
end

-------------------------------------------------
-- Initialization
-------------------------------------------------
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        -- Initialize SavedVariables
        PVPTrackerDB = PVPTrackerDB or {}
        for k, v in pairs(defaults) do
            if PVPTrackerDB[k] == nil then
                PVPTrackerDB[k] = v
            end
        end
        
        -- Initialize spell cache
        InitSpellCache()
        
        -- Create UI
        frame = CreateMainFrame()
        frame:SetScript("OnUpdate", OnUpdate)
        
        print("|cff00ffff[PVP Tracker]|r Loaded. Type /pvpt for commands.")
        
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        OnCombatLogEvent(...)
    end
end)
