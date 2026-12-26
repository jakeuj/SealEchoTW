local addonName, addon = ...
local rotationName = "SealEchoTWRotationButton"
local rotationAction = "CLICK " .. rotationName .. ":LeftButton"
BINDING_HEADER_SEALECHOTW = "台服聖印回音提示"
_G["BINDING_NAME_" .. rotationAction] = "懲戒一鍵切印"
local _, class = UnitClass("player")
addon.isPaladin = class == "PALADIN"
if not addon.isPaladin then return end
addon.holyShieldSpellID = 20925

local command = {
    key = "command", name = "命令聖印", echo = 1311703,
    color = { 1, 0.78, 0.22 },
    ranks = { 20375, 20915, 20918, 20919, 20920 },
    fallbackIcon = "Interface\\Icons\\Ability_Warrior_InnerRage",
}
local righteousness = {
    key = "righteousness", name = "正義聖印", echo = 1311704,
    color = { 0.38, 0.83, 1 },
    ranks = { 20154, 21084, 20287, 20288, 20289, 20290, 20291, 20292, 20293 },
    fallbackIcon = "Interface\\Icons\\Ability_ThunderBolt",
}
local protectionSeal = { spellID = 1311649, label = "施放憤怒聖印" }
local protectionShield = { spellID = addon.holyShieldSpellID, label = "施放神聖之盾" }
local seals = { command, righteousness }
local slotOffsets = { -45, 45 }
local layouts = {
    retribution = { spells = seals, combatOnly = true },
    protection = { spells = { protectionSeal, protectionShield } },
}
local sealBySpell = { [20420] = false }
local wrathIDs = {
    [protectionSeal.spellID] = true, [1311656] = true, [20163] = true,
    [20419] = true, [20421] = true, [20422] = true, [20423] = true,
}
for spellID in pairs(wrathIDs) do sealBySpell[spellID] = false end
local otherSealIDs = { [407798] = true } -- 殉難聖印
for _, spellID in ipairs({
    20164, -- 公正
    20165, 20347, 20348, 20349, -- 光明
    20166, 20356, 20357, -- 智慧
    21082, 20162, 20305, 20306, 20307, 20308, -- 十字軍
}) do
    sealBySpell[spellID] = false
    otherSealIDs[spellID] = true
end
for _, seal in ipairs(seals) do
    seal.spellID = seal.ranks[1]
    for _, spellID in ipairs(seal.ranks) do
        sealBySpell[spellID] = seal
        otherSealIDs[spellID] = true
    end
end
local holyShieldIDs = { [addon.holyShieldSpellID] = true, [20927] = true, [20928] = true, [1239570] = true }

local bars = {
    "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
    "MultiBarRightButton", "MultiBarLeftButton", "MultiBar5Button",
    "MultiBar6Button", "MultiBar7Button",
}
local iconSize = 44
local hudWidth, hudHeight = 180, 78
local miniSize, singleHeight = 30, 116
local miniOffsets, miniTop = { -23, 23 }, -67
local warningColor = { 1, 0.28, 0.09 }
local whiteTexture = "Interface\\Buttons\\WHITE8X8"
local maxEchoStacks = 3
local commandPromptHeight, commandPromptGap = 18, 6
local outlineTexture = "Interface\\AddOns\\" .. addonName .. "\\Media\\HighlightFrame"
local highlightStyles = {
    { id = "cyan", label = "亮青外框", texture = outlineTexture, width = 56, height = 56, color = { 0.28, 1, 1 } },
    { id = "pink", label = "桃紅外框", texture = outlineTexture, width = 56, height = 56, color = { 1, 0.37, 0.72 } },
    { id = "white", label = "亮白提示條", texture = "Interface\\Buttons\\WHITE8X8", width = iconSize, height = 5,
        offset = 29, color = { 1, 1, 1 } },
    { id = "gold", label = "金色光暈", texture = "Interface\\Buttons\\UI-ActionButton-Border", width = 80, height = 80,
        blend = "ADD", color = { 1, 0.83, 0.38 } },
}
local stylesByID = {}
for _, style in ipairs(highlightStyles) do
    stylesByID[style.id] = style
    style.cueFrames = {}
end
local defaultHighlight = "cyan"
local settings, activeSeal, activeUntil, preview, moving
local mode, bindingsQueued
local nativeReady, nativeFailed = {}, {}
local runtimeGeneration, confirmedConfig = 0, nil
local talentCheckPending = false
local talentStatus = "正在確認聖騎士天賦。"
local carriedCommandEchoUntil, waitingForRighteousnessHit
local settingsCategory, RefreshSettings, finishMoveButton
local UpdateMinimapVisibility, config
local inCombat = false
local commandCues = {}
local auraDisplays = { retribution = {}, protection = {}, single = {}, dual = {} }
local hud, moveBackground, commandPrompt
local protectionLive, protectionSample, CreateProtectionSample
local clickFrame, clickVisibility
local castButtons = {}
local rotationButton, sequence, nextSeal, warnedSequence
local singleLive, singleSample, CreateSingleSample
local rotationKey

local function SingleMode()
    return mode == "retribution" and settings.retributionLayout == "single"
end

local function SpellTexture(seal)
    return C_Spell.GetSpellTexture(seal.spellID) or seal.fallbackIcon
end

local function PositionMini(frame, parent, index)
    frame:SetSize(miniSize, miniSize)
    frame:SetPoint("TOP", parent, "TOP", miniOffsets[index], miniTop)
end

local function PositionHighlight(region, parent, style)
    region:ClearAllPoints()
    region:SetPoint("CENTER", parent, "CENTER", 0, style.offset or 0)
    region:SetSize(style.width, style.height)
end

local function ColorHighlight(texture, style)
    texture:SetBlendMode(style.blend or "BLEND")
    texture:SetVertexColor(unpack(style.color))
end

local function CreateIconTexture(iconFrame)
    local border = iconFrame:CreateTexture(nil, "BACKGROUND")
    border:SetPoint("TOPLEFT", -1, 1)
    border:SetPoint("BOTTOMRIGHT", 1, -1)
    border:SetColorTexture(0.36, 0.30, 0.20, 1)
    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    return icon
end

local function PositionIcon(frame, parent, x)
    frame:SetSize(iconSize, iconSize)
    frame:SetPoint("TOP", parent, "TOP", x, -3)
end

local function CreateSpellIcon(parent, spell, x)
    local iconFrame = CreateFrame("Frame", nil, parent)
    PositionIcon(iconFrame, parent, x)
    iconFrame.icon = CreateIconTexture(iconFrame)
    iconFrame.icon:SetTexture(SpellTexture(spell))
    return iconFrame
end

local function CreateSealIcon(parent, seal, index)
    local tile = CreateFrame("Frame", nil, parent)
    tile:SetSize(84, 78)
    tile:SetPoint("TOP", parent, "TOP", slotOffsets[index], 0)

    local iconFrame = CreateSpellIcon(tile, seal, 0)
    local name = tile:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    name:SetPoint("TOP", iconFrame, "BOTTOM", 0, -4)
    name:SetText(seal.name)

    local binding = tile:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    binding:SetPoint("TOP", name, "BOTTOM", 0, -2)
    binding:SetWidth(84)
    binding:SetWordWrap(false)

    local directGlow = iconFrame:CreateTexture(nil, "OVERLAY")
    directGlow:Hide()

    return iconFrame, binding, directGlow, tile
end

local function CreateCommandPrompt(iconFrame)
    local prompt = CreateFrame("Frame", nil, iconFrame)
    prompt:SetSize(62, commandPromptHeight)
    prompt:SetPoint("BOTTOM", iconFrame, "TOP", 0, commandPromptGap)

    local background = prompt:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0.06, 0.08, 0.10, 0.94)
    local text = prompt:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("CENTER")
    text:SetText("補命令")
    prompt:Hide()
    return prompt
end

