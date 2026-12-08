local frames, nativeCues, nativeCounts, nativeDurations = {}, {}, {}, {}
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
function Widget:SetAlpha(alpha) self.alpha = alpha end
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
function Widget:SetFrameLevel(level) self.level = level end
function Widget:GetFrameLevel() return self.level or 0 end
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
    if button.stackRange then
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
    self.stackRange = options
    self.highlight = bar:GetStatusBarTexture()
end
function Widget:SetApplicationCount(_, options) self.formatter = options.formatter end
function Widget:SetDurationText(_, options) self.durationFormatter = options.textFormatter end
function Widget:SetIcon(icon) self.icon = icon end

for _, method in ipairs({
    "SetFrameStrata", "SetMovable", "SetClampedToScreen", "SetClampRectInsets", "RegisterForDrag",
    "SetHighlightTexture",
    "SetAllPoints", "SetColorTexture", "SetTexCoord", "SetAutoFocus", "ClearFocus",
    "SetWidth", "SetWordWrap", "SetJustifyH", "ClearAllPoints",
    "SetAuraProcessingPolicy", "SetUnit", "SetAuraSlotEnabled",
}) do
    Widget[method] = function() end
end

function CreateFrame(kind, _, parent, template)
    local frame = WidgetInstance(parent)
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
function GetBindingKey(action) return action == "ACTIONBUTTON1" and "2" or "4" end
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
Enum = { NumericRuleFormatRounding = { Up = 1 } }
C_Spell = {
    GetSpellTexture = function(id) return id end,
    GetSpellName = function(id) return ({ [1311649] = "憤怒聖印", [20925] = "神聖之盾" })[id] end,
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
    while not icon.textures or not icon.textures[3] do icon = icon.parent end
    return icon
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
if savedMinimap then SealEchoTWSettings.minimap = { angle = 180, hidden = true } end
ActionButton1 = { action = 1, bindingAction = "ACTIONBUTTON1" }
ActionButton2 = { action = 2, bindingAction = "ACTIONBUTTON2" }
Fire("PLAYER_LOGIN")
AdvanceTime(now)
assert(not IsListening("UNIT_AURA") and #FindControls("AuraContainer") == 0 and #FindControls("Button", nil, Minimap) == 0,
    "天賦尚未讀取時應只登記設定與天賦監聽")
SlashCmdList.SEALECHOTW("settings")
assert(settingsPanel:IsVisible() and not FindControls("Button", "預覽補命令", settingsPanel)[1].enabled)
assert(#FindControls("Frame", nil, FindControls("Frame", nil, settingsPanel)[1]) == 0, "停用時不必建範例圖示")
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
local stackMenu, styleMenu = unpack(FindControls("DropdownButton", nil, settingsPanel))
assert(stackMenu.selection == "1 層" and styleMenu.selection == "亮青外框", "舊版設定應顯示預設門檻與樣式")
assert(styleMenu.options["桃紅外框"] and styleMenu.options["亮白提示條"] and styleMenu.options["金色光暈"])
local commandInput, righteousnessInput = unpack(FindControls("EditBox", nil, settingsPanel))
assert(commandInput:GetText() == "Q" and righteousnessInput:GetText() == "ALT+Q", "應載入舊的鍵位文字")
local hud = CueIcon(1311704).parent.parent
assert(hud.x == 120 and hud.y == -200, "應載入舊的 HUD 位置")
local sample = FindControls("Frame", nil, settingsPanel)[1]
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
EnterCombat()
local liveCommandIcon = CueIcon(1311704)
local openerPrompt = CommandPrompt(liveCommandIcon)
assert(openerPrompt.anchor == liveCommandIcon and openerPrompt.point == "BOTTOM" and openerPrompt.relativePoint == "TOP",
    "補印小牌應顯示在命令圖示上方")
assert(IsShown(openerPrompt) and not IsShown(liveCommandIcon.textures[3]) and not ActiveNativeHighlight(1311704),
    "開戰未掛聖印時應顯示補印小牌")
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
LeaveCombat()
assert(not hud.shown, "脫戰時應隱藏提示")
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

local autoCommand, autoRighteousness = unpack(FindControls("Button", "恢復自動偵測", settingsPanel))
local applyCommand = FindControls("Button", "套用", settingsPanel)[1]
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

local move = FindControls("Button", "移動 HUD", settingsPanel)[1]
local reset = FindControls("Button", "還原預設位置", settingsPanel)[1]
assert(not move.enabled and not reset.enabled, "戰鬥中應停用移動及重置位置")
LeaveCombat()
assert(move.enabled and reset.enabled)
move:OnClick()
local finish = FindControls("Button", "完成並返回設定")[1]
assert(hud.shown and hud.mouseEnabled and finish.shown and not settingsPanel:IsVisible())
hud:OnDragStart()
hud.x, hud.y = 60, -80
hud:OnDragStop()
finish:OnClick()
assert(not hud.shown and not hud.mouseEnabled and not finish.shown and settingsPanel:IsVisible())
assert(SealEchoTWSettings.x == 60 and SealEchoTWSettings.y == -80, "拖曳結束應儲存位置")
reset:OnClick()
assert(SealEchoTWSettings.x == nil and SealEchoTWSettings.y == nil and hud.x == 0 and hud.y == -136)
move:OnClick()
EnterCombat()
assert(not hud.mouseEnabled and not finish.shown and not settingsPanel:IsVisible(), "進戰應退出拖曳")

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
local displays = FindControls("AuraContainer")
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

talentConfig = 1
Fire("ACTIVE_COMBAT_CONFIG_CHANGED")
assert(minimapButton.shown and #frames == frameCount, "再次啟用時應重用原有元件")
for _, display in ipairs(displays) do assert(display.enabled, "重新啟用後應恢復原生增益監控") end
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

print("PASS: 職業與天賦啟停、設定頁、小地圖、拖曳和原有戰鬥提示")

talentConfig, shieldRanks[2], staged = 2, 1, true
Fire("ACTIVE_COMBAT_CONFIG_CHANGED")
assert(not hud.shown and not next(nativeIcons), "切換到尚未套用神聖之盾的配置時應等待確認")
staged = false
activeSpell, activeExpiration = 20423, now + 30
Fire("TRAIT_CONFIG_UPDATED")
local sealDisplay, shieldDisplay = assert(nativeIcons[20423]), assert(nativeIcons[20925])
assert(minimapButton.shown and move.enabled and not sample.shown, "防護模式可開啟設定與移動，應收起懲戒預覽")
assert(not IsShown(liveCommandIcon) and not IsListening("UNIT_AURA"), "防護模式應停用懲戒顯示與事件")
assert(nativeIcons[21084] == sealDisplay and nativeIcons[20166] == sealDisplay and nativeIcons[407798] == sealDisplay,
    "切換各類聖印時應重用同一個左側原生圖示")
assert(nativeIcons[20927] == shieldDisplay and nativeIcons[20928] == shieldDisplay and nativeIcons[1239570] == shieldDisplay,
    "神聖之盾各等級都應匹配同一個右側原生圖示")
assert(sealDisplay.anchor.offsetX < 0 and shieldDisplay.anchor.offsetX > 0, "聖印應在左側，神聖之盾應在右側")

local castButtons = {}
for _, button in ipairs(FindControls("Button")) do
    if button.template == "SecureActionButtonTemplate" then castButtons[button.offsetX] = button end
end
local castSeal = assert(castButtons[sealDisplay.anchor.offsetX])
local castShield = assert(castButtons[shieldDisplay.anchor.offsetX])
local castFrame = castSeal.parent
assert(castFrame == castShield.parent and castFrame.anchor == UIParent, "施法區應獨立於可拖曳的 HUD")
assert(castSeal.attributes.spell == "憤怒聖印" and castShield.attributes.spell == "神聖之盾")
for _, button in pairs(castButtons) do
    assert(button.attributes.type == "spell" and button.mouseEnabled and not button.OnClick)
    assert(#button.clicks == 2 and button.clicks[1] == "LeftButtonUp" and button.clicks[2] == "LeftButtonDown")
    assert(IsShown(button), "防護模式應顯示施法按鈕")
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
assert(not IsShown(castSeal) and not IsShown(castShield), "預覽圖示不應觸發施法")
local readsBeforeProtection = auraReads
EnterCombat()
assert(IsShown(castSeal) and IsShown(castShield), "進戰退出預覽後應可點擊施法")
local shownShield, shieldTime, charges = ProtectionAura(shieldDisplay)
assert(shownShield == 1239570 and shieldTime == "10秒" and charges == "4", "開戰應退出預覽並顯示神聖之盾倒數與次數")
CastSeal(21084)
shieldCharges = 1
AdvanceTime(now + 2.3)
shownSeal, sealTime = ProtectionAura(sealDisplay)
shownShield, shieldTime, charges = ProtectionAura(shieldDisplay)
assert(shownSeal == 21084 and sealTime == "28秒", "戰鬥中換印時左側應跟著更新")
assert(castSeal.attributes.spell == "憤怒聖印", "即時增益變動不得改寫左側的施法綁定")
assert(shownShield == 1239570 and shieldTime == "8秒" and charges == "1", "神聖之盾應持續顯示最後一次")
shieldSpell = nil
assert(ProtectionAura(shieldDisplay) == nil and ProtectionAura(sealDisplay) == 21084, "用完次數只應收起神聖之盾")
AdvanceTime(activeExpiration)
assert(ProtectionAura(sealDisplay) == nil and auraReads == readsBeforeProtection, "聖印到期應收起，防護模式無需讀取受限增益")
assert(IsShown(castSeal) and IsShown(castShield), "增益消失後應維持可補印及補盾")

talentConfig = 1
Fire("ACTIVE_COMBAT_CONFIG_CHANGED")
assert(sealDisplay.parent.enabled and not IsShown(liveCommandIcon), "戰鬥中應延後套用配置切換")
LeaveCombat()
assert(not sealDisplay.parent.enabled and IsListening("UNIT_AURA") and not hud.shown, "離戰後應恢復懲戒模式")
assert(not IsShown(castSeal) and not IsShown(castShield), "懲戒模式應停用防護施法按鈕")
EnterCombat()
assert(IsShown(liveCommandIcon) and IsShown(openerPrompt), "從防護切回懲戒後應正常提示補命令")
LeaveCombat()
shieldRanks[1] = 1
Fire("TRAIT_CONFIG_UPDATED")
assert(sealDisplay.parent.enabled and not IsShown(liveCommandIcon), "兩個天賦同時點出時應優先顯示防護模式")
shieldRanks[1], staged = 0, true
Fire("TRAIT_CONFIG_UPDATED")
assert(sealDisplay.parent.enabled, "未套用的洗點應延用已確認的防護狀態")
staged = false
Fire("TRAIT_CONFIG_UPDATED")
assert(not sealDisplay.parent.enabled and IsListening("UNIT_AURA"), "洗掉神聖之盾後應恢復解印之怒提示")

print("PASS: 防護模式啟用及切換、聖印倒數、神聖之盾倒數與次數、點擊施法")
