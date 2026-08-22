local api = require("api")

-- The shared ESC-menu "Addon Options" panel.
--
-- The convention (Michael's, hence the name) is that whichever addon loads first
-- builds the panel on the system config frame and every later addon just calls
-- AddAddon on it. This module therefore builds it only when it is missing and
-- never restyles one somebody else made - TrackThatPlease deliberately adopts and
-- repaints the panel, and two addons fighting over the look would be worse than
-- either one owning it.
local MichaelClient = {}

local PANEL_TITLE = "Addon Options"

function MichaelClient:initializeMichaelClient()
    local configMenu = ADDON:GetContent(UIC.SYSTEM_CONFIG_FRAME)
    if not configMenu then return nil end

    if configMenu.michaelClient == nil then
        local michaelClient = configMenu:CreateChildWidget("label", "michaelClient", 0, true)
        michaelClient:AddAnchor("TOPLEFT", configMenu, -110, 5)
        michaelClient:SetExtent(110, 28)
        michaelClient:SetText(PANEL_TITLE)
        configMenu.michaelClient = michaelClient
        michaelClient.addons = {}
        michaelClient.addonCount = 0

        michaelClient.bg = michaelClient:CreateNinePartDrawable("ui/common/tab_list.dds", "background")
        michaelClient.bg:SetTextureInfo("bg_quest")
        michaelClient.bg:SetColor(0, 0, 0, 0.5)
        michaelClient.bg:AddAnchor("TOPLEFT", michaelClient, 0, 0)
        michaelClient.bg:AddAnchor("BOTTOMRIGHT", michaelClient, 0, 0)

        function michaelClient:AddAddon(title, callback)
            if self.addons[title] then
                self.addons[title]:SetHandler("OnClick", function() callback() end)
                self.addons[title]:Show(true)
                return
            end
            self.addonCount = self.addonCount + 1
            local addonButton = self:CreateChildWidget("button", "hoahelper_addon_option_" .. tostring(self.addonCount), 0, true)
            addonButton:SetText(title)
            addonButton:AddAnchor("TOPLEFT", self, 5, self.addonCount * 30)
            addonButton:SetExtent(100, 28)
            addonButton:SetHandler("OnClick", function() callback() end)
            addonButton:Show(true)
            self.addons[title] = addonButton

            local currentWidth = self.bg:GetWidth()
            self.bg:SetExtent(currentWidth, self.addonCount * 30)
            self.bg:RemoveAllAnchors()
            self.bg:AddAnchor("TOPLEFT", self, 0, 0)
            self.bg:AddAnchor("BOTTOMRIGHT", self, 0, self.addonCount * 30 + 10)
        end
    end

    return configMenu
end

-- MichaelClient.Register(title, callback) - build-or-join, then add our entry.
function MichaelClient.Register(title, callback)
    local configMenu = MichaelClient:initializeMichaelClient()
    if configMenu == nil then return false end

    local mc = configMenu.michaelClient
    if mc == nil or mc.AddAddon == nil then return false end

    mc:AddAddon(title, callback)
    return true
end

-- Only our own entry is touched: the panel itself belongs to everyone.
function MichaelClient.Unregister(title)
    local ok, configMenu = pcall(function() return ADDON:GetContent(UIC.SYSTEM_CONFIG_FRAME) end)
    if ok and configMenu and configMenu.michaelClient and configMenu.michaelClient.addons then
        local button = configMenu.michaelClient.addons[title]
        if button then
            button:Show(false)
        end
    end
end

return MichaelClient