local function CreateIcon(index, seal)
    local iconFrame, binding, directGlow, tile = CreateSealIcon(hud, seal, index)
    -- 兩種懲戒版面共用同一套原生門檻和高亮。只定位一般外框，不碰增益按鈕。
    local cue = CreateFrame("Frame", nil, hud)
    cue:SetFrameLevel(hud:GetFrameLevel() + 12)
    cue:SetSize(iconSize, iconSize)
    cue:SetAlpha(0)

    seal.binding = binding
    seal.iconFrame = iconFrame
    seal.tile = tile
    seal.directGlow = directGlow
    seal.cue = cue
end

local function ApplyHighlight(glow, iconFrame, style)
    PositionHighlight(glow, iconFrame, style)
    glow:SetTexture(style.texture)
    ColorHighlight(glow, style)
end

local function SetHighlightStyle(id)
    local style = stylesByID[id]
    settings.highlightStyle = id
    if hud then
        for _, seal in ipairs(seals) do
            ApplyHighlight(seal.directGlow, seal.iconFrame, style)
        end
        if singleLive then
            ApplyHighlight(singleLive.glow, singleLive.main, style)
            ApplyHighlight(singleLive.manualGlow, singleLive.manual, style)
        end
    end
    for _, candidate in ipairs(highlightStyles) do
        for _, frame in ipairs(candidate.cueFrames) do
            frame:SetAlpha(candidate == style and 1 or 0)
        end
    end
    if RefreshSettings then RefreshSettings() end
end

local function Safe(value)
    return not issecretvalue or not issecretvalue(value)
end

-- 斬殺提示與離戰補增益分開處理。前者只畫提示，後者才有安全施法按鈕。
local hammerID, furyID = 24239, 25780
local hammerRanks = { hammerID, 24274, 24275 }
local hammer, fury, hammerSpell, furySpell
local reminderHeight, reminderGap = 30, 10

local function LearnedSpell(id, ranks)
    local name = C_Spell.GetSpellName(id)
    -- 以本地化名稱查法術書，同一技能的低等級也能使用。
    if name and C_SpellBook and C_SpellBook.FindSpellBookSlotForSpell then
        local ok, slot = pcall(C_SpellBook.FindSpellBookSlotForSpell, name)
        if ok and Safe(slot) and slot then return name end
    end
    local known = C_SpellBook and C_SpellBook.IsSpellKnown or IsPlayerSpell or IsSpellKnown
    if not known then return end
    if ranks then
        for _, rank in ipairs(ranks) do
            if known(rank) then return name or rank end
        end
    elseif known(id) then
        return name or id
    end
end

local function DrawReminder(frame, spell, text)
    frame:SetSize(reminderHeight, reminderHeight)
    frame.icon = CreateIconTexture(frame)
    frame.icon:SetTexture(C_Spell.GetSpellTexture(spell))
    local background = frame:CreateTexture(nil, "BACKGROUND")
    background:SetSize(54, 22)
    background:SetPoint("LEFT", frame, "RIGHT", 1, 0)
    background:SetColorTexture(0.04, 0.03, 0.02, 0.92)
    frame.label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.label:SetPoint("CENTER", background, "CENTER")
    frame.label:SetText(text)
end

local function UpdateHammer(_, event)
    if not hammerSpell then return end
    if event ~= "UNIT_HEALTH" then hammer.cooldown = nil end
    if moving or preview or not UnitExists("target") or not UnitCanAttack("player", "target")
        or UnitIsDeadOrGhost("target") or UnitIsDeadOrGhost("player") then
        hammer:Hide()
        return
    end
    -- 血量可能是受限值。將階梯曲線的結果直接交給透明度，不在 Lua 比較血量。
    local ok, alpha = pcall(UnitHealthPercent, "target", false, hammer.curve)
    if not ok or (Safe(alpha) and type(alpha) ~= "number") then
        hammer:Hide()
        return
    end
    -- 連續的血量事件可共用冷卻物件。
    hammer.cooldown = hammer.cooldown or C_Spell.GetSpellCooldownDuration(hammerSpell, true)
    if not hammer.cooldown then
        hammer:Hide()
        return
    end
    hammer:SetAlpha(alpha)
    local cue = hammer.cue
    cue:SetAlphaFromBoolean(hammer.cooldown:IsActive(), 0, 1)
    local range = C_Spell.IsSpellInRange(hammerSpell, "target")
    local _, noMana = C_Spell.IsSpellUsable(hammerSpell)
    local reason = Safe(range) and range == false and "距離過遠" or Safe(noMana) and noMana and "法力不足"
    cue.icon:SetDesaturated(not not reason)
    cue.label:SetText(reason or "憤怒之錘")
    cue.border:SetShown(not reason)
    hammer:Show()
end

local function PositionHammer()
    if not hammerSpell then return end
    hammer:ClearAllPoints()
    if mode then
        -- 雙格右上方避開左格的「補命令」，一鍵版面則對齊中央。
        hammer:SetPoint("BOTTOM", hud, "TOP", SingleMode() and 0 or slotOffsets[2], reminderGap)
    else
        hammer:SetPoint("CENTER", UIParent, "CENTER", settings.x or 0,
            (settings.y or -136) + hudHeight / 2 + reminderGap + reminderHeight / 2)
    end
end

local function CreateHammer()
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(84, reminderHeight)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(false)
    frame:Hide()
    local cue = CreateFrame("Frame", nil, frame)
    cue:SetPoint("LEFT")
    cue:EnableMouse(false)
    DrawReminder(cue, hammerID, "憤怒之錘")
    cue.border = cue:CreateTexture(nil, "OVERLAY")
    cue.border:SetAllPoints()
    cue.border:SetTexture(outlineTexture)
    cue.border:SetVertexColor(1, 0.82, 0.25)
    frame.cue = cue
    local curve = C_CurveUtil.CreateCurve()
    curve:SetType(Enum.LuaCurveType.Step)
    curve:AddPoint(0, 1)
    curve:AddPoint(0.20, 1)
    curve:AddPoint(0.200001, 0)
    curve:AddPoint(1, 0)
    frame.curve = curve
    frame:SetScript("OnEvent", UpdateHammer)
    return frame
end

local function UpdateFury()
    if not furySpell or inCombat or InCombatLockdown() then return end
    local button = fury.button
    if moving or preview or UnitIsDeadOrGhost("player") or IsMounted() or (UnitOnTaxi and UnitOnTaxi("player"))
        or (UnitInVehicle and UnitInVehicle("player")) then
        button:Hide()
        return
    end
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, furyID)
    button:SetShown(ok and Safe(aura) and aura == nil)
end

local function CreateFury()
    -- 正義之怒是離戰提醒，只跟著主施法區定位，不繼承主 HUD 的戰鬥顯示條件。
    local holder = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
    holder:SetFrameStrata("HIGH")
    holder:SetSize(84, reminderHeight)
    holder:SetPoint("BOTTOM", clickFrame, "TOP", slotOffsets[1], reminderGap)
    RegisterStateDriver(holder, "visibility", "[combat] hide; show")
    local button = CreateFrame("Button", nil, holder, "SecureActionButtonTemplate")
    button:Hide()
    button:SetPoint("LEFT")
    DrawReminder(button, furyID, "正義之怒")
    button:EnableMouse(true)
    button:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    button:SetAttribute("type", "spell")
    button:SetAttribute("unit", "player")
    button:SetAttribute("spell", furySpell)
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    holder.button = button
    holder:SetScript("OnEvent", UpdateFury)
    return holder
end

