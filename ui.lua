local api = require("api")

-- HoA Helper's own UI primitives. Standalone on purpose: the addon requires
-- nothing outside its own folder, so it installs by copying one directory.
--
-- The construction is the one AddonUILib and TrackThatPlease both use, because it
-- is the one that survives this client:
--
--  * Flat controls are a full-bleed dark drawable with the tone drawn inside it,
--    inset by exactly one DEVICE pixel. Colour rectangles are what addons have -
--    SetTgaTexture does not work on a NinePartDrawable here - and a 1-UI-unit
--    rectangle at 0.85 scale is 0.85 device pixels, which rasterises to 0 or 1
--    depending where it lands. Hence Px().
--  * Px is read LIVE at construction. The scale is not readable during OnLoad (it
--    returns 1 there), so everything here is built when the window first opens.
--  * A button's own label is made click-through, or it swallows the click meant
--    for the button under it.
local UI = {}

UI.colors = {
    dark    = {0.06, 0.06, 0.068, 0.96},   -- window body
    panel   = {0.045, 0.045, 0.052, 0.84}, -- grouped panel
    header  = {0.09, 0.09, 0.11, 0.98},    -- title bar and panel headers
    border  = {0, 0, 0, 0.92},             -- the 1px outline behind every fill
    button  = {0.14, 0.14, 0.16, 0.95},
    active  = {0.12, 0.28, 0.15, 0.95},    -- a toggle that is ON
    trackBg = {0.10, 0.10, 0.11, 0.96},
    gold    = {1, 0.84, 0, 1},             -- titles and the accent stripe
    white   = {1, 1, 1, 1},
    muted   = {0.64, 0.66, 0.70, 1},
    credit  = {0.30, 0.31, 0.35, 1}
}

function UI.Try(fn)
    local ok, result = pcall(fn)
    if ok then return result end
    return nil
end

function UI.UIScale()
    local scale = UI.Try(function() return api.Interface:GetUIScale() end)
    if type(scale) ~= "number" or scale <= 0 then return 1 end
    return scale
end

-- "n device pixels", in UI units, so a hairline is a hairline at every scale
function UI.Px(n)
    return (tonumber(n) or 0) / UI.UIScale()
end

-- The inset that renders as exactly one device pixel: on these controls the
-- border IS this gap between the dark plate and the fill drawn inside it.
function UI.Border()
    return UI.Px(1)
end

function UI.Clamp(value, minValue, maxValue)
    value = tonumber(value) or minValue
    if maxValue < minValue then return minValue end
    if value < minValue then return minValue end
    if value > maxValue then return maxValue end
    return value
end

function UI.SetTextColor(widget, color)
    if widget == nil or widget.style == nil or color == nil then return widget end
    widget.style:SetColor(color[1], color[2], color[3], color[4] or 1)
    return widget
end

-- Clickable(false) stops hit-testing, EnablePick(false) stops the widget being
-- chosen as a mouse target. A widget with only the first still eats clicks.
function UI.ClickThrough(widget)
    if widget == nil then return widget end
    if widget.Clickable then pcall(function() widget:Clickable(false) end) end
    if widget.EnablePick then pcall(function() widget:EnablePick(false) end) end
    return widget
end

function UI.AddBg(parent, color)
    if parent == nil or parent.CreateColorDrawable == nil then return nil end
    local bg = parent:CreateColorDrawable(color[1], color[2], color[3], color[4] or 1, "background")
    bg:AddAnchor("TOPLEFT", parent, 0, 0)
    bg:AddAnchor("BOTTOMRIGHT", parent, 0, 0)
    bg:Show(true)
    return bg
end

-- Every label in this window is decoration, so they are all click-through. The one
-- label that must NOT be is the shell's title, which is the drag grip - it is built
-- directly in UI.Shell rather than through here.
function UI.Label(parent, id, text, x, y, w, h, size, color, align)
    if parent == nil then return nil end
    local label = api.Interface:CreateWidget("label", id, parent)
    label:SetExtent(w, h)
    label:AddAnchor("TOPLEFT", parent, x, y)
    label.style:SetFontSize(size or 12)
    label.style:SetAlign(align or ALIGN.LEFT)
    if label.style.SetShadow then label.style:SetShadow(false) end
    if label.style.SetOutline then label.style:SetOutline(false) end
    UI.SetTextColor(label, color or UI.colors.white)
    label:SetText(text or "")
    label:Show(true)
    UI.ClickThrough(label)
    return label
