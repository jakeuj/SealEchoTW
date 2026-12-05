local _, class = UnitClass("player")
if class ~= "PALADIN" then return end

local command = {
    key = "command", name = "命令聖印", echo = 1311703,
    ranks = { 20375, 20915, 20918, 20919, 20920 },
    fallbackIcon = "Interface\\Icons\\Ability_Warrior_InnerRage",
}
local righteousness = {
    key = "righteousness", name = "正義聖印", echo = 1311704,
    ranks = { 20154, 21084, 20287, 20288, 20289, 20290, 20291, 20292, 20293 },
    fallbackIcon = "Interface\\Icons\\Ability_ThunderBolt",
}
local seals = { command, righteousness }
local sealBySpell = {}
for _, spellID in ipairs({
    1311649, 1311656, 20163, 20419, 20420, 20421, 20422, 20423, -- 憤怒
    20164, -- 公正
    20165, 20347, 20348, 20349, -- 光明
    20166, 20356, 20357, -- 智慧
    21082, 20162, 20305, 20306, 20307, 20308, -- 十字軍
}) do
    sealBySpell[spellID] = false
end
for _, seal in ipairs(seals) do
    for _, spellID in ipairs(seal.ranks) do
        sealBySpell[spellID] = seal
    end
end

local bars = {
    "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
    "MultiBarRightButton", "MultiBarLeftButton", "MultiBar5Button",
    "MultiBar6Button", "MultiBar7Button",
}
local talentID = 1310735
local iconSize = 44
local glowSize = 80
local glowTexture = "Interface\\Buttons\\UI-ActionButton-Border"
local settings, activeSeal, activeUntil, preview, moving
local talented, nativeReady, nativeFailed, bindingsQueued
local carriedCommandEchoUntil, waitingForRighteousnessHit
local inCombat = false

local hud = CreateFrame("Frame", nil, UIParent)
hud:SetSize(180, 78)
hud:SetFrameStrata("MEDIUM")
hud:SetMovable(true)
hud:SetClampedToScreen(true)
hud:RegisterForDrag("LeftButton")
hud:Hide()

local moveBackground = hud:CreateTexture(nil, "BACKGROUND")
moveBackground:SetAllPoints()
moveBackground:SetColorTexture(0.06, 0.08, 0.10, 0.88)
moveBackground:Hide()

local function SetGlowTexture(texture)
    texture:SetTexture(glowTexture)
    texture:SetBlendMode("ADD")
    texture:SetVertexColor(1, 0.83, 0.38)
end

local function CreateIcon(seal, x)
    local tile = CreateFrame("Frame", nil, hud)
    tile:SetSize(84, 78)
    tile:SetPoint("TOP", hud, "TOP", x, 0)

    local iconFrame = CreateFrame("Frame", nil, tile)
    iconFrame:SetSize(iconSize, iconSize)
    iconFrame:SetPoint("TOP", tile, "TOP", 0, -3)
    local border = iconFrame:CreateTexture(nil, "BACKGROUND")
    border:SetPoint("TOPLEFT", -1, 1)
    border:SetPoint("BOTTOMRIGHT", 1, -1)
    border:SetColorTexture(0.36, 0.30, 0.20, 1)
    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture(C_Spell.GetSpellTexture(seal.ranks[1]) or seal.fallbackIcon)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    local name = tile:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    name:SetPoint("TOP", iconFrame, "BOTTOM", 0, -4)
    name:SetText(seal.name)

    local binding = tile:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    binding:SetPoint("TOP", name, "BOTTOM", 0, -2)
    binding:SetWidth(84)
    binding:SetWordWrap(false)

    local directGlow = iconFrame:CreateTexture(nil, "OVERLAY")
    directGlow:SetPoint("CENTER")
    directGlow:SetSize(glowSize, glowSize)
    SetGlowTexture(directGlow)
    directGlow:Hide()

    local cue = CreateFrame("Frame", nil, iconFrame)
    cue:SetAllPoints()
    cue:SetAlpha(0)

    seal.binding = binding
    seal.directGlow = directGlow
    seal.cue = cue
end

CreateIcon(command, -45)
CreateIcon(righteousness, 45)

local function Safe(value)
    return not issecretvalue or not issecretvalue(value)
end

local function RefreshBindings()
    bindingsQueued = nil
    local found = {}
    for _, prefix in ipairs(bars) do
        for index = 1, 12 do
            local buttonName = prefix .. index
            local button = _G[buttonName]
            local slot = button and button.action
            if Safe(slot) and type(slot) == "number" and slot > 0 then
                local kind, spellID = GetActionInfo(slot)
                if Safe(kind) and Safe(spellID) and kind == "spell" then
                    local seal = sealBySpell[spellID]
                    if seal and not found[seal] then
                        local key = (button.bindingAction and GetBindingKey(button.bindingAction))
                            or GetBindingKey("CLICK " .. buttonName .. ":LeftButton")
                        if key then found[seal] = GetBindingText(key, 1) end
                    end
                end
            end
        end
    end
    for _, seal in ipairs(seals) do
        seal.binding:SetText(settings[seal.key] or found[seal] or "未綁定")
    end
