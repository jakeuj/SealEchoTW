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

local function ReadSpeed(text)
    if type(text) ~= "string" or not text:find(WEAPON_SPEED or "速度", 1, true) then return end
    local whole, fraction = text:match("(%d+)[.,](%d+)")
    if whole then return tonumber(whole .. "." .. fraction) end
end

local function MainHandSpeed()
    if not GetInventoryItemID or not GetInventoryItemID("player", 16) then return end
    local info = C_TooltipInfo and C_TooltipInfo.GetInventoryItem and C_TooltipInfo.GetInventoryItem("player", 16)
    if info and info.lines then
        for _, line in ipairs(info.lines) do
            local speed = ReadSpeed(line.rightText) or ReadSpeed(line.leftText)
            if speed and speed > 0 and speed <= 10 then return speed end
        end
    end
    local speed = UnitAttackSpeed and UnitAttackSpeed("player")
    local haste = GetMeleeHaste and GetMeleeHaste()
    if speed and haste then return speed * (1 + haste / 100), true end
end

local function WeaponAdvice()
    local speed, estimated = MainHandSpeed()
    if not speed or speed <= 0 or speed > 10 then return end
    speed = math.floor(speed * 10 + 0.5) / 10
    local pair = speed <= 2.5 and "正義 3 → 憤怒 1" or speed <= 3.2 and "正義 2 → 命令 1" or "命令 3 → 正義 1"
    return ("主手速度%s%.1f　建議打法　%s（不會自動套用）"):format(estimated and "約 " or " ", speed, pair)
end

