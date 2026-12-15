-------------------------------------------------------------------------------
--  EllesmereUI Druid Mana Bar
--
--  A thin mana bar for druids while shapeshifted into a form that runs on
--  another power (Cat = Energy, Bear = Rage), so the mana pool stays in view.
--  Mirrors the look of the EllesmereUI resource bars' mana strip: EUI mana
--  blue fill, dark background, 1px black border.
--
--  Non-combat companion for the EUI "Mana Bar while Shapeshifted" option:
--  that one lives on the Power Bar, which is set to show only in combat.
--  This bar shows while shapeshifted OUT of combat, matching that look, and
--  stays out of the way while EUI's own strip is up.
--
--  Move and resize it in EllesmereUI's Unlock Mode, exactly like the other
--  EllesmereUI elements. Without EllesmereUI, hold Shift and drag it.
--
--  Options (Game Menu > Options > AddOns > EllesmereUI Druid Mana Bar):
--      Five second rule spark, Show in combat, Width, Height.
--  Commands:
--      /edmb          open the options page
--      /edmb reset    put it back at the default position
--      /edmb always   also show it in combat (stop using EUI's strip)
--      /edmb auto     back to out-of-combat only (default)
--      /edmb fsr      toggle the five second rule spark
--      /edmb options  open the options page
--
--  Position and size are saved account-wide in EllesmereDruidManaBarDB.
-------------------------------------------------------------------------------

local addonName, ns = ...
-- Unlock Mode key: fixed, so a position saved before the folder rename still applies.
local UNLOCK_KEY = "EllesmereUIDruidManaBar"

-- EllesmereUI's Unlock Mode is the placement UI when it is installed; the
-- standalone path keeps Shift-drag. Same arrangement as EllesmereUI Poisons.
local EUI = _G.EllesmereUI
local HAS_UNLOCK = (EUI and EUI.RegisterUnlockElements and EUI.MakeUnlockElement
    and EUI.IsUnlockModeActive and EUI.RegisterUnlockModeListener) and true or false

local MANA       = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
local MANA_R, MANA_G, MANA_B = 0, 0.55, 1          -- EllesmereUI mana color
local BG_R, BG_G, BG_B, BG_A = 0x11/255, 0x11/255, 0x11/255, 0.75
local DEFAULT_WIDTH, DEFAULT_HEIGHT = 214, 6

local FONT_PATH = "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
local FALLBACK_FONT = "Fonts\\FRIZQT__.TTF"
local WHITE = "Interface\\Buttons\\WHITE8x8"

local format = string.format
local floor  = math.floor

-- Secret values throw on comparison / truth tests on newer clients.
local function Plain(v)
    return not (_G.issecretvalue and _G.issecretvalue(v))
end

-- Only druids get this addon.
do
    local _, class = UnitClass("player")
    if class ~= "DRUID" then return end
end

-------------------------------------------------------------------------------
--  Saved position
-------------------------------------------------------------------------------

EllesmereDruidManaBarDB = EllesmereDruidManaBarDB or {}
local db = EllesmereDruidManaBarDB

local function InitDB()
    if type(db.point) ~= "string" then db.point = "BOTTOM" end
    if type(db.relPoint) ~= "string" then db.relPoint = db.point end
    if type(db.x) ~= "number" then db.x = 0 end
    if type(db.y) ~= "number" then db.y = 180 end
    if type(db.showInCombat) ~= "boolean" then db.showInCombat = false end
    if type(db.width) ~= "number" then db.width = DEFAULT_WIDTH end
    if type(db.height) ~= "number" then db.height = DEFAULT_HEIGHT end
    if type(db.showFSR) ~= "boolean" then db.showFSR = true end
    if type(db.matchPlayerFrame) ~= "boolean" then db.matchPlayerFrame = false end
end
InitDB()

-------------------------------------------------------------------------------
--  Frames
-------------------------------------------------------------------------------

-- Outer frame: border + fill + text.
local host = CreateFrame("Frame", nil, UIParent)
host:SetSize(db.width, db.height)
host:SetFrameStrata("MEDIUM")
host:SetMovable(true)
host:SetClampedToScreen(true)
host:EnableMouse(false)
host:Hide()

-- 1px black border, drawn just outside the bar.
local border = host:CreateTexture(nil, "BACKGROUND", nil, -8)
border:SetPoint("TOPLEFT", host, "TOPLEFT", -1, 1)
border:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 1, -1)
border:SetColorTexture(0, 0, 0, 1)