end

local function QueueBindings()
    -- 等快捷列先套用新頁面的動作，再讀按鈕的 action 欄位。
    if bindingsQueued then return end
    bindingsQueued = true
    C_Timer.After(0, RefreshBindings)
end

local function Render()
    hud:SetShown(not not (moving or preview or (talented and nativeReady and inCombat)))
    local carriedFullEcho = carriedCommandEchoUntil and carriedCommandEchoUntil > GetTime()
    local canSwitchToRighteousness = activeSeal == command or (not activeSeal and carriedFullEcho)
    local waitingForHit = activeSeal == righteousness and (waitingForRighteousnessHit or carriedFullEcho)
    local startWithCommand = inCombat and not canSwitchToRighteousness and not waitingForHit

    command.cue:SetAlpha(not preview and waitingForHit and 1 or 0)
    righteousness.cue:SetAlpha(not preview and canSwitchToRighteousness and 1 or 0)
    command.directGlow:SetShown(preview == command or (not preview and startWithCommand))
    righteousness.directGlow:SetShown(preview == righteousness)
end

local function SetActiveSeal(seal, expiration)
    if activeSeal == seal and activeUntil == expiration then return end
    activeSeal, activeUntil = seal, expiration
    if expiration then
        C_Timer.After(math.max(0, expiration - GetTime()), function()
            if activeSeal == seal and activeUntil == expiration then
                SetActiveSeal(nil, nil)
                Render()
            end
        end)
    end
end

local function ReadActiveSeal()
    for _, seal in ipairs(seals) do
        for _, spellID in ipairs(seal.ranks) do
            local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
            if not ok or not Safe(aura) then return end
            if aura then
                local expiration = aura.expirationTime
                if Safe(expiration) and expiration and expiration > GetTime() then
                    SetActiveSeal(seal, expiration)
                end
                return
            end
        end
    end
    SetActiveSeal(nil, nil)
end

local function RefreshAuras()
    if inCombat or InCombatLockdown() then return end

    -- 用離戰時讀到的三層回音銜接下一場，戰鬥中的亮燈仍由原生增益元件處理。
    local ok, echo = pcall(C_UnitAuras.GetPlayerAuraBySpellID, command.echo)
    if ok and Safe(echo) then
        local expiration
        if echo and Safe(echo.applications) and Safe(echo.expirationTime)
            and echo.applications == 3 and echo.expirationTime and echo.expirationTime > GetTime() then
            expiration = echo.expirationTime
        end
        if carriedCommandEchoUntil ~= expiration then
            carriedCommandEchoUntil = expiration
            if expiration then
                C_Timer.After(expiration - GetTime(), function()
                    if carriedCommandEchoUntil == expiration then
                        carriedCommandEchoUntil = nil
                        Render()
                    end
                end)
            end
        end
    end

    waitingForRighteousnessHit = false
    ReadActiveSeal()
end

local function CreateAuraCue(parent, echoID, minimumStacks)
    -- 由客戶端篩選玩家增益並繪製提示。插件不讀取戰鬥中的回音層數。
    local display = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
    display:SetPoint("TOPLEFT")
    display:SetEnabled(false)
    display:SetAuraProcessingPolicy(CustomAuraContainerAuraProcessingPolicy.None)
    display:SetUnit("player")
    display:AddAuraSlot("Echo", "HELPFUL", {
        candidateFilters = { includeSpellIDs = { [echoID] = true } },
        initializeFrame = function(button)
            button:SetSize(iconSize, iconSize)
            button:SetPoint("CENTER", parent, "CENTER")
            local glow = CreateFrame("StatusBar", nil, button)
            glow:SetSize(glowSize, glowSize)
            glow:SetPoint("CENTER")
            glow:SetStatusBarTexture(glowTexture)
            SetGlowTexture(glow:GetStatusBarTexture())
            button:SetApplicationBar(glow, {
                minApplications = minimumStacks - 1, maxApplications = minimumStacks,
            })
        end,
    })
    display:SetAuraSlotEnabled("Echo", true)
    display:SetEnabled(true)
end

