local frames, nativeCues, nativeCounts, nativeDurations = {}, {}, {}, {}
local dots, bright, sealBars = {}, {}, {}
local sequenceIndex, boundKey, lastQuery = 1, nil, nil
local bindingAction = "CLICK SealEchoTWRotationButton:LeftButton"
local weaponID, weaponText, weaponHaste, weaponSpeed, gearReads = 42, "速度 3.40", 20, 2.5, 0
local nativeIcons, shieldRanks = {}, { [1] = 0, [2] = 0 }
local locked, activeSpell, activeExpiration = false, nil, nil
local visibilityDrivers = {}
local echoStacks = {}
local now, timers = 100, {}
local settingsPanel, openedCategory
local quickMenu
local cursorX, cursorY = 0, 0
local playerClass, talentConfig, staged = "PALADIN", nil, false
local ranks, treeReads = { [1] = 0, [2] = 0 }, 0
local actionReads, auraReads = 0, 0
local shieldCooldownEnd, cooldownReads = 0, 0
local cooldownBinding

-- 模擬戰鬥中只能由原生元件接收的布林值，避免 Lua 把受限的 false 當成 true。
local function NativeBoolean(value)
    if type(value) == "table" then return value.secret end
    return value
end

local Widget = {}
local function WidgetInstance(parent)
    return setmetatable({ parent = parent, alpha = 1, shown = true, events = {} }, { __index = Widget })
end

function Widget:SetShown(shown)
    assert(not locked or not self.protected, "戰鬥鎖定時不得更改施法按鈕顯示")
    if self.shown == shown then return end
    self.shown = shown
    local callback = shown and self.OnShow or not shown and self.OnHide
    if callback then callback(self) end
end
function Widget:Hide() self:SetShown(false) end
function Widget:Show() self:SetShown(true) end
function Widget:IsVisible()
    return self.shown and (not self.parent or self.parent:IsVisible())
end
function Widget:SetAlpha(alpha) self.alpha = NativeBoolean(alpha) end
function Widget:SetAlphaFromBoolean(value, yes, no) self.alpha = NativeBoolean(value) and yes or no end
function Widget:SetDesaturated(value) self.gray = NativeBoolean(value) end
function Widget:SetScale(scale) self.scale = scale end
function Widget:SetScript(event, callback) self[event] = callback end
function Widget:GetScript(event) return self[event] end
function Widget:HookScript(event, callback)
    local original = self[event]
    self[event] = function(...)
        if original then original(...) end
        callback(...)
    end
end
function Widget:RegisterEvent(event) self.events[event] = true end
function Widget:UnregisterEvent(event) self.events[event] = nil end
function Widget:UnregisterAllEvents() self.events = {} end
function Widget:SetFrameLevel(level) self.level = level end
function Widget:GetFrameLevel() return self.level or (self.parent and self.parent:GetFrameLevel() + 1) or 0 end
function Widget:SetTexture(path) self.texture = path end
function Widget:SetBlendMode(mode) self.blend = mode end
function Widget:SetVertexColor(...) self.color = { ... } end
function Widget:SetText(text) self.text = text end
function Widget:GetText() return self.text or "" end
function Widget:SetSize(width, height) self.width, self.height = width, height end
function Widget:GetWidth() return self.width end
function Widget:GetHeight() return self.height end
function Widget:GetEffectiveScale() return self.scale or 1 end
function Widget:SetChecked(checked) self.checked = checked end
function Widget:GetChecked() return self.checked end
function Widget:SetEnabled(enabled) self.enabled = enabled end
function Widget:SetMinMaxValues(a, b) self.range = { a, b } end
function Widget:SetValue(v) self.value = v end
function Widget:SetStatusBarColor(...) self.barColor = { ... } end
function Widget:SetSwipeColor(...) self.swipeColor = { ... } end
function Widget:SetReverse(v) self.reverse = v end
function Widget:SetDrawSwipe(v) self.drawSwipe = v end
function Widget:SetDrawBling(v) self.bling = v end
function Widget:SetDrawEdge(v) self.edge = v end
function Widget:SetHideCountdownNumbers(v) self.hideNumbers = v end
function Widget:SetCooldown(start, length) self.start, self.length = start, length end
function Widget:Pause() self.paused = true end
function Widget:Clear() self.start, self.length, self.duration = nil, nil, nil end
function Widget:SetCooldownFromDurationObject(duration) self.duration = duration end
function Widget:EnableMouse(enabled) self.mouseEnabled = enabled end
function Widget:SetPoint(point, anchor, relativePoint, x, y)
    assert(not locked or not self.protected, "戰鬥鎖定時不得移動施法按鈕")
    self.anchor = anchor
    self.point = point
    self.relativePoint = relativePoint
    self.offsetX, self.offsetY = x, y
    if point == "CENTER" and anchor == UIParent then
        self.x, self.y = x, y
    end
end
function Widget:GetCenter() return self.x or 0, self.y or 0 end
function Widget:StartMoving() self.dragging = true end
function Widget:StopMovingOrSizing() self.dragging = false end
function Widget:SetAttribute(key, value)
    assert(self.protected and not locked, "施法屬性應預先設定")
    self.attributes[key] = value
end
function Widget:RegisterForClicks(...)
    self.clicks = { ... }
end
Widget.RegisterUnitEvent = Widget.RegisterEvent

local function MenuStub()
    return {
        options = {},
        submenus = {},
        CreateTitle = function() end,
        CreateDivider = function() end,
        CreateButton = function(self, label)
            self.submenus[label] = MenuStub()
            return self.submenus[label]
        end,
        CreateRadio = function(self, label, isSelected, setSelected, value)
            self.options[label] = {
                selected = function() return isSelected(value) end,
                select = function() setSelected(value) end,
            }
        end,
    }
end

function Widget:SetupMenu(generator)
    local menu = MenuStub()
    generator(self, menu)
    self.options = menu.options
end

function Widget:Update()
    for label, option in pairs(self.options) do
        if option.selected() then self.selection = label end
    end
end