-- Mana fill. Built like EUI's own strip: dark background texture inside the
-- StatusBar, then the fill on top of it.
local bar = CreateFrame("StatusBar", nil, host)
-- Quarter-pixel inset so the fill never bleeds past the border (as EUI does).
bar:SetPoint("TOPLEFT", host, "TOPLEFT", 0.25, -0.25)
bar:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -0.25, 0.25)
bar:SetStatusBarTexture(WHITE)
bar:SetMinMaxValues(0, 1)
bar:SetValue(0)
bar:SetStatusBarColor(MANA_R, MANA_G, MANA_B, 1)
bar:SetFrameLevel(host:GetFrameLevel() + 1)
bar:SetAlpha(1)
-- Older clients need the vertex color stamped on the texture itself.
local fill = bar:GetStatusBarTexture()
if fill then fill:SetVertexColor(MANA_R, MANA_G, MANA_B, 1) end

-- Dark backing behind the fill, inside the StatusBar so it never covers it.
local bg = bar:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(bar)
bg:SetColorTexture(BG_R, BG_G, BG_B, BG_A)

-- Percentage text, styled like the EUI resource bar text. Parented to the
-- StatusBar so it draws above the fill (host regions would sit under it).
local text = bar:CreateFontString(nil, "OVERLAY")
text:SetFont(FONT_PATH, 8, "")
if not text:GetFont() then text:SetFont(FALLBACK_FONT, 8, "") end
text:SetPoint("CENTER", bar, "CENTER", 0, 0)
text:SetJustifyH("CENTER")
text:SetTextColor(1, 1, 1, 1)
text:SetText("")

-- Five second rule spark: sweeps the bar during the 5 seconds after a spell
-- that costs mana completes, until Spirit regen resumes. Same spark texture
-- as EUI's own mana regen spark.
local spark = bar:CreateTexture(nil, "OVERLAY", nil, 2)
spark:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\cast_spark.tga")
spark:SetBlendMode("ADD")
spark:SetSize(8, db.height + 2)
spark:SetPoint("LEFT", bar, "LEFT", 0, 0)
spark:Hide()

-- Grab area around the thin bar: shown while unlocked, or while Shift is held
-- so the bar can always be dragged without a slash command.
local mover = CreateFrame("Frame", nil, UIParent)
mover:SetFrameStrata("TOOLTIP")
mover:SetPoint("TOPLEFT", host, "TOPLEFT", -6, 12)
mover:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 6, -16)
mover:SetMovable(true)
mover:EnableMouse(false)
mover:RegisterForDrag("LeftButton")
mover:Hide()

local moverBg = mover:CreateTexture(nil, "BACKGROUND")
moverBg:SetAllPoints(mover)
moverBg:SetColorTexture(0, 0, 0, 0.25)

local moverEdge = mover:CreateTexture(nil, "BACKGROUND", nil, 1)
moverEdge:SetPoint("TOPLEFT", mover, "TOPLEFT", 0, 0)
moverEdge:SetPoint("TOPRIGHT", mover, "TOPRIGHT", 0, 0)
moverEdge:SetHeight(1)
moverEdge:SetColorTexture(1, 0.82, 0.25, 1)

local moverEdge2 = mover:CreateTexture(nil, "BACKGROUND", nil, 1)
moverEdge2:SetPoint("BOTTOMLEFT", mover, "BOTTOMLEFT", 0, 0)
moverEdge2:SetPoint("BOTTOMRIGHT", mover, "BOTTOMRIGHT", 0, 0)
moverEdge2:SetHeight(1)
moverEdge2:SetColorTexture(1, 0.82, 0.25, 1)