end

-- Border + inset fill + a centred, click-through label
function UI.FlatButton(parent, id, text, x, y, w, h, tone, onClick)
    if parent == nil then return nil end
    tone = tone or UI.colors.button

    local button = api.Interface:CreateWidget("button", id, parent)
    button:SetExtent(w, h)
    button:AddAnchor("TOPLEFT", parent, x, y)
    -- No ApplyButtonSkin anywhere in here: the skin carries the texture's own
    -- width and height and applies them, overriding whatever SetExtent said.
    button:SetText("")

    local border = UI.AddBg(button, UI.colors.border)
    local inset = UI.Border()
    local fill = button:CreateColorDrawable(tone[1], tone[2], tone[3], tone[4] or 1, "background")
    fill:AddAnchor("TOPLEFT", button, inset, inset)
    fill:AddAnchor("BOTTOMRIGHT", button, -inset, -inset)
    fill:Show(true)

    local label = UI.Label(button, id .. "_txt", text, 1, 2, w - 2, h - 4, 11,
        UI.colors.white, ALIGN.CENTER)

    button._border = border
    button._fill = fill
    button._text = label
    function button:SetCleanText(value) self._text:SetText(value or "") end
    function button:SetTone(color) self._fill:SetColor(color[1], color[2], color[3], color[4] or 1) end

    if onClick then button:SetHandler("OnClick", onClick) end
    button:Show(true)
    return button
end

-- A toggle whose text carries the state: "Label ON" in green, "Label OFF" grey.
function UI.SetToggle(button, enabled, text)
    if button == nil then return button end
    if button.SetCleanText then
        button:SetCleanText((text or "") .. (enabled and " ON" or " OFF"))
    end
    if button.SetTone then
        button:SetTone(enabled and UI.colors.active or UI.colors.button)
    end
    return button
end

-- A grouped surface with a 24-unit header bar and the accent stripe down its left
-- edge - the settings-window building block.
--
-- LAYOUT RULE: keep every control inside the panel's height. A control whose
-- y + height runs past h is created, lands outside, and cannot be clicked, with
-- nothing to warn you.
function UI.SectionPanel(parent, id, x, y, w, h, title)
    if parent == nil or parent.CreateChildWidget == nil then return nil end

    local panel = parent:CreateChildWidget("emptywidget", id, 0, true)
    panel:SetExtent(w, h)
    panel:AddAnchor("TOPLEFT", parent, x, y)
    UI.AddBg(panel, UI.colors.panel)

    local header = panel:CreateColorDrawable(UI.colors.header[1], UI.colors.header[2],
        UI.colors.header[3], UI.colors.header[4], "background")
    header:SetExtent(w, 24)
    header:AddAnchor("TOPLEFT", panel, 0, 0)
    header:Show(true)

    local accent = panel:CreateColorDrawable(UI.colors.gold[1], UI.colors.gold[2],
        UI.colors.gold[3], 0.85, "background")
    accent:SetExtent(4, 24)
    accent:AddAnchor("TOPLEFT", panel, 0, 0)
    accent:Show(true)

    UI.Label(panel, id .. "_title", title or "", 14, 4, w - 28, 16, 12, UI.colors.gold, ALIGN.LEFT)
    panel:Show(true)
    return panel
end

