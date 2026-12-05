local frames, nativeCues, nativeCounts, nativeDurations = {}, {}, {}, {}
local locked, activeSpell, activeExpiration = false, nil, nil
local echoStacks = {}
local now, timers = 100, {}
local settingsPanel, openedCategory

local Widget = {}
local function WidgetInstance(parent)
    return setmetatable({ parent = parent, alpha = 1, shown = true, events = {} }, { __index = Widget })
end

function Widget:SetShown(shown)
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
function Widget:RegisterEvent(event) self.events[event] = true end
function Widget:SetFrameLevel(level) self.level = level end
function Widget:GetFrameLevel() return self.level or 0 end
function Widget:SetTexture(path) self.texture = path end
function Widget:SetBlendMode(mode) self.blend = mode end
function Widget:SetVertexColor(...) self.color = { ... } end
function Widget:SetText(text) self.text = text end
function Widget:GetText() return self.text or "" end
function Widget:SetEnabled(enabled) self.enabled = enabled end
function Widget:EnableMouse(enabled) self.mouseEnabled = enabled end
function Widget:SetPoint(point, anchor, relativePoint, x, y)
    self.anchor = anchor
    self.point = point
    self.relativePoint = relativePoint
    if point == "CENTER" and anchor == UIParent then
        self.x, self.y = x, y
    end
end
function Widget:GetCenter() return self.x or 0, self.y or 0 end
function Widget:StartMoving() self.dragging = true end
function Widget:StopMovingOrSizing() self.dragging = false end
Widget.RegisterUnitEvent = Widget.RegisterEvent

function Widget:SetupMenu(generator)
    self.options = {}
    generator(self, {
        CreateRadio = function(_, label, isSelected, setSelected, value)
            self.options[label] = {
                selected = function() return isSelected(value) end,
                select = function() setSelected(value) end,
            }
        end,
    })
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

for _, method in ipairs({
    "SetSize", "SetFrameStrata", "SetMovable", "SetClampedToScreen", "SetClampRectInsets", "RegisterForDrag",
    "SetAllPoints", "SetColorTexture", "SetTexCoord", "SetAutoFocus", "ClearFocus",
    "SetWidth", "SetWordWrap", "SetJustifyH", "ClearAllPoints",
    "SetAuraProcessingPolicy", "SetUnit", "SetAuraSlotEnabled",
}) do
    Widget[method] = function() end
end

function CreateFrame(kind, _, parent)
    local frame = WidgetInstance(parent)
    frame.kind = kind
    frames[#frames + 1] = frame
    return frame
end

function UnitClass() return "聖騎士", "PALADIN" end
function GetTime() return now end
function InCombatLockdown() return locked end
function IsPlayerSpell() return true end
function GetActionInfo(slot) return "spell", slot == 1 and 20375 or 21084 end
function GetBindingKey(action) return action == "ACTIONBUTTON1" and "2" or "4" end
function GetBindingText(key) return key end

UIParent = WidgetInstance()
Enum = { NumericRuleFormatRounding = { Up = 1 } }
C_Spell = { GetSpellTexture = function(id) return id end }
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
end

local function LeaveCombat()
    locked = false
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
local addon = {}
assert(loadfile(folder .. "Settings.lua"))("SealEchoTW", addon)
assert(loadfile(source))("SealEchoTW", addon)
SealEchoTWSettings = { command = "Q", righteousness = "ALT+Q", x = 120, y = -200 }
ActionButton1 = { action = 1, bindingAction = "ACTIONBUTTON1" }
ActionButton2 = { action = 2, bindingAction = "ACTIONBUTTON2" }
Fire("PLAYER_LOGIN")
AdvanceTime(now)
assert(SealEchoTWSettings.righteousnessStacks == 1, "舊版設定應沿用 1 層回切")
SlashCmdList.SEALECHOTW("settings")
assert(openedCategory == 7 and settingsPanel:IsVisible(), "設定指令應開啟插件設定頁")
local stackMenu, styleMenu = unpack(FindControls("DropdownButton", nil, settingsPanel))
assert(stackMenu.selection == "1 層" and styleMenu.selection == "亮青外框", "舊版設定應顯示預設門檻與樣式")
assert(styleMenu.options["桃紅外框"] and styleMenu.options["亮白提示條"] and styleMenu.options["金色光暈"])
local commandInput, righteousnessInput = unpack(FindControls("EditBox", nil, settingsPanel))
assert(commandInput:GetText() == "Q" and righteousnessInput:GetText() == "ALT+Q", "應載入舊的鍵位文字")
local hud = frames[1]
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
assert(not frames[1].shown, "脫戰時應隱藏提示")
EnterCombat()
assert(frames[1].shown, "下一場開打後，應立即重新顯示兩個聖印圖示")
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
stackMenu.options["3 層"].select()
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
styleMenu.options["桃紅外框"].select()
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

print("PASS: 補命令小牌、回切高亮、三種頁內預覽、聖印倒數、層數、鍵位文字及拖曳位置")