local moverText = mover:CreateFontString(nil, "OVERLAY")
moverText:SetFont(FONT_PATH, 10, "")
if not moverText:GetFont() then moverText:SetFont(FALLBACK_FONT, 10, "") end
moverText:SetPoint("BOTTOM", mover, "BOTTOM", 0, 2)
moverText:SetTextColor(1, 0.82, 0.25, 1)
moverText:SetText("Drag to move  |  /edmb to lock")

-------------------------------------------------------------------------------
--  Position
-------------------------------------------------------------------------------

local function ApplyPosition()
    host:ClearAllPoints()
    host:SetPoint(db.point or "BOTTOM", UIParent, db.relPoint or db.point or "BOTTOM", db.x or 0, db.y or 0)
end

local function SavePosition()
    local hx, hy = host:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if not (hx and hy and ux and uy) then return end
    local scale = host:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if scale == 0 then return end
    db.point = "CENTER"
    db.relPoint = "CENTER"
    db.x = (hx - ux) / scale
    db.y = (hy - uy) / scale
    ApplyPosition()
end

ApplyPosition()

-------------------------------------------------------------------------------
--  Paint
-------------------------------------------------------------------------------

local lastCur, lastMax, lastText

local function PercentText(cur, mx)
    if _G.UnitPowerPercent then
        local p = UnitPowerPercent("player", MANA, true,
            _G.CurveConstants and _G.CurveConstants.ScaleTo100)
        if Plain(p) and type(p) == "number" then
            return format("%d%%", floor(p + 0.5))
        end
    end
    if mx > 0 then
        return format("%d%%", floor((cur / mx) * 100 + 0.5))
    end
    return ""
end

local function Paint(force)
    local cur = UnitPower("player", MANA)
    local mx  = UnitPowerMax("player", MANA)
    local curPlain, mxPlain = Plain(cur), Plain(mx)

    -- Secret values cannot be compared or formatted, but the client still
    -- accepts them on a StatusBar. Mirror EUI: paint them, skip the text.
    if not curPlain or not mxPlain then
        bar:SetMinMaxValues(0, mx)
        bar:SetValue(cur)
        lastCur, lastMax = nil, nil
        if lastText ~= "" then lastText = ""; text:SetText("") end
        return
    end
    if type(cur) ~= "number" or type(mx) ~= "number" then return end
    if mx <= 0 then mx = 1 end
    if cur < 0 then cur = 0 end
    if cur > mx then cur = mx end
    if not force and cur == lastCur and mx == lastMax then return end
    lastCur, lastMax = cur, mx
    bar:SetMinMaxValues(0, mx)
    bar:SetValue(cur)
    local s = PercentText(cur, mx)
    if s ~= lastText then
        lastText = s
        text:SetText(s)
    end
end

-------------------------------------------------------------------------------
--  Visibility
-------------------------------------------------------------------------------

local shown = false
local live = false
local unlocked = false   -- standalone: /edmb toggles the grab area on

-- Standalone only: Shift-drag grab area. With EllesmereUI installed the bar
-- has no handle of its own; EllesmereUI's Unlock Mode moves it.
local function UpdateMover()
    if HAS_UNLOCK then
        mover:Hide()
        mover:EnableMouse(false)
        return
    end
    local shiftHeld = (IsShiftKeyDown and IsShiftKeyDown()) and true or false
    local active = (shiftHeld or unlocked) and shown
    mover:SetShown(active)
    mover:EnableMouse(active)
    moverBg:SetShown(active)
    moverText:SetShown(active)
    moverEdge:SetShown(active)
    moverEdge2:SetShown(active)
    moverText:SetText(unlocked and "Drag to move  |  /edmb to lock" or "Shift-drag to move")
end

local function SetUnlocked(on)
    unlocked = on and true or false
    UpdateMover()
end