local function RefreshReminders()
    if inCombat or InCombatLockdown() then return end
    local nextHammer = settings.showHammer ~= false and C_Spell.GetSpellCooldownDuration
        and UnitHealthPercent and C_CurveUtil and LearnedSpell(hammerID, hammerRanks) or nil
    if hammerSpell ~= nextHammer then
        if hammerSpell then
            hammer:UnregisterAllEvents()
            hammer:Hide()
            if C_Spell.EnableSpellRangeCheck then C_Spell.EnableSpellRangeCheck(hammerSpell, false) end
        end
        hammerSpell = nextHammer
        if hammerSpell then
            hammer = hammer or CreateHammer()
            for _, name in ipairs({ "PLAYER_TARGET_CHANGED", "SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_USABLE",
                "SPELL_RANGE_CHECK_UPDATE", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
                hammer:RegisterEvent(name)
            end
            for _, name in ipairs({ "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_FLAGS", "UNIT_FACTION" }) do
                hammer:RegisterUnitEvent(name, "target")
            end
            if C_Spell.EnableSpellRangeCheck then C_Spell.EnableSpellRangeCheck(hammerSpell, true) end
        end
    end
    PositionHammer()
    UpdateHammer()
    local nextFury = mode == "protection" and settings.showFury ~= false and LearnedSpell(furyID) or nil
    if furySpell ~= nextFury then
        furySpell = nextFury
        if furySpell then
            fury = fury or CreateFury()
            fury:RegisterUnitEvent("UNIT_AURA", "player")
            for _, name in ipairs({ "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
                fury:RegisterEvent(name)
            end
        elseif fury then
            fury:UnregisterAllEvents()
            fury.button:Hide()
        end
    end
end

local function RefreshBindings()
    if mode ~= "retribution" then return end
    if SingleMode() then
        local key = GetBindingKey(rotationAction)
        rotationKey = key and GetBindingText(key, 1) or ""
        singleLive.binding:SetText(nextSeal and rotationKey or "")
        if RefreshSettings then RefreshSettings() end
        return
    end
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
        seal.bindingLabel = settings[seal.key] or found[seal] or "未綁定"
        seal.binding:SetText(seal.bindingLabel)
    end
    if RefreshSettings then RefreshSettings() end
end

local function SetBindingLabel(key, label)
    label = (label or ""):gsub("[|%c]", ""):match("^%s*(.-)%s*$")
    if label == "auto" or label == "" then label = nil end
    settings[key] = label
    if mode == "retribution" then
        RefreshBindings()
    elseif RefreshSettings then
        RefreshSettings()
    end
end

local function QueueBindings()
    -- 等快捷列先套用新頁面的動作，再讀按鈕的 action 欄位。
    if mode ~= "retribution" or bindingsQueued then return end
    local generation = runtimeGeneration
    bindingsQueued = true
    C_Timer.After(0, function()
        if generation ~= runtimeGeneration then return end
        bindingsQueued = nil
        RefreshBindings()
    end)
end

local function UpdateHUDVisibility()
    local layout = layouts[mode]
    local editing = moving or preview
    local combatOnly = settings.combatOnly or (layout and layout.combatOnly)
    hud:SetShown(not not (layout and (not combatOnly or editing or inCombat)))
    if inCombat or InCombatLockdown() then return end
    -- 預覽和拖曳只顯示圖示，進戰時由遊戲恢復兩格的點擊區。
    local visibility = "hide"
    if layout then
        visibility = (combatOnly or editing) and "[combat] show; hide" or "show"
    end
    if visibility ~= clickVisibility then
        RegisterStateDriver(clickFrame, "visibility", visibility)
        clickVisibility = visibility
    end
end

local function QueryNextSeal()
    if not sequence then return end
    local ok, index, item, spell = pcall(QueryCastSequence, sequence.text)
    if ok and Safe(index) and Safe(item) and Safe(spell) and not item and (index == 1 or index == 2) then
        local seal = sequence[index]
        if spell == strlower(sequence.names[seal]) then return seal end
    end
    if not warnedSequence then
        warnedSequence = true
        print("聖印回音提示：無法確認切印順序，請先點下方亮起的小圖示。")
    end
end

local function PrepareRotation(first)
    if inCombat or InCombatLockdown() then return end
    if not first then
        sequence, nextSeal = nil, nil
    else
        local second = first == command and righteousness or command
        local a = C_Spell.GetSpellName(first.spellID) or first.name
        local b = C_Spell.GetSpellName(second.spellID) or second.name
        local text = "reset=combat " .. a .. ", " .. b
        if sequence and sequence.text == text and nextSeal then return end
        sequence = { first, second, text = text, names = { [first] = a, [second] = b } }
        nextSeal = QueryNextSeal()
        if not nextSeal then sequence = nil end
    end
    -- 綁鍵也走同一顆按鈕。即使隱藏按鈕仍收到鍵盤事件，離戰時也不能施放。
    rotationButton:SetAttribute("macrotext", nextSeal and ("/castsequence [combat] " .. sequence.text))
    rotationButton:SetAttribute("type", nextSeal and "macro")
    rotationButton:SetShown(nextSeal ~= nil)
end

local function PlaceCue(seal, target, enabled)
    local cue = seal.cue
    if seal.cueTarget ~= target then
        cue:ClearAllPoints()
        cue:SetScale(target:GetWidth() / iconSize)
        cue:SetPoint("CENTER", target, "CENTER")
        seal.cueTarget = target
    end
    cue:SetAlpha(enabled and 1 or 0)
    if seal.bright then
        seal.bright:SetAlpha(enabled and SingleMode() and nextSeal == seal and 1 or 0)
    end
end

local function RenderSingle(editing, opener)
    if editing and not singleSample then singleSample = CreateSingleSample(hud) end
    if singleSample then
        singleSample.frame:SetShown(not not editing)
        if editing then singleSample.show((preview or righteousness).key) end
    end
    singleLive.frame:SetShown(not editing)
    if editing then return end
    local ready = opener and nextSeal == command
    singleLive.icon:SetTexture(nextSeal and SpellTexture(nextSeal) or "Interface\\Icons\\INV_Misc_QuestionMark")
    local light = ready and 1 or 0.48
    singleLive.icon:SetVertexColor(light, light, light)
    singleLive.binding:SetText(nextSeal and rotationKey or "")
    singleLive.glow:SetShown(not not ready)
    singleLive.manualGlow:SetShown(opener and nextSeal ~= command)
    for _, seal in ipairs(seals) do
        local expiring = activeSeal == seal and activeUntil and activeUntil - GetTime() <= 5
        local mini = singleLive[seal]
        mini.normal:SetAlpha(expiring and 0 or 1)
        mini.warning:SetAlpha(expiring and 1 or 0)
    end
end

local function Render()
    if not hud then return end
    UpdateHUDVisibility()
    UpdateHammer()
    if mode == "protection" then
        UpdateFury()
        local showSample = moving or preview == "protection"
        if showSample and not protectionSample then protectionSample = CreateProtectionSample(hud) end
        if protectionSample then protectionSample:SetShown(not not showSample) end
        protectionLive:SetShown(not showSample)
    end
    if mode ~= "retribution" then return end
    local carriedFullEcho = carriedCommandEchoUntil and carriedCommandEchoUntil > GetTime()
    local canSwitchToRighteousness = activeSeal == command or (not activeSeal and carriedFullEcho)
    local followRighteousnessStacks = activeSeal == righteousness
        and (SingleMode() or settings.righteousnessStacks > 1 or waitingForRighteousnessHit or carriedFullEcho)
    local startWithCommand = inCombat and not canSwitchToRighteousness and not followRighteousnessStacks

    if SingleMode() then
        PrepareRotation(canSwitchToRighteousness and righteousness or command)
        local editing = moving or preview
        RenderSingle(editing, startWithCommand)
        -- 順序錯開時，門檻提示跟著固定技能走，中央仍忠實顯示按鍵下一發。
        PlaceCue(command, nextSeal == command and singleLive.main or singleLive[command].icon,
            not editing and followRighteousnessStacks)
        PlaceCue(righteousness, nextSeal == righteousness and singleLive.main or singleLive[righteousness].icon,
            not editing and canSwitchToRighteousness)
        return
    end
    PlaceCue(command, command.iconFrame, not preview and followRighteousnessStacks)
    PlaceCue(righteousness, righteousness.iconFrame, not preview and canSwitchToRighteousness)
    commandPrompt:SetShown(not preview and startWithCommand)
    command.directGlow:SetShown(preview == command)
    righteousness.directGlow:SetShown(preview == righteousness)
end

local function QueueSequenceRead()
    if not SingleMode() or not sequence then return end
    -- 暴雪在施法成功事件中才更新序列，等這輪事件結束再查詢，不以按下次數推算。
    local generation, current = runtimeGeneration, sequence
    C_Timer.After(0, function()
        if generation ~= runtimeGeneration or current ~= sequence or not inCombat then return end
        nextSeal = QueryNextSeal()
        Render()
    end)
end

local function SetActiveSeal(seal, expiration)
    if activeSeal == seal and activeUntil == expiration then return end
    activeSeal, activeUntil = seal, expiration
    if expiration then
        local generation = runtimeGeneration
        if expiration - GetTime() > 5 then
            C_Timer.After(expiration - GetTime() - 5, function()
                if generation == runtimeGeneration and SingleMode() and activeSeal == seal and activeUntil == expiration then
                    Render()
                end
            end)
        end
        C_Timer.After(math.max(0, expiration - GetTime()), function()
            if generation == runtimeGeneration and activeSeal == seal and activeUntil == expiration then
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
    if mode ~= "retribution" or inCombat or InCombatLockdown() then return end

    -- 用離戰時讀到的三層回音銜接下一場，戰鬥中的亮燈仍由原生增益元件處理。
    local ok, echo = pcall(C_UnitAuras.GetPlayerAuraBySpellID, command.echo)
    if ok and Safe(echo) then
        local expiration
        if echo and Safe(echo.applications) and Safe(echo.expirationTime)
            and echo.applications == maxEchoStacks and echo.expirationTime and echo.expirationTime > GetTime() then
            expiration = echo.expirationTime
        end
        if carriedCommandEchoUntil ~= expiration then
            carriedCommandEchoUntil = expiration
            if expiration then
                local generation = runtimeGeneration
                C_Timer.After(expiration - GetTime(), function()
                    if generation == runtimeGeneration and carriedCommandEchoUntil == expiration then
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

local function CreateAuraDisplay(displayMode, parent, includeSpellIDs, initialize, size)
    -- 玩家增益的篩選與顯示交給客戶端。
    local display = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
    display:SetPoint("TOPLEFT")
    display:SetEnabled(false)
    display:SetAuraProcessingPolicy(CustomAuraContainerAuraProcessingPolicy.None)
    display:SetUnit("player")
    display:AddAuraSlot("Aura", "HELPFUL", {
        candidateFilters = { includeSpellIDs = includeSpellIDs },
        initializeFrame = function(button)
            button:SetSize(size or iconSize, size or iconSize)
            button:SetPoint("CENTER", parent, "CENTER")
            initialize(button)
        end,
    })
    display:SetAuraSlotEnabled("Aura", true)
    table.insert(auraDisplays[displayMode], display)
end

local function CreateAuraCue(parent, echoID, minimumStacks)
    -- 樣式先交給原生增益元件，之後只切換外層自己的框架。
    for _, style in ipairs(highlightStyles) do
        local layer = CreateFrame("Frame", nil, parent)
        layer:SetAllPoints()
        layer:SetAlpha(style.id == settings.highlightStyle and 1 or 0)
        table.insert(style.cueFrames, layer)
        CreateAuraDisplay("retribution", layer, { [echoID] = true }, function(button)
            local glow = CreateFrame("StatusBar", nil, button)
            PositionHighlight(glow, button, style)
            glow:SetStatusBarTexture(style.texture)
            ColorHighlight(glow:GetStatusBarTexture(), style)
            button:SetApplicationBar(glow, {
                minApplications = minimumStacks - 1, maxApplications = minimumStacks,
            })
        end)
    end
end

local function SetRighteousnessStacks(stacks)
    settings.righteousnessStacks = stacks
    for threshold, cue in ipairs(commandCues) do
        cue:SetAlpha(threshold == stacks and 1 or 0)
        if command.brightCues then command.brightCues[threshold]:SetAlpha(threshold == stacks and 1 or 0) end
    end
    Render()
    if RefreshSettings then RefreshSettings() end
end

local function IsValidThreshold(stacks)
    return stacks == 1 or stacks == 2 or stacks == maxEchoStacks
end

local function CreateIconOverlay(iconFrame)
    local layer = CreateFrame("Frame", nil, iconFrame)
    layer:SetAllPoints()
    layer:SetFrameLevel(iconFrame:GetFrameLevel() + 8)
    return layer
end

local function CreateStackLabel(parent)
    local count = parent:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
    count:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -2, -2)
    return count
end

local function CreateTimeBadge(parent, point, relativePoint, x, y)
    local background = parent:CreateTexture(nil, "BACKGROUND")
    background:SetSize(27, 14)
    background:SetPoint(point, parent, relativePoint, x, y)
    background:SetColorTexture(0, 0, 0, 0.8)

    local duration = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    duration:SetPoint("CENTER", background, "CENTER")
    return duration
end

local function CreateDurationLabel(parent, x)
    return CreateTimeBadge(parent, "BOTTOMLEFT", "BOTTOMLEFT", x or 2, 2)
end

local function CreateEchoLabel(parent, seal)
    -- 回音秒數排在三顆圓點外側，留出小圖示和聖印時間條。
    return CreateTimeBadge(parent, "CENTER", "BOTTOM", seal == command and -30 or 30, -12)
end

local function CreatePreviewIcon(parent, index)
    local seal = seals[index]
    local iconFrame, binding, glow = CreateSealIcon(parent, seal, index)
    local prompt = seal == command and CreateCommandPrompt(iconFrame)
    local overlay = CreateIconOverlay(iconFrame)
    local count = CreateStackLabel(overlay)
    CreateDurationLabel(overlay):SetText("18秒")

    return function(styleID, suggested, stacks, showPrompt)
        binding:SetText(seal.bindingLabel or "未綁定")
        ApplyHighlight(glow, iconFrame, stylesByID[styleID])
        glow:SetShown(suggested)
        if prompt then prompt:SetShown(not not showPrompt) end
        count:SetText(stacks and tostring(stacks) or "")
        overlay:SetShown(stacks ~= nil)
    end
end

local function CreateCountFormatter()
    local formatter = C_StringUtil.CreateNumericRuleFormatter()
    formatter:SetBreakpoints({ { threshold = 0, format = "%d", step = 1 } })
    return formatter
end

local function CreateStackDisplays()
    local formatter = CreateCountFormatter()
    for _, seal in ipairs(seals) do
        CreateAuraDisplay("dual", CreateIconOverlay(seal.iconFrame), { [seal.echo] = true }, function(button)
            button:SetApplicationCount(CreateStackLabel(button), { formatter = formatter })
        end)
    end
end

local function CreateDurationFormatter(format)
    local formatter = C_StringUtil.CreateNumericRuleFormatter()
    formatter:SetBreakpoints({ {
        threshold = 0, format = format or "%d秒", step = 1, rounding = Enum.NumericRuleFormatRounding.Up,
    } })
    return formatter
end

local function CreateDurationDisplays()
    local formatter = CreateDurationFormatter()
    for _, seal in ipairs(seals) do
        local includeSpellIDs = {}
        for _, spellID in ipairs(seal.ranks) do includeSpellIDs[spellID] = true end

        CreateAuraDisplay("dual", CreateIconOverlay(seal.iconFrame), includeSpellIDs, function(button)
            button:SetDurationText(CreateDurationLabel(button), { textFormatter = formatter })
        end)
    end
end

local function Layer(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints()
    return frame
end

local function Dot(parent, index, color)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetSize(5, 5)
    bar:SetPoint("TOP", parent, "BOTTOM", (index - 2) * 9, -10)
    bar:SetStatusBarTexture(whiteTexture)
    bar:SetStatusBarColor(unpack(color))
    local mask = bar:CreateMaskTexture()
    mask:SetAllPoints()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    bar:GetStatusBarTexture():AddMaskTexture(mask)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(1)
    return bar
end

local function DurationBar(parent, color)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetSize(miniSize, 3)
    bar:SetPoint("TOP", parent, "BOTTOM", 0, -4)
    bar:SetStatusBarTexture(whiteTexture)
    bar:SetStatusBarColor(unpack(color))
    return bar
end

local function CreateSingleView(parent)
    local view = { frame = Layer(parent) }
    view.frame:Hide()
    local main = CreateFrame("Frame", nil, view.frame)
    PositionIcon(main, view.frame, 0)
    view.main, view.icon = main, CreateIconTexture(main)
    view.glow = main:CreateTexture(nil, "OVERLAY")
    view.binding = main:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    view.binding:SetPoint("TOP", main, "BOTTOM", 0, -4)
    view.binding:SetWidth(hudWidth)
    view.binding:SetWordWrap(false)
    for index, seal in ipairs(seals) do
        local icon = CreateFrame("Frame", nil, view.frame)
        PositionMini(icon, view.frame, index)
        CreateIconTexture(icon):SetTexture(SpellTexture(seal))
        local track = icon:CreateTexture(nil, "BACKGROUND")
        track:SetSize(miniSize, 3)
        track:SetPoint("TOP", icon, "BOTTOM", 0, -4)
        track:SetColorTexture(0, 0, 0, 0.72)
        for n = 1, maxEchoStacks do Dot(icon, n, { 0.17, 0.16, 0.14 }) end
        view[seal] = { icon = icon }
    end
    view.manual = CreateFrame("Frame", nil, view[command].icon)
    view.manual:SetSize(iconSize, iconSize)
    view.manual:SetScale(miniSize / iconSize)
    view.manual:SetPoint("CENTER")
    view.manual:SetFrameLevel(main:GetFrameLevel() + 10)
    view.manualGlow = view.manual:CreateTexture(nil, "OVERLAY")
    return view
end

-- 與實戰共用尺寸與素材，預覽只使用範例資料，沒有可點擊的施法框架。
CreateSingleSample = function(parent)
    local view = CreateSingleView(parent)
    for _, seal in ipairs(seals) do
        local mini = view[seal]
        mini.echo = Layer(mini.icon)
        CreateEchoLabel(mini.echo, seal):SetText("6秒")
        mini.duration = DurationBar(mini.icon, seal.color)
        mini.duration:SetMinMaxValues(0, 30)
        for n = 1, maxEchoStacks do mini[n] = Dot(mini.icon, n, seal.color) end
    end
    view.show = function(example)
        local mismatch = example == "manual"
        local target = (example == "righteousness" or mismatch) and righteousness or command
        local style = stylesByID[settings.highlightStyle]
        ApplyHighlight(view.glow, view.main, style)
        ApplyHighlight(view.manualGlow, view.manual, style)
        view.icon:SetTexture(SpellTexture(target))
        local light = mismatch and 0.48 or 1
        view.icon:SetVertexColor(light, light, light)
        view.binding:SetText(rotationKey or "")
        view.glow:SetShown(not mismatch)
        view.manualGlow:SetShown(mismatch)
        for _, seal in ipairs(seals) do
            local mini = view[seal]
            local active = example ~= "opener" and (example == "righteousness" and seal == command
                or example ~= "righteousness" and seal == righteousness)
            local stacks = active and (seal == command and maxEchoStacks or settings.righteousnessStacks) or 0
            for n = 1, maxEchoStacks do mini[n]:SetShown(n <= stacks) end
            mini.duration:SetValue(active and (mismatch and 4 or 18) or 0)
            mini.duration:SetStatusBarColor(unpack(mismatch and warningColor or seal.color))
            mini.echo:SetShown(active)
        end
    end
    return view
end

local function BindMiniAuras(seal)
    local mini = singleLive[seal]
    local filter = { [seal.echo] = true }
    for n = 1, maxEchoStacks do
        CreateAuraDisplay("single", mini.icon, filter, function(button)
            button:SetApplicationBar(Dot(button, n, seal.color), { minApplications = n - 1, maxApplications = n })
            if n == 1 then
                button:SetDurationText(CreateEchoLabel(button, seal), { textFormatter = CreateDurationFormatter() })
            end
        end, miniSize)
    end
    local ranks = {}
    for _, id in ipairs(seal.ranks) do ranks[id] = true end
    -- 倒數由客戶端驅動。先建立兩種顏色，最後五秒只切換自己的外層。
    local function Timer(color)
        local layer = Layer(mini.icon)
        CreateAuraDisplay("single", layer, ranks, function(button)
            button:SetDurationBar(DurationBar(button, color), { direction = Enum.StatusBarTimerDirection.RemainingTime })
        end, miniSize)
        return layer
    end
    mini.normal, mini.warning = Timer(seal.color), Timer(warningColor)
end

local function BindMainIcon(seal, echo, threshold)
    local layer = Layer(seal.bright)
    CreateAuraDisplay("single", layer, { [echo] = true }, function(button)
        local bright = CreateFrame("StatusBar", nil, button)
        bright:SetAllPoints()
        bright:SetStatusBarTexture(SpellTexture(seal))
        bright:GetStatusBarTexture():SetTexCoord(0.07, 0.93, 0.07, 0.93)
        button:SetApplicationBar(bright, { minApplications = threshold - 1, maxApplications = threshold })
    end)
    return layer
end

local function InitializeSingleView()
    singleLive = CreateSingleView(hud)
    local style = stylesByID[settings.highlightStyle]
    ApplyHighlight(singleLive.glow, singleLive.main, style)
    ApplyHighlight(singleLive.manualGlow, singleLive.manual, style)
    for _, seal in ipairs(seals) do
        BindMiniAuras(seal)
        seal.bright = Layer(singleLive.main)
    end
    BindMainIcon(righteousness, command.echo, maxEchoStacks)
    local cues = {}
    for threshold = 1, maxEchoStacks do
        cues[threshold] = BindMainIcon(command, righteousness.echo, threshold)
        cues[threshold]:SetAlpha(threshold == settings.righteousnessStacks and 1 or 0)
    end
    command.brightCues = cues
end

local function InitializeRetributionDisplays()
    if not nativeReady.retribution and not nativeFailed.retribution then
        local ok, failure = pcall(function()
            CreateAuraCue(righteousness.cue, command.echo, maxEchoStacks)
            -- 離戰時先建好各門檻，戰鬥中改設定只切換一般容器的透明度。
            for threshold = 1, maxEchoStacks do
                local cue = CreateFrame("Frame", nil, command.cue)
                cue:SetAllPoints()
                cue:SetAlpha(threshold == settings.righteousnessStacks and 1 or 0)
                commandCues[threshold] = cue
                CreateAuraCue(cue, righteousness.echo, threshold)
            end
        end)
        nativeReady.retribution, nativeFailed.retribution = ok, not ok
        if not ok then
            print("聖印回音提示：原生增益顯示初始化失敗。", failure)
        else
            local singleReady, singleError = pcall(InitializeSingleView)
            nativeReady.single = singleReady
            if not singleReady then
                settings.retributionLayout = "dual"
                print("聖印回音提示：一鍵切印初始化失敗，已切回雙格。", singleError)
            end
            local countsReady, countError = pcall(CreateStackDisplays)
            if not countsReady then
                print("聖印回音提示：回音層數顯示初始化失敗。", countError)
            end
            local durationsReady, durationError = pcall(CreateDurationDisplays)
            if not durationsReady then
                print("聖印回音提示：聖印倒數顯示初始化失敗。", durationError)
            end
        end
    end
    return nativeReady.retribution
end

local function CreateProtectionSlot(parent, index)
    local spell = layouts.protection.spells[index]
    local slot = CreateSpellIcon(parent, spell, slotOffsets[index])
    local label = slot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOP", slot, "BOTTOM", 0, -4)
    label:SetText(spell.label)
    return slot
end

-- 無盾時才看得到底層的補盾提示或冷卻秒數。原生增益圖示會蓋住這兩者，
-- 扇形再疊在圖示上方，增益秒數和次數放最上層，戰鬥中不用查增益狀態。
local function CreateShieldView(slot)
    local ready, waiting = Layer(slot), Layer(slot)
    local border = ready:CreateTexture(nil, "OVERLAY")
    border:SetAllPoints()
    border:SetTexture(outlineTexture)
    ColorHighlight(border, stylesByID.cyan)
    CreateTimeBadge(ready, "BOTTOM", "BOTTOM", 0, 7):SetText("補盾")
    local shade = waiting:CreateTexture(nil, "BACKGROUND")
    shade:SetSize(26, 22)
    shade:SetPoint("CENTER")
    shade:SetColorTexture(0, 0, 0, 0.8)
    local seconds = waiting:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
    seconds:SetPoint("CENTER")
    seconds:SetTextColor(1, 1, 1)

    local swipe = CreateFrame("Cooldown", nil, slot, "CooldownFrameTemplate")
    swipe:SetAllPoints()
    swipe:SetFrameLevel(slot:GetFrameLevel() + 5)
    swipe:SetReverse(false)
    swipe:SetDrawEdge(false)
    swipe:SetDrawBling(false)
    swipe:SetDrawSwipe(true)
    swipe:SetSwipeColor(0, 0, 0, 0.35)
    swipe:SetHideCountdownNumbers(true)
    swipe.noCooldownCount = true
    swipe:EnableMouse(false)
    return { icon = slot.icon, ready = ready, waiting = waiting, seconds = seconds, swipe = swipe }
end

local function SetShieldCooling(view, cooling)
    -- 冷卻狀態可能是受限值，直接交給原生元件。
    view.icon:SetDesaturated(cooling)
    view.ready:SetAlphaFromBoolean(cooling, 0, 1)
    view.waiting:SetAlphaFromBoolean(cooling, 1, 0)
end

local shieldView
local function ClearShieldCooldown()
    shieldView.duration = nil
    shieldView.binding:SetEnabled(false)
    shieldView.swipe:Clear()
    shieldView.icon:SetDesaturated(false)
    shieldView.ready:Hide()
    shieldView.waiting:Hide()
end

local function UpdateShieldCooldown()
    if not shieldView then return end
    -- 使用與點擊施法相同的法術名稱，讓客戶端選等級並排除公共冷卻。
    local spell = C_Spell.GetSpellName(protectionShield.spellID) or protectionShield.spellID
    local duration = C_Spell.GetSpellCooldownDuration(spell, true)
    if not duration then return ClearShieldCooldown() end
    shieldView.duration = duration
    shieldView.ready:Show()
    shieldView.waiting:Show()
    shieldView.binding:SetDuration(duration)
    shieldView.binding:SetEnabled(true)
    shieldView.swipe:SetCooldownFromDurationObject(duration)
    SetShieldCooling(shieldView, duration:IsActive())
end

local function BindShieldCooldown(slot)
    if not (C_Spell.GetSpellCooldownDuration and C_DurationUtil and C_DurationUtil.CreateDurationTextBinding) then
        print("聖印回音提示：無法取得技能冷卻，神聖之盾只顯示增益與剩餘次數。")
        return
    end
    local view = CreateShieldView(slot)
    local binding = C_DurationUtil.CreateDurationTextBinding()
    binding:SetFontString(view.seconds)
    binding:SetFormatter(CreateDurationFormatter("%d"))
    binding:SetExpiredText("")
    binding:SetZeroDurationText("")
    view.binding = binding
    view.swipe:HookScript("OnCooldownDone", function()
        if view.duration then SetShieldCooling(view, view.duration:IsActive()) end
    end)
    shieldView = view
end

CreateProtectionSample = function(parent)
    local sample = CreateFrame("Frame", nil, parent)
    sample:SetAllPoints()
    local seal = CreateProtectionSlot(sample, 1)
    local shield = CreateProtectionSlot(sample, 2)
    CreateDurationLabel(seal):SetText("18秒")
    local view = CreateShieldView(shield)
    local labels = CreateIconOverlay(shield)
    CreateDurationLabel(labels):SetText("8秒")
    CreateStackLabel(labels):SetText("4")
    view.seconds:SetText("4")
    function sample:ShowShield(state)
        local active = state == "active"
        labels:SetShown(active)
        view.ready:SetShown(state == "ready")
        view.waiting:SetShown(state == "cooling")
        view.icon:SetDesaturated(state == "cooling")
        if state == "ready" then
            view.swipe:Clear()
        else
            view.swipe:Pause()
            view.swipe:SetCooldown(GetTime() - (active and 2 or 6), 10)
        end
    end
    sample:ShowShield("active")
    return sample
end

local function PositionHUDFrame(frame)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", settings.x or 0, settings.y or -136)
end

local function CreateClickFrame()
    -- 施法按鈕獨立定位，避免戰鬥中切換增益或預覽時改動受保護框架。
    local frame = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
    frame:SetSize(hudWidth, hudHeight)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetClampRectInsets(0, 0, reminderHeight + reminderGap, 0)
    frame:Hide()
    local function CreateAction(name)
        local button = CreateFrame("Button", name, frame, "SecureActionButtonTemplate")
        button:EnableMouse(true)
        button:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
        button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        return button
    end
    for index = 1, #slotOffsets do
        castButtons[index] = CreateAction()
        castButtons[index]:SetAttribute("type", "spell")
    end
    rotationButton = CreateAction(rotationName)
    PositionIcon(rotationButton, frame, 0)
    rotationButton:Hide()
    return frame
end

local function BindCastButtons(layout)
    -- 只在離戰套用配置時更新，戰鬥中的增益與提示不影響施法。
    PrepareRotation(nil)
    for index, button in ipairs(castButtons) do
        button:ClearAllPoints()
        if SingleMode() then
            PositionMini(button, clickFrame, index)
        else
            PositionIcon(button, clickFrame, slotOffsets[index])
        end
        local spellID = layout and layout.spells[index].spellID
        button:SetAttribute("spell", spellID and (C_Spell.GetSpellName(spellID) or spellID))
    end
end

local function InitializeProtectionDisplays()
    if not nativeReady.protection and not nativeFailed.protection then
        protectionLive = CreateFrame("Frame", nil, hud)
        protectionLive:SetAllPoints()
        protectionLive:Hide()
        local ok, failure = pcall(function()
            local durationFormatter = CreateDurationFormatter()
            local countFormatter = CreateCountFormatter()
            local function InitializeIcon(button)
                button:SetIcon(CreateIconTexture(button))
                button:SetDurationText(CreateDurationLabel(button), { textFormatter = durationFormatter })
            end
            local sealSlot = CreateProtectionSlot(protectionLive, 1)
            CreateAuraDisplay("protection", sealSlot, wrathIDs, InitializeIcon)
            -- 其他聖印只在倒數旁顯示小圖示，主圖始終對應點擊施放的技能。
            CreateAuraDisplay("protection", sealSlot, otherSealIDs, function(button)
                local icon = button:CreateTexture(nil, "ARTWORK")
                icon:SetSize(14, 14)
                icon:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 1, 2)
                icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
                button:SetIcon(icon)
                button:SetDurationText(CreateDurationLabel(button, 16), { textFormatter = durationFormatter })
            end)
            local shieldSlot = CreateProtectionSlot(protectionLive, 2)
            CreateAuraDisplay("protection", shieldSlot, holyShieldIDs, function(button)
                button:SetIcon(CreateIconTexture(button))
                local labels = CreateIconOverlay(button)
                button:SetDurationText(CreateDurationLabel(labels), { textFormatter = durationFormatter })
                button:SetApplicationCount(CreateStackLabel(labels), { formatter = countFormatter })
            end)
            BindShieldCooldown(shieldSlot)
        end)
        nativeReady.protection, nativeFailed.protection = ok, not ok
        if not ok then print("聖印回音提示：防護增益顯示初始化失敗。", failure) end
    end
    return nativeReady.protection
end

local function RestorePosition()
    PositionHUDFrame(hud)
    if not inCombat and not InCombatLockdown() then
        PositionHUDFrame(clickFrame)
    end
end

local function ApplyLayout()
    if not hud then return end
    local single = SingleMode()
    local dual = mode == "retribution" and not single
    for _, frame in ipairs({ hud, clickFrame }) do
        frame:SetSize(hudWidth, single and singleHeight or hudHeight)
        frame:SetClampRectInsets(0, 0, reminderHeight + reminderGap, 0)
    end
    RestorePosition()
    BindCastButtons(layouts[mode])
    PositionHammer()
    for _, seal in ipairs(seals) do
        seal.tile:SetShown(dual)
        seal.cue:SetAlpha(0)
    end
    if singleLive then singleLive.frame:Hide() end
    if singleSample then singleSample.frame:Hide() end
    for group, displays in pairs(auraDisplays) do
        local enabled = group == mode or (group == "dual" and dual) or (group == "single" and single)
        for _, display in ipairs(displays) do display:SetEnabled(enabled) end
    end
end

local function SavePosition()
    hud:StopMovingOrSizing()
    if inCombat or InCombatLockdown() then
        RestorePosition()
        return
    end
    local x, y = hud:GetCenter()
    local centerX, centerY = UIParent:GetCenter()
    if x and y and centerX and centerY then
        settings.x, settings.y = x - centerX, y - centerY
        RestorePosition()
    end
end

local function FinishMoving()
    if not hud then return end
    if moving then SavePosition() end
    moving = nil
    moveBackground:Hide()
    hud:EnableMouse(false)
    if finishMoveButton then finishMoveButton:Hide() end
end

local function StartMoving()
    moving = true
    moveBackground:Show()
    hud:EnableMouse(true)
end

local function CanMoveHUD()
    return mode ~= nil and not inCombat and not InCombatLockdown()
end

local function OpenSettings()
    if not settingsCategory then return end
    if moving then
        FinishMoving()
        Render()
    end
    Settings.OpenToCategory(settingsCategory:GetID())
    return true
end

local function SetMinimapShown(shown)
    settings.minimap.hidden = not shown
    if UpdateMinimapVisibility then UpdateMinimapVisibility() end
end

local function MoveFromSettings()
    if not CanMoveHUD() then return end
    if not finishMoveButton then
        finishMoveButton = CreateFrame("Button", nil, UIParent, "UIPanelButtonTemplate")
        finishMoveButton:SetPoint("TOP", UIParent, "TOP", 0, -90)
        finishMoveButton:SetSize(172, 28)
        finishMoveButton:SetFrameStrata("DIALOG")
        finishMoveButton:SetText("完成並返回設定")
        finishMoveButton:SetScript("OnClick", OpenSettings)
    end
    if SettingsPanel then HideUIPanel(SettingsPanel) end
    preview = nil
    StartMoving()
    finishMoveButton:Show()
    Render()
end

local function ResetPosition()
    if not CanMoveHUD() then return end
    FinishMoving()
    settings.x, settings.y = nil, nil
    RestorePosition()
    Render()
end

local function CreateHUD()
    if hud then return end
    hud = CreateFrame("Frame", nil, UIParent)
    hud:SetSize(hudWidth, hudHeight)
    hud:SetFrameStrata("MEDIUM")
    hud:SetMovable(true)
    hud:SetClampedToScreen(true)
    hud:SetClampRectInsets(0, 0, reminderHeight + reminderGap, 0)
    hud:RegisterForDrag("LeftButton")
    hud:Hide()

    moveBackground = hud:CreateTexture(nil, "BACKGROUND")
    moveBackground:SetAllPoints()
    moveBackground:SetColorTexture(0.06, 0.08, 0.10, 0.88)
    moveBackground:Hide()

    for index, seal in ipairs(seals) do CreateIcon(index, seal) end
    commandPrompt = CreateCommandPrompt(command.iconFrame)
    SetHighlightStyle(settings.highlightStyle)
    clickFrame = CreateClickFrame()
    RestorePosition()

    hud:SetScript("OnDragStart", function(self)
        if moving then self:StartMoving() end
    end)
    hud:SetScript("OnDragStop", function()
        if moving then SavePosition() end
    end)
    hud:EnableMouse(false)
end

SLASH_SEALECHOTW1 = "/sealecho"
SlashCmdList.SEALECHOTW = function(message)
    local operation, rest = message:match("^%s*(%S*)%s*(.-)%s*$")
    if not mode and (operation == "preview" or operation == "move") then
        print("聖印回音提示：" .. talentStatus)
        return
    end
    if operation == "preview" then
        if inCombat or InCombatLockdown() then return end
        if mode == "protection" then
            if preview then preview = nil else preview = "protection" end
        elseif preview == nil then
            preview = righteousness
        elseif preview == righteousness then
            preview = command
        else
            preview = nil
        end
    elseif operation == "move" then
        if not CanMoveHUD() then
            print("聖印回音提示：離開戰鬥後就能調整位置。")
            return
        end
        if moving then FinishMoving() else StartMoving() end
    elseif operation == "settings" or (operation == "style" and rest == "") then
        if not OpenSettings() then print("聖印回音提示：目前無法開啟插件設定頁。") end
        return
    elseif operation == "style" then
        if stylesByID[rest] then
            SetHighlightStyle(rest)
            print("聖印回音提示：已選擇" .. stylesByID[rest].label .. "。")
        else
            print("聖印回音提示：/sealecho style 可用 cyan（亮青）、pink（桃紅）、white（亮白）、gold（金色）。")
        end
        return
    elseif operation == "stacks" then
        local stacks = tonumber(rest)
        if rest ~= "" then
            if not IsValidThreshold(stacks) then
                print("聖印回音提示：用 /sealecho stacks 1、2 或 3 設定回切門檻。")
                return
            end
            SetRighteousnessStacks(stacks)
        end
        print(("聖印回音提示：正義回音達 %d 層時亮命令聖印。"):format(settings.righteousnessStacks))
        return
    elseif operation == "key" then
        local sealKey, label = rest:match("^(%S+)%s+(.+)$")
        if sealKey ~= "command" and sealKey ~= "righteousness" then
            print("聖印回音提示：用 /sealecho key command Q 或 /sealecho key righteousness ALT+Q 設定鍵位，auto 恢復自動偵測。")
            return
        end
        SetBindingLabel(sealKey, label)
    else
        print("聖印回音提示：/sealecho settings 設定、/sealecho preview 預覽、/sealecho move 移動、/sealecho style 切換高亮、/sealecho stacks 設定回切層數、/sealecho key 設定鍵位文字。")
        return
    end
    Render()
end

local events = CreateFrame("Frame")
local retributionEvents = {
    "PLAYER_DEAD", "UPDATE_BINDINGS", "ACTIONBAR_SLOT_CHANGED",
    "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR",
}
local retributionUnitEvents = { "UNIT_SPELLCAST_SUCCEEDED", "UNIT_AURA" }
local talentEvents = {
    PLAYER_ENTERING_WORLD = true,
    PLAYER_REGEN_ENABLED = true,
    SPELLS_CHANGED = true,
    CHARACTER_POINTS_CHANGED = true,
    PLAYER_TALENT_UPDATE = true,
    ACTIVE_TALENT_GROUP_CHANGED = true,
    ACTIVE_COMBAT_CONFIG_CHANGED = true,
    TRAIT_CONFIG_UPDATED = true,
    TRAIT_CONFIG_LIST_UPDATED = true,
}
events:RegisterEvent("PLAYER_LOGIN")
for event in pairs(talentEvents) do
    pcall(events.RegisterEvent, events, event)
end

local function SetRuntimeMode(nextMode)
    if nextMode == mode then return end
    local previousMode = mode
    mode = nextMode
    runtimeGeneration = runtimeGeneration + 1
    FinishMoving()
    preview = nil
    if mode then events:RegisterEvent("PLAYER_REGEN_DISABLED") else events:UnregisterEvent("PLAYER_REGEN_DISABLED") end
    if previousMode == "retribution" then
        for _, event in ipairs(retributionEvents) do events:UnregisterEvent(event) end
        for _, event in ipairs(retributionUnitEvents) do events:UnregisterEvent(event) end
        activeSeal, activeUntil, bindingsQueued = nil, nil, nil
        carriedCommandEchoUntil, waitingForRighteousnessHit = nil, false
        for _, seal in ipairs(seals) do seal.bindingLabel = nil end
    elseif previousMode == "protection" then
        events:UnregisterEvent("SPELL_UPDATE_COOLDOWN")
        if shieldView then ClearShieldCooldown() end
    end
    if mode == "retribution" then
        for _, event in ipairs(retributionEvents) do events:RegisterEvent(event) end
        for _, event in ipairs(retributionUnitEvents) do events:RegisterUnitEvent(event, "player") end
    elseif mode == "protection" and shieldView then
        events:RegisterEvent("SPELL_UPDATE_COOLDOWN")
    end
    ApplyLayout()
    if protectionLive then protectionLive:Hide() end
    if protectionSample then protectionSample:Hide() end
    if mode and not UpdateMinimapVisibility then UpdateMinimapVisibility = addon.RegisterMinimap(config) end
    if UpdateMinimapVisibility then UpdateMinimapVisibility() end
end

local function CanChangeLayout()
    return not inCombat and not InCombatLockdown() and nativeReady.single ~= false
end

local function SetLayout(layout)
    if not CanChangeLayout() or (layout ~= "single" and layout ~= "dual") then return end
    if settings.retributionLayout == layout then return end
    FinishMoving()
    preview = nil
    settings.retributionLayout = layout
    if mode == "retribution" then
        ApplyLayout()
        RefreshAuras()
        Render()
        RefreshBindings()
    elseif RefreshSettings then
        RefreshSettings()
    end
end

local function RefreshTalent()
    if inCombat or InCombatLockdown() then
        talentCheckPending = true
        return
    end

    local retribution, configID, protection = addon.ReadTalent()
    talentCheckPending = protection == nil or (not protection and retribution == nil)
    -- 同一配置暫時有未套用的變更時，沿用上一次確認的結果。
    if talentCheckPending and configID and configID == confirmedConfig then return end
    confirmedConfig = (not talentCheckPending or retribution) and configID or nil
    if protection then
        CreateHUD()
        local ready = InitializeProtectionDisplays()
        talentStatus = ready and "防護模式已啟用。" or "神聖之盾已學習，請重載介面以重新初始化提示。"
        SetRuntimeMode(ready and "protection" or nil)
    elseif retribution then
        CreateHUD()
        local ready = InitializeRetributionDisplays()
        talentStatus = not ready and "解印之怒已學習，請重載介面以重新初始化提示。" or nil
        SetRuntimeMode(ready and "retribution" or nil)
    else
        talentStatus = talentCheckPending and "正在確認聖騎士天賦。"
            or "點出「解印之怒」或「神聖之盾」後啟用 HUD 和小地圖圖示。"
        SetRuntimeMode(nil)
    end
end

local function RefreshCharacter(checkTalent)
    if checkTalent then RefreshTalent() end
    RefreshReminders()
    if mode == "retribution" then
        RefreshAuras()
        QueueBindings()
    elseif mode == "protection" then
        UpdateShieldCooldown()
    end
    Render()
    if RefreshSettings then RefreshSettings() end
end

events:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "PLAYER_LOGIN" then
        inCombat = not not InCombatLockdown()
        SealEchoTWSettings = SealEchoTWSettings or {}
        settings = SealEchoTWSettings
        if type(settings.minimap) ~= "table" then settings.minimap = {} end
        settings.combatOnly = settings.combatOnly ~= false
        if settings.retributionLayout ~= "dual" then settings.retributionLayout = "single" end
        if not IsValidThreshold(settings.righteousnessStacks) then settings.righteousnessStacks = 1 end
        SetHighlightStyle(stylesByID[settings.highlightStyle] and settings.highlightStyle or defaultHighlight)
        config = {
            values = settings,
            seals = seals,
            styles = highlightStyles,
            maxStacks = maxEchoStacks,
            setStyle = SetHighlightStyle,
            setStacks = SetRighteousnessStacks,
            setLayout = SetLayout,
            canChangeLayout = CanChangeLayout,
            createSingleSample = CreateSingleSample,
            getRotationKey = function() return rotationKey end,
            setBinding = SetBindingLabel,
            createPreviewIcon = CreatePreviewIcon,
            createProtectionSample = CreateProtectionSample,
            canMove = CanMoveHUD,
            move = MoveFromSettings,
            resetPosition = ResetPosition,
            openSettings = OpenSettings,
            setMinimapShown = SetMinimapShown,
            setDisplayOption = function(key, enabled)
                if inCombat or InCombatLockdown() then return end
                settings[key] = enabled
                if key == "combatOnly" then
                    if hud then UpdateHUDVisibility() end
                else
                    RefreshReminders()
                    UpdateFury()
                end
            end,
            canEditDisplay = function() return not inCombat and not InCombatLockdown() end,
            isActive = function() return mode ~= nil end,
            isRetribution = function() return mode == "retribution" end,
            isProtection = function() return mode == "protection" end,
            getStatus = function() return talentStatus end,
            getMinimapIcon = function() return C_Spell.GetSpellTexture(command.spellID) or command.fallbackIcon end,
        }
        settingsCategory, RefreshSettings = addon.RegisterSettings(config)
        RefreshCharacter(true)
    elseif not settings then
        return
    elseif talentEvents[event] then
        if event == "PLAYER_ENTERING_WORLD" then
            inCombat = not not InCombatLockdown()
        elseif event == "PLAYER_REGEN_ENABLED" then
            inCombat = false
            -- reset=combat 由遊戲重設，下一場依當下聖印重選起手。
            nextSeal = nil
        end
        RefreshCharacter(event ~= "PLAYER_REGEN_ENABLED" or talentCheckPending)
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- 進戰事件先於戰鬥鎖定，畫面顯示需以事件為準。
        inCombat = true
        FinishMoving()
        preview = nil
        if SingleMode() then nextSeal = QueryNextSeal() end
        Render()
        if RefreshSettings then RefreshSettings() end
    elseif event == "SPELL_UPDATE_COOLDOWN" then
        UpdateShieldCooldown()
    elseif event == "PLAYER_DEAD" then
        SetActiveSeal(nil, nil)
        carriedCommandEchoUntil, waitingForRighteousnessHit = nil, false
        QueueSequenceRead()
        Render()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if mode ~= "retribution" then return end
        if not Safe(spellID) then
            QueueSequenceRead()
            return
        end
        local seal = sealBySpell[spellID]
        if seal == nil then return end
        waitingForRighteousnessHit = seal == righteousness
            and (activeSeal == command or (activeSeal == righteousness and waitingForRighteousnessHit))
        if inCombat and seal ~= righteousness then carriedCommandEchoUntil = nil end
        -- 聖印在本分支持續 30 秒。離戰時改以實際增益的到期時間為準。
        SetActiveSeal(seal or nil, seal and GetTime() + 30 or nil)
        if SingleMode() and inCombat then QueueSequenceRead() else Render() end
    elseif event == "UNIT_AURA" then
        if mode == "retribution" and not inCombat then
            RefreshAuras()
            Render()
        end
    elseif event == "UPDATE_BINDINGS" or not SingleMode() then
        QueueBindings()
    end
end)
