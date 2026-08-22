local api = require("api")
local UI = require("hoahelper/ui")

-- HoA Helper settings: icon size and icon placement.
--
-- Everything it draws comes from hoahelper/ui.lua, so the addon has no dependency
-- outside its own folder.
local settingsPage = {}

-- The page owns no state: everything is read and written through the controller
-- main.lua hands over when the window is opened.
local ctrl
local window
local sizeSlider, posLabel, moveButton
-- The scale the window's borders and insets were laid at. Every thin line in here
-- is a device-pixel colour rectangle evaluated at construction, so a window built
-- at one scale is full of stale hairlines at another.
local builtScale

local WINDOW_W = 340
-- tall enough for the two credit lines to sit clear of the Close button row
local WINDOW_H = 258
local PANEL_X = 12
local PANEL_W = WINDOW_W - 2 * PANEL_X
local TRACK_X = 60
local TRACK_Y = 32
local TRACK_W = 110

-- Pull every displayed value back out of the controller. Called on open, after
-- each click, and by main.lua once a drag has landed a new position.
local function Refresh()
    if window == nil or ctrl == nil then return end

    if sizeSlider ~= nil then sizeSlider.Update() end

    if posLabel ~= nil then
        local x, y = ctrl.GetPosition()
        posLabel:SetText(string.format("X %d      Y %d", x, y))
    end

    if moveButton ~= nil then
        UI.SetToggle(moveButton, ctrl.IsMoveMode(), "Move icon")
    end
end
settingsPage.Refresh = Refresh

-- Closing always turns move mode off, so the icon can never be left stuck on
-- screen after the window is gone.
local function CloseWindow()
    if ctrl ~= nil then
        if ctrl.IsMoveMode() then ctrl.SetMoveMode(false) end
        ctrl.SetPreview(false)
        -- the size control saves on a throttle, so write out anything pending
        ctrl.Flush()
    end
    if window ~= nil then
        window:Show(false)
    end
end

local function OnToggleMove()
    if ctrl == nil then return end
    ctrl.SetMoveMode(not ctrl.IsMoveMode())
    Refresh()
end

local function OnReset()
    if ctrl == nil then return end
    ctrl.ResetAll()
    Refresh()
end

local function Build()
    local settings = ctrl.GetSettings()

    window = UI.Shell({
        id = "hoahelperSettings",
        title = "HoA Helper",
        width = WINDOW_W,
        height = WINDOW_H,
        x = settings.settingsX,
        y = settings.settingsY,
        onClose = CloseWindow,
        onMoved = function(x, y)
            settings.settingsX = x
            settings.settingsY = y
            ctrl.Save()
        end
    })
    if window == nil then return end

    local panel = UI.SectionPanel(window, "hoahelperPanel", PANEL_X, 44, PANEL_W, 112, "Staff icon")

    UI.Label(panel, "hoahelperSizeLabel", "Size", 12, 34, 44, 14, 11, UI.colors.muted, ALIGN.LEFT)
    sizeSlider = UI.Slider(panel, "hoahelperSize", TRACK_X, TRACK_Y, TRACK_W, {
        min = ctrl.MIN_ICON_SIZE,
        max = ctrl.MAX_ICON_SIZE,
        step = ctrl.ICON_SIZE_STEP,
        get = ctrl.GetIconSize,
        set = ctrl.SetIconSize
    })

    UI.Label(panel, "hoahelperPosLabel", "Position", 12, 62, 60, 14, 11, UI.colors.muted, ALIGN.LEFT)
    posLabel = UI.Label(panel, "hoahelperPosValue", "", 76, 62, 150, 14, 11, UI.colors.white, ALIGN.LEFT)

    moveButton = UI.FlatButton(panel, "hoahelperMove", "", 12, 84, 170, 22,
        UI.colors.button, OnToggleMove)
    UI.FlatButton(panel, "hoahelperReset", "Reset", 190, 84, 114, 22,
        UI.colors.button, OnReset)

    UI.Label(window, "hoahelperHint1", "The staff icon is shown while this window is open.",
        14, 164, PANEL_W, 14, 10, UI.colors.muted, ALIGN.LEFT)
    UI.Label(window, "hoahelperHint2", "Move icon ON to drag it into place.",
        14, 180, PANEL_W, 14, 10, UI.colors.muted, ALIGN.LEFT)

    UI.FlatButton(window, "hoahelperClose", "Close", WINDOW_W - 128, 204, 114, 22,
        UI.colors.button, CloseWindow)

    UI.Credit(window, {
        "HoA Helper " .. tostring(ctrl.VERSION or "") .. " - staff tracker by Delarme",
        "Settings, placement and scaling by Dehling"
    })
end

local function DestroyWindow()
    if window ~= nil then
        window:Show(false)
        pcall(function() api.Interface:Free(window) end)
        window = nil
    end
    sizeSlider, posLabel, moveButton = nil, nil, nil
    builtScale = nil
end

function settingsPage.Toggle(controller)
    if controller ~= nil then
        ctrl = controller
    end
    if ctrl == nil then return end

    -- Built on first open, not at OnLoad, so the scale is live and the hairlines
    -- are simply correct. If the player has moved the option slider since, the
    -- cached window is stale: throw it away and build it again.
    if window ~= nil and builtScale ~= nil and math.abs(UI.UIScale() - builtScale) > 0.001 then
        DestroyWindow()
    end

    if window == nil then
        Build()
        if window == nil then
            api.Log:Err("[HoA Helper] Failed to create the settings window")
            return
        end
        builtScale = UI.UIScale()
        window:Show(false)
    end

    if window:IsVisible() then
        CloseWindow()
        return
    end

    -- the icon comes up with the window, so a size change is visible as it happens
    ctrl.SetPreview(true)
    Refresh()
    window:Show(true)
end

function settingsPage.Destroy()
    DestroyWindow()
    ctrl = nil
end

return settingsPage