-- The current form runs on a power other than mana (Cat / Bear). Moonkin,
-- Tree, Travel and caster form all run on mana, so the bar stays hidden.
local function FormWantsBar()
    local form = GetShapeshiftForm and GetShapeshiftForm() or 0
    if type(form) ~= "number" or form <= 0 then return false end
    local ptype, token = UnitPowerType("player")
    -- Prefer the numeric power type: the token may be a restricted value on
    -- newer clients. Energy (Cat) and Rage (Bear) both differ from mana.
    if Plain(ptype) and type(ptype) == "number" then
        return ptype ~= MANA
    end
    if Plain(token) and type(token) == "string" then
        return token ~= "MANA"
    end
    return shown
end

-- Visible only when EUI's own strip is not: out of combat, unless the user
-- asked for this bar to cover combat too. Unlock Mode always shows it.
-- EllesmereUI's player unit frame, when it is the one in use. Shown means it is
-- visible; alpha is EllesmereUI's own fade, which hides it without hiding the frame.
local function PlayerFrameVisible()
    local pf = _G.EllesmereUIUnitFrames_Player
    if not pf then return true end
    -- EllesmereUI fades the frame through its visibility wrapper, not the frame itself.
    local wrap = pf._visWrap or pf
    return pf:IsShown() and (wrap:GetAlpha() or 1) > 0.05
end

local function ShouldShow()
    if HAS_UNLOCK and EUI:IsUnlockModeActive() then return true end
    if not FormWantsBar() then return false end
    if db.matchPlayerFrame then return PlayerFrameVisible() end
    if db.showInCombat then return true end
    return not InCombatLockdown()
end

local evf = CreateFrame("Frame")

------------------------------------------------------------------------------
--  Five second rule
------------------------------------------------------------------------------

local FSR_WINDOW = 5
local fsrEnd = nil
local fsrCheck
local widthSlider, heightSlider
local syncingSize = false

-- True when the spell's cost includes mana. A secret amount counts as a cost;
-- only a plain 0 is free. Mirrors EUI's own regen spark.
local function CostsMana(spellID)
    if not spellID or not Plain(spellID) then return false end
    local getCost = _G.C_Spell and _G.C_Spell.GetSpellPowerCost
    if not getCost then return false end
    local costs = getCost(spellID)
    if not costs then return false end
    for i = 1, #costs do
        local c = costs[i]
        local t = c.type or c.powerType
        if Plain(t) and t == MANA then
            local amt = c.cost or c.amount
            return not Plain(amt) or (type(amt) == "number" and amt > 0)
        end
    end
    return false
end

local function StopFSR()
    fsrEnd = nil
    spark:Hide()
    if evf then evf:SetScript("OnUpdate", nil) end
end

local function FSRUpdate()
    if not fsrEnd then return end
    local remain = fsrEnd - GetTime()
    if remain <= 0 then
        StopFSR()
        return
    end
    local p = 1 - remain / FSR_WINDOW
    if p < 0 then p = 0 elseif p > 1 then p = 1 end
    local w = bar:GetWidth() or db.width
    spark:ClearAllPoints()
    spark:SetPoint("LEFT", bar, "LEFT", p * math.max(0, w - 8), 0)
    spark:SetHeight(math.max(2, (bar:GetHeight() or db.height) + 2))
end

local function StartFSR()
    if not db.showFSR then return end
    fsrEnd = GetTime() + FSR_WINDOW
    spark:Show()
    FSRUpdate()
    evf:SetScript("OnUpdate", FSRUpdate)
end

local function SetFSREnabled(on)
    db.showFSR = on and true or false
    if db.showFSR then
        evf:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    else
        evf:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
        StopFSR()
    end
    if fsrCheck then fsrCheck:SetChecked(db.showFSR) end
end

-- Width / height from the options. Defaults match the EUI mana strip: 214x6.
local function ApplySize()
    local w = math.max(40, floor((tonumber(db.width) or DEFAULT_WIDTH) + 0.5))
    local h = math.max(2, floor((tonumber(db.height) or DEFAULT_HEIGHT) + 0.5))
    db.width, db.height = w, h
    host:SetSize(w, h)
    spark:SetHeight(math.max(2, h + 2))
    syncingSize = true
    if widthSlider then widthSlider:SetValue(w) end
    if heightSlider then heightSlider:SetValue(h) end
    syncingSize = false
    if fsrEnd then FSRUpdate() end
