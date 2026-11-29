local api = require("api")
local CreateCheckButton 
local CreateSlider 
-- First up is the addon definition!
-- This information is shown in the Addon Manager.
-- You also specify "unload" which is the function called when unloading your addon.
local hoa_addon = {
  name = "HoA Helper",
  author = "Delarme",
  desc = "Staff Tracker",
  version = "0.3.1"
}

ICON_SIZE = {
  SOCKET = 18,
  BUFF = 24,
  APPELLAITON = 30,
  AUCTION = 35,
  DEFAULT = 42,
  LARGE = 48,
  XLARGE = 50,
  SLAVE = 52
}

--Note, Hyu HoA group was sacrificed to the instance gods RIP Hyu, Elzo, Egress, Waifublaster

local staffrechargetime = 5000
local staffdisappeartime = 10000
local staffbuffid = 15404
--local staffbuffid = 127 -- for testing
local helper
local step = 0
local timerms = 0
local uiScale = 1
local settings
local SettingsFrame

local dungeonChannel = "Heart of Ayanad"
local timerstarted = false

local function StopTimerEvent()
    if timerstarted == true then
        timerstarted = false
        helper:ReleaseHandler("OnUpdate")
    end
end

local function OnUpdate(dt)
  helper:CheckIfRescaled()
  local currtime = api.Time:GetUiMsec() + 0
  local remainingtime = (timerms - currtime)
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
    helper:Show(false)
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
  for i = 1, buffCount do 
    local buff = api.Unit:UnitBuff("player", i)
    if buff.buff_id == staffbuffid then
      helper:Show(true)
      helper.childIcon:Show(true)
      helper.childIconRecharge:Show(false)
      timerms = buff.timeLeft + api.Time:GetUiMsec()
      if timerstarted == false then
          StartTimerEvent()
      end
      step = 0
    end
  end
end

local function CheckIfStaffDrop()
  if step ~= 0 then
    return
  end

  local buffCount = api.Unit:UnitBuffCount("player")

  for i=1, buffCount do
    local buff = api.Unit:UnitBuff("player", i)
    if buff.buff_id == staffbuffid then
      return
    end
  end

  step = 1
  helper.childIcon:Show(false)
  helper.childIconRecharge:Show(true)
  timerms = staffrechargetime + api.Time:GetUiMsec()
end

local function RefreshBuffs(action)
  if action == "create" then
    CheckStaffBuff()
    return
  end
  CheckIfStaffDrop()
end

local function ProcessBuff(action, target)
  if target == "character" then
     RefreshBuffs(action)
  end
end

local function OnEvent(this, event, ...)
  if event == "BUFF_UPDATE" then
    ProcessBuff(...)
  end 
end

local FILE = "hoahelper\\.data\\_global.lua"

local function LoadDefaults()
  local settingsdata = {}
  settingsdata.x = 0
  settingsdata.y = 250
  settingsdata.iconSize = ICON_SIZE.DEFAULT
  settingsdata.fontsize = FONT_SIZE.LARGE
  settingsdata.anchor = "TOP"
  settingsdata.movable = false
  return settingsdata
end

local function LoadFile()
	return api.File:Read(FILE)
end

local function LoadData()
  local res, settingsdata = pcall(LoadFile)
  if res == true then
    if settingsdata ~= nil then
      return settingsdata
    end
    return LoadDefaults()	
  end
  api.Log:Err(settingsdata)
  return LoadDefaults()
end

local function SaveData(settings)
	api.File:Write(FILE, settings)
end


local function CreateSliderControl(parent, attach, x, y, name, labeltext, initial, min, max)
  local label = parent:CreateChildWidget("label", name .. "Label", 0, true)
  label:SetHeight(FONT_SIZE.LARGE)
  label:SetAutoResize(true)
  label:AddAnchor("TOPLEFT", parent, attach, x, y)
  label:SetText(labeltext)
  label.style:SetFontSize(FONT_SIZE.LARGE)
  ApplyTextColor(label, FONT_COLOR.DEFAULT)

  local scroll = CreateSlider(name .. "Scroll", label)
  scroll:SetStep(1)
  scroll:SetMinMaxValues(min, max)
  scroll:SetInitialValue(initial, false)
  scroll:UseWheel()
  scroll:AddAnchor("TOPLEFT", label, "BOTTOMLEFT", 0, 7)
  scroll:AddAnchor("RIGHT", parent, -15, 0)
  

  local SettingLabel = scroll:CreateChildWidget("label", "Label", 0, true)
  SettingLabel:SetExtent(30, 20)
  SettingLabel:AddAnchor("LEFT", label, "RIGHT", 7, 0)
  SettingLabel.style:SetAlign(ALIGN_CENTER)
  ApplyTextColor(SettingLabel, FONT_COLOR.BLUE)
  local bg = SettingLabel:CreateImageDrawable(TEXTURE_PATH.MONEY_WINDOW, "background")
  bg:SetCoords(0, 0, 190, 29)
  bg:AddAnchor("TOPLEFT", SettingLabel, -3, -6)
  bg:AddAnchor("BOTTOMRIGHT", SettingLabel, 5, 6)
  SettingLabel.bg = bg
  
  str = string.format("%d", initial)
  SettingLabel:SetText(tostring(str))

  return scroll
