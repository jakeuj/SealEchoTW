local _, addon = ...
if not addon.isPaladin then return end
local defaultAngle = 45

local function OpenQuickSettings(owner, config)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        config.openSettings()
        return
    end

    MenuUtil.CreateContextMenu(owner, function(_, menu)
        menu:CreateTitle("回切命令的正義回音")
        local function IsCurrentThreshold(value)
            return config.values.righteousnessStacks == value
        end
        for stacks = 1, config.maxStacks do
            menu:CreateRadio(("%d 層"):format(stacks), IsCurrentThreshold, config.setStacks, stacks)
        end

        menu:CreateDivider()
        local styles = menu:CreateButton("切印高亮樣式")
        local function IsCurrentStyle(value)
            return config.values.highlightStyle == value
        end
        for _, style in ipairs(config.styles) do
            styles:CreateRadio(style.label, IsCurrentStyle, config.setStyle, style.id)
        end
    end)
end

function addon.RegisterMinimap(config)
    local map = Minimap
    if not map then return end

    local position = config.values.minimap
    local button = CreateFrame("Button", "SealEchoTWMinimapButton", map)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(map:GetFrameLevel() + 8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(20, 20)
    background:SetPoint("TOPLEFT", 7, -5)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 7, -5)
    icon:SetTexture(config.getMinimapIcon())
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    local dragAngle, dragged
    local function PlaceButton()
        local angle = dragAngle or position.angle
        if type(angle) ~= "number" or not (angle >= 0 and angle < 360) then angle = defaultAngle end

        local radians = math.rad(angle)
        local x, y = math.cos(radians), math.sin(radians)
        local margin = 8
        if GetMinimapShape and GetMinimapShape() == "SQUARE" then
            local edge = math.max(math.abs(x), math.abs(y))
            x, y = x / edge, y / edge
            margin = 4
        end
        local width = map:GetWidth() / 2 + margin
        local height = map:GetHeight() / 2 + margin
        button:ClearAllPoints()
        button:SetPoint("CENTER", map, "CENTER", x * width, y * height)
    end

    local function UpdateDragPosition()
        local centerX, centerY = map:GetCenter()
        if not centerX or not centerY then return end

        local cursorX, cursorY = GetCursorPosition()
        local scale = map:GetEffectiveScale()
        local x, y = cursorX / scale - centerX, cursorY / scale - centerY
        if x == 0 and y == 0 then return end
        dragAngle = math.deg(math.atan2(y, x)) % 360
        PlaceButton()
    end

    local function StopDragging()
        button:SetScript("OnUpdate", nil)
        if dragAngle then
            position.angle = dragAngle
            dragAngle = nil
        end
    end

    local function HideTooltip(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end

    button:SetScript("OnEnter", function(self)
        if self:GetScript("OnUpdate") then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("台服聖印回音提示")
        if config.isProtection() then
            GameTooltip:AddLine("防護模式・點一下開設定")
        else
            GameTooltip:AddDoubleLine("回切門檻", ("%d 層"):format(config.values.righteousnessStacks))
            for _, style in ipairs(config.styles) do
                if style.id == config.values.highlightStyle then
                    GameTooltip:AddDoubleLine("切印高亮", style.label)
                    break
                end
            end
            GameTooltip:AddLine("左鍵開設定・右鍵快速設定")
        end
        GameTooltip:AddLine("按住左鍵拖曳圖示")
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", HideTooltip)
    button:SetScript("OnMouseDown", function() dragged = false end)
    button:SetScript("OnDragStart", function(self)
        dragged = true
        HideTooltip(self)
        self:SetScript("OnUpdate", UpdateDragPosition)
        UpdateDragPosition()
    end)
    button:SetScript("OnDragStop", function(self)
        if not self:GetScript("OnUpdate") then return end
        UpdateDragPosition()
        StopDragging()
    end)
    button:SetScript("OnClick", function(self, mouseButton)
        if dragged then return end
        HideTooltip(self)
        if mouseButton == "RightButton" and config.isRetribution() then
            OpenQuickSettings(self, config)
        else
            config.openSettings()
        end
    end)
    button:SetScript("OnShow", PlaceButton)
    button:SetScript("OnHide", function(self)
        StopDragging()
        HideTooltip(self)
    end)
    map:HookScript("OnSizeChanged", function()
        if config.isActive() then PlaceButton() end
    end)

    local function UpdateVisibility()
        button:SetShown(config.isActive() and not position.hidden)
    end
    PlaceButton()
    UpdateVisibility()
    return UpdateVisibility
end