end

-- EllesmereUI keeps its mover's size in sync with the element; tell it when
-- the options or a command change the size.
local function NotifyResize()
    if HAS_UNLOCK and EUI.NotifyElementResized then
        EUI.NotifyElementResized(UNLOCK_KEY)
    end
end

local function UpdateLive()
    local want = shown and true or false
    if want == live then return end
    live = want
    if live then
        evf:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
        evf:RegisterUnitEvent("UNIT_MAXPOWER", "player")
        Paint(true)
    else
        evf:UnregisterEvent("UNIT_POWER_FREQUENT")
        evf:UnregisterEvent("UNIT_MAXPOWER")
    end
end

local function Refresh()
    local want = ShouldShow()
    if want ~= shown then
        shown = want
        if want then host:Show() else host:Hide() end
    end
    UpdateMover()
    UpdateLive()
    -- Repaint on every visibility/form pass so a shown bar is never left
    -- at its zero-value default (black strip).
    if want then Paint(true) end
end

-- Follows the player frame's visibility by checking it regularly, since its
-- visibility changes without any event this addon listens for.
local matchCheck
local matchTicker
local function SetMatchPlayerFrame(on)
    db.matchPlayerFrame = on and true or false
    if db.matchPlayerFrame and not matchTicker then
        matchTicker = C_Timer.NewTicker(0.25, Refresh)
    elseif not db.matchPlayerFrame and matchTicker then
        matchTicker:Cancel()
        matchTicker = nil
    end
    if matchCheck then matchCheck:SetChecked(db.matchPlayerFrame) end
    Refresh()
end

-------------------------------------------------------------------------------
--  EllesmereUI Unlock Mode
-------------------------------------------------------------------------------

-- Registered at login, like EllesmereUI Poisons: the bar is moved and resized
-- in Unlock Mode, and shows while the session is open so it can be placed.
local function RegisterUnlock()
    EUI:RegisterUnlockElements({
        EUI.MakeUnlockElement({
            key = UNLOCK_KEY, label = "Druid Mana Bar", group = "Druid Mana Bar", order = 902,
            getFrame = function() return host end,
            getSize = function() return db.width, db.height end,
            setWidth = function(_, w)
                db.width = w
                ApplySize()
            end,
            setHeight = function(_, h)
                db.height = h
                ApplySize()
            end,
            savePos = function(_, point, relPoint, x, y)
                if not point then return end
                db.point, db.relPoint, db.x, db.y = point, relPoint or point, x, y
                ApplyPosition()
            end,
            loadPos = function()
                return { point = db.point, relPoint = db.relPoint, x = db.x, y = db.y }
            end,
            clearPos = function()
                db.point, db.relPoint, db.x, db.y = "BOTTOM", "BOTTOM", 0, 180
                ApplyPosition()
            end,
            applyPos = function()
                ApplyPosition()
            end,
        }),
    }, UNLOCK_KEY)
    EUI:RegisterUnlockModeListener(UNLOCK_KEY, function()
        Refresh()
    end)
end

-------------------------------------------------------------------------------
--  Events
-------------------------------------------------------------------------------

evf:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    if event == "PLAYER_LOGIN" then
        -- Per-character saved data is loaded after this file runs, so take the real table now.
        EllesmereDruidManaBarDB = EllesmereDruidManaBarDB or {}
        db = EllesmereDruidManaBarDB
        InitDB()
        ApplySize()
        ApplyPosition()
        if db.matchPlayerFrame then SetMatchPlayerFrame(true) end
    end
    if event == "PLAYER_LOGIN" and HAS_UNLOCK then
        RegisterUnlock()
    end
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD"
        or event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" then
        Refresh()
    elseif event == "UPDATE_SHAPESHIFT_FORM"
        or event == "UPDATE_SHAPESHIFT_FORMS"
        or event == "UNIT_DISPLAYPOWER" then
        Refresh()
    elseif event == "MODIFIER_STATE_CHANGED" then
        if arg1 == "LSHIFT" or arg1 == "RSHIFT" then UpdateMover() end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- arg3 is the spell ID for a unit event.
        if db.showFSR and CostsMana(arg3) then StartFSR() end
    elseif event == "UNIT_POWER_FREQUENT" or event == "UNIT_MAXPOWER" then
        -- Energy / rage ticks share these events; only listen to mana.
        local powerType = arg2
        if Plain(powerType) and powerType and powerType ~= "MANA" then return end
        if live then Paint(false) end
    end