local function TrackWeapon(panel)
    local label = Label(panel, "", 24, -164, "GameFontHighlightSmall")
    local pending, revision = false, 0
    local function Refresh()
        pending = InCombatLockdown()
        if pending then
            label:SetText("離戰後更新主手速度建議。")
            return
        end
        local ok, advice = pcall(WeaponAdvice)
        label:SetText(ok and advice or "暫時無法取得主手武器速度。")
    end
    panel:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    panel:RegisterEvent("PLAYER_REGEN_ENABLED")
    panel:SetScript("OnEvent", function(_, event, slot)
        if event == "PLAYER_REGEN_ENABLED" then
            if pending then Refresh() end
        elseif slot == 16 then
            revision = revision + 1
            local current = revision
            Refresh()
            C_Timer.After(0.5, function()
                if current == revision then Refresh() end
            end)
        end
    end)
    Refresh()
    return Refresh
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

    Label(panel, "切印提示", 24, -16, "GameFontNormalLarge")
    local layout = Dropdown(panel, "懲戒 HUD 模式", -44, {
        { value = "single", label = "一鍵切印" }, { value = "dual", label = "雙格切印" },
    }, function() return config.values.retributionLayout end, config.setLayout)
    local stacks = Dropdown(panel, "回切命令的正義回音", -76, stackOptions,
        function() return config.values.righteousnessStacks end, config.setStacks)
    local style = Dropdown(panel, "切印高亮樣式", -108, styleOptions,
        function() return config.values.highlightStyle end, config.setStyle)
    local status = Label(panel, "", 24, -141, "GameFontNormalSmall")
    local RefreshWeapon = TrackWeapon(panel)

    local dualOptions = CreateFrame("Frame", nil, panel)
    dualOptions:SetAllPoints()
    Label(dualOptions, "雙格快捷鍵文字　留空會自動偵測，只影響顯示。", 24, -189, "GameFontNormalSmall")
    local commandInput, RefreshCommand = BindingRow(dualOptions, config, config.seals[1], -213)
    local righteousnessInput, RefreshRighteousness = BindingRow(dualOptions, config, config.seals[2], -265)
    local singleOptions = CreateFrame("Frame", nil, panel)
    singleOptions:SetAllPoints()
    local binding = Label(singleOptions, "", 24, -192, "GameFontNormal")
    Label(singleOptions, "在「按鍵設定 → 插件」搜尋「懲戒一鍵切印」，可自行綁定 Q。", 24, -218)
    Label(singleOptions, "中央亮起時按一次快捷鍵或點一下。連按可能提早切印。", 24, -244)
    Label(singleOptions, "下方小圖示亮起時，直接左鍵點它補印，再跟著中央提示。", 24, -270)
    Label(singleOptions, "圓點看回音層數，旁邊是回音秒數。聖印細條最後 5 秒轉橘紅。", 24, -296, "GameFontHighlightSmall")

    Label(panel, "HUD 預覽與位置", 24, -324, "GameFontNormalLarge")
    local legend = Label(panel, "", 24, -350, "GameFontHighlightSmall")
    local sample = CreateFrame("Frame", nil, panel)
    sample:SetSize(184, 116)
    sample:SetPoint("TOPLEFT", panel, "TOPLEFT", 24, -384)
    local ShowCommand, ShowRighteousness, protectionSample, singleSample
    local preview = "righteousness"
    local shieldPreview = "active"
    local shieldHints = {
        active = "扇形代表技能冷卻，左下是增益秒數，右上是剩餘次數。",
        cooling = "次數提前耗盡時，圖示反灰，中央數字是冷卻剩餘秒數。",
        ready = "沒有神聖之盾且冷卻結束時，亮青框會提醒你補盾。",
    }
    local function RefreshPreview()
        local protection = config.isProtection()
        if protection and not protectionSample then
            protectionSample = config.createProtectionSample(panel)
            protectionSample:SetAllPoints(sample)
        end
        if protectionSample then protectionSample:SetShown(protection) end
        if protection then
            protectionSample:ShowShield(shieldPreview)
            legend:SetText(shieldHints[shieldPreview])
        else
            legend:SetText("範例中的倒數和層數用於展示。")
        end
        local active = config.isRetribution()
        local single = active and config.values.retributionLayout == "single"
        sample:SetShown(active and not single)
        if single and not singleSample then
            singleSample = config.createSingleSample(panel)
            singleSample.frame:ClearAllPoints()
            singleSample.frame:SetAllPoints(sample)
        end
        if singleSample then singleSample.frame:SetShown(single) end
        if single then
            singleSample.show(preview)
            return
        end
        if not active then return end
        if preview == "manual" then preview = "righteousness" end
        if not ShowCommand then
            ShowCommand = config.createPreviewIcon(sample, 1)
            ShowRighteousness = config.createPreviewIcon(sample, 2)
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
        PreviewButton("預覽補命令", -373, "opener"),
        PreviewButton("預覽切正義", -404, "righteousness"),
        PreviewButton("預覽切回命令", -435, "command"),
        PreviewButton("預覽手動修正", -466, "manual"),
    }
    local function ShieldButton(label, y, state)
        return Button(panel, label, 229, y, 126, function()
            shieldPreview = state
            RefreshPreview()
        end)
    end
    local shieldButtons = {
        ShieldButton("預覽盾生效", -373, "active"),
        ShieldButton("預覽盾耗盡", -404, "cooling"),
        ShieldButton("預覽可補盾", -435, "ready"),
    }

    local move = Button(panel, "移動 HUD", 24, -504, 112, config.move)
    local reset = Button(panel, "還原預設位置", 146, -504, 120, config.resetPosition)
    Label(panel, "離開戰鬥後可以切換版面和調整 HUD 位置。", 24, -535, "GameFontHighlightSmall")

    local minimap = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    minimap:SetSize(24, 24)
    minimap:SetPoint("TOPLEFT", panel, "TOPLEFT", 24, -556)
    local minimapLabel = minimap:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    minimapLabel:SetPoint("LEFT", minimap, "RIGHT", 4, 0)
    minimapLabel:SetText("顯示小地圖圖示")
    minimap:SetScript("OnClick", function(self)
        config.setMinimapShown(self:GetChecked())
    end)

    local function DisplayToggle(x, y, key, label, description)
        local toggle = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        toggle:SetSize(24, 24)
        toggle:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
        local title = toggle:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        title:SetPoint("LEFT", toggle, "RIGHT", 4, 0)
        title:SetText(label)
        toggle:SetScript("OnClick", function(self)
            config.setDisplayOption(key, not not self:GetChecked())
            self:SetChecked(config.values[key] ~= false)
        end)
        toggle:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(label)
            GameTooltip:AddLine(description, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        toggle:SetScript("OnLeave", function(self)
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end)
        return function()
            toggle:SetChecked(config.values[key] ~= false)
            toggle:SetEnabled(config.canEditDisplay())
        end
    end
    local RefreshHammer = DisplayToggle(184, -556, "showHammer", "憤怒之錘提示",
        "所有聖騎士都能用。敵人生命值降到 20% 以下時提示，技能冷卻時隱藏。請用原本的快捷鍵施放。")
    local RefreshFury = DisplayToggle(334, -556, "showFury", "防護補正義之怒",
        "防護模式離戰且缺少正義之怒時，左鍵點圖示補上。進戰時自動隱藏。")
    local RefreshCombatOnly = DisplayToggle(229, -320, "combatOnly", "僅戰鬥中顯示 HUD",
        "取消勾選可讓防護主 HUD 在離戰時常駐。懲戒主 HUD 只在戰鬥中顯示。憤怒之錘和正義之怒各有獨立開關。")

    local function Refresh(resetDraft)
        status:SetText(config.getStatus() or "")
        local single = config.values.retributionLayout == "single"
        layout:SetEnabled(config.canChangeLayout())
        layout:Update()
        dualOptions:SetShown(not single)
        singleOptions:SetShown(single)
        local key = config.getRotationKey()
        binding:SetText("懲戒一鍵切印　" .. (key and key ~= "" and key or "未綁定，可用滑鼠左鍵"))
        stacks:Update()
        style:Update()
        RefreshCommand(resetDraft)
        RefreshRighteousness(resetDraft)
        RefreshPreview()
        local protection = config.isProtection()
        for index, button in ipairs(previewButtons) do
            button:SetShown(not protection and (index ~= 4 or single))
            button:SetEnabled(config.isRetribution())
        end
        for _, button in ipairs(shieldButtons) do button:SetShown(protection) end
        local canMove = config.canMove()
        move:SetEnabled(canMove)
        reset:SetEnabled(canMove)
        minimap:SetChecked(not config.values.minimap.hidden)
        RefreshHammer()
        RefreshFury()
        RefreshCombatOnly()
    end
    local function OnShow()
        RefreshWeapon()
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