-- UI.Shell(opts) -> a dark settings window with a title bar and a close button.
--
-- opts: id, title, width, height, x, y, onClose, onMoved(x, y)
--
-- Dragged by the TITLE, not the whole window: a full-size drag handle has to be
-- clickable to receive OnDragStart, and it then swallows every click meant for the
-- controls underneath it.
--
-- The drag follows the same contract as the tracker icon: the window is anchored
-- from creation, the anchors are NEVER stripped before StartMoving (that leaves the
-- widget on a different engine mechanism and GetOffset stops round-tripping), the
-- offset is saved raw at DragStop, and it is re-applied immediately so what is on
-- screen IS what was saved.
function UI.Shell(opts)
    opts = opts or {}
    local width = opts.width or 340
    local height = opts.height or 244
    local id = opts.id or "hoahelperWindow"

    local window = api.Interface:CreateEmptyWindow(id)
    if window == nil then return nil end
    window:SetExtent(width, height)
    window:AddAnchor("TOPLEFT", "UIParent", opts.x or 0, opts.y or 0)
    UI.AddBg(window, {0, 0, 0, 0.96})

    local inset = UI.Border()
    local body = window:CreateColorDrawable(UI.colors.dark[1], UI.colors.dark[2],
        UI.colors.dark[3], UI.colors.dark[4], "background")
    body:AddAnchor("TOPLEFT", window, inset, inset)
    body:AddAnchor("BOTTOMRIGHT", window, -inset, -inset)
    body:Show(true)

    local header = window:CreateColorDrawable(UI.colors.header[1], UI.colors.header[2],
        UI.colors.header[3], UI.colors.header[4], "background")
    header:SetExtent(width - 2 * inset, 34)
    header:AddAnchor("TOPLEFT", window, inset, inset)
    header:Show(true)

    -- The title is the drag grip, so it must NOT be click-through
    local title = api.Interface:CreateWidget("label", id .. "_title", window)
    title:SetExtent(width - 120, 18)
    title:AddAnchor("TOPLEFT", window, 16, 8)
    title.style:SetFontSize(14)
    title.style:SetAlign(ALIGN.LEFT)
    UI.SetTextColor(title, UI.colors.gold)
    title:SetText(opts.title or "")

    local function startDrag()
        window:StartMoving()
        if api.Cursor and api.Cursor.ClearCursor then api.Cursor:ClearCursor() end
    end
    local function stopDrag()
        window:StopMovingOrSizing()
        if api.Cursor and api.Cursor.ClearCursor then api.Cursor:ClearCursor() end
        local x, y = window:GetOffset()
        if tonumber(x) and tonumber(y) then
            x, y = math.floor(x), math.floor(y)
            window:RemoveAllAnchors()
            window:AddAnchor("TOPLEFT", "UIParent", x, y)
            if opts.onMoved then opts.onMoved(x, y) end
        end
    end

    if window.EnableDrag then window:EnableDrag(true) end
    if window.RegisterForDrag then window:RegisterForDrag("LeftButton") end
    window:SetHandler("OnDragStart", startDrag)
    window:SetHandler("OnDragStop", stopDrag)
    if title.EnableDrag then title:EnableDrag(true) end
    if title.RegisterForDrag then title:RegisterForDrag("LeftButton") end
    title:SetHandler("OnDragStart", startDrag)
    title:SetHandler("OnDragStop", stopDrag)

    UI.FlatButton(window, id .. "_close", "X", width - 36, 7, 22, 22,
        UI.colors.button, opts.onClose)

    window.title = title
    return window
end

-- Dim attribution at the foot of the window: the house convention, and
-- deliberately not a popup. Takes a string or an array of them, stacked upward
-- from the bottom edge so the first line given reads last.
function UI.Credit(window, lines)
    if window == nil then return nil end
    if type(lines) ~= "table" then lines = {lines} end

    local made = {}
    for i = #lines, 1, -1 do
        local index = #lines - i + 1
        local label = window:CreateChildWidget("label", "hoahelper_credit" .. index, 0, true)
        label:SetExtent(300, 12)
        label:AddAnchor("BOTTOMLEFT", window, 10, -(6 + ((index - 1) * 13)))
        label.style:SetFontSize(10)
        label.style:SetAlign(ALIGN.LEFT)
        UI.SetTextColor(label, UI.colors.credit)
        label:SetText(tostring(lines[i] or ""))
        UI.ClickThrough(label)
        made[index] = label
    end
    return made
end