end)

evf:RegisterEvent("PLAYER_LOGIN")
evf:RegisterEvent("PLAYER_ENTERING_WORLD")
evf:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
evf:RegisterEvent("UPDATE_SHAPESHIFT_FORMS")
evf:RegisterEvent("UNIT_DISPLAYPOWER")
evf:RegisterEvent("PLAYER_REGEN_ENABLED")
evf:RegisterEvent("PLAYER_REGEN_DISABLED")
evf:RegisterEvent("MODIFIER_STATE_CHANGED")
if db.showFSR then
    evf:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
end

-------------------------------------------------------------------------------
--  Unlock / drag
-------------------------------------------------------------------------------

mover:SetScript("OnDragStart", function()
    if HAS_UNLOCK then return end
    if unlocked or (IsShiftKeyDown and IsShiftKeyDown()) then
        host:StartMoving()
    end
end)

mover:SetScript("OnDragStop", function()
    if HAS_UNLOCK then return end
    host:StopMovingOrSizing()
    SavePosition()
end)

local function Print(msg)
    print("|cff0cd29fEllesmereUI Druid Mana Bar|r: " .. msg)
end

------------------------------------------------------------------------------
--  Options
------------------------------------------------------------------------------

local optionsPanel, optionsCategory
local combatCheck
local GREEN_R, GREEN_G, GREEN_B = 0x0c / 255, 0xd2 / 255, 0x9f / 255

local function SetShowInCombat(on)
    db.showInCombat = on and true or false
    if combatCheck then combatCheck:SetChecked(db.showInCombat) end
    Refresh()
end

