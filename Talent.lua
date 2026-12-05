local _, addon = ...
if not addon.isPaladin then return end

local talentID = 1310735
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

local function FindNode(traits, configID)
    local config = Read(traits.GetConfigInfo, configID)
    for _, treeID in ipairs(config and config.treeIDs or {}) do
        for _, nodeID in ipairs(Read(traits.GetTreeNodes, treeID) or {}) do
            local node = Read(traits.GetNodeInfo, configID, nodeID)
            for _, entryID in ipairs(node and node.entryIDs or {}) do
                local entry = Read(traits.GetEntryInfo, configID, entryID)
                local definition = entry and entry.definitionID and Read(traits.GetDefinitionInfo, entry.definitionID)
                if definition and definition.spellID == talentID then
                    local match = { nodeID = nodeID, entryID = entryID }
                    talentNodes[configID] = match
                    return match
                end
            end
        end
    end
end

function addon.ReadTalent()
    local traits = C_Traits
    local hasConfigAPI = (C_ClassTalents and C_ClassTalents.GetActiveConfigID)
        or (C_SpecializationInfo and C_SpecializationInfo.GetCombatConfigIDForSpecGroup)
    if not (hasConfigAPI and traits and traits.GetConfigInfo and traits.GetTreeNodes
        and traits.GetNodeInfo and traits.GetEntryInfo and traits.GetDefinitionInfo) then
        local playerSpell = Read(IsPlayerSpell, talentID)
        local knownSpell = Read(IsSpellKnown, talentID)
        if playerSpell ~= nil or knownSpell ~= nil then
            return playerSpell == true or knownSpell == true
        end
        return
    end

    local configID = ActiveConfig()
    if not configID then return end
    if traits.ConfigHasStagedChanges and Read(traits.ConfigHasStagedChanges, configID) ~= false then
        return nil, configID
    end
    local match = talentNodes[configID] or FindNode(traits, configID)
    local node = match and Read(traits.GetNodeInfo, configID, match.nodeID)
    local rank = node and node.currentRank
    if (issecretvalue and issecretvalue(rank)) or type(rank) ~= "number" then return nil, configID end
    local entry = node.activeEntry
    return rank > 0 and (not entry or entry.entryID == match.entryID), configID
end