end

local function CreateCheckboxControl(parent, anchor, x, y, name, labeltext, buttonx, value)

  local label = parent:CreateChildWidget("label", name .. "Label", 0, true)
  label:AddAnchor(anchor, parent, x, y)
  label:SetText(labeltext)
  label:SetHeight(FONT_SIZE.LARGE)
  label.style:SetFontSize(FONT_SIZE.LARGE)
  label.style:SetAlign(3)
  ApplyTextColor(label, FONT_COLOR.DEFAULT)

  local check = CreateCheckButton(name .. "CheckButton", parent, nil)
  check:AddAnchor("RIGHT", label, buttonx, 0)
  check:SetButtonStyle("default")
  check:Show(true)
  check:SetChecked(value)

  return check
end

local function CreateViewOfSettingsFrame()
  local w = api.Interface:CreateWindow("HelperSettingsWnd", "HoA Helper Settings", 600, 300)
  w:SetTitle("Settings")
  w:AddAnchor("CENTER", "UIParent", 0, 0)
  w:SetCloseOnEscape(true)

  local closeButton = w:CreateChildWidget("button", "closeButton", 0, false)
  closeButton:SetText("Save")
  closeButton:AddAnchor("BOTTOM", w, -45, -10)
  ApplyButtonSkin(closeButton, BUTTON_BASIC.DEFAULT)

  w.closeButton = closeButton


  w.preview = CreateItemIconButton("Item", w)
  w.preview:Clickable(false)
  F_SLOT.ApplySlotSkin(w.preview, w.preview.back, SLOT_STYLE.BUFF)
  F_SLOT.SetIconBackGround(w.preview, "Game\\ui\\icon\\quest/icon_item_quest219.dds")
  w.preview:AddAnchor("BOTTOMRIGHT", w, -10, -10)
  w.preview:SetExtent(settings.iconSize * uiScale, settings.iconSize * uiScale)

  w.preview.timerLabel = w.preview:CreateChildWidget("label", "previewtimerLabel", 0, true)
  w.preview.timerLabel.style:SetShadow(true)
  w.preview.timerLabel.style:SetAlign(ALIGN.RIGHT)
  w.preview.timerLabel.style:SetFontSize(settings.fontsize * uiScale)
  w.preview.timerLabel:SetText("10")
  w.preview.timerLabel:AddAnchor("BOTTOMRIGHT", w.preview, "BOTTOMRIGHT", -4 * uiScale, -((settings.fontsize / 2) * uiScale) - 2)
  w.preview.timerLabel:Clickable(false)


  w.SizeScroll = CreateSliderControl(w, "TOPLEFT", 15, 40, "Size", "Size", settings.iconSize, 20, 160)
  w.TextSizeScroll = CreateSliderControl(w.SizeScroll, "BOTTOMLEFT", 0, 0, "TextSize", "Font Size", settings.fontsize, 10, 110)
  w.Lock = CreateCheckboxControl(w.TextSizeScroll, "TOPLEFT", 0, FONT_SIZE.LARGE + 15, "LockHelper", "Moveable", 100, settings.movable)


  function w.SizeScroll:OnSliderChanged(arg)
    local value = w.SizeScroll:GetValue() or 0
    local str = string.format("%d", value)
    w.SizeScroll.Label:SetText(tostring(str))
    settings.iconSize = value
    w.preview:SetExtent(value * uiScale, value * uiScale)
  end

  function w.TextSizeScroll:OnSliderChanged(arg)
    local value = w.TextSizeScroll:GetValue() or 0
    local str = string.format("%d", value)
    w.TextSizeScroll.Label:SetText(tostring(str))
    settings.fontsize = value
    w.preview.timerLabel.style:SetFontSize(value * uiScale)
    w.preview.timerLabel:RemoveAllAnchors()
    w.preview.timerLabel:AddAnchor("BOTTOMRIGHT", w.preview, "BOTTOMRIGHT", -4 * uiScale, -((settings.fontsize / 2) * uiScale) - 2)
  end

  function w.Lock:OnCheckChanged()
    local checked = w.Lock:GetChecked()
    settings.movable = checked
    helper:Clickable(checked)
  end  

  function w:OnClose()
    w:Show(false)
    helper:SetSize(settings.iconSize, settings.fontsize)
    SaveData(settings)
  end
  w.closeButton:SetHandler("OnClick", w.OnClose)
  w.SizeScroll:SetHandler("OnSliderChanged", w.SizeScroll.OnSliderChanged)
  w.TextSizeScroll:SetHandler("OnSliderChanged", w.TextSizeScroll.OnSliderChanged)
  w.Lock:SetHandler("OnCheckChanged", w.Lock.OnCheckChanged)
  return w
