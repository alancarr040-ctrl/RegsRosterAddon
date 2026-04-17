local frame = CreateFrame("Frame")

GuildRosterDB = GuildRosterDB or {}
GuildRosterDB.profiles = GuildRosterDB.profiles or {}

local activityBuffer = {}
local chatBuffer = {}
local raidBuffer = {}
local savePending = false

local GEAR_SLOT_NAMES = {
    [1] = "Head",
    [2] = "Neck",
    [3] = "Shoulder",
    [4] = "Shirt",
    [5] = "Chest",
    [6] = "Waist",
    [7] = "Legs",
    [8] = "Feet",
    [9] = "Wrist",
    [10] = "Hands",
    [11] = "Finger 1",
    [12] = "Finger 2",
    [13] = "Trinket 1",
    [14] = "Trinket 2",
    [15] = "Back",
    [16] = "Main Hand",
    [17] = "Off Hand",
}

local function esc(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\")
    s = s:gsub('"', '\\"')
    s = s:gsub("\n", " ")
    s = s:gsub("\r", " ")
    return s
end

local function encodeBool(v)
    return v and "true" or "false"
end

local function getCharacterKey()
    local name = UnitName("player") or "Unknown"

    local realm = ""
    if GetNormalizedRealmName then
        realm = GetNormalizedRealmName() or ""
    end
    if realm == "" and GetRealmName then
        realm = GetRealmName() or ""
    end

    return name .. "-" .. realm
end

local function getPlayerRealm()
    local realm = ""
    if GetNormalizedRealmName then
        realm = GetNormalizedRealmName() or ""
    end
    if realm == "" and GetRealmName then
        realm = GetRealmName() or ""
    end
    return realm
end

local function pushActivity(activityType, detailText)
    table.insert(activityBuffer, string.format(
        '{"player_name":"%s","activity_type":"%s","detail_text":"%s"}',
        esc(UnitName("player") or "Unknown"),
        esc(activityType),
        esc(detailText)
    ))

    if #activityBuffer > 150 then
        table.remove(activityBuffer, 1)
    end
end

local function pushChat(channelName, author, message)
    table.insert(chatBuffer, string.format(
        '{"channel_name":"%s","player_name":"%s","message_text":"%s"}',
        esc(channelName),
        esc(author),
        esc(message)
    ))

    if #chatBuffer > 150 then
        table.remove(chatBuffer, 1)
    end
end

local function snapshotRaid(eventType, bossName)
    local players = {}
    local count = GetNumGroupMembers() or 0

    for i = 1, count do
        local unit = IsInRaid() and ("raid" .. i) or ("party" .. i)
        if UnitExists(unit) then
            table.insert(players, string.format(
                '{"name":"%s"}',
                esc(UnitName(unit) or "Unknown")
            ))
        end
    end

    if UnitExists("player") then
        table.insert(players, string.format(
            '{"name":"%s"}',
            esc(UnitName("player") or "Unknown")
        ))
    end

    table.insert(raidBuffer, string.format(
        '{"event_type":"%s","raid_name":"%s","boss_name":"%s","players":[%s]}',
        esc(eventType),
        esc(GetRealZoneText() or "Unknown Raid"),
        esc(bossName or ""),
        table.concat(players, ",")
    ))

    if #raidBuffer > 80 then
        table.remove(raidBuffer, 1)
    end
end

local function buildGuildJSON()
    if not IsInGuild() then
        return "[]"
    end

    local num = GetNumGuildMembers() or 0
    if num <= 0 then
        return "[]"
    end

    local parts = {}

    for i = 1, num do
        local name, rankName, rankIndex, level, _, zone, _, _, online, _, classFileName = GetGuildRosterInfo(i)

        if name then
            local cleanName, cleanRealm = strsplit("-", name, 2)

            table.insert(parts, string.format(
                '{"name":"%s","realm":"%s","class":"%s","race":"","faction":"","level":%d,"zone":"%s","subzone":"","online":%s,"guild_rank":"%s","guild_rank_index":%d}',
                esc(cleanName or name),
                esc(cleanRealm or ""),
                esc(classFileName or "UNKNOWN"),
                tonumber(level) or 0,
                esc(zone or ""),
                encodeBool(online),
                esc(rankName or "Member"),
                tonumber(rankIndex) or 0
            ))
        end
    end

    return "[" .. table.concat(parts, ",") .. "]"
end

local function getClassIcon()
    local _, classFile = UnitClass("player")
    if not classFile or not CLASS_ICON_TCOORDS[classFile] then
        return ""
    end
    return "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
end

local function getSpecData()
    local specName = ""
    local roleName = ""
    local specIcon = ""

    if GetSpecialization and GetSpecializationInfo then
        local specIndex = GetSpecialization()
        if specIndex then
            local specID, name, _, icon, role = GetSpecializationInfo(specIndex)
            specName = name or ""
            roleName = role or ""
            specIcon = tostring(icon or "")

            if specName == "" and specID and GetSpecializationInfoByID then
                local _, altName, _, altIcon, altRole = GetSpecializationInfoByID(specID)
                specName = altName or specName
                roleName = altRole or roleName
                specIcon = tostring(altIcon or specIcon)
            end
        end
    end

    if roleName == "" then
        local assignedRole = UnitGroupRolesAssigned("player")
        if assignedRole and assignedRole ~= "NONE" then
            roleName = assignedRole
        end
    end

    return specName, roleName, specIcon
end

local function buildProfessionsJSON()
    local out = {}
    local prof1, prof2, archaeology, fishing, cooking = GetProfessions()
    local profs = { prof1, prof2, archaeology, fishing, cooking }

    for _, profIndex in ipairs(profs) do
        if profIndex then
            local name, icon, skillLevel, _, _, _, skillLineID = GetProfessionInfo(profIndex)
            if name then
                local specialization = ""

                if C_ProfSpecs and C_ProfSpecs.SkillLineHasSpecialization and skillLineID then
                    local ok, hasSpec = pcall(C_ProfSpecs.SkillLineHasSpecialization, skillLineID)
                    if ok and hasSpec then
                        specialization = "Has specialization"
                    end
                end

                table.insert(out, string.format(
                    '{"name":"%s","icon":"%s","skill":%d,"skillLineID":%d,"specialization":"%s"}',
                    esc(name),
                    esc(tostring(icon or "")),
                    tonumber(skillLevel) or 0,
                    tonumber(skillLineID) or 0,
                    esc(specialization)
                ))
            end
        end
    end

    return "[" .. table.concat(out, ",") .. "]"
end

local function buildGearJSON()
    local out = {}

    for slot = 1, 17 do
        local itemLink = GetInventoryItemLink("player", slot)
        if itemLink then
            local itemName, _, _, itemLevel, _, _, _, _, equipLoc, icon = C_Item.GetItemInfo and C_Item.GetItemInfo(itemLink) or GetItemInfo(itemLink)

            table.insert(out, string.format(
                '{"slot":"%d","slot_name":"%s","name":"%s","ilvl":%d,"equip_loc":"%s","icon":"%s","link":"%s"}',
                slot,
                esc(GEAR_SLOT_NAMES[slot] or ("Slot " .. tostring(slot))),
                esc(itemName or itemLink),
                tonumber(itemLevel) or 0,
                esc(equipLoc or ""),
                esc(tostring(icon or "")),
                esc(itemLink)
            ))
        end
    end

    return "[" .. table.concat(out, ",") .. "]"
end

local function buildCurrenciesJSON()
    local out = {}

    if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyListSize then
        local size = C_CurrencyInfo.GetCurrencyListSize()

        for i = 1, size do
            local info = C_CurrencyInfo.GetCurrencyListInfo(i)
            if info and info.name then
                local amount = tonumber(info.quantity or 0)

                if info.isHeader then
                    table.insert(out, string.format(
                        '{"name":"%s","amount":0,"group":"%s","is_header":true}',
                        esc(info.name),
                        esc(info.name)
                    ))
                else
                    table.insert(out, string.format(
                        '{"name":"%s","amount":%s,"group":"","is_header":false}',
                        esc(info.name),
                        tostring(amount)
                    ))
                end
            end
        end
    end

    return "[" .. table.concat(out, ",") .. "]"
end

local function buildTalentsJSON()
    local out = {}

    if not (C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetConfigInfo) then
        return "[]"
    end

    local configID = C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
    if not configID then
        return "[]"
    end

    local configInfo = C_Traits.GetConfigInfo(configID)
    if not configInfo or not configInfo.treeIDs then
        return "[]"
    end

    for _, treeID in ipairs(configInfo.treeIDs) do
        local nodeIDs = C_Traits.GetTreeNodes and C_Traits.GetTreeNodes(treeID)
        if nodeIDs then
            for _, nodeID in ipairs(nodeIDs) do
                local nodeInfo = C_Traits.GetNodeInfo and C_Traits.GetNodeInfo(configID, nodeID)
                if nodeInfo and nodeInfo.entryIDs and #nodeInfo.entryIDs > 0 then
                    local activeEntryID = nodeInfo.activeEntry and nodeInfo.activeEntry.entryID or nodeInfo.entryIDs[1]
                    local entryInfo = activeEntryID and C_Traits.GetEntryInfo and C_Traits.GetEntryInfo(configID, activeEntryID)

                    local definitionID = entryInfo and entryInfo.definitionID
                    local definitionInfo = definitionID and C_Traits.GetDefinitionInfo and C_Traits.GetDefinitionInfo(definitionID)

                    local spellID = definitionInfo and definitionInfo.spellID
                    local spellName = ""
                    local spellIcon = ""

                    if spellID and C_Spell and C_Spell.GetSpellInfo then
                        local spellInfo = C_Spell.GetSpellInfo(spellID)
                        if spellInfo then
                            spellName = spellInfo.name or ""
                            spellIcon = tostring(spellInfo.iconID or "")
                        end
                    end

                    local selected = false
                    if nodeInfo.activeEntry and nodeInfo.activeRank and nodeInfo.activeRank > 0 then
                        selected = true
                    elseif nodeInfo.ranksPurchased and nodeInfo.ranksPurchased > 0 then
                        selected = true
                    end

                    if spellName ~= "" then
                        table.insert(out, string.format(
                            '{"name":"%s","tree":"Tree %d","node":"Node %d","selected":%s,"spell_id":%d,"icon":"%s"}',
                            esc(spellName),
                            tonumber(treeID) or 0,
                            tonumber(nodeID) or 0,
                            encodeBool(selected),
                            tonumber(spellID) or 0,
                            esc(spellIcon)
                        ))
                    end
                end
            end
        end
    end

    return "[" .. table.concat(out, ",") .. "]"
end

local function buildProfileJSON()
    local name = UnitName("player")
    local realm = getPlayerRealm()
    local raceName = UnitRace("player")
    local _, classFile = UnitClass("player")
    local faction = UnitFactionGroup("player")
    local level = UnitLevel("player")
    local zone = GetRealZoneText() or ""
    local subzone = GetSubZoneText() or ""

    local guildRankName = "Member"
    local guildRankIndex = 0

    if IsInGuild() then
        local myName = UnitName("player")
        local fullName = realm ~= "" and (myName .. "-" .. realm) or myName

        local num = GetNumGuildMembers() or 0
        for i = 1, num do
            local rosterName, rankName, rankIndex = GetGuildRosterInfo(i)
            if rosterName == fullName or rosterName == myName then
                guildRankName = rankName or "Member"
                guildRankIndex = tonumber(rankIndex) or 0
                break
            end
        end
    end

    local specName, roleName, specIcon = getSpecData()
    local classIcon = getClassIcon()

    local ilvlOverall, ilvlEquipped = 0, 0
    if GetAverageItemLevel then
        ilvlOverall, ilvlEquipped = GetAverageItemLevel()
    end

    local money = GetMoney() or 0
    local achievementPoints = GetTotalAchievementPoints and GetTotalAchievementPoints() or 0

    return string.format(
        '{"name":"%s","realm":"%s","class":"%s","class_icon":"%s","race":"%s","faction":"%s","level":%d,"zone":"%s","subzone":"%s","online":true,"guild_rank":"%s","guild_rank_index":%d,"spec_name":"%s","spec_icon":"%s","role_name":"%s","ilvl_equipped":%.2f,"ilvl_overall":%.2f,"money":%s,"achievement_points":%d,"professions":%s,"talents":%s,"currencies":%s,"gear":%s}',
        esc(name or "Unknown"),
        esc(realm or ""),
        esc(classFile or "UNKNOWN"),
        esc(classIcon),
        esc(raceName or ""),
        esc(faction or ""),
        tonumber(level) or 0,
        esc(zone),
        esc(subzone),
        esc(guildRankName or "Member"),
        tonumber(guildRankIndex) or 0,
        esc(specName),
        esc(specIcon),
        esc(roleName),
        tonumber(ilvlEquipped) or 0,
        tonumber(ilvlOverall) or 0,
        tostring(money or 0),
        tonumber(achievementPoints) or 0,
        buildProfessionsJSON(),
        buildTalentsJSON(),
        buildCurrenciesJSON(),
        buildGearJSON()
    )
end

local function saveBuffersOnly()
    GuildRosterDB.activity_json = "[" .. table.concat(activityBuffer, ",") .. "]"
    GuildRosterDB.chat_json = "[" .. table.concat(chatBuffer, ",") .. "]"
    GuildRosterDB.raid_json = "[" .. table.concat(raidBuffer, ",") .. "]"
end

local function saveAll()
    GuildRosterDB = GuildRosterDB or {}
    GuildRosterDB.profiles = GuildRosterDB.profiles or {}

    GuildRosterDB.guild_json = buildGuildJSON()

    local key = getCharacterKey()
    GuildRosterDB.profiles[key] = buildProfileJSON()
    GuildRosterDB.profile_json = GuildRosterDB.profiles[key]

    GuildRosterDB.activity_json = "[" .. table.concat(activityBuffer, ",") .. "]"
    GuildRosterDB.chat_json = "[" .. table.concat(chatBuffer, ",") .. "]"
    GuildRosterDB.raid_json = "[" .. table.concat(raidBuffer, ",") .. "]"

    print("|cff00ff00[GuildRosterExporter]|r Detailed data updated for", key)
end

local function requestAndSave(delaySeconds)
    if IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster()
    end

    if savePending then
        return
    end

    savePending = true
    C_Timer.After(delaySeconds or 2, function()
        savePending = false
        saveAll()
    end)
end

SLASH_GSCAN1 = "/gscan"
SlashCmdList["GSCAN"] = function()
    requestAndSave(2)
end

frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_LOGOUT")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("GUILD_ROSTER_UPDATE")
frame:RegisterEvent("PLAYER_GUILD_UPDATE")
frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
frame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
frame:RegisterEvent("CHAT_MSG_GUILD")
frame:RegisterEvent("CHAT_MSG_OFFICER")
frame:RegisterEvent("ENCOUNTER_START")
frame:RegisterEvent("ENCOUNTER_END")
frame:RegisterEvent("TRAIT_CONFIG_UPDATED")
frame:RegisterEvent("TRAIT_CONFIG_LIST_UPDATED")

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        pushActivity("login", GetZoneText() or "login")
        requestAndSave(4)
        return
    end

    if event == "PLAYER_LOGOUT" then
        pushActivity("logout", GetZoneText() or "logout")
        saveBuffersOnly()
        return
    end

    if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_SPECIALIZATION_CHANGED" then
        requestAndSave(3)
        return
    end

    if event == "TRAIT_CONFIG_UPDATED" or event == "TRAIT_CONFIG_LIST_UPDATED" then
        requestAndSave(2)
        return
    end

    if event == "GUILD_ROSTER_UPDATE" or event == "PLAYER_GUILD_UPDATE" then
        pushActivity("guild_update", GetZoneText() or "")
        requestAndSave(2)
        return
    end

    if event == "PLAYER_EQUIPMENT_CHANGED" then
        pushActivity("gear_change", GetZoneText() or "")
        requestAndSave(2)
        return
    end

    if event == "ZONE_CHANGED_NEW_AREA" then
        pushActivity("zone_change", GetRealZoneText() or "")
        requestAndSave(2)
        return
    end

    if event == "CHAT_MSG_GUILD" then
        local message, author = ...
        pushChat("GUILD", author or "Unknown", message or "")
        return
    end

    if event == "CHAT_MSG_OFFICER" then
        local message, author = ...
        pushChat("OFFICER", author or "Unknown", message or "")
        return
    end

    if event == "ENCOUNTER_START" then
        local _, encounterName = ...
        snapshotRaid("raid_start", encounterName)
        requestAndSave(2)
        return
    end

    if event == "ENCOUNTER_END" then
        local _, encounterName, _, _, success = ...
        snapshotRaid(success == 1 and "boss_kill" or "raid_end", encounterName)
        requestAndSave(2)
        return
    end
end)