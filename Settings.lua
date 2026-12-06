local _, addon = ...
if not addon.isPaladin then return end

local function Label(parent, text, x, y, font)
    local label = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlight")
    label:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    label:SetText(text)
    return label
end

local function Button(parent, text, x, y, width, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    button:SetSize(width, 24)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

local function Dropdown(panel, label, y, options, getValue, setValue)
    Label(panel, label, 24, y - 5)
    local dropdown = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    dropdown:SetPoint("TOPLEFT", panel, "TOPLEFT", 180, y)
    dropdown:SetWidth(170)
    dropdown:SetupMenu(function(_, menu)
        for _, option in ipairs(options) do
            menu:CreateRadio(option.label, function(value) return getValue() == value end, setValue, option.value)
        end
    end)
    return dropdown
end

local function BindingRow(panel, config, seal, y)
    Label(panel, seal.name, 24, y - 5)
    local input = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    input:SetPoint("TOPLEFT", panel, "TOPLEFT", 180, y)
    input:SetSize(158, 24)
    input:SetAutoFocus(false)

    local current = Label(panel, "", 180, y - 30, "GameFontHighlightSmall")
    current:SetWidth(410)
    current:SetJustifyH("LEFT")
    current:SetWordWrap(false)

    local savedLabel
    local function Refresh(resetDraft)
        local label = config.values[seal.key] or ""
        if resetDraft or label ~= savedLabel then
            savedLabel = label
            input:SetText(label)
        end
        if config.isRetribution() then
            current:SetText("目前顯示 " .. (seal.bindingLabel or "未綁定"))
        else
            current:SetText(label ~= "" and ("啟用後顯示 " .. label) or "啟用後自動偵測")
        end
    end

    local function SetLabel(label)
        config.setBinding(seal.key, label)
        Refresh(true)
        input:ClearFocus()
    end
    local function Apply()
        SetLabel(input:GetText())
    end
    input:SetScript("OnEnterPressed", Apply)
    input:SetScript("OnEscapePressed", function()
        Refresh(true)
        input:ClearFocus()
    end)
    Button(panel, "套用", 349, y, 64, Apply)
    Button(panel, "恢復自動偵測", 420, y, 120, function() SetLabel(nil) end)

    return input, Refresh
end

function addon.RegisterSettings(config)
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory
        and Settings.OpenToCategory) then return end

    local panel = CreateFrame("Frame")
    panel:Hide()

    local stackOptions, styleOptions = {}, {}
    for stacks = 1, config.maxStacks do
        stackOptions[stacks] = { value = stacks, label = ("%d 層"):format(stacks) }
    end
    for _, style in ipairs(config.styles) do
        styleOptions[#styleOptions + 1] = { value = style.id, label = style.label }
    end

    Label(panel, "切印提示", 24, -22, "GameFontNormalLarge")
    local stacks = Dropdown(panel, "回切命令的正義回音", -54, stackOptions,
        function() return config.values.righteousnessStacks end, config.setStacks)
    local style = Dropdown(panel, "切印高亮樣式", -88, styleOptions,
        function() return config.values.highlightStyle end, config.setStyle)
    local status = Label(panel, "", 24, -120, "GameFontNormalSmall")

    Label(panel, "快捷鍵文字", 24, -142, "GameFontNormalLarge")
    Label(panel, "留空會使用自動偵測。此設定只改 HUD 顯示的文字。", 24, -169, "GameFontHighlightSmall")
    local commandInput, RefreshCommand = BindingRow(panel, config, config.seals[1], -199)
    local righteousnessInput, RefreshRighteousness = BindingRow(panel, config, config.seals[2], -254)

    Label(panel, "HUD 預覽與位置", 24, -324, "GameFontNormalLarge")
    Label(panel, "範例中的倒數和層數用於展示。", 24, -350, "GameFontHighlightSmall")
    local sample = CreateFrame("Frame", nil, panel)
    sample:SetSize(184, 84)
    sample:SetPoint("TOPLEFT", panel, "TOPLEFT", 24, -398)
    local ShowCommand, ShowRighteousness, protectionSample
    local preview = "righteousness"
    local function RefreshPreview()
        local protection = config.isProtection()
        if protection and not protectionSample then
            protectionSample = config.createProtectionSample(panel)
            protectionSample:SetAllPoints(sample)
        end
        if protectionSample then protectionSample:SetShown(protection) end
        local active = config.isRetribution()
        sample:SetShown(active)
        if not active then return end
        if not ShowCommand then
            ShowCommand = config.createPreviewIcon(sample, config.seals[1], -45)
            ShowRighteousness = config.createPreviewIcon(sample, config.seals[2], 45)
        end
        local values = config.values
        local switchToRighteousness = preview == "righteousness"
        local switchToCommand = preview == "command"
        ShowCommand(values.highlightStyle, switchToCommand, switchToRighteousness and config.maxStacks or nil,
            preview == "opener")
        ShowRighteousness(values.highlightStyle, switchToRighteousness, switchToCommand and values.righteousnessStacks or nil)
    end
    local function PreviewButton(label, y, mode)
        return Button(panel, label, 229, y, 126, function()
            preview = mode
            RefreshPreview()
        end)
    end
    local previewButtons = {
        PreviewButton("預覽補命令", -379, "opener"),
        PreviewButton("預覽切正義", -412, "righteousness"),
        PreviewButton("預覽切回命令", -445, "command"),
    }

    local move = Button(panel, "移動 HUD", 24, -489, 112, config.move)
    local reset = Button(panel, "還原預設位置", 146, -489, 120, config.resetPosition)
    Label(panel, "離開戰鬥後可以調整 HUD 位置。", 24, -523, "GameFontHighlightSmall")

    local minimap = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    minimap:SetSize(24, 24)
    minimap:SetPoint("TOPLEFT", panel, "TOPLEFT", 24, -550)
    local minimapLabel = minimap:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    minimapLabel:SetPoint("LEFT", minimap, "RIGHT", 4, 0)
    minimapLabel:SetText("顯示小地圖圖示")
    minimap:SetScript("OnClick", function(self)
        config.setMinimapShown(self:GetChecked())
    end)

    local function Refresh(resetDraft)
        status:SetText(config.getStatus() or "")
        stacks:Update()
        style:Update()
        RefreshCommand(resetDraft)
        RefreshRighteousness(resetDraft)
        RefreshPreview()
        for _, button in ipairs(previewButtons) do button:SetEnabled(config.isRetribution()) end
        local canMove = config.canMove()
        move:SetEnabled(canMove)
        reset:SetEnabled(canMove)
        minimap:SetChecked(not config.values.minimap.hidden)
    end
    local function OnShow()
        Refresh(true)
    end
    panel:SetScript("OnShow", OnShow)
    panel.OnRefresh = OnShow
    panel:SetScript("OnHide", function()
        commandInput:ClearFocus()
        righteousnessInput:ClearFocus()
    end)

    local category = Settings.RegisterCanvasLayoutCategory(panel, "台服聖印回音提示")
    Settings.RegisterAddOnCategory(category)
    return category, function()
        if panel:IsVisible() then Refresh(false) end
    end
end