-- UI.Slider(parent, id, x, y, w, opts) -> control with Update()
--
-- opts: min, max, step, get(), set(v), format(v)
--
-- Not the native slider: W_CTRL's scroll widget renders as a VERTICAL scrollbar
-- and cannot be made to look like a horizontal track, and a free-drag knob inside
-- a drag-anywhere window fights the window move. So: a flat track that takes a
-- click, the wheel, and a pair of steppers.
function UI.Slider(parent, id, x, y, w, opts)
    if parent == nil then return nil end
    opts = opts or {}
    local minValue = tonumber(opts.min) or 0
    local maxValue = tonumber(opts.max) or 100
    local step = tonumber(opts.step) or 1
    local trackW = tonumber(w) or 110
    local trackH = 16
    local stepW, stepH = 22, 18
    -- Captured once: the fill is anchored with this inset at construction and
    -- resized against it in Update, so the two cannot disagree later.
    local inset = UI.Border()
    local control = {}

    local function currentValue()
        local value = opts.get and tonumber(opts.get()) or minValue
        return UI.Clamp(value, minValue, maxValue)
    end

    local function commit(value)
        value = math.floor(UI.Clamp(value, minValue, maxValue) + 0.5)
        if opts.set then opts.set(value) end
        control.Update()
    end

    -- Click-to-set, in ONE coordinate space, with the track reporting its own
    -- position. Both readings are DEVICE pixels: api.Input:GetMousePos() always is,
    -- and a widget's GetEffectiveOffset is its post-scale screen position - the
    -- client's own SaveBound/ApplyLastWindowOffset pair divides that by the UI scale
    -- before re-anchoring, which is what certifies the space. The only conversion is
    -- the track's own width, which is in UI units and multiplied up; the fraction is
    -- then scale-free. This is TrackThatPlease's shape (buff_settings_wnd.lua:1836).
    --
    -- What NOT to do, because it looks reasonable and is wrong: take the window's
    -- offset, add the panel's and the track's, and compare the sum against a mouse
    -- reading divided by the scale. That is three spaces in one expression; they
    -- agree at 100% and nowhere else, and every click lands at one end of the range.
    local function setFromMouse()
        local track = control.track
        if track == nil or track.GetEffectiveOffset == nil then return end
        local mouseX = UI.Try(function() return api.Input:GetMousePos() end)
        if type(mouseX) ~= "number" then return end
        local trackX = track:GetEffectiveOffset()
        if type(trackX) ~= "number" then return end
        local frac = (mouseX - trackX) / math.max(1, trackW * UI.UIScale())
        commit(minValue + UI.Clamp(frac, 0, 1) * (maxValue - minValue))
    end

    -- A button, so the click arrives as OnClick rather than as a drag
    control.track = UI.FlatButton(parent, id .. "_track", "", x, y, trackW, trackH,
        UI.colors.trackBg, setFromMouse)
    -- The wheel needs no position information at all, so it works wherever the
    -- cursor mapping might not.
    control.track:SetHandler("OnWheelUp", function() commit(currentValue() + step) end)
    control.track:SetHandler("OnWheelDown", function() commit(currentValue() - step) end)

    control.fill = control.track:CreateColorDrawable(UI.colors.gold[1], UI.colors.gold[2],
        UI.colors.gold[3], 0.55, "background")
    control.fill:AddAnchor("TOPLEFT", control.track, inset, inset)
    control.fill:SetExtent(inset, math.max(inset, trackH - 2 * inset))
    control.fill:Show(false)

    local valueX = x + trackW + 8
    control.down = UI.FlatButton(parent, id .. "_down", "-", valueX, y - 1, stepW, stepH,
        UI.colors.button, function() commit(currentValue() - step) end)
    control.value = UI.Label(parent, id .. "_value", "", valueX + stepW + 4, y + 1, 42, 14,
        11, UI.colors.white, ALIGN.CENTER)
    control.up = UI.FlatButton(parent, id .. "_up", "+", valueX + stepW + 50, y - 1,
        stepW, stepH, UI.colors.button, function() commit(currentValue() + step) end)

    -- Call from the refresh pass: a slider that is never refreshed shows a stale
    -- value and says nothing about it.
    function control.Update()
        local value = currentValue()
        local span = math.max(1, maxValue - minValue)
        local frac = (value - minValue) / span
        local width = math.floor(frac * (trackW - 2 * inset) + 0.5)
        if width > 0 then
            control.fill:SetExtent(width, math.max(inset, trackH - 2 * inset))
            control.fill:Show(true)
        else
            control.fill:Show(false)
        end
        control.value:SetText(opts.format and opts.format(value) or tostring(value))
    end

    control.Update()
    return control
end

return UI
