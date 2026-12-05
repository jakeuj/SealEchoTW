local frames, nativeCues = {}, {}
local locked, activeSpell = false, nil
local echoStacks = {}
local now, timers = 100, {}

local Widget = {}
local function WidgetInstance(parent)
    return setmetatable({ parent = parent, alpha = 1, shown = true, events = {} }, { __index = Widget })
end

function Widget:Hide() self.shown = false end
function Widget:SetShown(shown) self.shown = shown end
function Widget:SetAlpha(alpha) self.alpha = alpha end
function Widget:SetScript(event, callback) self[event] = callback end
function Widget:RegisterEvent(event) self.events[event] = true end
Widget.RegisterUnitEvent = Widget.RegisterEvent

function Widget:CreateTexture()
    local texture = WidgetInstance(self)
    self.textures = self.textures or {}
    self.textures[#self.textures + 1] = texture
    return texture
end
Widget.CreateFontString = Widget.CreateTexture
Widget.GetStatusBarTexture = Widget.CreateTexture

function Widget:AddAuraSlot(_, _, options)
    local spell = next(options.candidateFilters.includeSpellIDs)
    local button = WidgetInstance(self)
    options.initializeFrame(button)
    nativeCues[spell] = button
end

function Widget:SetApplicationBar(_, options) self.stackRange = options end

for _, method in ipairs({
    "SetSize", "SetFrameStrata", "SetMovable", "SetClampedToScreen", "RegisterForDrag",
    "SetAllPoints", "SetPoint", "SetColorTexture", "SetTexture", "SetTexCoord", "SetBlendMode",
    "SetVertexColor", "SetWidth", "SetWordWrap", "SetText", "EnableMouse", "ClearAllPoints",
    "SetEnabled", "SetAuraProcessingPolicy", "SetUnit", "SetAuraSlotEnabled", "SetStatusBarTexture",
}) do
    Widget[method] = function() end
end

function CreateFrame(_, _, parent)
    local frame = WidgetInstance(parent)
    frames[#frames + 1] = frame
    return frame
end

function UnitClass() return "聖騎士", "PALADIN" end
function GetTime() return now end
function InCombatLockdown() return locked end
function IsPlayerSpell() return true end

UIParent = WidgetInstance()
C_Spell = { GetSpellTexture = function(id) return id end }
C_Timer = {
    After = function(delay, callback)
        -- 本測試只推進回音／聖印到期，鍵位掃描與戰鬥顯示無關。
        if delay > 0 then timers[#timers + 1] = { at = now + delay, callback = callback } end
    end,
}
C_UnitAuras = {
    GetPlayerAuraBySpellID = function(id)
        assert(not locked, "戰鬥鎖定時不得掃描聖印增益")
        if id == activeSpell then return { expirationTime = 130 } end
        if echoStacks[id] then return { applications = echoStacks[id], expirationTime = 115 } end
    end,
}
CustomAuraContainerAuraProcessingPolicy = { None = 0 }
SlashCmdList = {}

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
    activeSpell = spell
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

local function IsCueLit(spell)
    local cue = assert(nativeCues[spell])
    local glowParent = cue.parent.parent
    local directGlow = glowParent.parent.textures[3]
    local nativeGlow = glowParent.alpha == 1 and (echoStacks[spell] or 0) >= cue.stackRange.maxApplications
    return frames[1].shown and (directGlow.shown or nativeGlow)
end

assert(loadfile(arg[1] or "SealEchoTW.lua"))()
Fire("PLAYER_LOGIN")
EnterCombat()
assert(IsCueLit(1311704), "開戰未掛聖印時應亮命令")
CastSeal(20375)
assert(not IsCueLit(1311704), "掛上命令後應關閉開場提示")
echoStacks[1311703] = 2
assert(not IsCueLit(1311703), "命令回音 2 層時應維持熄燈")
echoStacks[1311703] = 3
assert(IsCueLit(1311703), "命令回音滿 3 層應提示切正義")
CastSeal(21084)
assert(not IsCueLit(1311704), "剛切正義時應等第一刀命中")
echoStacks[1311703], echoStacks[1311704] = nil, 1
assert(IsCueLit(1311704), "正義回音應顯示回切命令的提示")
LeaveCombat()
assert(not frames[1].shown, "脫戰時應隱藏提示")
EnterCombat()
assert(frames[1].shown, "下一場開打後，應立即重新顯示兩個聖印圖示")
assert(IsCueLit(1311704), "尚未到期的正義回音應立即顯示回切提示")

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

print("PASS: 開戰補印、3 層換印、命中回切及跨戰鬥提示")