local function RefreshTalent()
    talented = IsPlayerSpell(talentID) or (IsSpellKnown and IsSpellKnown(talentID))
    if talented and not nativeReady and not nativeFailed and not inCombat and not InCombatLockdown() then
        local ok, failure = pcall(function()
            CreateAuraCue(righteousness.cue, command.echo, 3)
            CreateAuraCue(command.cue, righteousness.echo, 1)
        end)
        nativeReady, nativeFailed = ok, not ok
        if nativeFailed then
            print("聖印回音提示：原生增益顯示初始化失敗。", failure)
        end
    end
    if talented then RefreshAuras() end
    Render()
end

local function RestorePosition()
    hud:ClearAllPoints()
    hud:SetPoint("CENTER", UIParent, "CENTER", settings.x or 0, settings.y or -136)
end

local function SavePosition()
    hud:StopMovingOrSizing()
    local x, y = hud:GetCenter()
    local centerX, centerY = UIParent:GetCenter()
    if x and y and centerX and centerY then
        settings.x, settings.y = x - centerX, y - centerY
        RestorePosition()
    end
end

local function StopEditing()
    if moving then SavePosition() end
    moving, preview = nil, nil
    moveBackground:Hide()
    hud:EnableMouse(false)
end

hud:SetScript("OnDragStart", function(self)
    if moving then self:StartMoving() end
end)
hud:SetScript("OnDragStop", SavePosition)
hud:EnableMouse(false)

SLASH_SEALECHOTW1 = "/sealecho"
SlashCmdList.SEALECHOTW = function(message)
    local operation, rest = message:match("^%s*(%S*)%s*(.-)%s*$")
    if operation == "preview" then
        if preview == nil then
            preview = righteousness
        elseif preview == righteousness then
            preview = command
        else
            preview = nil
        end
    elseif operation == "move" then
        if InCombatLockdown() then
            print("聖印回音提示：離開戰鬥後就能調整位置。")
            return
        end
        moving = not moving
        if not moving then SavePosition() end
        hud:EnableMouse(moving)
        moveBackground:SetShown(moving)
    elseif operation == "key" then
        local sealKey, label = rest:match("^(%S+)%s+(.+)$")
        if sealKey ~= "command" and sealKey ~= "righteousness" then
            print("聖印回音提示：用 /sealecho key command Q 或 /sealecho key righteousness ALT+Q 設定鍵位，auto 恢復自動偵測。")
            return
        end
        if label == "auto" then
            settings[sealKey] = nil
        else
            settings[sealKey] = label:gsub("|", "")
        end
        RefreshBindings()
    else
        print("聖印回音提示：/sealecho preview 預覽、/sealecho move 移動、/sealecho key 設定鍵位文字。")
        return
    end
    Render()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("SPELLS_CHANGED")
events:RegisterEvent("CHARACTER_POINTS_CHANGED")
events:RegisterEvent("UPDATE_BINDINGS")
events:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
events:RegisterEvent("ACTIONBAR_PAGE_CHANGED")
events:RegisterEvent("UPDATE_BONUS_ACTIONBAR")
for _, event in ipairs({ "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED", "TRAIT_CONFIG_UPDATED" }) do
    pcall(events.RegisterEvent, events, event)
end
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
events:RegisterUnitEvent("UNIT_AURA", "player")
events:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "PLAYER_LOGIN" then
        inCombat = not not InCombatLockdown()
        SealEchoTWSettings = SealEchoTWSettings or {}
        settings = SealEchoTWSettings
        RestorePosition()
        RefreshTalent()
        QueueBindings()
    elseif not settings then
        return
    elseif event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_REGEN_ENABLED"
        or event == "SPELLS_CHANGED" or event == "CHARACTER_POINTS_CHANGED"
        or event == "PLAYER_TALENT_UPDATE" or event == "ACTIVE_TALENT_GROUP_CHANGED"
        or event == "TRAIT_CONFIG_UPDATED" then
        if event == "PLAYER_ENTERING_WORLD" then
            inCombat = not not InCombatLockdown()
        elseif event == "PLAYER_REGEN_ENABLED" then
            inCombat = false
        end
        RefreshTalent()
        QueueBindings()
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- 進戰事件先於戰鬥鎖定，畫面顯示需以事件為準。
        inCombat = true
        StopEditing()
        Render()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if not talented or not Safe(spellID) then return end
        local seal = sealBySpell[spellID]
        if seal == nil then return end
        waitingForRighteousnessHit = seal == righteousness
            and (activeSeal == command or (activeSeal == righteousness and waitingForRighteousnessHit))
        if inCombat and seal ~= righteousness then carriedCommandEchoUntil = nil end
        -- 聖印在本分支持續 30 秒。離戰時改以實際增益的到期時間為準。
        SetActiveSeal(seal or nil, seal and GetTime() + 30 or nil)
        Render()
    elseif event == "UNIT_AURA" then
        if talented and not inCombat then
            RefreshAuras()
            Render()
        end
    else
        QueueBindings()
    end
end)