local function OpenOptions()
    if not optionsPanel then return end
    if optionsCategory and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(optionsCategory:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(optionsPanel)
    end
end

local function BuildOptions()
    local parent = _G.InterfaceOptionsFramePanelContainer or UIParent
    local panel = CreateFrame("Frame", "EllesmereUIDruidManaBarOptions", parent)
    panel.name = "EllesmereUI Druid Mana Bar"
    panel:Hide()
    optionsPanel = panel

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    title:SetText("EllesmereUI Druid Mana Bar")

    local desc = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    desc:SetWidth(500)
    desc:SetJustifyH("LEFT")
    desc:SetText("Shows your mana while shapeshifted out of combat.")

    local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -8)
    note:SetWidth(500)
    note:SetJustifyH("LEFT")
    note:SetTextColor(0.7, 0.7, 0.7)
    if HAS_UNLOCK then
        note:SetText("Move and resize the bar in EllesmereUI's Unlock Mode, like the other EllesmereUI elements.")
    else
        note:SetText("Hold Shift and drag the bar to move it.")
    end

    -- Five second rule spark.
    fsrCheck = CreateFrame("CheckButton", nil, panel, "InterfaceOptionsCheckButtonTemplate")
    fsrCheck:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -14)
    fsrCheck.Text:SetText("Five second rule spark")
    fsrCheck.tooltipText = "Show a spark for the 5 seconds after a spell that costs mana, until mana regen resumes."
    fsrCheck:SetChecked(db.showFSR)
    fsrCheck:SetScript("OnClick", function(self)
        SetFSREnabled(self:GetChecked())
    end)

    -- Combat display, the same switch as /edmb always.
    combatCheck = CreateFrame("CheckButton", nil, panel, "InterfaceOptionsCheckButtonTemplate")
    combatCheck:SetPoint("TOPLEFT", fsrCheck, "BOTTOMLEFT", 0, -6)
    combatCheck.Text:SetText("Show in combat too")
    combatCheck.tooltipText = "Normally the bar is out of combat only, so it does not double EllesmereUI's own in-combat mana strip."
    combatCheck:SetChecked(db.showInCombat)
    combatCheck:SetScript("OnClick", function(self)
        SetShowInCombat(self:GetChecked())
    end)

    matchCheck = CreateFrame("CheckButton", nil, panel, "InterfaceOptionsCheckButtonTemplate")
    matchCheck:SetPoint("TOPLEFT", combatCheck, "BOTTOMLEFT", 0, -6)
    matchCheck.Text:SetText("Match player frame visibility")
    matchCheck.tooltipText = "Show the bar only while EllesmereUI shows its player unit frame, so it follows the same fade and hide rules."
    matchCheck:SetChecked(db.matchPlayerFrame)
    matchCheck:SetScript("OnClick", function(self)
        SetMatchPlayerFrame(self:GetChecked())
    end)

    -- EllesmereUI-style size row: label on the left, green slider and an
    -- editable value box on the right. Pixel steps, live apply.
    local function NewSlider(name, label, minV, maxV, value, apply)
        local row = CreateFrame("Frame", nil, panel)
        row:SetSize(500, 26)

        local labelText = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        labelText:SetPoint("LEFT", row, "LEFT", 4, 0)
        labelText:SetText(label)

        local box = CreateFrame("EditBox", name .. "Value", row)
        box:SetSize(46, 20)
        box:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        box:SetAutoFocus(false)
        box:SetMaxLetters(4)
        box:SetFontObject("GameFontHighlightSmall")
        box:SetJustifyH("CENTER")

        local boxBg = box:CreateTexture(nil, "BACKGROUND", nil, -7)
        boxBg:SetAllPoints()
        boxBg:SetColorTexture(0, 0, 0, 0.55)
        local boxEdge = box:CreateTexture(nil, "BACKGROUND", nil, -8)
        boxEdge:SetPoint("TOPLEFT", box, "TOPLEFT", -1, 1)
        boxEdge:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 1, -1)
        boxEdge:SetColorTexture(0, 0, 0, 0.85)

        local s = CreateFrame("Slider", name, row)
        s:SetOrientation("HORIZONTAL")
        s:SetSize(170, 16)
        s:SetPoint("RIGHT", box, "LEFT", -10, 0)
        s:SetMinMaxValues(minV, maxV)
        s:SetValueStep(1)
        s:SetObeyStepOnDrag(true)
        s:SetHitRectInsets(0, 0, -5, -5)
        s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
        local thumb = s:GetThumbTexture()
        if thumb then thumb:SetSize(12, 20) end

        local track = s:CreateTexture(nil, "BACKGROUND")
        track:SetPoint("LEFT", s, "LEFT", 0, 0)
        track:SetPoint("RIGHT", s, "RIGHT", 0, 0)
        track:SetHeight(4)
        track:SetColorTexture(0, 0, 0, 0.6)

        local fill = s:CreateTexture(nil, "ARTWORK")
        fill:SetPoint("LEFT", s, "LEFT", 0, 0)
        fill:SetHeight(4)
        fill:SetColorTexture(GREEN_R, GREEN_G, GREEN_B, 1)

        local function Show(v)
            local ratio = (v - minV) / (maxV - minV)
            if ratio < 0 then ratio = 0 elseif ratio > 1 then ratio = 1 end
            fill:SetWidth(math.max(1, 170 * ratio))
            if not box:HasFocus() then
                box:SetText(tostring(floor(v + 0.5)))
            end
        end

        local function Commit()
            local n = tonumber(box:GetText())
            if n then
                if n < minV then n = minV elseif n > maxV then n = maxV end
                n = floor(n + 0.5)
                s:SetValue(n)
                apply(n)
            end
            box:ClearFocus()
            Show(s:GetValue())
        end

        box:SetScript("OnEnterPressed", Commit)
        box:SetScript("OnEscapePressed", function()
            box:ClearFocus()
            Show(s:GetValue())
        end)
        box:SetScript("OnEditFocusLost", function()
            Show(s:GetValue())
        end)

        s:SetValue(value)
        s:SetScript("OnValueChanged", function(self, v)
            local n = floor((tonumber(v) or value) + 0.5)
            if not syncingSize then apply(n) end
            Show(n)
        end)
        Show(value)

        return row, s
    end

    local widthRow, width = NewSlider("EDMBWidthSlider", "Width", 40, 600, db.width, function(n)
        db.width = n
        ApplySize()
        NotifyResize()
    end)
    widthSlider = width
    widthRow:SetPoint("TOPLEFT", matchCheck, "BOTTOMLEFT", 0, -18)

    local heightRow, height = NewSlider("EDMBHeightSlider", "Height", 2, 40, db.height, function(n)
        db.height = n
        ApplySize()
        NotifyResize()
    end)
    heightSlider = height
    heightRow:SetPoint("TOPLEFT", widthRow, "BOTTOMLEFT", 0, -4)

    local reset = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    reset:SetSize(140, 22)
    reset:SetPoint("TOPLEFT", heightRow, "BOTTOMLEFT", 0, -18)
    reset:SetText("Reset Position")
    reset:SetScript("OnClick", function()
        db.point, db.relPoint, db.x, db.y = "BOTTOM", "BOTTOM", 0, 180
        ApplyPosition()
        Print("position reset.")
    end)

    panel:SetScript("OnShow", function()
        if fsrCheck then fsrCheck:SetChecked(db.showFSR) end
        if combatCheck then combatCheck:SetChecked(db.showInCombat) end
        if matchCheck then matchCheck:SetChecked(db.matchPlayerFrame) end
        ApplySize()
    end)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        optionsCategory = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(optionsCategory)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

