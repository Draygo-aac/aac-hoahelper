local api = require("api")
local settingsPage = require("hoahelper/settings_page")
local michaelClient = require("hoahelper/michael_client")

-- First up is the addon definition!
-- This information is shown in the Addon Manager.
-- You also specify "unload" which is the function called when unloading your addon.
local hoa_addon = {
  name = "HoA Helper",
  author = "Delarme, Dehling",
  desc = "Staff Tracker",
  version = "0.3"
}

--Note, Hyu HoA group was sacrificed to the instance gods RIP Hyu, Elzo, Egress, Waifublaster

local staffrechargetime = 5000
local staffdisappeartime = 10000

local staffbuffid = 15404
--local staffbuffid = 127 -- for testing
local helper
local step = 0
local timerms = 0
-- What the tracker believes about the staff. BUFF_UPDATE fires for every buff on
-- the character, so without this the drop sequence would arm itself on any random
-- buff expiring and then sit at step 1 with no timer, swallowing the real drop.
local hasStaff = false

local dungeonChannel = "Heart of Ayanad"

timerstarted = false

-- Icon size / placement -------------------------------------------------------
-- Both live in the addon's own settings table, so they survive /reload and
-- relogs, and both are in DEVICE PIXELS (see the UI scale block below). The
-- layout was drawn at 44x44 - the client's own slot size - and everything else
-- is a ratio off that.
local BASE_ICON_SIZE = 44
local MIN_ICON_SIZE = 20
local MAX_ICON_SIZE = 160
local ICON_SIZE_STEP = 4
-- Where the countdown sits inside the icon's bottom-right corner, as fractions of
-- the icon rather than fixed pixels - the number scales with the icon, so a fixed
-- inset would look right at one end of the size range and wrong at the other.
-- X 0.06 is ~3px in from the right at 44 and ~10px at 160; Y 0.09 is ~4px up from
-- the bottom at 44 and ~14px at 160. These two are the dials to turn.
local TIMER_INSET_X = 0.06
local TIMER_INSET_Y = 0.09
local DEFAULT_POS_Y = 250  -- the original AddAnchor("TOP", "UIParent", 0, 250) height
local DEFAULT_SETTINGS_X = 420   -- where the settings window opens the first time
local DEFAULT_SETTINGS_Y = 260
-- api.SaveSettings() rewrites the whole shared addon_settings file, so the size
-- control (wheel and click-to-set can both fire in bursts) writes at most once a
-- second and the pending change is flushed when the window closes or unloads.
local SAVE_THROTTLE_MS = 1000
-- TOPLEFT, and nothing else. The drag machinery speaks TOPLEFT whatever point you
-- anchored with: StartMoving updates the existing anchor's offset, but GetOffset
-- hands back a TOPLEFT-relative figure, so a TOP-anchored icon (x measured from
-- the screen's top CENTRE) saved its drop position and re-applied it half a screen
-- to the right. Every addon that gets this right - TrackThatPlease, dawnsdrop,
-- CooldawnBuffTracker, power_ranger_on - pins TOPLEFT for exactly this reason.
local ANCHOR_POINT = "TOPLEFT"
-- Bumped when the meaning of the stored position changes; v1 was TOP-anchored
local POS_SCHEMA = 2
-- One name for both ESC-menu routes: it is the dedupe key ESCMenu uses to tell
-- a native registration from a caught michaelClient entry.
local ESC_MENU_TITLE = "HoA Helper"

local settings
local moveMode = false     -- unlocked: icon is always shown and draggable
local previewMode = false  -- settings window open: icon shown so size changes are visible
local settingsDirty = false
local lastSaveMs = 0

-- A HIDDEN window receives no events in this engine (the same fact
-- power_ranger_on/node_tracker.lua:614 and mailwarden/main.lua:445 both had to
-- write down), and the tracker window is hidden whenever there is no staff to
-- show. BUFF_UPDATE therefore lives on its own 1x1 always-shown listener.
local eventWindow
-- /reload does NOT fire OnUnload, and CreateEmptyWindow widgets are invisible to
-- FindWidget, so a fresh load cannot find the previous load's listener. Each load
-- bumps a shared counter and a listener born under an older one retires itself the
-- first time it hears anything.
local mySession = 0

-- UI scale ---------------------------------------------------------------------
-- Declared above every geometric function on purpose: a local is only visible
-- from its declaration point, so a helper defined below its first caller is nil
-- there - a runtime failure that luac -p parses clean.
--
-- Device pixels = UI units x scale, and the scale is usually neither 1 nor round
-- (the option slider's "80" applies 0.85, "90" applies 0.93, and 0.85 is the
-- default below 1280x864). The tracker is a world overlay, so its size is fixed
-- in DEVICE pixels exactly as TrackThatPlease fixes its buff icons: size 44
-- means the same 44 screen pixels at 80% and at 160%, matching the stored
-- position, which is a device-space value too. Both conversions are the identity
-- at 100%, which is also why testing there proves nothing - test at 80 and 130.
local function UIScale()
    local scale
    pcall(function() scale = api.Interface:GetUIScale() end)
    if type(scale) ~= "number" or scale <= 0 then return 1 end
    return scale
end

-- Fix a size in device pixels (the client's own CalcDontApplyUIScale arithmetic).
-- Read LIVE every time: the scale is not readable during OnLoad (it reads 1
-- there) and the player can move the option slider mid-session.
local function Px(n)
    return n / UIScale()
end

local function ClampIconSize(value)
    value = math.floor(tonumber(value) or BASE_ICON_SIZE)
    if value < MIN_ICON_SIZE then value = MIN_ICON_SIZE end
    if value > MAX_ICON_SIZE then value = MAX_ICON_SIZE end
    return value
end

-- Top centre, in TOPLEFT terms. GetScreenWidth is device pixels and is readable
-- even at load; the stored position is device space too, so no scale term.
local function DefaultPosition(size)
    size = size or BASE_ICON_SIZE
    local screenW = tonumber(api.Interface:GetScreenWidth()) or 0
    local x = 0
    if screenW > 0 then x = math.floor(screenW / 2 - size / 2) end
    return x, DEFAULT_POS_Y
end

local function LoadSettings()
    settings = api.GetSettings("hoahelper")
    -- explicit nil checks so a legitimate 0 is never replaced by a default
    if settings.iconSize == nil then settings.iconSize = BASE_ICON_SIZE end
    settings.iconSize = ClampIconSize(settings.iconSize)

    if settings.posX == nil or settings.posY == nil then
        settings.posX, settings.posY = DefaultPosition(settings.iconSize)
        settings.posSchema = POS_SCHEMA
    elseif settings.posSchema ~= POS_SCHEMA then
        -- A v1 position cannot be converted, because v1 stored two different things
        -- under one name: an untouched default measured x from the screen's top
        -- CENTRE (the tracker was TOP-anchored), while anything ever dragged was a
        -- TOPLEFT figure that GetOffset handed back - which is exactly why the icon
        -- jumped half a screen right when it was placed. No formula is right for
        -- both, and every dragged v1 value landed somewhere the player did not
        -- choose anyway. So: back to top centre, and one re-place.
        settings.posX, settings.posY = DefaultPosition(settings.iconSize)
        settings.posSchema = POS_SCHEMA
        api.Log:Info("[HoA Helper] Icon position reset to top centre - drag it once to place it.")
    end
    settings.posX = math.floor(tonumber(settings.posX) or 0)
    settings.posY = math.floor(tonumber(settings.posY) or DEFAULT_POS_Y)

    if settings.settingsX == nil then settings.settingsX = DEFAULT_SETTINGS_X end
    if settings.settingsY == nil then settings.settingsY = DEFAULT_SETTINGS_Y end
end

local function SaveSettingsNow()
    settingsDirty = false
    lastSaveMs = api.Time:GetUiMsec()
    pcall(function() api.SaveSettings() end)
end

-- For controls that can fire in bursts: write at most once per throttle window
-- and leave the rest to FlushSettings.
local function SaveSettingsThrottled()
    if api.Time:GetUiMsec() - lastSaveMs >= SAVE_THROTTLE_MS then
        SaveSettingsNow()
    else
        settingsDirty = true
    end
end

local function FlushSettings()
    if settingsDirty then SaveSettingsNow() end
end

-- Pinned position, TrackThatPlease's static-bar treatment ----------------------
--
-- Anchors laid while the client is still loading resolve WRONG when a UI scale is
-- active, and /reload's loading screen outlasts every one-shot scheme TTP tried -
-- the creation anchor, the first UPDATE tick, timed kicks at 1.5s and 4s. All of
-- them left bars up-left, proportionally. Only re-anchoring after the world was
-- demonstrably live ever landed right.
--
-- So the tracker re-anchors EVERY FRAME while it is on screen, until the world has
-- been live for PIN_SETTLE_MS - a clock that advances only on frames where the
-- player projection returns finite numbers, because the loading screen's own
-- UPDATE ticks advance a wall clock perfectly well. That is the property every
-- failed timer lacked. After it fills, anchoring drops to on-change only: two
-- number compares per frame, no anchor calls, no allocations.
local PIN_SETTLE_MS = 5000
local pinSettleMs = 0
local pinSettled = false
-- last-applied anchor; plain numbers, so the per-frame check allocates nothing
local lastAppliedX, lastAppliedY

-- NaN/Inf guard: the screen-projection calls can return NaN for a frame on mount
-- or dismount, and NaN passes a plain truthy check.
local function isFiniteNumber(n)
    return type(n) == "number" and n == n
        and n ~= math.huge and n ~= -math.huge
end

-- The ONE way the tracker is ever positioned: clear, then a bare anchor on the
-- same point with the raw stored numbers. No scale arithmetic in this path, in
-- either direction. Never called between StartMoving and StopMovingOrSizing - the
-- drag owns the anchors while it runs, and stripping them mid-drag is what makes
-- GetOffset return a scale-divided figure that no longer round-trips.
local function SetPinnedPosition(x, y)
    if helper == nil then return end
    helper:RemoveAllAnchors()
    helper:AddAnchor(ANCHOR_POINT, "UIParent", x, y)
end

local function ApplyPosition()
    if helper == nil or settings == nil then return end
    lastAppliedX, lastAppliedY = settings.posX, settings.posY
    SetPinnedPosition(settings.posX, settings.posY)
end

-- One device-space element: extent, font and inset all follow the same rule, so
-- nothing inside it lands mid-pixel or drifts out of step with the rest.
local function ApplyLayout()
    if helper == nil or settings == nil then return end

    local size = settings.iconSize          -- device pixels, as the player set it
    local ratio = size / BASE_ICON_SIZE
    local extent = Px(size)

    helper:SetExtent(extent, extent)
    if helper.childIcon ~= nil then helper.childIcon:SetExtent(extent, extent) end
    if helper.childIconRecharge ~= nil then helper.childIconRecharge:SetExtent(extent, extent) end

    if helper.timerLabel ~= nil then
        -- Px on the font too: a device-fixed icon carrying a UI-scaled number
        -- would desync everywhere except 100%.
        local fontSize = math.floor(FONT_SIZE.LARGE * ratio + 0.5)
        if fontSize < 8 then fontSize = 8 end
        helper.timerLabel.style:SetFontSize(Px(fontSize))
        -- The countdown sits INSIDE the icon, in its bottom-right corner. Both
        -- the box and the text are pinned to that corner - BOTTOMRIGHT to
        -- BOTTOMRIGHT, aligned BOTTOM_RIGHT - so the number can never grow out
        -- past the icon's edge, at any size or scale. (Anchoring it to the
        -- icon's BOTTOM edge and letting the box extend downward is what pushed
        -- it outside.) The label is not the dragged widget, so re-anchoring is
        -- free.
        helper.timerLabel:SetExtent(Px(size), Px(fontSize + 4))
        helper.timerLabel.style:SetAlign(ALIGN.BOTTOM_RIGHT)
        helper.timerLabel:RemoveAllAnchors()
        local insetX = math.max(2, math.floor(size * TIMER_INSET_X + 0.5))
        local insetY = math.max(3, math.floor(size * TIMER_INSET_Y + 0.5))
        helper.timerLabel:AddAnchor("BOTTOMRIGHT", helper, "BOTTOMRIGHT", Px(-insetX), Px(-insetY))
    end
end

-- Keep the icon on screen. Device pixels on both sides - GetScreenWidth/Height
-- are device pixels (and readable even at load), and the anchor offset IS the
-- visual device position - so there is no scale arithmetic here either. Applied
-- at SAVE only: clamping stored values at load is what moved edge placements in
-- TrackThatPlease.
local function ClampToScreen(x, y)
    x = tonumber(x) or 0
    y = tonumber(y) or 0
    local size = (settings and settings.iconSize) or BASE_ICON_SIZE
    local screenW = tonumber(api.Interface:GetScreenWidth()) or 0
    local screenH = tonumber(api.Interface:GetScreenHeight()) or 0

    if screenW > 0 then
        local maxX = math.max(0, screenW - size)
        if x < 0 then x = 0 elseif x > maxX then x = maxX end
    end
    if screenH > 0 then
        -- room left below the icon for the countdown, which hangs under it
        local maxY = math.max(0, screenH - size - 24)
        if y < 0 then y = 0 elseif y > maxY then y = maxY end
    end
    return math.floor(x), math.floor(y)
end

-- Every show re-lays the anchor. The tracker only ever appears well after the
-- loading screen is gone, which is exactly when an anchor resolves correctly at
-- a non-100% UI scale.
local function ShowHelper(visible)
    if helper == nil then return end
    local show = visible or moveMode or previewMode
    if not show then
        helper:Show(false)
        return
    end
    -- Shown BEFORE it is anchored, deliberately: an anchor laid on a hidden widget
    -- is the one that resolves wrong, and every anchor after the first is a
    -- RE-anchor of an already-resolved widget, which is the operation that
    -- demonstrably works.
    helper:Show(true)
    -- The scale is unreadable during OnLoad, so the layout laid there is
    -- provisional: re-lay it with the live scale every time the tracker comes up.
    -- That also absorbs a mid-session change of the option slider.
    ApplyLayout()
    ApplyPosition()
end


local function StopTimerEvent()
    if timerstarted == true then
        timerstarted = false
        helper:ReleaseHandler("OnUpdate")
    end

end

local function OnUpdate(dt)

    local currtime = api.Time:GetUiMsec() + 0
    local remainingtime = (timerms - currtime)
    --api.Log:Info(remainingtime)
    if remainingtime > 0 then

        helper.timerLabel:SetText(string.format("%.0f", remainingtime / 1000))
        return
    end
    helper.timerLabel:SetText("0")
    if step == 1 then
        step = 2
        helper.childIcon:Show(true)
        helper.childIconRecharge:Show(false)
        timerms = staffdisappeartime + api.Time:GetUiMsec()
        failedkey = timerms
      return
    end
    if step == 2 then
        step = 0
        StopTimerEvent()
        ShowHelper(false)
        return
    end

end
local function StartTimerEvent()
    if timerstarted == false then
        timerstarted = true
        helper:SetHandler("OnUpdate", OnUpdate)
    end
end



local function CheckStaffBuff()

    local buffCount = api.Unit:UnitBuffCount("player")

   -- local lbuff = api.Unit:UnitBuff("player", buffCount)
    --api.Log:Info(lbuff.buff_id)
    for i = 1, buffCount do
        local buff = api.Unit:UnitBuff("player", i)
        if buff.buff_id == staffbuffid then
            hasStaff = true
            ShowHelper(true)
            helper.childIcon:Show(true)
            helper.childIconRecharge:Show(false)
            timerms = buff.timeLeft + api.Time:GetUiMsec()
            if timerstarted == false then
                StartTimerEvent()
                --api.Log:Info("aaa")
            end
            step = 0
        end
    end
    --api.Log:Info(buff.buff_id)
end


local function FailedToPickupStaff()

end


local function StaffReadyToPickup()

    --3 seconds after drop

    --api.DoIn(5000, FailedToPickupStaff)
end

local function CheckIfStaffDrop()

    if step ~= 0 then
        return
    end

    -- nothing was being tracked, so nothing dropped
    if not hasStaff then
        return
    end

    local buffCount = api.Unit:UnitBuffCount("player")

    for i=1, buffCount do
        local buff = api.Unit:UnitBuff("player", i)
        if buff.buff_id == staffbuffid then
            return
        end
    end

    hasStaff = false
    step = 1
    helper.childIcon:Show(false)
    helper.childIconRecharge:Show(true)
    timerms = staffrechargetime + api.Time:GetUiMsec()
    -- The countdown runs on the tracker window's own OnUpdate, so it has to be up
    -- and ticking. Both calls are no-ops on the normal path, where the buff phase
    -- left the window shown and the timer running.
    ShowHelper(true)
    StartTimerEvent()
    --api.DoIn(3000, StaffReadyToPickup)
    --helper:Show(false)
end






local function RefreshBuffs(action)
    -- should only need to look at the last buff
      --api.Log:Info(action )
    if action == "create" then
        CheckStaffBuff()
        return
    end
    CheckIfStaffDrop()
    --for i=1
end


local function ProcessBuff(action, target)
  --api.Log:Info(action)
  if target == "character" then

     RefreshBuffs(action)
  end

end

-- A listener left behind by a previous load: shut it and its orphaned tracker up
local function RetireStaleSession(listener)
    if listener ~= nil then
        pcall(function() listener:UnregisterEvent("BUFF_UPDATE") end)
        pcall(function() listener:ReleaseHandler("OnEvent") end)
        pcall(function() listener:Show(false) end)
        eventWindow = nil
    end
    if helper ~= nil then
        pcall(function() helper:ReleaseHandler("OnUpdate") end)
        pcall(function() helper:Show(false) end)
        helper = nil
    end
end

local function OnEvent(this, event, ...)

   -- api.Log:Info(event)
  if mySession ~= HOAHELPER_SESSION then
    RetireStaleSession(this)
    return
  end
  if event == "BUFF_UPDATE" then
    ProcessBuff(...)
  end
    --HudUpdate()
end


-- Drag-to-place, live only while the icon is unlocked from the settings window
local function OnHelperDragStart(self)
    if not moveMode then return end
    -- NO RemoveAllAnchors here: StartMoving on a still-anchored window updates
    -- that anchor's offset, which is what keeps GetOffset and AddAnchor
    -- speaking the same space.
    self:StartMoving()
    api.Cursor:ClearCursor()
    api.Cursor:SetCursorImage(CURSOR_PATH.MOVE, 0, 0)
end

local function OnHelperDragStop(self)
    if not moveMode then return end
    self:StopMovingOrSizing()
    api.Cursor:ClearCursor()
    -- Save the offset raw and floored, then re-apply it immediately through the
    -- same call the restores use: what is on screen after the drop IS the saved
    -- position, so a mismatch would show at mouse release, not on next reload.
    local ox, oy = self:GetOffset()
    settings.posX, settings.posY = ClampToScreen(tonumber(ox) or settings.posX,
                                                 tonumber(oy) or settings.posY)
    -- re-applied through the same call the restores use, and it seeds the
    -- last-applied pair so the per-frame pass does not fight the drop
    ApplyPosition()
    SaveSettingsNow()
    if settingsPage.Refresh then settingsPage.Refresh() end
end

-- Put the icon up for the player to look at: while the settings window is open,
-- and while it is unlocked for dragging. A live staff run keeps its own icon
-- state - only an idle tracker gets the stand-in.
local function ShowPreviewIcon()
    if helper == nil then return end
    if step == 0 and timerstarted == false then
        helper.childIcon:Show(true)
        helper.childIconRecharge:Show(false)
        helper.timerLabel:SetText("0")
    end
    -- ShowHelper shows first and anchors after, which also guarantees the anchor
    -- exists on the right point BEFORE any drag can start
    ShowHelper(true)
end

-- Hand the icon back to the tracker once nothing else wants it up
local function RefreshHelperVisibility()
    if helper == nil then return end
    if moveMode or previewMode then
        ShowPreviewIcon()
    elseif step == 0 and timerstarted == false then
        ShowHelper(false)
    end
end

-- Per frame until the session settles, on-change after. Nothing to fix while the
-- tracker is hidden, and the drag owns the anchors while the icon is unlocked.
local function UpdateTrackerPosition()
    if helper == nil or settings == nil then return end
    if moveMode then return end
    if helper.IsVisible and not helper:IsVisible() then return end

    local ax, ay = settings.posX, settings.posY
    if not pinSettled or ax ~= lastAppliedX or ay ~= lastAppliedY then
        lastAppliedX, lastAppliedY = ax, ay
        SetPinnedPosition(ax, ay)
    end
end

-- The global frame tick: the settle clock, then the position pass. Also the
-- fastest place to catch a listener left behind by a /reload, which fires here on
-- the very next frame instead of waiting for a buff event.
local function OnFrame(dt)
    if mySession ~= HOAHELPER_SESSION then
        -- eventWindow here is the STALE chunk's own listener, so this reaches it a
        -- frame after the reload instead of waiting for the next buff event
        RetireStaleSession(eventWindow)
        if api.Off then pcall(function() api.Off("UPDATE", OnFrame) end) end
        return
    end

    -- Advance the settle clock only while the world renders: one projection read
    -- per frame, and none at all once settled.
    if not pinSettled then
        local wx, wy, wz = api.Unit:GetUnitScreenPosition("player")
        if isFiniteNumber(wx) and isFiniteNumber(wy) and isFiniteNumber(wz) then
            pinSettleMs = pinSettleMs + (dt or 0)
            if pinSettleMs >= PIN_SETTLE_MS then
                pinSettled = true
            end
        end
    end

    UpdateTrackerPosition()
end

local function SetMoveMode(enabled)
    moveMode = enabled and true or false
    if helper == nil then return end

    if moveMode then
        ShowPreviewIcon()
        helper:Clickable(true)
        if helper.EnableDrag then helper:EnableDrag(true) end
    else
        helper:Clickable(false)
        if helper.EnableDrag then helper:EnableDrag(false) end
        RefreshHelperVisibility()
    end
end

-- Everything the settings window is allowed to touch
local hoaController = {
    MIN_ICON_SIZE = MIN_ICON_SIZE,
    MAX_ICON_SIZE = MAX_ICON_SIZE,
    ICON_SIZE_STEP = ICON_SIZE_STEP,
    -- read from the manifest, so the credit line cannot drift from the version
    VERSION = hoa_addon.version
}

-- The raw settings table, for the settings window's own saved position
function hoaController.GetSettings()
    return settings
end

function hoaController.Save()
    SaveSettingsNow()
end

function hoaController.Flush()
    FlushSettings()
end

function hoaController.GetIconSize()
    if settings == nil then return BASE_ICON_SIZE end
    return settings.iconSize
end

function hoaController.SetIconSize(value)
    if settings == nil then return end
    settings.iconSize = ClampIconSize(value)
    ApplyLayout()
    SaveSettingsThrottled()
end

function hoaController.StepIconSize(direction)
    hoaController.SetIconSize(hoaController.GetIconSize() + direction * ICON_SIZE_STEP)
end

function hoaController.GetPosition()
    if settings == nil then return DefaultPosition() end
    return settings.posX, settings.posY
end

function hoaController.IsMoveMode()
    return moveMode
end

function hoaController.SetMoveMode(enabled)
    SetMoveMode(enabled)
    FlushSettings()
end

-- Called when the settings window opens and closes: the icon has to be on screen
-- for a size change to be worth anything.
function hoaController.SetPreview(enabled)
    previewMode = enabled and true or false
    if previewMode then
        ShowPreviewIcon()
    else
        RefreshHelperVisibility()
    end
end

function hoaController.ResetAll()
    if settings == nil then return end
    settings.iconSize = BASE_ICON_SIZE
    settings.posX, settings.posY = DefaultPosition(BASE_ICON_SIZE)
    ApplyLayout()
    ApplyPosition()
    SaveSettingsNow()
end




-- The Load Function is called as soon as the game loads its UI. Use it to initialize anything you need!
local function Load()
    api.Log:Info("Loading hoa helper...")
    LoadSettings()
    -- Bumped here, in main.lua: a global written inside a required module lands in
    -- that module's private write-environment where nothing else can see it.
    HOAHELPER_SESSION = (HOAHELPER_SESSION or 0) + 1
    mySession = HOAHELPER_SESSION
    helper = api.Interface:CreateEmptyWindow("Staff Tracker", "UIParent")
    -- Anchored from creation, like dawnsdrop's canvas and TTP's pinned ones: a
    -- widget whose FIRST-ever anchor comes later - especially while hidden - is
    -- the one that resolves wrong, and this seed makes every later call a
    -- RE-anchor of an already-resolved widget.
    ApplyPosition()
    -- provisional: the scale reads 1 here, ApplyLayout below and every ShowHelper
    -- re-lay it once the real one is readable
    helper:SetExtent(Px(settings.iconSize), Px(settings.iconSize))
    helper:Clickable(false)

    helper.childIcon = CreateItemIconButton("Item", helper)
    helper.childIcon:Clickable(false)
    F_SLOT.ApplySlotSkin(helper.childIcon, helper.childIcon.back, SLOT_STYLE.BUFF)
    F_SLOT.SetIconBackGround(helper.childIcon, "Game\\ui\\icon\\quest/icon_item_quest219.dds")
    helper.childIcon:AddAnchor("CENTER", helper, "CENTER", 0,0)

    helper.childIconRecharge = CreateItemIconButton("Item", helper)
    helper.childIconRecharge:Clickable(false)
    F_SLOT.ApplySlotSkin(helper.childIconRecharge, helper.childIconRecharge.back, SLOT_STYLE.BUFF)
    F_SLOT.SetIconBackGround(helper.childIconRecharge, "Game\\ui\\icon\\icon_buff_buff.dds")
    helper.childIconRecharge:AddAnchor("CENTER", helper, "CENTER", 0,0)
    helper.childIconRecharge:Show(false)

    helper.timerLabel = helper:CreateChildWidget("label", "timerLabel", 0, true)
    helper.timerLabel:Clickable(false)
    helper.timerLabel.style:SetShadow(true)
    helper.timerLabel.style:SetAlign(ALIGN.BOTTOM_RIGHT)
    helper.timerLabel:AddAnchor("BOTTOMRIGHT", helper, "BOTTOMRIGHT", -2, -2)
    helper.timerLabel.style:SetFontSize(FONT_SIZE.LARGE)
    helper.timerLabel:SetText("0.0")

    -- size the whole thing from the saved icon size
    ApplyLayout()

    helper:SetHandler("OnDragStart", OnHelperDragStart)
    helper:SetHandler("OnDragStop", OnHelperDragStop)
    if helper.RegisterForDrag then helper:RegisterForDrag("LeftButton") end
    if helper.EnableDrag then helper:EnableDrag(false) end

    helper:Show(false)

    -- The event listener: 1x1, click-through, and always shown, because the
    -- tracker window it drives spends most of its life hidden.
    eventWindow = api.Interface:CreateEmptyWindow("HoaHelperEvents")
    eventWindow:SetExtent(1, 1)
    eventWindow:AddAnchor("TOPLEFT", "UIParent", 0, 0)
    pcall(function() eventWindow:Clickable(false) end)
    pcall(function() eventWindow:EnablePick(false) end)
    eventWindow:Show(true)
    eventWindow:SetHandler("OnEvent", OnEvent)
    eventWindow:RegisterEvent("BUFF_UPDATE")

    -- The position pass. api.On is additive, so this is detached by reference in
    -- OnUnload and by the session check in OnFrame itself after a /reload.
    api.On("UPDATE", OnFrame)

    -- Entry in the shared ESC-menu "Addon Options" panel. The panel belongs to
    -- whichever addon loads first; this builds it only if nobody has yet, and
    -- never restyles one somebody else made.
    pcall(function()
        michaelClient.Register(ESC_MENU_TITLE, function()
            settingsPage.Toggle(hoaController)
        end)
    end)

    -- Native ESCMenu registration. The queue is pure data drained by the ESCMenu
    -- addon's two-phase loader, so order does not matter and it is a harmless
    -- no-op when ESCMenu is not installed. It has to be written from main.lua:
    -- required modules get a private write-environment, so a global set inside
    -- one lands in a silo nobody reads.
    pcall(function()
        ESCMenu = ESCMenu or {}
        ESCMenu.queue = ESCMenu.queue or {}
        table.insert(ESCMenu.queue, {
            name = ESC_MENU_TITLE,
            callback = function() settingsPage.Toggle(hoaController) end,
            category = "Combat",
            icon = "raid"
        })
    end)
end



-- Opened from the addon manager's settings gear
local function OnSettingToggle()
    settingsPage.Toggle(hoaController)
end


-- Unload is called when addons are reloaded.
-- Here you want to destroy your windows and do other tasks you find useful.
local function Unload()
    FlushSettings()
    -- api.On is additive: binding a no-op does NOT unbind, so detach the actual
    -- handler reference
    if api.Off then pcall(function() api.Off("UPDATE", OnFrame) end) end
    pcall(function() settingsPage.Destroy() end)
    -- Only our own entry is hidden; the panel is shared with other addons
    pcall(function() michaelClient.Unregister(ESC_MENU_TITLE) end)
    if eventWindow ~= nil then
        pcall(function() eventWindow:UnregisterEvent("BUFF_UPDATE") end)
        pcall(function() eventWindow:ReleaseHandler("OnEvent") end)
        eventWindow:Show(false)
        pcall(function() api.Interface:Free(eventWindow) end)
        eventWindow = nil
    end
    if helper ~= nil then
    moveMode = false
    previewMode = false
    StopTimerEvent()
    helper:Show(false)
    pcall(function() helper:ReleaseHandler("OnDragStart") end)
    pcall(function() helper:ReleaseHandler("OnDragStop") end)
    pcall(function() api.Interface:Free(helper) end)
    helper = nil
  end
end

-- Here we make sure to bind the functions we defined to our addon. This is how the game knows what function to use!
hoa_addon.OnLoad = Load
hoa_addon.OnUnload = Unload
hoa_addon.OnSettingToggle = OnSettingToggle

return hoa_addon
