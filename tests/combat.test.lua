local frames, nativeCues = {}, {}
local locked, activeSpell, echoStacks = false, nil, 0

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

function Widget:CreateTexture() return WidgetInstance(self) end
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
function GetTime() return 100 end
function InCombatLockdown() return locked end
function IsPlayerSpell() return true end

UIParent = WidgetInstance()
C_Spell = { GetSpellTexture = function(id) return id end }
C_Timer = { After = function() end }
C_UnitAuras = {
    GetPlayerAuraBySpellID = function(id)
        assert(not locked, "戰鬥鎖定時不得掃描聖印增益")
        if id == activeSpell then return { expirationTime = 130 } end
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

local function IsCueLit(spell)
    local cue = assert(nativeCues[spell])
    local glowParent = cue.parent.parent
    return frames[1].shown and glowParent.alpha == 1 and echoStacks >= cue.stackRange.maxApplications
end

assert(loadfile(arg[1] or "SealEchoTW.lua"))()
Fire("PLAYER_LOGIN")
EnterCombat()
CastSeal(21084)
echoStacks = 3
assert(IsCueLit(1311704), "正義回音應顯示回切命令的提示")
LeaveCombat()
assert(not frames[1].shown, "脫戰時應隱藏提示")
EnterCombat()
assert(frames[1].shown, "下一場開打後，應立即重新顯示兩個聖印圖示")
assert(IsCueLit(1311704), "尚未到期的正義回音應立即顯示回切提示")

echoStacks = 0
assert(not IsCueLit(1311704), "回音到期後應熄燈")
CastSeal(20375)
echoStacks = 2
assert(not IsCueLit(1311703), "命令回音 2 層時應維持熄燈")
echoStacks = 3
assert(IsCueLit(1311703), "命令回音滿 3 層應提示切正義")
LeaveCombat()
EnterCombat()
assert(IsCueLit(1311703), "尚未到期的 3 層命令回音應立即提示切正義")

print("PASS: 進戰／脫戰顯示與跨戰鬥保留切印提示")