BuildOptions()

SLASH_ELLESMEREUIDRUIDMANABAR1 = "/edmb"
SLASH_ELLESMEREUIDRUIDMANABAR2 = "/ellesmereuidruidmanabar"
SlashCmdList["ELLESMEREUIDRUIDMANABAR"] = function(input)
    local cmd = (input or ""):lower():match("^%s*(.-)%s*$")
    if cmd == "reset" then
        db.point, db.relPoint, db.x, db.y = "BOTTOM", "BOTTOM", 0, 180
        ApplyPosition()
        Print("position reset.")
    elseif cmd == "always" or cmd == "combat" then
        db.showInCombat = true
        Refresh()
        Print("showing in combat too - you can turn off EUI's own shapeshift mana strip.")
    elseif cmd == "auto" or cmd == "ooc" or cmd == "outofcombat" then
        db.showInCombat = false
        Refresh()
        Print("out-of-combat only.")
    elseif cmd == "lock" then
        SetUnlocked(false)
        Print("locked.")
    elseif cmd == "unlock" or cmd == "move" then
        if HAS_UNLOCK then
            Print("move it in EllesmereUI's Unlock Mode (/unlock).")
        else
            SetUnlocked(true)
            Print("unlocked - drag the bar to move it, /edmb to lock.")
        end
    elseif cmd == "fsr" or cmd == "five" then
        SetFSREnabled(not db.showFSR)
        Print(db.showFSR and "five second rule spark on." or "five second rule spark off.")
    elseif cmd == "options" or cmd == "config" then
        OpenOptions()
    elseif cmd:match("^width%s+%d+$") then
        db.width = tonumber(cmd:match("%d+"))
        ApplySize()
        if widthSlider then widthSlider:SetValue(db.width) end
        Print("width " .. db.width .. ".")
    elseif cmd:match("^height%s+%d+$") then
        db.height = tonumber(cmd:match("%d+"))
        ApplySize()
        if heightSlider then heightSlider:SetValue(db.height) end
        Print("height " .. db.height .. ".")
    elseif cmd == "" then
        if HAS_UNLOCK then
            Print("move it in EllesmereUI's Unlock Mode (/unlock).")
        else
            SetUnlocked(not unlocked)
            if unlocked then
                Print("unlocked - drag the bar to move it, /edmb to lock.")
            else
                Print("locked.")
            end
        end
    else
        Print("commands: /edmb (unlock/lock), /edmb reset, /edmb always, /edmb auto, /edmb fsr, /edmb options")
    end
end
