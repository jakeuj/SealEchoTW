local _, addon = ...
if not addon.isPaladin then return end

local unsealedWrath = 1310735
local holyShield = addon.holyShieldSpellID
local talentNodes = {}

local function Read(api, ...)
    if not api then return end
    local ok, value = pcall(api, ...)
    if ok and not (issecretvalue and issecretvalue(value)) then return value end
end

local function ActiveConfig()
    local configID = Read(C_ClassTalents and C_ClassTalents.GetActiveConfigID)
    if type(configID) == "number" and configID > 0 then return configID end
    local specs = C_SpecializationInfo
    local group = Read(specs and specs.GetActiveSpecGroup) or 1
    configID = Read(specs and specs.GetCombatConfigIDForSpecGroup, group)
    if type(configID) == "number" and configID > 0 then return configID end
end

local function FindNodes(traits, configID)
    local matches = talentNodes[configID]
    if matches and matches[unsealedWrath] and matches[holyShield] then return matches end
    matches = matches or {}
    talentNodes[configID] = matches
    local config = Read(traits.GetConfigInfo, configID)
    for _, treeID in ipairs(config and config.treeIDs or {}) do
        for _, nodeID in ipairs(Read(traits.GetTreeNodes, treeID) or {}) do
            local node = Read(traits.GetNodeInfo, configID, nodeID)
            for _, entryID in ipairs(node and node.entryIDs or {}) do
                local entry = Read(traits.GetEntryInfo, configID, entryID)
                local definition = entry and entry.definitionID and Read(traits.GetDefinitionInfo, entry.definitionID)
                local spellID = definition and definition.spellID
                if spellID == unsealedWrath or spellID == holyShield then
                    matches[spellID] = { nodeID = nodeID, entryID = entryID }
                    if matches[unsealedWrath] and matches[holyShield] then return matches end
                end
            end
        end
    end
    return matches
end

local function KnowsSpell(spellID)
    local playerSpell = Read(IsPlayerSpell, spellID)
    local knownSpell = Read(IsSpellKnown, spellID)
    if playerSpell ~= nil or knownSpell ~= nil then
        return playerSpell == true or knownSpell == true
    end
end

local function ReadRank(traits, configID, match)
    local node = match and Read(traits.GetNodeInfo, configID, match.nodeID)
    local rank = node and node.currentRank
    if (issecretvalue and issecretvalue(rank)) or type(rank) ~= "number" then return end
    local entry = node.activeEntry
    return rank > 0 and (not entry or entry.entryID == match.entryID)
end

function addon.ReadTalent()
    local traits = C_Traits
    local hasConfigAPI = (C_ClassTalents and C_ClassTalents.GetActiveConfigID)
        or (C_SpecializationInfo and C_SpecializationInfo.GetCombatConfigIDForSpecGroup)
    if not (hasConfigAPI and traits and traits.GetConfigInfo and traits.GetTreeNodes
        and traits.GetNodeInfo and traits.GetEntryInfo and traits.GetDefinitionInfo) then
        return KnowsSpell(unsealedWrath), nil, KnowsSpell(holyShield)
    end

    local configID = ActiveConfig()
    if not configID then return end
    if traits.ConfigHasStagedChanges and Read(traits.ConfigHasStagedChanges, configID) ~= false then
        return nil, configID
    end
    local matches = FindNodes(traits, configID)
    return ReadRank(traits, configID, matches[unsealedWrath]), configID, ReadRank(traits, configID, matches[holyShield])
end