end

local function ShowSettings()
  SettingsFrame:Show(true)
end

-- The Load Function is called as soon as the game loads its UI. Use it to initialize anything you need!
local function Load() 
  api.Log:Info("Loading hoa helper...")
  CreateCheckButton = api._Library.UI.CreateCheckButton
  CreateSlider = api._Library.UI.CreateSlider

  helper = api.Interface:CreateEmptyWindow("Staff Tracker", "UIParent")

  function helper:CheckMove()
    if self:CheckOutOfScreen() then
      self:RemoveAllAnchors()
      local x, y = self:CorrectOffsetByScreen()
      self:AddAnchor("TOPLEFT", "UIParent", x / uiScale, y / uiScale)
    end
  end

  function helper:Save()
    local x, y = helper:GetOffset()
    settings.x = x
    settings.y = y
    settings.anchor = "TOPLEFT"
    SaveData(settings)
  end

  function helper:CheckIfRescaled()
    local sc = api.Interface:GetUIScale()
    if sc ~= uiScale then
      helper:CheckMove()
      helper:Save()
    end
  end
  settings = LoadData()
  SettingsFrame = CreateViewOfSettingsFrame()
  uiScale = api.Interface:GetUIScale()
  helper:AddAnchor(settings.anchor, "UIParent", settings.x * uiScale, settings.y * uiScale)
  helper:Clickable(settings.movable)
  helper:SetExtent(settings.iconSize * uiScale, settings.iconSize * uiScale)
  helper:CheckMove()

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
  helper.timerLabel.style:SetShadow(true)
  helper.timerLabel.style:SetAlign(ALIGN.RIGHT)
  helper.timerLabel.style:SetFontSize(4 * uiScale)
  helper.timerLabel:SetText("10")
 
  helper.timerLabel:Clickable(false)

  helper:SetHandler("OnEvent", OnEvent)
  helper:RegisterEvent("BUFF_UPDATE")

  function helper:SetSize(size, fontsize)
    local side = size * uiScale
    helper:SetExtent(side, side)
    helper.childIcon:SetExtent(side, side)
    helper.childIconRecharge:SetExtent(side, side)
    helper.timerLabel.style:SetFontSize(fontsize * uiScale)
    helper.timerLabel:RemoveAllAnchors()
    helper.timerLabel:AddAnchor("BOTTOMRIGHT", helper, "BOTTOMRIGHT", -4 * uiScale, -((uiScale * (fontsize / 2)) + 2))
  end
  helper:SetSize(settings.iconSize, settings.fontsize)

  function helper:OnDragStart(arg)
    if api.Input:IsShiftKeyDown() then
      helper:StartMoving()
      api.Cursor:ClearCursor()
      api.Cursor:SetCursorImage(CURSOR_PATH.MOVE, 0, 0)
    end
  end

  function helper:OnDragStop()
    helper:StopMovingOrSizing()
    api.Cursor:ClearCursor()
    helper:CheckMove()
    helper:Save()
  end

  helper:SetHandler("OnDragStart", helper.OnDragStart)
  helper:SetHandler("OnDragStop", helper.OnDragStop)
  if helper.EnableDrag ~= nil then
    helper:EnableDrag(true)
  end
  helper:Show(false)
  --optionally attach to ESCMenu
  if ESCMenu then
    ESCMenu:RegisterAddonBtn("HoA Helper", ShowSettings, "Combat", "optimizer")
  end

end

-- Unload is called when addons are reloaded.
-- Here you want to destroy your windows and do other tasks you find useful.
local function Unload()
  if helper ~= nil then
    StopTimerEvent()
    helper:Show(false)
    helper:ReleaseHandler("OnEvent")
    helper:ReleaseHandler("OnDragStart") 
    helper:ReleaseHandler("OnDragStop")
    helper = nil
  end
  if SettingsFrame ~= nil then
    SettingsFrame:Show(false)
    SettingsFrame = nil
  end
end

-- Here we make sure to bind the functions we defined to our addon. This is how the game knows what function to use!
hoa_addon.OnLoad = Load
hoa_addon.OnUnload = Unload
hoa_addon.OnSettingToggle = ShowSettings

return hoa_addon