function Widget:CreateTexture()
    local texture = WidgetInstance(self)
    self.textures = self.textures or {}
    self.textures[#self.textures + 1] = texture
    return texture
end
Widget.CreateFontString = Widget.CreateTexture
Widget.CreateMaskTexture = Widget.CreateTexture
function Widget:AddMaskTexture(mask) self.mask = mask end

function Widget:SetStatusBarTexture(path)
    self.barTexture = self:CreateTexture()
    self.barTexture:SetTexture(path)
end

function Widget:GetStatusBarTexture() return self.barTexture end

function Widget:AddAuraSlot(_, _, options)
    local candidates = options.candidateFilters.includeSpellIDs
    local spell = next(candidates)
    local button = WidgetInstance(self)
    options.initializeFrame(button)
    if button.timerBar then
        for id in pairs(candidates) do
            sealBars[id] = sealBars[id] or {}
            table.insert(sealBars[id], button.timerBar)
        end
    elseif button.stackRange and button.stackBar.width == 5 then
        dots[spell] = dots[spell] or {}
        table.insert(dots[spell], button)
    elseif button.stackRange and type(button.highlight.texture) == "number" then
        bright[spell] = bright[spell] or {}
        table.insert(bright[spell], button)
    elseif button.stackRange then
        nativeCues[spell] = nativeCues[spell] or {}
        table.insert(nativeCues[spell], button)
    elseif button.icon then
        button.candidates = candidates
        for spellID in pairs(candidates) do nativeIcons[spellID] = button end
    elseif button.formatter then
        nativeCounts[spell] = button
    elseif button.durationFormatter then
        button.candidates = candidates
        for spellID in pairs(candidates) do nativeDurations[spellID] = button end
    end
end

function Widget:SetApplicationBar(bar, options)
    self.stackBar = bar
    self.stackRange = options
    self.highlight = bar:GetStatusBarTexture()
end
function Widget:SetDurationBar(bar, options)
    assert(options.direction == Enum.StatusBarTimerDirection.RemainingTime)
    self.timerBar = bar
end
function Widget:SetApplicationCount(label, options) self.count, self.formatter = label, options.formatter end
function Widget:SetDurationText(label, options) self.time, self.durationFormatter = label, options.textFormatter end
function Widget:SetIcon(icon) self.icon = icon end

for _, method in ipairs({
    "SetFrameStrata", "SetMovable", "SetClampedToScreen", "SetClampRectInsets", "RegisterForDrag",
    "SetHighlightTexture", "SetTextColor",
    "SetAllPoints", "SetColorTexture", "SetTexCoord", "SetAutoFocus", "ClearFocus",
    "SetWidth", "SetWordWrap", "SetJustifyH", "ClearAllPoints",
    "SetAuraProcessingPolicy", "SetUnit", "SetAuraSlotEnabled",
}) do
    Widget[method] = function() end
end

function CreateFrame(kind, name, parent, template)
    local frame = WidgetInstance(parent)
    if name then _G[name] = frame end
    frame.kind, frame.template = kind, template
    frame.protected = template == "SecureHandlerStateTemplate" or template == "SecureActionButtonTemplate"
    frame.attributes = {}
    assert(not locked or not frame.protected, "戰鬥鎖定時不得建立施法按鈕")
    frames[#frames + 1] = frame
    return frame
end

local function ApplyVisibilityDrivers()
    for frame, driver in pairs(visibilityDrivers) do
        frame.shown = driver == "show" or (driver == "[combat] show; hide" and locked)
            or (driver == "[combat] hide; show" and not locked)
    end
end

function RegisterStateDriver(frame, state, driver)
    assert(not locked and frame.protected and state == "visibility")
    visibilityDrivers[frame] = driver
    ApplyVisibilityDrivers()
end

function UnitClass() return "職業", playerClass end
function GetTime() return now end
function InCombatLockdown() return locked end
function IsPlayerSpell(id) return id == 1310735 end
function GetActionInfo(slot)
    actionReads = actionReads + 1
    return "spell", slot == 1 and 20375 or 21084
end
function GetBindingKey(action)
    if action == bindingAction then return boundKey end
    return action == "ACTIONBUTTON1" and "2" or "4"
end
strlower = string.lower
function QueryCastSequence(text)
    lastQuery = text
    local first, second = text:match("^reset=combat ([^,]+), (.+)$")
    assert(first and second)
    return sequenceIndex, nil, sequenceIndex == 1 and first or second
end
WEAPON_SPEED = "速度"
function GetInventoryItemID(unit, slot)
    assert(not locked and unit == "player" and slot == 16)
    gearReads = gearReads + 1
    return weaponID
end
function UnitAttackSpeed() return weaponSpeed end
function GetMeleeHaste() return weaponHaste end
C_TooltipInfo = { GetInventoryItem = function() return { lines = { { rightText = weaponText } } } end }
function GetBindingText(key) return key end
function GetCursorPosition() return cursorX, cursorY end
C_ClassTalents = { GetActiveConfigID = function() return talentConfig end }
C_Traits = {
    ConfigHasStagedChanges = function() return staged end,
    GetConfigInfo = function() return { treeIDs = { 1 } } end,
    GetTreeNodes = function()
        treeReads = treeReads + 1
        return { 11, 12 }
    end,
    GetNodeInfo = function(configID, nodeID)
        local entryID = nodeID + 10
        return {
            entryIDs = { entryID }, activeEntry = { entryID = entryID },
            currentRank = nodeID == 11 and ranks[configID] or shieldRanks[configID],
        }
    end,
    GetEntryInfo = function(_, entryID) return { definitionID = entryID + 10 } end,
    GetDefinitionInfo = function(definitionID) return { spellID = definitionID == 31 and 1310735 or 20925 } end,
}

UIParent = WidgetInstance()
Minimap = WidgetInstance(UIParent)
Minimap.x, Minimap.y, Minimap.scale = 310, 250, 1.5
Minimap:SetSize(140, 140)
MenuUtil = {
    CreateContextMenu = function(owner, generator)
        quickMenu = MenuStub()
        generator(owner, quickMenu)
    end,
}
GameTooltip = {
    SetOwner = function(self, owner)
        self.owner, self.lines = owner, {}
    end,
    IsOwned = function(self, owner) return self.owner == owner end,
    AddLine = function() end,
    AddDoubleLine = function(self, label, value) self.lines[label] = value end,
    Show = function(self) self.shown = true end,
    Hide = function(self) self.shown, self.owner = false, nil end,
}
Enum = { NumericRuleFormatRounding = { Up = 1 }, StatusBarTimerDirection = { RemainingTime = 1 } }
C_Spell = {
    GetSpellTexture = function(id) return id end,
    GetSpellName = function(id)
        return ({
            [20375] = "命令聖印", [20154] = "正義聖印",
            [1311649] = "憤怒聖印", [20925] = "神聖之盾",
        })[id]
    end,
    GetSpellCooldownDuration = function(spell, ignoreGCD)
        assert(spell == "神聖之盾" and ignoreGCD == true, "應查詢實際施放的等級，略過公共冷卻")
        cooldownReads = cooldownReads + 1
        if not shieldCooldownEnd then return end
        local finish = shieldCooldownEnd
        return {
            IsActive = function()
                if locked then return { secret = finish > now } end
                return finish > now
            end,
            Remaining = function() return math.max(0, finish - now) end,
        }
    end,
}
C_DurationUtil = {
    CreateDurationTextBinding = function()
        cooldownBinding = {
            SetFontString = function(self, label) self.label = label end,
            SetDuration = function(self, duration) self.duration = duration end,
            SetFormatter = function(self, formatter) self.formatter = formatter end,
            SetEnabled = function(self, enabled) self.enabled = enabled end,
            SetExpiredText = function(self, text) self.expired = text end,
            SetZeroDurationText = function(self, text) self.zero = text end,
            Text = function(self)
                assert(self.enabled)
                local t = self.duration:Remaining()
                return t > 0 and self.formatter:FormatNumber(t) or self.expired
            end,
        }
        return cooldownBinding
    end,
}
C_StringUtil = {
    CreateNumericRuleFormatter = function()
        return {
            SetBreakpoints = function(self, rules) self.rule = rules[1] end,
            FormatNumber = function(self, value)
                assert(value >= self.rule.threshold and self.rule.step == 1)
                if self.rule.rounding == Enum.NumericRuleFormatRounding.Up then value = math.ceil(value) end
                return self.rule.format:format(value)
            end,
        }
    end,
}
C_Timer = {
    After = function(delay, callback)
        timers[#timers + 1] = { at = now + delay, callback = callback }
    end,
}
C_UnitAuras = {
    GetPlayerAuraBySpellID = function(id)
        auraReads = auraReads + 1
        assert(not locked, "戰鬥鎖定時不得掃描聖印增益")
        if id == activeSpell and activeExpiration > now then return { expirationTime = activeExpiration } end
        if echoStacks[id] then return { applications = echoStacks[id], expirationTime = 115 } end
    end,
}
CustomAuraContainerAuraProcessingPolicy = { None = 0 }
SlashCmdList = {}
SettingsPanel = WidgetInstance()
function HideUIPanel(frame)
    assert(frame == SettingsPanel)
    settingsPanel:Hide()
end
Settings = {
    RegisterCanvasLayoutCategory = function(panel, name)
        assert(name == "台服聖印回音提示")
        settingsPanel = panel
        return { GetID = function() return 7 end }
    end,
    RegisterAddOnCategory = function() end,
    OpenToCategory = function(id)
        openedCategory = id
        settingsPanel:Show()
    end,
}

local function Fire(event, ...)
    for _, frame in ipairs(frames) do
        if frame.events[event] then frame.OnEvent(frame, event, ...) end
    end
end

local function EnterCombat()
    -- 永恆是在進戰事件發送後才套用戰鬥鎖定。
    assert(not locked)
    Fire("PLAYER_REGEN_DISABLED")
    locked = true
    ApplyVisibilityDrivers()
end

local function LeaveCombat()
    locked = false
    sequenceIndex = 1
    ApplyVisibilityDrivers()
    Fire("PLAYER_REGEN_ENABLED")
end

local function CastSeal(spell)
    activeSpell, activeExpiration = spell, now + 30
    Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", spell)
end

local function AdvanceTime(targetTime)
    now = targetTime
    for index = #timers, 1, -1 do
        if timers[index].at <= now then
            local timer = table.remove(timers, index)
            timer.callback()
        end
    end
end

local function IsShown(widget)
    while widget do
        if not widget.shown or widget.alpha == 0 then return false end
        widget = widget.parent
    end
    return true
end

local function ActiveNativeHighlight(spell)
    local cues = assert(nativeCues[spell])
    local highlight
    for _, cue in ipairs(cues) do
        if IsShown(cue) and (echoStacks[spell] or 0) >= cue.stackRange.maxApplications then
            assert(not highlight, "同一提示只應顯示選定的樣式與門檻")
            highlight = cue.highlight
        end
    end
    return highlight
end

local function CueIcon(spell)
    local icon = nativeCues[spell][1]
    while not icon.anchor or not icon.scale do icon = icon.parent end
    return icon.anchor
end

local function CommandPrompt(icon)
    for _, frame in ipairs(frames) do
        if frame.parent == icon and frame.textures and frame.textures[2]
            and frame.textures[2]:GetText() == "補命令" then
            return frame
        end
    end
    error("缺少補命令小牌")
end

local function IsCueLit(spell)
    local icon = CueIcon(spell)
    return ActiveNativeHighlight(spell) ~= nil or IsShown(icon.textures[3])
        or (spell == 1311704 and IsShown(CommandPrompt(icon)))
end

local function DisplayedStacks(spell)
    local button = assert(nativeCounts[spell])
    if IsShown(button) and echoStacks[spell] then return button.formatter:FormatNumber(echoStacks[spell]) end
end

local function DisplayedDuration(spell)
    local button = assert(nativeDurations[spell], "每個聖印等級都應有原生倒數")
    if IsShown(button) and button.candidates[activeSpell] and activeExpiration > now then
        return button.durationFormatter:FormatNumber(activeExpiration - now)
    end
end

local function FindControls(kind, text, parent)
    local controls = {}
    for _, frame in ipairs(frames) do
        if frame.kind == kind and (text == nil or frame.text == text)
            and (parent == nil or frame.parent == parent) then
            controls[#controls + 1] = frame
        end
    end
    return controls
end

local function CastButtons()
    local buttons = {}
    for _, button in ipairs(FindControls("Button")) do
        if button.template == "SecureActionButtonTemplate" then
            assert(not buttons[button.offsetX], "同一格不應疊加多個施法按鈕")
            buttons[button.offsetX] = button
            assert((button == SealEchoTWRotationButton or button.attributes.type == "spell")
                and button.mouseEnabled and not button.OnClick)
            assert(#button.clicks == 2 and button.clicks[1] == "LeftButtonUp" and button.clicks[2] == "LeftButtonDown")
        end
    end
    return buttons
end

local source = arg[1] or "SealEchoTW.lua"
local folder = source:match("^(.*[/\\])") or ""
local function LoadAddon(class)
    playerClass = class
    local addon = {}
    for line in io.lines(folder .. "SealEchoTW.toc") do
        local file = line:match("^%s*([%w_]+%.lua)%s*$")
        if file then
            assert(loadfile(file == "SealEchoTW.lua" and source or folder .. file))("SealEchoTW", addon)
        end
    end
    return addon
end

local function IsListening(event)
    for _, frame in ipairs(frames) do
        if frame.events[event] then return true end
    end
    return false
end

local nonPaladin = LoadAddon("WARRIOR")
assert(#frames == 0 and not SlashCmdList.SEALECHOTW and not nonPaladin.RegisterSettings and not nonPaladin.ReadTalent,
    "其他職業應在建立監聽、介面與指令之前退出")
local addon = LoadAddon("PALADIN")
local traits = C_Traits
C_Traits = nil
assert(addon.ReadTalent() == true, "舊客戶端缺少天賦樹 API 時應能沿用已學法術檢查")
C_Traits = traits
SealEchoTWSettings = { command = "Q", righteousness = "ALT+Q", x = 120, y = -200 }
local savedMinimap = arg[2] == "saved-minimap"
if savedMinimap then
    SealEchoTWSettings.minimap = { angle = 180, hidden = true }
    SealEchoTWSettings.retributionLayout = "dual"
    SealEchoTWSettings.combatOnly = false
end
ActionButton1 = { action = 1, bindingAction = "ACTIONBUTTON1" }
ActionButton2 = { action = 2, bindingAction = "ACTIONBUTTON2" }
Fire("PLAYER_LOGIN")
AdvanceTime(now)
assert(not IsListening("UNIT_AURA") and #FindControls("AuraContainer") == 0 and #FindControls("Button", nil, Minimap) == 0,
    "天賦尚未讀取時應只登記設定與天賦監聽")
SlashCmdList.SEALECHOTW("settings")
assert(settingsPanel:IsVisible() and not FindControls("Button", "預覽補命令", settingsPanel)[1].enabled)
local combatToggle
for _, toggle in ipairs(FindControls("CheckButton", nil, settingsPanel)) do
    if toggle.textures[1]:GetText() == "僅戰鬥中顯示 HUD" then combatToggle = toggle end
end
assert(combatToggle and combatToggle:GetChecked() == (not savedMinimap)
    and SealEchoTWSettings.combatOnly == (not savedMinimap), "舊存檔預設只在戰鬥顯示，已儲存的關閉值應保留")
local function SetCombatOnly(enabled)
    combatToggle:SetChecked(enabled)
    combatToggle:OnClick()
end
local dualOptions, singleOptions, sample = unpack(FindControls("Frame", nil, settingsPanel))
assert(#FindControls("Frame", nil, sample) == 0, "停用時不必建範例圖示")
talentConfig = 1
Fire("SPELLS_CHANGED")
SlashCmdList.SEALECHOTW("key command TEMP")
SlashCmdList.SEALECHOTW("key command Q")
SlashCmdList.SEALECHOTW("preview")
Fire("ACTIONBAR_SLOT_CHANGED")
Fire("UNIT_AURA", "player")
AdvanceTime(now)
assert(actionReads == 0 and auraReads == 0, "未點天賦時可以改設定，無需掃描快捷列或增益")
assert(not IsListening("UNIT_SPELLCAST_SUCCEEDED") and #FindControls("AuraContainer") == 0)

ranks[1], staged = 1, true
Fire("TRAIT_CONFIG_UPDATED")
assert(not IsListening("UNIT_AURA"), "未套用的天賦不能啟用 HUD")
staged, locked = false, true
Fire("TRAIT_CONFIG_UPDATED")
assert(not IsListening("UNIT_AURA"), "傳來已套用的天賦變更時，戰鬥鎖定期間應暫緩啟用")
LeaveCombat()
AdvanceTime(now)
assert(IsListening("UNIT_AURA") and IsListening("ACTIONBAR_SLOT_CHANGED"), "離戰確認學會天賦後應啟用監聽")
assert(SealEchoTWSettings.righteousnessStacks == 1, "舊版設定應沿用 1 層回切")
local minimapButton = assert(FindControls("Button", nil, Minimap)[1])
local minimapToggle = assert(FindControls("CheckButton", nil, settingsPanel)[1])
assert(minimapButton.anchor == Minimap)
if savedMinimap then
    assert(not minimapButton.shown and minimapButton.offsetX < 0, "應載入之前隱藏的圖示與拖曳位置")
    SlashCmdList.SEALECHOTW("settings")
    assert(not minimapToggle:GetChecked(), "設定頁應反映之前隱藏的圖示")
    minimapToggle:SetChecked(true)
    minimapToggle:OnClick()
    assert(minimapButton.shown)
else
    assert(minimapButton.shown and minimapButton.offsetX > 0 and minimapButton.offsetY > 0, "舊存檔應預設顯示在右上方")
    minimapButton:OnClick("LeftButton")
end
assert(openedCategory == 7 and settingsPanel:IsVisible(), "小地圖與斜線指令應開啟同一個設定頁")
local layoutMenu, stackMenu, styleMenu = unpack(FindControls("DropdownButton", nil, settingsPanel))
assert(stackMenu.selection == "1 層" and styleMenu.selection == "亮青外框", "舊版設定應顯示預設門檻與樣式")
assert(styleMenu.options["桃紅外框"] and styleMenu.options["亮白提示條"] and styleMenu.options["金色光暈"])
local commandInput, righteousnessInput = unpack(FindControls("EditBox", nil, dualOptions))
assert(commandInput:GetText() == "Q" and righteousnessInput:GetText() == "ALT+Q", "應載入舊的鍵位文字")
local function CheckSingleLayout()
    local rotation = assert(SealEchoTWRotationButton)
    local macro = "/castsequence [combat] reset=combat 命令聖印, 正義聖印"
    local reversed = "/castsequence [combat] reset=combat 正義聖印, 命令聖印"
    local function Advice()
        for _, label in ipairs(settingsPanel.textures) do
            if label:GetText():find("主手") then return label:GetText() end
        end
        error("設定缺少武器速度")
    end
    local xml = assert(io.open(folder .. "Bindings.xml"))
    assert(xml:read("*a"):find('name="' .. bindingAction .. '"', 1, true))
    xml:close()
    assert(_G["BINDING_NAME_" .. bindingAction] == "懲戒一鍵切印" and BINDING_HEADER_SEALECHOTW)
    if savedMinimap then
        assert(layoutMenu.selection == "雙格切印" and not rotation.attributes.type)
        layoutMenu.options["一鍵切印"].select()
    else
        assert(SealEchoTWSettings.retributionLayout == "single" and actionReads == 0, "升級預設單鍵，不依賴快捷列")
    end
    assert(layoutMenu.selection == "一鍵切印" and singleOptions.shown and not dualOptions.shown)
    assert(Advice():find("3.4") and Advice():find("命令 3 → 正義 1"))
    for _, case in ipairs({ {"2,50", "正義 3 → 憤怒 1"}, {"2.60", "正義 2 → 命令 1"},
        {"3.20", "正義 2 → 命令 1"}, {"3.30", "命令 3 → 正義 1"} }) do
        weaponText = "速度 " .. case[1]
        Fire("PLAYER_EQUIPMENT_CHANGED", 16)
        assert(Advice():find(case[2], 1, true))
    end
    weaponText = nil
    Fire("PLAYER_EQUIPMENT_CHANGED", 16)
    assert(Advice():find("約 3.0") and Advice():find("正義 2 → 命令 1"), "無提示資料時扣除加速影響")
    weaponID = nil
    Fire("PLAYER_EQUIPMENT_CHANGED", 16)
    assert(Advice():find("無法") and SealEchoTWSettings.righteousnessStacks == 1)
    weaponID, weaponText = 42, "速度 3.40"
    AdvanceTime(now + 0.5)
    assert(Advice():find("命令 3 → 正義 1"))
    assert(rotation.attributes.type == "macro" and rotation.attributes.macrotext == macro and not IsShown(rotation))
    local buttons = CastButtons()
    local left, right = assert(buttons[-23]), assert(buttons[23])
    assert(buttons[0] == rotation and left.attributes.spell == "命令聖印" and right.attributes.spell == "正義聖印")
    assert(rotation.width == 44 and left.width == 30 and right.width == 30 and left.offsetY == right.offsetY)
    local main = CueIcon(1311704)
    local singleHUD = main.parent.parent
    local centerIcon, centerGlow, key = main.textures[2], main.textures[3], main.textures[4]
    assert(key:GetText() == "" and not IsShown(main), "手動填寫的雙格鍵位不可誤當實際綁鍵")
    boundKey = "Q"
    Fire("UPDATE_BINDINGS")
    AdvanceTime(now)
    assert(key:GetText() == "Q")
    assert(#FindControls("Cooldown") == 0 and not IsListening("SPELL_UPDATE_COOLDOWN") and cooldownReads == 0,
        "懲戒 HUD 和設定預覽不應建立扇形或監聽公共冷卻")
    for _, spell in ipairs({1311703, 1311704}) do
        local echo = dots[spell][1]
        assert(#dots[spell] == 3 and echo.durationFormatter:FormatNumber(5.2) == "6秒")
        local badge = echo.time.anchor
        assert(badge.anchor == echo and badge.relativePoint == "BOTTOM" and badge.offsetY == -12)
        assert(badge.offsetX == (spell == 1311703 and -30 or 30), "回音秒數應在圓點外側")
        for i, dot in ipairs(dots[spell]) do
            assert((dot.time ~= nil) == (i == 1), "每種回音只需一個倒數")
            assert(dot.stackRange.minApplications == i - 1 and dot.stackRange.maxApplications == i)
            assert(dot.highlight.mask and dot.stackBar.width == 5)
        end
    end
    local function IsBright(spell)
        for _, button in ipairs(bright[spell]) do
            if IsShown(button) and (echoStacks[spell] or 0) >= button.stackRange.maxApplications then
                assert(button.highlight.texture == centerIcon.texture)
                return true
            end
        end
        return false
    end
    local function Succeed(id, index)
        CastSeal(id)
        sequenceIndex = index -- 遊戲在插件之後才處理 SUCCEEDED
        AdvanceTime(now)
    end
    FindControls("Button", "預覽手動修正", settingsPanel)[1]:OnClick()
    SlashCmdList.SEALECHOTW("preview")
    assert(singleHUD.shown and not IsShown(rotation) and not IsShown(main), "預覽不可點擊")
    local reads = auraReads
    EnterCombat()
    assert(IsShown(rotation) and IsShown(left) and IsShown(right) and IsShown(main))
    assert(rotation.offsetY == main.offsetY and rotation.parent.height == singleHUD.height)
    assert(IsShown(centerGlow) and centerIcon.texture == 20375 and key:GetText() == "Q")
    assert(not layoutMenu.enabled and lastQuery == "reset=combat 命令聖印, 正義聖印")
    layoutMenu.options["雙格切印"].select()
    assert(SealEchoTWSettings.retributionLayout == "single")
    Fire("UNIT_SPELLCAST_FAILED", "player", "cast", 20375)
    Fire("UNIT_SPELLCAST_INTERRUPTED", "player", "cast", 20375)
    AdvanceTime(now)
    assert(IsShown(centerGlow) and centerIcon.texture == 20375, "失敗或中斷不推進")
    Succeed(20375, 2)
    assert(centerIcon.texture == 20154 and not IsShown(centerGlow) and main == CueIcon(1311703))
    echoStacks[1311703] = 2
    assert(not ActiveNativeHighlight(1311703) and not IsBright(1311703))
    echoStacks[1311703] = 3
    assert(ActiveNativeHighlight(1311703) and IsBright(1311703))
    Fire("PLAYER_TARGET_CHANGED")
    assert(centerIcon.texture == 20154 and rotation.attributes.macrotext == macro)
    Succeed(21084, 1)
    assert(centerIcon.texture == 20375 and not IsBright(1311704) and not IsShown(centerGlow))
    echoStacks[1311703], echoStacks[1311704] = nil, 1
    assert(ActiveNativeHighlight(1311704) and IsBright(1311704))
    SlashCmdList.SEALECHOTW("stacks 2")
    assert(not ActiveNativeHighlight(1311704) and not IsBright(1311704))
    echoStacks[1311704] = 2
    assert(ActiveNativeHighlight(1311704) and IsBright(1311704))
    Succeed(20375, 1)
    echoStacks[1311704], echoStacks[1311703] = nil, 3
    assert(CueIcon(1311703).offsetX == right.offsetX and ActiveNativeHighlight(1311703) and not IsBright(1311703))
    assert(centerIcon.texture == 20375 and not IsShown(centerGlow), "錯序應提示右下修正，不得誤亮中央")
    Succeed(20293, 1)
    echoStacks[1311704], echoStacks[1311703] = 2, nil
    assert(main == CueIcon(1311704) and IsBright(1311704), "手動補印後可接回中央")
    local queries = QueryCastSequence
    QueryCastSequence = nil
    Succeed(20375, 2)
    assert(CueIcon(1311703).offsetX == right.offsetX and key:GetText() == "" and not IsShown(centerGlow))
    QueryCastSequence = queries
    assert(auraReads == reads, "單鍵模式戰鬥中不可掃增益")
    local gear = gearReads
    Fire("PLAYER_EQUIPMENT_CHANGED", 16)
    assert(gearReads == gear)
    LeaveCombat()
    assert(gearReads > gear and rotation.attributes.macrotext == reversed and not IsShown(rotation))
    activeSpell, echoStacks[1311704], echoStacks[1311703] = nil, nil, 3
    Fire("UNIT_AURA", "player")
    assert(rotation.attributes.macrotext == reversed, "帶滿命令回音開場應先正義")
    echoStacks[1311703] = nil
    Fire("UNIT_AURA", "player")
    assert(rotation.attributes.macrotext == macro)
    SlashCmdList.SEALECHOTW("stacks 1")
    layoutMenu.options["雙格切印"].select()
    assert(layoutMenu.selection == "雙格切印" and dualOptions.shown and not singleOptions.shown)
    assert(not rotation.attributes.type and not rotation.attributes.macrotext and not IsShown(rotation))
    assert(not dots[1311703][1].parent.enabled, "雙格模式不執行單鍵的原生監控")
    print("PASS: 單鍵與滑鼠、切印順序與修正、回音秒數和圓點、武器速度、切換版面")
end
CheckSingleLayout()
local hud = CueIcon(1311704).parent.parent
assert(hud.x == 120 and hud.y == -200, "應載入舊的 HUD 位置")
local liveCommandIcon, liveRighteousnessIcon = CueIcon(1311704), CueIcon(1311703)
local castButtons = CastButtons()
local castLeft = assert(castButtons[liveCommandIcon.parent.offsetX], "左格缺少命令聖印施法按鈕")
local castRight = assert(castButtons[liveRighteousnessIcon.parent.offsetX], "右格缺少正義聖印施法按鈕")
local castFrame = castLeft.parent
assert(castFrame == castRight.parent and castFrame.anchor == UIParent, "施法區應獨立於可拖曳的 HUD")
local function AssertAligned(button, icon, tile)
    assert(castFrame.x == hud.x and castFrame.y == hud.y, "施法區應跟著 HUD 定位")
    assert(button.anchor == castFrame and button.point == icon.point and button.relativePoint == icon.relativePoint)
    assert(button.offsetX == icon.offsetX + (tile and tile.offsetX or 0)
        and button.offsetY == icon.offsetY + (tile and tile.offsetY or 0), "點擊位置應對準圖示")
    assert(button.width == icon.width and button.height == icon.height, "點擊範圍只應涵蓋圖示")
end
local function CheckRetributionButtons(visible)
    assert(castLeft.attributes.spell == "命令聖印" and castRight.attributes.spell == "正義聖印")
    assert(castLeft:IsVisible() == visible and castRight:IsVisible() == visible, "兩格只應在懲戒實戰 HUD 顯示時接受點擊")
    if visible then
        for button, icon in pairs({ [castLeft] = liveCommandIcon, [castRight] = liveRighteousnessIcon }) do
            AssertAligned(button, icon, icon.parent)
            assert(button.attributes.spell == C_Spell.GetSpellName(icon.textures[2].texture), "主圖應對應點擊施放的技能")
        end
    end
end
CheckRetributionButtons(false)
local sampleCommand, sampleRighteousness = unpack(FindControls("Frame", nil, sample))
assert(sampleCommand.anchor == sample and sampleRighteousness.anchor == sample, "範例圖示應定位在頁內預覽區")
local commandPreviewIcon = FindControls("Frame", nil, sampleCommand)[1]
local commandGlow = commandPreviewIcon.textures[3]
local righteousnessGlow = FindControls("Frame", nil, sampleRighteousness)[1].textures[3]
local previewPrompt = CommandPrompt(commandPreviewIcon)
assert(IsShown(righteousnessGlow) and not IsShown(commandGlow) and not IsShown(previewPrompt), "預設範例應預覽切正義")
FindControls("Button", "預覽補命令", settingsPanel)[1]:OnClick()
assert(IsShown(previewPrompt) and not IsShown(commandGlow) and not IsShown(righteousnessGlow), "補印預覽只應顯示小牌")
FindControls("Button", "預覽切回命令", settingsPanel)[1]:OnClick()
assert(IsShown(commandGlow) and not IsShown(righteousnessGlow) and not IsShown(previewPrompt) and not hud.shown,
    "回切預覽應顯示高亮並維持戰鬥 HUD 隱藏")
SlashCmdList.SEALECHOTW("preview")
assert(hud.shown)
CheckRetributionButtons(false)
EnterCombat()
CheckRetributionButtons(true)
local openerPrompt = CommandPrompt(liveCommandIcon)
assert(openerPrompt.anchor == liveCommandIcon and openerPrompt.point == "BOTTOM" and openerPrompt.relativePoint == "TOP",
    "補印小牌應顯示在命令圖示上方")
assert(IsShown(openerPrompt) and not IsShown(liveCommandIcon.textures[3]) and not ActiveNativeHighlight(1311704),
    "開戰未掛聖印時應顯示補印小牌")
SlashCmdList.SEALECHOTW("preview")
assert(IsShown(openerPrompt), "戰鬥中不可將可施法的 HUD 切成預覽")
assert(DisplayedStacks(1311703) == nil and DisplayedStacks(1311704) == nil, "沒有回音的圖示應留白")
assert(DisplayedDuration(20375) == nil and DisplayedDuration(21084) == nil, "沒有聖印時應隱藏倒數")
CastSeal(20375)
assert(not IsCueLit(1311704), "掛上命令後應關閉開場提示")
echoStacks[1311703] = 2
assert(not IsCueLit(1311703), "命令回音 2 層時應維持熄燈")
assert(DisplayedStacks(1311703) == "2", "圖示應顯示未達門檻的命令層數")
echoStacks[1311703] = 3
assert(IsCueLit(1311703), "命令回音滿 3 層應提示切正義")
assert(DisplayedDuration(20375) == "30秒" and DisplayedStacks(1311703) == "3", "命令圖示應同時顯示倒數與層數")
CastSeal(21084)
assert(not IsCueLit(1311704), "剛切正義時應等第一刀命中")
assert(DisplayedStacks(1311703) == "3", "換印後仍應看得到待消耗的命令回音")
assert(DisplayedDuration(20375) == nil and DisplayedDuration(21084) == "30秒", "倒數應移到正義圖示")
echoStacks[1311703], echoStacks[1311704] = nil, 1
assert(ActiveNativeHighlight(1311704) and not IsShown(openerPrompt), "正義回音達標時只應高亮命令圖示")
assert(DisplayedStacks(1311703) == nil and DisplayedStacks(1311704) == "1", "回切後應顯示正義第一層")
CheckRetributionButtons(true)
LeaveCombat()
assert(not hud.shown, "脫戰時應隱藏提示")
CheckRetributionButtons(false)
EnterCombat()
assert(hud.shown, "下一場開打後，應立即重新顯示兩個聖印圖示")
assert(IsCueLit(1311704), "尚未到期的正義回音應立即顯示回切提示")
assert(DisplayedDuration(21084) == "30秒", "下一場應顯示尚在生效的正義聖印")

CastSeal(20375)
echoStacks[1311703], echoStacks[1311704] = 3, nil
LeaveCombat()
EnterCombat()
assert(IsCueLit(1311703), "尚未到期的 3 層命令回音應立即提示切正義")

LeaveCombat()
activeSpell = nil
Fire("UNIT_AURA", "player")
EnterCombat()
assert(IsCueLit(1311703) and not IsCueLit(1311704), "未掛聖印但已有 3 層命令回音，應先亮正義")
CastSeal(21084)
assert(not IsCueLit(1311704), "帶著 3 層回音開場切正義，也應等第一刀命中")

echoStacks[1311703] = nil
LeaveCombat()
EnterCombat()
assert(IsCueLit(1311704), "開場掛正義但沒有待消耗的命令回音，應亮命令")

LeaveCombat()
activeSpell, echoStacks[1311703] = nil, 3
Fire("UNIT_AURA", "player")
EnterCombat()
assert(IsCueLit(1311703))
echoStacks[1311703] = nil
AdvanceTime(116)
assert(IsCueLit(1311704) and not IsCueLit(1311703), "上一場的回音到期後應恢復開場補命令的提示")

local setStacks = SlashCmdList.SEALECHOTW
minimapButton:OnClick("RightButton")
assert(quickMenu.options["1 層"].selected(), "右鍵選單應標示目前門檻")
quickMenu.options["3 層"].select()
assert(stackMenu.selection == "3 層", "右鍵改門檻應同步設定頁")
assert(SealEchoTWSettings.righteousnessStacks == 3, "應儲存每個角色選的回切層數")
assert(IsCueLit(1311704), "沒有聖印時，省魔模式也應提醒先上命令")
CastSeal(20375)
echoStacks[1311703] = 3
assert(IsCueLit(1311703), "調高正義門檻後，命令仍然滿 3 層才換正義")
CastSeal(21084)
echoStacks[1311703], echoStacks[1311704] = nil, 1
assert(not IsCueLit(1311704) and DisplayedStacks(1311704) == "1", "正義第一層可見，還沒到省魔門檻")
echoStacks[1311704] = 2
assert(not IsCueLit(1311704))
LeaveCombat()
EnterCombat()
assert(not IsCueLit(1311704) and DisplayedStacks(1311704) == "2", "換怪後仍應依省魔門檻繼續疊正義")
echoStacks[1311704] = 3
assert(IsCueLit(1311704), "正義滿 3 層才提示回切")
echoStacks[1311704] = 2
setStacks("stacks 2")
assert(stackMenu.selection == "2 層", "指令改門檻後應更新設定頁")
assert(IsCueLit(1311704), "戰鬥中下調門檻應立即套用")
echoStacks[1311704] = 1
assert(not IsCueLit(1311704), "門檻為 2 時第一層不應亮命令")
setStacks("stacks 4")
assert(SealEchoTWSettings.righteousnessStacks == 2 and not IsCueLit(1311704), "無效設定應保留原值")
setStacks("stacks 1")
assert(IsCueLit(1311704), "調回預設門檻應立即顯示回切")

setStacks("stacks 2")
echoStacks[1311704] = 2
minimapButton:OnClick("RightButton")
local styleSubmenu = quickMenu.submenus["切印高亮樣式"]
assert(styleSubmenu.options["亮青外框"].selected())
assert(styleSubmenu.options["亮白提示條"] and styleSubmenu.options["金色光暈"])
styleSubmenu.options["桃紅外框"].select()
assert(styleMenu.selection == "桃紅外框", "右鍵改高亮應同步設定頁")
local pink = assert(ActiveNativeHighlight(1311704), "戰鬥中應立即套用選項的高亮樣式")
assert(pink.texture:match("Media\\HighlightFrame$") and pink.color[1] > pink.color[2])
assert(commandGlow.color[1] > commandGlow.color[2], "頁內預覽應即時更新高亮")
assert(not IsShown(openerPrompt) and not IsShown(previewPrompt), "更改回切樣式時應維持兩種提示分開")
setStacks("style white")
local white = assert(ActiveNativeHighlight(1311704))
assert(white.texture:match("WHITE8X8$") and SealEchoTWSettings.highlightStyle == "white")
setStacks("style unknown")
assert(styleMenu.selection == "亮白提示條", "未知樣式應保留原設定")
CastSeal(20375)
echoStacks[1311703], echoStacks[1311704] = 3, nil
assert(ActiveNativeHighlight(1311703).texture:match("WHITE8X8$"), "兩個聖印應套用同一樣式")
setStacks("style gold")
assert(ActiveNativeHighlight(1311703).blend == "ADD", "仍應可選原本的金色光暈")

AdvanceTime(128.25)
assert(DisplayedDuration(20375) == "18秒", "倒數應將剩餘秒數向上取整")
CastSeal(20920)
assert(DisplayedDuration(20375) == "30秒", "重放另一等級的同一聖印應刷新倒數")
activeSpell = nil
Fire("UNIT_AURA", "player")
assert(DisplayedDuration(20375) == nil and DisplayedStacks(1311703) == "3", "移除聖印時應只收起倒數")
CastSeal(20293)
AdvanceTime(158)
assert(DisplayedDuration(21084) == "1秒", "最後一秒應可讀取")
AdvanceTime(158.25)
assert(DisplayedDuration(21084) == nil, "聖印到期時應隱藏倒數")

local autoCommand, autoRighteousness = unpack(FindControls("Button", "恢復自動偵測", dualOptions))
local applyCommand = FindControls("Button", "套用", dualOptions)[1]
commandInput:SetText("  |ALT+2  ")
applyCommand:OnClick()
assert(SealEchoTWSettings.command == "ALT+2" and commandInput:GetText() == "ALT+2", "套用應儲存純文字鍵位")
autoCommand:OnClick()
assert(SealEchoTWSettings.command == nil and commandInput:GetText() == "" and SealEchoTWSettings.righteousness == "ALT+Q")
assert(sampleCommand.textures[2]:GetText() == "2", "命令應恢復顯示原生快捷鍵")
setStacks("key righteousness SHIFT+4")
assert(righteousnessInput:GetText() == "SHIFT+4", "指令改鍵位後應更新設定頁")
autoRighteousness:OnClick()
assert(SealEchoTWSettings.righteousness == nil and righteousnessInput:GetText() == "")
assert(sampleRighteousness.textures[2]:GetText() == "4", "正義應恢復顯示原生快捷鍵")
ActionButton1, ActionButton2 = nil, nil
Fire("ACTIONBAR_SLOT_CHANGED")
AdvanceTime(now)
assert(sampleCommand.textures[2]:GetText() == "未綁定" and sampleRighteousness.textures[2]:GetText() == "未綁定")
CheckRetributionButtons(true)

local move = FindControls("Button", "移動 HUD", settingsPanel)[1]
local reset = FindControls("Button", "還原預設位置", settingsPanel)[1]
assert(not move.enabled and not reset.enabled, "戰鬥中應停用移動及重置位置")
LeaveCombat()
assert(move.enabled and reset.enabled)
move:OnClick()
local finish = FindControls("Button", "完成並返回設定")[1]
assert(hud.shown and hud.mouseEnabled and finish.shown and not settingsPanel:IsVisible())
CheckRetributionButtons(false)
hud:OnDragStart()
hud.x, hud.y = 60, -80
hud:OnDragStop()
finish:OnClick()
assert(not hud.shown and not hud.mouseEnabled and not finish.shown and settingsPanel:IsVisible())
assert(SealEchoTWSettings.x == 60 and SealEchoTWSettings.y == -80, "拖曳結束應儲存位置")
assert(castFrame.x == hud.x and castFrame.y == hud.y, "儲存位置後施法區應對準圖示")
reset:OnClick()
assert(SealEchoTWSettings.x == nil and SealEchoTWSettings.y == nil and hud.x == 0 and hud.y == -136)
move:OnClick()
hud:OnDragStart()
hud.x, hud.y = 90, -90
EnterCombat()
assert(not hud.mouseEnabled and not finish.shown and not settingsPanel:IsVisible(), "進戰應退出拖曳")
assert(hud.x == 0 and hud.y == -136, "拖曳途中進戰應還原上次定位")
CheckRetributionButtons(true)

LeaveCombat()
minimapButton:OnEnter()
assert(GameTooltip.shown and GameTooltip.lines["回切門檻"] == "2 層" and GameTooltip.lines["切印高亮"] == "金色光暈")
local oldAngle = SealEchoTWSettings.minimap.angle
cursorX, cursorY = Minimap.x * Minimap.scale, (Minimap.y - 40) * Minimap.scale
minimapButton:OnMouseDown()
minimapButton:OnDragStart()
assert(not GameTooltip.shown and minimapButton.offsetY < 0 and SealEchoTWSettings.minimap.angle == oldAngle)
minimapButton:OnDragStop()
assert(not minimapButton.OnUpdate and math.abs(SealEchoTWSettings.minimap.angle - 270) < 0.001)
minimapButton:OnClick("LeftButton")
assert(not settingsPanel:IsVisible(), "放開拖曳時不應開啟設定")
minimapButton:OnMouseDown()
minimapButton:OnClick("LeftButton")
minimapToggle:SetChecked(false)
minimapToggle:OnClick()
assert(not minimapButton.shown and SealEchoTWSettings.minimap.hidden)
settingsPanel:Hide()
SlashCmdList.SEALECHOTW("settings")
assert(settingsPanel:IsVisible() and not minimapToggle:GetChecked())
minimapToggle:SetChecked(true)
minimapToggle:OnClick()
assert(minimapButton.shown and not SealEchoTWSettings.minimap.hidden and minimapButton.offsetY < 0)

LeaveCombat()
minimapToggle:SetChecked(true)
minimapToggle:OnClick()
local frameCount = #frames
local displays, enabledBefore = FindControls("AuraContainer"), {}
for _, display in ipairs(displays) do enabledBefore[display] = display.enabled end
assert(#displays > 0 and displays[1].enabled)
assert(minimapButton.shown)
SlashCmdList.SEALECHOTW("preview")
assert(hud.shown)
Fire("ACTIONBAR_SLOT_CHANGED")
talentConfig = 2
Fire("ACTIVE_COMBAT_CONFIG_CHANGED")
assert(not hud.shown and not minimapButton.shown and not IsListening("UPDATE_BINDINGS"), "切到未點天賦的配置應暫停 HUD、小地圖及監聽")
for _, display in ipairs(displays) do assert(display.enabled == false, "停用時應關閉原生增益監控") end
local readsBefore = actionReads
AdvanceTime(now)
assert(actionReads == readsBefore, "停用後已排程的快捷列掃描應略過")
EnterCombat()
assert(not IsShown(castLeft) and not IsShown(castRight), "停用後進戰不應留下隱形施法區")
LeaveCombat()

talentConfig = 1
Fire("ACTIVE_COMBAT_CONFIG_CHANGED")
assert(minimapButton.shown and #frames == frameCount, "再次啟用時應重用原有元件")
for _, display in ipairs(displays) do assert(display.enabled == enabledBefore[display], "重新啟用應只恢復所選版面的監控") end
assert(treeReads == 2, "切換天賦配置時應沿用已找到的節點")

ranks[1], staged = 0, true
Fire("TRAIT_CONFIG_UPDATED")
assert(minimapButton.shown, "同一配置未套用的移除預覽應沿用已確認的狀態")
staged = false
Fire("TRAIT_CONFIG_UPDATED")
assert(not minimapButton.shown and not IsListening("UNIT_AURA"), "洗掉解印之怒應在同一配置立即停用")
ranks[1] = 1
Fire("TRAIT_CONFIG_UPDATED")
assert(minimapButton.shown and #frames == frameCount, "洗點後重新學會應重用元件與偏好")

print("PASS: 職業與天賦啟停、設定頁、小地圖、拖曳、懲戒切印提示與點擊施法")

talentConfig, shieldRanks[2], staged = 2, 1, true
Fire("ACTIVE_COMBAT_CONFIG_CHANGED")
assert(not hud.shown and not next(nativeIcons), "切換到尚未套用神聖之盾的配置時應等待確認")
staged = false
activeSpell, activeExpiration = 20423, now + 30
Fire("TRAIT_CONFIG_UPDATED")
local sealDisplay, shieldDisplay = assert(nativeIcons[20423]), assert(nativeIcons[20925])
local otherSealDisplay = assert(nativeIcons[21084])
assert(minimapButton.shown and move.enabled and not sample.shown, "防護模式可開啟設定與移動，應收起懲戒預覽")
assert(not IsShown(liveCommandIcon) and not IsListening("UNIT_AURA"), "防護模式應停用懲戒顯示與事件")
assert(nativeIcons[1311649] == sealDisplay and nativeIcons[20166] == otherSealDisplay and nativeIcons[407798] == otherSealDisplay,
    "憤怒聖印各等級共用主圖，其他聖印共用小圖示")
assert(otherSealDisplay.anchor == sealDisplay.anchor and otherSealDisplay.icon.width < sealDisplay.anchor.width
    and otherSealDisplay.icon.point == "BOTTOMLEFT", "其他聖印應在左格倒數旁顯示小圖示")
assert(nativeIcons[20927] == shieldDisplay and nativeIcons[20928] == shieldDisplay and nativeIcons[1239570] == shieldDisplay,
    "神聖之盾各等級都應匹配同一個右側原生圖示")
assert(sealDisplay.anchor.offsetX < 0 and shieldDisplay.anchor.offsetX > 0, "聖印應在左側，神聖之盾應在右側")

castButtons = CastButtons()
local castSeal = assert(castButtons[sealDisplay.anchor.offsetX])
local castShield = assert(castButtons[shieldDisplay.anchor.offsetX])
assert(castSeal == castLeft and castShield == castRight, "切換模式應沿用同一對施法按鈕")
assert(castSeal.attributes.spell == "憤怒聖印" and castShield.attributes.spell == "神聖之盾")
assert(castSeal.attributes.spell == C_Spell.GetSpellName(sealDisplay.anchor.textures[2].texture)
    and castShield.attributes.spell == C_Spell.GetSpellName(shieldDisplay.anchor.textures[2].texture),
    "防護兩格的主圖應對應點擊施放的技能")
local function CheckProtectionVisibility(visible)
    assert(hud:IsVisible() == visible and sealDisplay.anchor:IsVisible() == visible
        and shieldDisplay.anchor:IsVisible() == visible, "防護兩格應跟著主 HUD 顯示或隱藏")
    assert(castSeal:IsVisible() == visible and castShield:IsVisible() == visible, "主 HUD 隱藏時不能留下點擊區")
end
CheckProtectionVisibility(savedMinimap)
SetCombatOnly(true)
CheckProtectionVisibility(false)
assert(minimapButton.shown and move.enabled and combatToggle.enabled)
assert(visibilityDrivers[castFrame] == "[combat] show; hide")
for _, action in ipairs({ "preview", "move" }) do
    SlashCmdList.SEALECHOTW(action)
    assert(hud:IsVisible() and not castSeal:IsVisible() and not castShield:IsVisible(), "離戰仍可預覽或拖曳，不能施法")
    SlashCmdList.SEALECHOTW(action)
    CheckProtectionVisibility(false)
end
EnterCombat()
CheckProtectionVisibility(true)
assert(not combatToggle.enabled)
SetCombatOnly(false)
assert(combatToggle.checked and SealEchoTWSettings.combatOnly, "戰鬥鎖定時不能更改 HUD 可見性設定")
LeaveCombat()
CheckProtectionVisibility(false)
SetCombatOnly(false)
CheckProtectionVisibility(true)
assert(SealEchoTWSettings.combatOnly == false and visibilityDrivers[castFrame] == "show")
settingsPanel:Hide()
SlashCmdList.SEALECHOTW("settings")
assert(not combatToggle.checked and combatToggle.enabled, "重新開啟設定頁應保留離戰常駐偏好")
print("PASS: 防護 HUD 預設僅戰鬥顯示、離戰常駐、點擊區、拖曳預覽與戰鬥鎖定")
AssertAligned(castSeal, sealDisplay.anchor)
AssertAligned(castShield, shieldDisplay.anchor)
local shieldSlot = shieldDisplay.anchor
local swipe = assert(FindControls("Cooldown", nil, shieldSlot)[1])
local ready, waiting = unpack(FindControls("Frame", nil, shieldSlot))
assert(ready.textures[3]:GetText() == "補盾" and IsShown(ready) and not IsShown(waiting))
assert(IsListening("SPELL_UPDATE_COOLDOWN") and cooldownReads > 0 and swipe.duration == cooldownBinding.duration)
assert(swipe.drawSwipe and swipe.reverse == false and swipe.hideNumbers and not swipe.edge and not swipe.bling and not swipe.mouseEnabled)
assert(swipe.swipeColor[4] > 0 and swipe.swipeColor[4] < 0.5 and swipe.noCooldownCount)
assert(cooldownBinding.label.parent == waiting and cooldownBinding.label.point == "CENTER")
assert(ready:GetFrameLevel() < shieldDisplay:GetFrameLevel() and waiting:GetFrameLevel() < shieldDisplay:GetFrameLevel()
    and shieldDisplay:GetFrameLevel() < swipe:GetFrameLevel(), "生效的盾圖示應蓋住底層提示，扇形疊在圖示上")
assert(shieldDisplay.time.parent:GetFrameLevel() > swipe:GetFrameLevel()
    and shieldDisplay.count.parent:GetFrameLevel() > swipe:GetFrameLevel(), "扇形不可蓋住增益秒數和次數")
do
    local sampleSwipe
    for _, control in ipairs(FindControls("Cooldown")) do
        if control.parent.parent.parent == settingsPanel then sampleSwipe = control end
    end
    assert(sampleSwipe and sampleSwipe.paused and sampleSwipe.start == now - 2)
    local slot = sampleSwipe.parent
    local cue, cd, labels = unpack(FindControls("Frame", nil, slot))
    assert(IsShown(labels) and not slot.icon.gray and not IsShown(cue) and not IsShown(cd))
    local function PreviewShield(label)
        local button = assert(FindControls("Button", label, settingsPanel)[1])
        assert(IsShown(button) and not IsShown(FindControls("Button", "預覽切正義", settingsPanel)[1]))
        button:OnClick()
        assert(IsShown(ready) and not shieldSlot.icon.gray and IsShown(castShield), "頁內預覽不能改動即時提示和施法")
    end
    PreviewShield("預覽盾耗盡")
    assert(not IsShown(cue) and IsShown(cd) and slot.icon.gray and not IsShown(labels))
    assert(cd.textures[2]:GetText() == "4" and sampleSwipe.start == now - 6)
    PreviewShield("預覽可補盾")
    assert(IsShown(cue) and not IsShown(cd) and not slot.icon.gray and not IsShown(labels) and not sampleSwipe.start)
    PreviewShield("預覽盾生效")
    assert(not IsShown(cue) and not IsShown(cd) and not slot.icon.gray and IsShown(labels))
end

SlashCmdList.SEALECHOTW("move")
assert(not IsShown(castSeal) and not IsShown(castShield), "拖曳時應暫停施法按鈕")
hud:OnDragStart()
hud.x, hud.y = 65, -110
hud:OnDragStop()
SlashCmdList.SEALECHOTW("move")
assert(IsShown(castSeal) and castFrame.x == hud.x and castFrame.y == hud.y, "移動後施法區應對準圖示")
SlashCmdList.SEALECHOTW("move")
hud:OnDragStart()
hud.x, hud.y = -40, -30
EnterCombat()
assert(IsShown(castSeal) and castFrame.x == hud.x and castFrame.y == hud.y,
    "拖曳中進戰應回到最後保存的位置並恢復點擊")
LeaveCombat()

local shieldSpell, shieldExpiration, shieldCharges = 1239570, now + 10, 4
local function ProtectionAura(button)
    if not button.parent.enabled or not IsShown(button) then return end
    if activeSpell and button.candidates[activeSpell] and activeExpiration > now then
        return activeSpell, button.durationFormatter:FormatNumber(activeExpiration - now)
    end
    if shieldSpell and button.candidates[shieldSpell] and shieldExpiration > now then
        return shieldSpell, button.durationFormatter:FormatNumber(shieldExpiration - now),
            button.formatter:FormatNumber(shieldCharges)
    end
end

local shownSeal, sealTime = ProtectionAura(sealDisplay)
assert(shownSeal == 20423 and sealTime == "30秒", "開戰前應顯示已生效的憤怒聖印及倒數")
SlashCmdList.SEALECHOTW("preview")
assert(ProtectionAura(sealDisplay) == nil and ProtectionAura(shieldDisplay) == nil, "預覽時應隱藏即時圖示")
assert(not IsShown(swipe), "拖曳和預覽不能露出真實冷卻")
assert(not IsShown(castSeal) and not IsShown(castShield), "預覽圖示不應觸發施法")
local readsBeforeProtection = auraReads
EnterCombat()
assert(IsShown(castSeal) and IsShown(castShield), "進戰退出預覽後應可點擊施法")
SlashCmdList.SEALECHOTW("preview")
shieldCooldownEnd = now + 8
Fire("SPELL_UPDATE_COOLDOWN")
assert(IsShown(swipe) and swipe.duration == cooldownBinding.duration and cooldownBinding:Text() == "8")
assert(shieldSlot.icon.gray and not shieldDisplay.icon.gray and not IsShown(ready) and IsShown(waiting))
local shownShield, shieldTime, charges = ProtectionAura(shieldDisplay)
assert(shownShield == 1239570 and shieldTime == "10秒" and charges == "4", "開戰應退出預覽並顯示神聖之盾倒數與次數")
CastSeal(21084)
shieldCharges = 1
AdvanceTime(now + 2.3)
shownSeal, sealTime = ProtectionAura(otherSealDisplay)
shownShield, shieldTime, charges = ProtectionAura(shieldDisplay)
assert(ProtectionAura(sealDisplay) == nil and shownSeal == 21084 and sealTime == "28秒",
    "戰鬥中換正義聖印時應在憤怒聖印主圖上顯示正義小圖示與倒數")
assert(castSeal.attributes.spell == "憤怒聖印", "即時增益變動不得改寫左側的施法綁定")
assert(shownShield == 1239570 and shieldTime == "8秒" and charges == "1", "神聖之盾應持續顯示最後一次")
shieldSpell = nil
assert(ProtectionAura(shieldDisplay) == nil and ProtectionAura(otherSealDisplay) == 21084, "用完次數只應收起神聖之盾")
assert(IsShown(waiting) and cooldownBinding:Text() == "6" and not IsShown(ready), "盾提前耗盡時顯示技能剩餘冷卻")
AdvanceTime(shieldCooldownEnd - 0.1)
assert(cooldownBinding:Text() == "1")
AdvanceTime(shieldCooldownEnd)
swipe:OnCooldownDone()
assert(IsShown(ready) and not IsShown(waiting) and not shieldSlot.icon.gray and cooldownBinding:Text() == "")
Fire("SPELL_UPDATE_COOLDOWN")
assert(IsShown(ready) and not shieldSlot.icon.gray, "只有公共冷卻時不應出現神聖之盾冷卻提示")
shieldCooldownEnd = nil
Fire("SPELL_UPDATE_COOLDOWN")
assert(not IsShown(ready) and not IsShown(waiting) and not swipe.duration, "缺少冷卻資料時不能誤報可補盾")
shieldCooldownEnd = now + 2
Fire("SPELL_UPDATE_COOLDOWN")
shieldSpell, shieldExpiration, shieldCharges = 20927, now + 5, 3
AdvanceTime(shieldCooldownEnd)
Fire("SPELL_UPDATE_COOLDOWN")
assert(ProtectionAura(shieldDisplay) == 20927 and not IsShown(waiting) and not shieldSlot.icon.gray,
    "冷卻先結束時，生效中的盾仍應遮住底層補盾提示")
AdvanceTime(activeExpiration)
assert(ProtectionAura(otherSealDisplay) == nil and auraReads == readsBeforeProtection, "聖印到期應收起，防護模式無需讀取受限增益")
assert(IsShown(castSeal) and IsShown(castShield), "增益消失後應維持可補印及補盾")

talentConfig = 1
Fire("ACTIVE_COMBAT_CONFIG_CHANGED")
assert(sealDisplay.parent.enabled and not IsShown(liveCommandIcon), "戰鬥中應延後套用配置切換")
LeaveCombat()
assert(not sealDisplay.parent.enabled and IsListening("UNIT_AURA") and not hud.shown, "離戰後應恢復懲戒模式")
assert(not IsListening("SPELL_UPDATE_COOLDOWN") and not IsShown(swipe))
assert(not swipe.duration and not cooldownBinding.enabled, "停用防護應清除冷卻並停止倒數")
assert(not IsShown(FindControls("Button", "預覽可補盾", settingsPanel)[1]))
CheckRetributionButtons(false)
EnterCombat()
CheckRetributionButtons(true)
assert(IsShown(liveCommandIcon) and IsShown(openerPrompt), "從防護切回懲戒後應正常提示補命令")
LeaveCombat()
shieldRanks[1] = 1
shieldCooldownEnd = now + 3
Fire("TRAIT_CONFIG_UPDATED")
assert(sealDisplay.parent.enabled and not IsShown(liveCommandIcon), "兩個天賦同時點出時應優先顯示防護模式")
assert(IsShown(swipe) and IsShown(waiting) and cooldownBinding:Text() == "3", "切回防護應立即讀取進行中的冷卻")
shieldRanks[1], staged = 0, true
Fire("TRAIT_CONFIG_UPDATED")
assert(sealDisplay.parent.enabled, "未套用的洗點應延用已確認的防護狀態")
staged = false
Fire("TRAIT_CONFIG_UPDATED")
assert(not sealDisplay.parent.enabled and IsListening("UNIT_AURA"), "洗掉神聖之盾後應恢復解印之怒提示")

print("PASS: 防護模式切換、盾增益與冷卻、提前耗盡、補盾提示、排除 GCD、預覽、點擊施法")

-- 在雙格就生效的聖印，換成一鍵版面後也應準時顯示警示。
activeSpell, activeExpiration = 20920, now + 15
Fire("UNIT_AURA", "player")
layoutMenu.options["一鍵切印"].select()
local rotation = SealEchoTWRotationButton
local normal, warning = unpack(sealBars[20920])
assert(normal == sealBars[20375][1] and warning.height == 3 and warning.barColor[2] < 0.3)
assert(rotation.attributes.macrotext == "/castsequence [combat] reset=combat 正義聖印, 命令聖印")
SlashCmdList.SEALECHOTW("move")
hud:OnDragStart()
hud.x, hud.y = 33, -70
hud:OnDragStop()
assert(not IsShown(rotation) and not IsShown(castLeft))
EnterCombat()
assert(IsShown(rotation) and not hud.mouseEnabled and rotation.parent.x == 33 and rotation.parent.y == -70)
assert(IsShown(normal) and not IsShown(warning))
AdvanceTime(activeExpiration - 5)
assert(not IsShown(normal) and IsShown(warning), "最後 5 秒轉為橘紅")
local oldExpiry = activeExpiration
CastSeal(20375)
AdvanceTime(now)
assert(IsShown(normal) and not IsShown(warning), "重放同名不同等級聖印後應清除警示")
AdvanceTime(oldExpiry)
assert(IsShown(normal) and not IsShown(warning))
AdvanceTime(activeExpiration - 5)
assert(IsShown(warning))
AdvanceTime(activeExpiration)
assert(not IsShown(warning) and CueIcon(1311704).offsetX == castLeft.offsetX)
LeaveCombat()
local originalQuery = QueryCastSequence
QueryCastSequence = nil
activeSpell, activeExpiration = 20375, now + 30
Fire("UNIT_AURA", "player")
assert(not rotation.attributes.type and not rotation.attributes.macrotext)
EnterCombat()
assert(not IsShown(rotation) and IsShown(castRight) and CueIcon(1311703).offsetX == castRight.offsetX)
QueryCastSequence = originalQuery
LeaveCombat()
assert(rotation.attributes.type == "macro")
shieldRanks[1] = 1
Fire("TRAIT_CONFIG_UPDATED")
assert(not rotation.attributes.type and not IsShown(rotation) and IsShown(castShield))
assert(castLeft.offsetX == -45 and castRight.offsetX == 45 and castLeft.width == 44)
assert(not IsShown(normal) and not IsShown(warning) and not IsShown(dots[1311703][1].time))
print("PASS: 單鍵拖曳、聖印最後 5 秒變色、重放與過期、序列不可用及轉防護")

local function CheckReminders()
    local target, canAttack, dead, health = true, true, false, 0.21
    local mounted, playerDead, furyAura, learned = false, false, nil, true
    local outOfRange, oom, cooling, watching = false, false, false, false
    local furyReads, queryFails = 0, false
    local name, duration, aura = C_Spell.GetSpellName, C_Spell.GetSpellCooldownDuration, C_UnitAuras.GetPlayerAuraBySpellID
    C_Spell.GetSpellName = function(id)
        if id == 24239 then return "憤怒之錘" end
        if id == 25780 then return "正義之怒" end
        return name(id)
    end
    C_SpellBook = { FindSpellBookSlotForSpell = function(spell)
        assert(not locked)
        if learned then return spell == "憤怒之錘" and 5 or 6 end
    end }
    C_UnitAuras.GetPlayerAuraBySpellID = function(id)
        if id ~= 25780 then return aura(id) end
        furyReads = furyReads + 1
        assert(not locked)
        if queryFails then error("受限增益") end
        return furyAura
    end
    function UnitExists(unit) return unit == "target" and target end
    function UnitCanAttack(unit, other) return unit == "player" and other == "target" and canAttack end
    function UnitIsDeadOrGhost(unit) return unit == "target" and dead or unit == "player" and playerDead end
    function IsMounted() return mounted end
    function issecretvalue(v) return type(v) == "table" and v.secret ~= nil end
    Enum.LuaCurveType = { Step = 1 }
    C_CurveUtil = { CreateCurve = function()
        return {
            SetType = function(_, kind) assert(kind == Enum.LuaCurveType.Step) end,
            AddPoint = function(self, x, y) self[#self + 1] = {x, y} end,
        }
    end }
    function UnitHealthPercent(unit, predicted, curve)
        assert(unit == "target" and not predicted)
        if not health then error("受限目標") end
        local result
        for _, point in ipairs(curve) do
            if health >= point[1] then result = point[2] end
        end
        return { secret = result }
    end
    C_Spell.GetSpellCooldownDuration = function(spell, ignoreGCD)
        if spell ~= "憤怒之錘" then return duration(spell, ignoreGCD) end
        assert(ignoreGCD)
        return { IsActive = function() return { secret = cooling } end }
    end
    C_Spell.EnableSpellRangeCheck = function(spell, enabled)
        assert(spell == "憤怒之錘")
        watching = enabled
    end
    C_Spell.IsSpellInRange = function(spell, unit)
        assert(spell == "憤怒之錘" and unit == "target")
        return not outOfRange
    end
    C_Spell.IsSpellUsable = function() return not oom, oom end

    Fire("SPELLS_CHANGED")
    SlashCmdList.SEALECHOTW("settings")
    local _, hammerToggle, furyToggle = unpack(FindControls("CheckButton", nil, settingsPanel))
    assert(hammerToggle.checked and furyToggle.checked and watching)
    local hammer, fury
    for _, frame in ipairs(frames) do
        if frame.icon and frame.icon.texture == 24239 then hammer = frame end
        if frame.attributes.spell == "正義之怒" then fury = frame end
    end
    assert(hammer and not hammer.mouseEnabled and not IsShown(hammer) and hammer.parent.offsetX == 45)
    assert(fury and fury:IsVisible() and fury.attributes.type == "spell" and fury.attributes.unit == "player")
    assert(fury.parent.anchor == castFrame and fury.parent.offsetX == -45 and fury.mouseEnabled)
    assert(fury.parent.offsetY > 0 and fury.width == 30 and #fury.clicks == 2)
    SetCombatOnly(true)
    CheckProtectionVisibility(false)
    assert(fury:IsVisible(), "離戰隱藏主 HUD 時仍可用獨立的正義之怒提醒")
    local function CheckFury(value, expected)
        furyAura = value
        Fire("UNIT_AURA", "player")
        assert(fury:IsVisible() == expected)
    end
    CheckFury({}, false)
    CheckFury({ secret = true }, false)
    queryFails = true
    CheckFury(nil, false)
    queryFails = false
    CheckFury(nil, true)
    mounted = true
    Fire("PLAYER_MOUNT_DISPLAY_CHANGED")
    assert(not fury:IsVisible())
    mounted = false
    Fire("PLAYER_MOUNT_DISPLAY_CHANGED")
    assert(fury:IsVisible())
    health = 0.2
    Fire("UNIT_HEALTH", "target")
    assert(IsShown(hammer) and hammer.border.shown and not hammer.icon.gray)
    for _, action in ipairs({ "preview", "move" }) do
        SlashCmdList.SEALECHOTW(action)
        assert(not fury:IsVisible() and not IsShown(hammer), "預覽與拖曳應隱藏額外提示及點擊區")
        SlashCmdList.SEALECHOTW(action)
        assert(fury:IsVisible() and IsShown(hammer))
        CheckProtectionVisibility(false)
    end
    local reads = furyReads
    EnterCombat()
    Fire("UNIT_AURA", "player")
    assert(not fury:IsVisible() and furyReads == reads and not furyToggle.enabled)
    assert(IsShown(hammer) and IsShown(castShield))
    outOfRange = true
    Fire("SPELL_RANGE_CHECK_UPDATE")
    assert(hammer.icon.gray and hammer.label:GetText() == "距離過遠" and not hammer.border.shown)
    outOfRange, oom = false, true
    Fire("SPELL_UPDATE_USABLE")
    assert(hammer.icon.gray and hammer.label:GetText() == "法力不足")
    oom, cooling = false, true
    Fire("SPELL_UPDATE_COOLDOWN")
    assert(not IsShown(hammer))
    cooling = false
    Fire("SPELL_UPDATE_COOLDOWN")
    assert(IsShown(hammer) and hammer.border.shown and hammer.label:GetText() == "憤怒之錘")
    for _, case in ipairs({
        {false, true, false, 0.1}, {true, false, false, 0.1}, {true, true, true, 0},
        {true, true, false, 0.201}, {true, true, false, false},
    }) do
        target, canAttack, dead, health = unpack(case)
        Fire("PLAYER_TARGET_CHANGED")
        assert(not IsShown(hammer), "未知、友善、死亡、未進斬殺線的目標不應提示")
    end
    health = 0.1
    Fire("UNIT_HEALTH", "target")
    assert(IsShown(hammer))
    playerDead = true
    Fire("PLAYER_DEAD")
    assert(not IsShown(hammer) and not fury:IsVisible())
    LeaveCombat()
    assert(not fury:IsVisible())
    CheckProtectionVisibility(false)
    playerDead = false
    Fire("PLAYER_ALIVE")
    assert(fury:IsVisible() and IsShown(hammer))
    local function Toggle(button, enabled)
        button:SetChecked(enabled)
        button:OnClick()
    end
    Toggle(hammerToggle, false)
    Toggle(furyToggle, false)
    assert(not IsShown(hammer) and not fury:IsVisible() and not IsListening("UNIT_HEALTH") and not watching)
    assert(SealEchoTWSettings.showHammer == false and SealEchoTWSettings.showFury == false)
    local count = #frames
    Toggle(hammerToggle, true)
    Toggle(furyToggle, true)
    assert(IsShown(hammer) and fury:IsVisible() and #frames == count)
    shieldRanks[1] = 0
    Fire("TRAIT_CONFIG_UPDATED")
    assert(not fury:IsVisible() and IsShown(hammer) and hammer.parent.offsetX == 0)
    EnterCombat()
    assert(IsShown(rotation) and IsShown(hammer) and not fury:IsVisible())
    LeaveCombat()
    layoutMenu.options["雙格切印"].select()
    EnterCombat()
    assert(IsShown(hammer) and hammer.parent.offsetX == 45 and not fury:IsVisible())
    CheckRetributionButtons(true)
    LeaveCombat()
    ranks[1] = 0
    Fire("TRAIT_CONFIG_UPDATED")
    assert(not hud.shown and IsShown(hammer) and hammer.parent.anchor == UIParent and not fury:IsVisible())
    learned = false
    Fire("SPELLS_CHANGED")
    assert(not IsShown(hammer) and not watching and not IsListening("UNIT_HEALTH"))
    C_SpellBook.IsSpellKnown = function(id) return id == 24275 end
    Fire("SPELLS_CHANGED")
    assert(IsShown(hammer) and watching, "只學會第一級且名稱查詢無結果時仍應提示")
    C_SpellBook.IsSpellKnown = nil
    Fire("SPELLS_CHANGED")
    print("PASS: 通用憤怒之錘、受限血量、斬殺門檻、距離與冷卻、防護補正義之怒、戰鬥鎖定與開關")
end
CheckReminders()
