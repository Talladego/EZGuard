----------------------------------------------------------------
-- EZGuard.lua
----------------------------------------------------------------

----------------------------------------------------------------
-- Local variables
----------------------------------------------------------------

local VERSION = 1.38
local TIME_DELAY = 0.5
local MAX_MAP_POINTS = 511
local DISTANCE_FIX_COEFFICIENT = 1 / 1.06
local SNAPSHOT_FALLBACK_INTERVAL = 2
local TRANSIENT_REFRESH_INTERVAL = TIME_DELAY
local TARGET_REFRESH_INTERVAL = TIME_DELAY
local PARTY_AUTO_TARGET_THROTTLE = 0.25
local GUARD_PRESS_TIMEOUT = 1.0
local DEFAULT_GUARD_DISTANCE = 50
local MAX_GUARD_DISTANCE = 150
local SELECTION_LOG_HEARTBEAT = 2
local HEALTH_HISTORY_STALE_SECONDS = 10
local DAMAGE_RATE_DECAY_PER_SECOND = 1.2
local HISTORY_WINDOW_SECONDS = 5
local PROJECT_SECONDS = 2
local GUARD_SHARE_RANGE = 30
local PRESSURE_RATE = 4
local PRESSURE_HP = 92
local RECENT_DAMAGE_SECONDS = 3
local EMERGENCY_HP = 30
local EMERGENCY_PROJECTED_HP = 18
local BURST_RATE = 20
local SWITCH_MARGIN = 16
local SWITCH_HOLD_MARGIN = 22
local SWITCH_CONFIRM_SECONDS = 2
local PRIMARY_RETURN_SECONDS = 4
local STABILIZE_SECONDS = 4
local PRIMARY_OUT_OF_RANGE_SECONDS = 4
local PRIMARY_COVERED_SECONDS = 6
local ROLLING_DECAY = 0.985
local EZGUARD_CHAT_PREFIX_TEXT = "EZGuard"
local EZGUARD_CHAT_PREFIX_COLOR = { 0, 255, 255 }
local EZGUARD_CHAT_LINK_DATA = "EZG:"
local EZGUARD_CHAT_LINK_TAG = L"EZG:"
local HEALER = "HEALER"
local DPS = "DPS"
local MELEE_DPS = "MELEE_DPS"
local RANGED_DPS = "RANGED_DPS"
local TANK = "TANK"
local LOCAL_PLAYER_NAME = GameData.Player.name

local timeLeft = TIME_DELAY
local gatedCleanupElapsed = 0
local currentTime = 0
local lastSelectionLogKey = ""
local lastSelectionLogTime = 0
local isTank = false
local hasGuard = false
local loadingEndEventRegistered = false
local activeEventsRegistered = false
local hotbarEventRegistered = false
local actionButtonHooksInstalled = false
local slashCommandsRegistered = false
local cachedSelfName = nil

-- Scenario HP overrides from SCENARIO_PLAYER_HITS_UPDATED (CustomUI / ScenarioGroupWindow / WarTriage).
local m_scenarioHitHp = {}
local m_lastScenarioRosterHp = {}

local mathFloor = math.floor
local mathMax = math.max
local mathMin = math.min
local mathExp = math.exp
local pairs = pairs
local ipairs = ipairs

local refreshFriendlyTargetState
local refreshGuardTargetState
local installActionButtonHooks
local uninstallActionButtonHooks

local MapPointTypeFilter = {
	[SystemData.MapPips.PLAYER] = true,
	[SystemData.MapPips.GROUP_MEMBER] = true,
	[SystemData.MapPips.WARBAND_MEMBER] = true,
	[SystemData.MapPips.DESTRUCTION_ARMY] = true,
	[SystemData.MapPips.ORDER_ARMY] = true,
}

-- Viewer / wiki: Guard for IB/Knight/SM/Chosen/BG; Save Da Runts for Black Orc.
-- Cast range 150ft; damage split only while the guarder is within 30ft.
local GuardAbilityID = {
	[GameData.CareerLine.IRON_BREAKER] = 1363, -- Guard
	[GameData.CareerLine.CHOSEN] = 8325, -- Guard
	[GameData.CareerLine.SWORDMASTER] = 9008, -- Guard
	[GameData.CareerLine.BLACK_ORC] = 1674, -- Save Da Runts
	[GameData.CareerLine.KNIGHT] = 8013, -- Guard
	[GameData.CareerLine.BLACKGUARD] = 9325, -- Guard
}

-- Effects that mean the ally currently has Guard / Save Da Runts / Guarded.
local GuardEffectIds = {
	[1008] = true, -- legacy Guard
	[1363] = true, -- Guard (Ironbreaker)
	[1674] = true, -- Save Da Runts (Black Orc)
	[3186] = true, -- Guarded (applied by Guard / Save Da Runts)
	[8013] = true, -- Guard (Knight)
	[8325] = true, -- Guard (Chosen)
	[9008] = true, -- Guard (Swordmaster)
	[9325] = true, -- Guard (Blackguard)
}

local GuardEffectNames = {
	[L"Guard"] = true,
	[L"Save Da Runts"] = true,
	[L"Guarded"] = true,
}

local ArcheType = {
	[GameData.CareerLine.ZEALOT] = HEALER,
	[GameData.CareerLine.ARCHMAGE] = HEALER,
	[GameData.CareerLine.SHAMAN] = HEALER,
	[GameData.CareerLine.RUNE_PRIEST] = HEALER,
	[GameData.CareerLine.WARRIOR_PRIEST] = HEALER,
	[GameData.CareerLine.DISCIPLE] = HEALER,
	[GameData.CareerLine.ENGINEER] = RANGED_DPS,
	[GameData.CareerLine.SLAYER] = MELEE_DPS,
	[GameData.CareerLine.MARAUDER] = MELEE_DPS,
	[GameData.CareerLine.SHADOW_WARRIOR] = RANGED_DPS,
	[GameData.CareerLine.CHOPPA] = MELEE_DPS,
	[GameData.CareerLine.SQUIG_HERDER] = RANGED_DPS,
	[GameData.CareerLine.WHITE_LION] = MELEE_DPS,
	[GameData.CareerLine.WITCH_ELF] = MELEE_DPS,
	[GameData.CareerLine.SORCERER] = RANGED_DPS,
	[GameData.CareerLine.WITCH_HUNTER] = MELEE_DPS,
	[GameData.CareerLine.MAGUS] = RANGED_DPS,
	[GameData.CareerLine.BRIGHT_WIZARD] = RANGED_DPS,
	[GameData.CareerLine.IRON_BREAKER] = TANK,
	[GameData.CareerLine.KNIGHT] = TANK,
	[GameData.CareerLine.SWORDMASTER] = TANK,
	[GameData.CareerLine.BLACKGUARD] = TANK,
	[GameData.CareerLine.CHOSEN] = TANK,
	[GameData.CareerLine.BLACK_ORC] = TANK,
}

local CareerIDsToLines = {
	[20] = GameData.CareerLine.IRON_BREAKER,
	[100] = GameData.CareerLine.SWORDMASTER,
	[64] = GameData.CareerLine.CHOSEN,
	[24] = GameData.CareerLine.BLACK_ORC,
	[60] = GameData.CareerLine.WITCH_HUNTER,
	[102] = GameData.CareerLine.WHITE_LION,
	[65] = GameData.CareerLine.MARAUDER,
	[105] = GameData.CareerLine.WITCH_ELF,
	[62] = GameData.CareerLine.BRIGHT_WIZARD,
	[67] = GameData.CareerLine.MAGUS,
	[107] = GameData.CareerLine.SORCERER,
	[23] = GameData.CareerLine.ENGINEER,
	[101] = GameData.CareerLine.SHADOW_WARRIOR,
	[27] = GameData.CareerLine.SQUIG_HERDER,
	[63] = GameData.CareerLine.WARRIOR_PRIEST,
	[106] = GameData.CareerLine.DISCIPLE,
	[103] = GameData.CareerLine.ARCHMAGE,
	[26] = GameData.CareerLine.SHAMAN,
	[22] = GameData.CareerLine.RUNE_PRIEST,
	[66] = GameData.CareerLine.ZEALOT,
	[104] = GameData.CareerLine.BLACKGUARD,
	[61] = GameData.CareerLine.KNIGHT,
	[25] = GameData.CareerLine.CHOPPA,
	[21] = GameData.CareerLine.SLAYER,
}

local PartyTargetEvent = {
	[1] = SystemData.Events.TARGET_GROUP_MEMBER_1,
	[2] = SystemData.Events.TARGET_GROUP_MEMBER_2,
	[3] = SystemData.Events.TARGET_GROUP_MEMBER_3,
	[4] = SystemData.Events.TARGET_GROUP_MEMBER_4,
	[5] = SystemData.Events.TARGET_GROUP_MEMBER_5,
	[6] = SystemData.Events.TARGET_GROUP_MEMBER_6,
}

local orgActionButtonOnLButtonDown = nil
local orgActionButtonOnLButtonUp = nil
local orgActionButtonUpdateBurning = nil
local orgActionButtonUpdateInventory = nil
local orgChatHyperLinkLButtonUp = nil
local chatLinkHookInstalled = false
local guardToggleClick = false

local function fixString(str)
	if str == nil then
		return nil
	end
	local pos = str:find(L"^", 1, true)
	if pos then
		str = str:sub(1, pos - 1)
	end
	return str
end

local function getSelfName()
	if cachedSelfName == nil then
		cachedSelfName = fixString(LOCAL_PLAYER_NAME)
	end
	return cachedSelfName
end

local function toWString(value)
	if value == nil then
		return L""
	end
	if type(value) == "string" then
		return towstring(value)
	end
	return value
end

EZGuard = EZGuard or {}

local function getChatPrefixWString(includeSpace)
	local r = EZGUARD_CHAT_PREFIX_COLOR[1]
	local g = EZGUARD_CHAT_PREFIX_COLOR[2]
	local b = EZGUARD_CHAT_PREFIX_COLOR[3]
	local coloredPartRaw = string.format(
		"<LINK data=\"%s\" color=\"%d,%d,%d\" text=\"%s\">",
		EZGUARD_CHAT_LINK_DATA, r, g, b, EZGUARD_CHAT_PREFIX_TEXT
	)
	local prefix = L"[" .. towstring(coloredPartRaw) .. L"]"
	if includeSpace then
		prefix = prefix .. L" "
	end
	return prefix
end

local function registerSlashCommands()
	if slashCommandsRegistered then
		return
	end
	if type(LibSlash) ~= "table" or type(LibSlash.RegisterSlashCmd) ~= "function" then
		return
	end
	LibSlash.RegisterSlashCmd("ezguard", function(input) EZGuard_Config.Slash(input) end)
	LibSlash.RegisterSlashCmd("ezg", function(input) EZGuard_Config.Slash(input) end)
	slashCommandsRegistered = true
end

local function isEzGuardChatLink(linkData)
	if linkData == nil or type(wstring) ~= "table" or type(wstring.sub) ~= "function" then
		return false
	end
	local data = linkData
	if type(data) ~= "wstring" then
		data = towstring(tostring(data))
	end
	return wstring.sub(data, 1, 4) == EZGUARD_CHAT_LINK_TAG
end

function EZGuard.OnHyperLinkLButtonUp(linkData, flags, x, y)
	if isEzGuardChatLink(linkData) then
		if EZGuard_Config and type(EZGuard_Config.Open) == "function" then
			EZGuard_Config.Open()
		end
		return
	end
	if orgChatHyperLinkLButtonUp then
		return orgChatHyperLinkLButtonUp(linkData, flags, x, y)
	end
end

local function installChatLinkHook()
	if chatLinkHookInstalled then
		return
	end
	if type(EA_ChatWindow) ~= "table" or type(EA_ChatWindow.OnHyperLinkLButtonUp) ~= "function" then
		return
	end
	orgChatHyperLinkLButtonUp = EA_ChatWindow.OnHyperLinkLButtonUp
	EA_ChatWindow.OnHyperLinkLButtonUp = EZGuard.OnHyperLinkLButtonUp
	chatLinkHookInstalled = true
end

local function uninstallChatLinkHook()
	if not chatLinkHookInstalled then
		return
	end
	if type(EA_ChatWindow) == "table"
		and EA_ChatWindow.OnHyperLinkLButtonUp == EZGuard.OnHyperLinkLButtonUp
		and orgChatHyperLinkLButtonUp ~= nil
	then
		EA_ChatWindow.OnHyperLinkLButtonUp = orgChatHyperLinkLButtonUp
	end
	orgChatHyperLinkLButtonUp = nil
	chatLinkHookInstalled = false
end

local function flagsHaveControl(flags)
	flags = tonumber(flags) or 0
	local control = SystemData and SystemData.ButtonFlags and SystemData.ButtonFlags.CONTROL or 8
	local doubled = control * 2
	return doubled > 0 and (flags % doubled) >= control
end

local function clampHealthPercent(value)
	value = tonumber(value) or 0
	if value < 0 then
		return 0
	end
	if value > 100 then
		return 100
	end
	return value
end

local function clampGuardDistance(value, fallback)
	value = tonumber(value)
	if value == nil or value <= 0 or value ~= value then
		return fallback
	end
	if value > MAX_GUARD_DISTANCE then
		return MAX_GUARD_DISTANCE
	end
	return value
end

local function mergeSettings(defaults, current)
	local merged = {}
	current = type(current) == "table" and current or {}

	for key, defaultValue in pairs(defaults) do
		local currentValue = current[key]
		if type(defaultValue) == "table" then
			merged[key] = mergeSettings(defaultValue, currentValue)
		elseif currentValue == nil then
			merged[key] = defaultValue
		else
			merged[key] = currentValue
		end
	end

	return merged
end

local function migrateSettings(settings)
	settings = type(settings) == "table" and settings or {}
	if settings.rangeCheck == nil then
		settings.rangeCheck = true
	end
	if settings.debugLog == nil then
		settings.debugLog = false
	end
	return settings
end

local function normalizeSettings(settings)
	settings = settings or {}
	settings.guardDistance = clampGuardDistance(settings.guardDistance, DEFAULT_GUARD_DISTANCE)
	settings.healerWeight = nil
	settings.dpsWeight = nil
	settings.tankWeight = nil
	settings.debugLog = settings.debugLog == true
	settings.version = VERSION
	return settings
end

local function initializeSettings(currentSettings)
	local settings = mergeSettings(EZGuard.DefaultSettings, migrateSettings(currentSettings))
	return normalizeSettings(settings)
end

local function getGuardAbilityId()
	local career = GameData.Player and GameData.Player.career or {}
	return GuardAbilityID[career.line]
end

local function checkIsTank()
	local career = GameData.Player and GameData.Player.career or {}
	local careerLine = career.line or CareerIDsToLines[career.id]
	return ArcheType[careerLine] == TANK
end

local function isAddonActive()
	return isTank and EZGuard.Settings and EZGuard.Settings.enabled
end

local function clearScenarioHitHp()
	m_scenarioHitHp = {}
	m_lastScenarioRosterHp = {}
end

local function markPlayersDirty()
	EZGuard.RefreshState.playersDirty = true
	EZGuard.RefreshState.transientDirty = true
end

local function markTargetDirty()
	EZGuard.RefreshState.targetDirty = true
	EZGuard.RefreshState.transientDirty = true
end

local function markAllDirty()
	markPlayersDirty()
	markTargetDirty()
	EZGuard.RefreshState.nextPlayersSnapshotTime = 0
	EZGuard.RefreshState.nextTransientRefreshTime = 0
	EZGuard.RefreshState.nextTargetRefreshTime = 0
end

local function isDpsArchetype(archeType)
	return archeType == DPS or archeType == MELEE_DPS or archeType == RANGED_DPS
end

local function isMeleeDpsArchetype(archeType)
	return archeType == MELEE_DPS
end

local function archetypeLabel(archeType)
	if archeType == MELEE_DPS then
		return "Melee DPS"
	elseif archeType == RANGED_DPS then
		return "Ranged DPS"
	elseif archeType == HEALER then
		return "Healer"
	elseif archeType == TANK then
		return "Tank"
	elseif archeType == DPS then
		return "DPS"
	end
	return "Ally"
end

local function getPlayerHealthHistory(name)
	if not name or name == L"" then
		return nil
	end
	local history = EZGuard.PlayerHealthHistory[name]
	if history then
		return history
	end

	history = {
		health = nil,
		lastUpdateTime = currentTime,
		lastSeenTime = currentTime,
		lastDamageTime = 0,
		damageRate = 0,
		healRate = 0,
		prevDamageRate = 0,
		accel = 0,
		samples = {},
		shareSeconds = 0,
		pressureSeconds = 0,
	}
	EZGuard.PlayerHealthHistory[name] = history
	return history
end

local function updatePlayerHealthHistory(player)
	if not player or not player.name or player.name == L"" then
		return
	end

	local history = getPlayerHealthHistory(player.name)
	local now = currentTime
	local lastHealth = history.health
	local dt = now - (history.lastUpdateTime or now)

	if lastHealth ~= nil and dt > 0 then
		history.prevDamageRate = history.damageRate or 0
		if player.health < lastHealth then
			local damageRate = (lastHealth - player.health) / dt
			local previousRate = history.damageRate or 0
			history.damageRate = mathMax(damageRate, (previousRate * 0.4) + (damageRate * 0.6))
			history.healRate = 0
			history.lastDamageTime = now
		elseif player.health > lastHealth then
			local healRate = (player.health - lastHealth) / dt
			local previousRate = history.damageRate or 0
			history.healRate = healRate
			history.damageRate = mathMax(0, previousRate - healRate)
		end
		history.accel = (history.damageRate or 0) - (history.prevDamageRate or 0)
	end

	history.samples = history.samples or {}
	history.samples[#history.samples + 1] = { t = now, hp = player.health }
	while history.samples[1] and (now - history.samples[1].t) > HISTORY_WINDOW_SECONDS do
		table.remove(history.samples, 1)
	end

	history.health = player.health
	history.lastUpdateTime = now
	history.lastSeenTime = now
end

local function decayPlayerHealthHistory(elapsed)
	if elapsed <= 0 then
		return
	end

	local decayFactor = mathExp(-DAMAGE_RATE_DECAY_PER_SECOND * elapsed)
	for _, history in pairs(EZGuard.PlayerHealthHistory) do
		if history.damageRate and history.damageRate > 0 then
			history.damageRate = history.damageRate * decayFactor
			if history.damageRate < 0.05 then
				history.damageRate = 0
			end
		end
		if history.healRate and history.healRate > 0 then
			history.healRate = history.healRate * decayFactor
			if history.healRate < 0.05 then
				history.healRate = 0
			end
		end
		if history.accel then
			history.accel = history.accel * decayFactor
		end
	end
end

local function cleanupPlayerHealthHistory(activePlayers)
	local activeNames = nil
	if activePlayers then
		activeNames = {}
		for _, player in ipairs(activePlayers) do
			activeNames[player.name] = true
		end
	end

	for name, history in pairs(EZGuard.PlayerHealthHistory) do
		local staleTime = currentTime - (history.lastSeenTime or 0)
		local missingFromSnapshot = activeNames and not activeNames[name]
		if staleTime > HEALTH_HISTORY_STALE_SECONDS or (missingFromSnapshot and staleTime > TIME_DELAY) then
			EZGuard.PlayerHealthHistory[name] = nil
		end
	end
end

local function getProjectedHealth(player)
	if not player then
		return 100
	end
	local history = EZGuard.PlayerHealthHistory[player.name]
	local damageRate = history and history.damageRate or 0
	local healRate = history and history.healRate or 0
	local projected = player.health - (damageRate * PROJECT_SECONDS) + (healRate * PROJECT_SECONDS * 0.5)
	if history and history.samples and #history.samples >= 2 then
		local first = history.samples[1]
		local last = history.samples[#history.samples]
		local span = (last.t or 0) - (first.t or 0)
		if span > 0.4 then
			local slope = ((last.hp or player.health) - (first.hp or player.health)) / span
			local sampleProjected = player.health + (slope * PROJECT_SECONDS)
			projected = (projected * 0.6) + (sampleProjected * 0.4)
		end
	end
	return clampHealthPercent(projected)
end

local function playerUnderPressure(player)
	if not player then
		return false
	end
	local history = EZGuard.PlayerHealthHistory[player.name]
	local damageRate = history and history.damageRate or 0
	if damageRate >= PRESSURE_RATE then
		return true
	end
	if history and history.lastDamageTime and (currentTime - history.lastDamageTime) <= RECENT_DAMAGE_SECONDS then
		return player.health <= PRESSURE_HP and damageRate > 0
	end
	return false
end

local function playerIsEmergency(player)
	if not player then
		return false
	end
	local history = EZGuard.PlayerHealthHistory[player.name]
	local damageRate = history and history.damageRate or 0
	local projected = getProjectedHealth(player)
	local recent = history and history.lastDamageTime and (currentTime - history.lastDamageTime) <= RECENT_DAMAGE_SECONDS
	if projected <= EMERGENCY_PROJECTED_HP then
		return true
	end
	if player.health <= EMERGENCY_HP and (damageRate > 0 or recent) then
		return true
	end
	if damageRate >= BURST_RATE and player.health <= 55 then
		return true
	end
	if player.health <= 40 and projected <= 28 then
		return true
	end
	return false
end

local function getPlayerNeedScore(player)
	if not player then
		return -1
	end
	local history = EZGuard.PlayerHealthHistory[player.name]
	local damageRate = history and history.damageRate or 0
	local accel = history and history.accel or 0
	local projected = getProjectedHealth(player)
	local need = (100 - clampHealthPercent(player.health)) * 0.55
	need = need + mathMin(45, damageRate * 3.2)
	need = need + mathMin(20, mathMax(0, accel) * 1.5)
	need = need + mathMin(15, (history and history.pressureSeconds or 0) * 0.35)
	need = need + mathMax(0, player.health - projected) * 0.8
	if (player.distance or 999999) <= GUARD_SHARE_RANGE then
		need = need + 4
	end
	if player.guardByOther then
		need = need - 3
	end
	return need
end

local function roleTieBreak(archeType)
	if archeType == HEALER then
		return 1
	elseif archeType == MELEE_DPS then
		return 2
	elseif archeType == RANGED_DPS or archeType == DPS then
		return 3
	elseif archeType == TANK then
		return 4
	end
	return 5
end

local function isBetterNeedCandidate(candidate, current)
	if not candidate then
		return false
	end
	if not current then
		return true
	end

	local candidateEmergency = playerIsEmergency(candidate)
	local currentEmergency = playerIsEmergency(current)
	if candidateEmergency ~= currentEmergency then
		return candidateEmergency
	end

	local candidateNeed = getPlayerNeedScore(candidate)
	local currentNeed = getPlayerNeedScore(current)
	if candidateNeed > currentNeed + 0.5 then
		return true
	end
	if currentNeed > candidateNeed + 0.5 then
		return false
	end

	local candidateProjected = getProjectedHealth(candidate)
	local currentProjected = getProjectedHealth(current)
	if candidateProjected < currentProjected then
		return true
	end
	if currentProjected < candidateProjected then
		return false
	end
	if candidate.health < current.health then
		return true
	end
	if current.health < candidate.health then
		return false
	end

	local candidateShare = (candidate.distance or 999999) <= GUARD_SHARE_RANGE
	local currentShare = (current.distance or 999999) <= GUARD_SHARE_RANGE
	if candidateShare ~= currentShare then
		return candidateShare
	end

	local candidateRole = roleTieBreak(candidate.archeType)
	local currentRole = roleTieBreak(current.archeType)
	if candidateRole ~= currentRole then
		return candidateRole < currentRole
	end
	return (candidate.distance or 999999) < (current.distance or 999999)
end

local function effectIsGuard(effect)
	if not effect then
		return false
	end
	if GuardEffectIds[effect.abilityId] then
		return true
	end
	return GuardEffectNames[effect.name] == true
end

local function readLiveMemberStatus(status, fallbackHealth, fallbackOnline, fallbackDistant)
	if type(status) ~= "table" then
		return fallbackHealth, fallbackOnline, fallbackDistant
	end
	local health = fallbackHealth
	if status.healthPercent ~= nil then
		health = status.healthPercent
	end
	local online = fallbackOnline
	if status.online ~= nil then
		online = status.online
	end
	local distant = fallbackDistant
	if status.isDistant ~= nil then
		distant = status.isDistant
	end
	return health, online, distant
end

local function mergeScenarioHitHealth(playerData, health)
	local gi = tonumber(playerData.sgroupindex)
	local mi = tonumber(playerData.sgroupslotnum)
	if gi == nil or mi == nil then
		return health
	end

	local rosterHealth = tonumber(health)
	local lastRosterForGroup = m_lastScenarioRosterHp[gi]
	local lastRoster = lastRosterForGroup and lastRosterForGroup[mi]
	local cachedHit = m_scenarioHitHp[gi] and tonumber(m_scenarioHitHp[gi][mi])
	if lastRoster ~= nil and rosterHealth ~= nil then
		if lastRoster <= 0 and rosterHealth > 0 then
			if cachedHit ~= nil and cachedHit <= 0 then
				m_scenarioHitHp[gi][mi] = nil
			end
		elseif lastRoster > 0 and rosterHealth <= 0 then
			if cachedHit ~= nil and cachedHit > 0 then
				m_scenarioHitHp[gi][mi] = nil
			end
		end
	end
	m_lastScenarioRosterHp[gi] = m_lastScenarioRosterHp[gi] or {}
	if rosterHealth ~= nil then
		m_lastScenarioRosterHp[gi][mi] = rosterHealth
	end

	local hitsForGroup = m_scenarioHitHp[gi]
	local hit = hitsForGroup and hitsForGroup[mi]
	if hit ~= nil then
		local merged = tonumber(hit)
		if merged ~= nil then
			return merged
		end
	end
	return health
end

local function getOwnPartyTargetEvents()
	local ownPartyTargetEvents = {}
	local ownPartySlotByName = {}
	local ownPartyBuffTypeByName = {}
	local selfName = getSelfName()
	local groupMemberStart = GameData.BuffTargetType and GameData.BuffTargetType.GROUP_MEMBER_START or 0
	-- GetGroupData / PartyUtils.GetPartyData is other members only, in TARGET_GROUP_MEMBER_n order.
	-- Warband players[] includes self, so those slot numbers must not be used as target events.
	local partyData = PartyUtils.GetPartyData and PartyUtils.GetPartyData() or {}

	for index, member in ipairs(partyData) do
		local memberName = fixString(member and member.name)
		if memberName and memberName ~= L"" and memberName ~= selfName then
			ownPartySlotByName[memberName] = index
			if PartyTargetEvent[index] then
				ownPartyTargetEvents[memberName] = PartyTargetEvent[index]
			end
			ownPartyBuffTypeByName[memberName] = groupMemberStart + index - 1
		end
	end

	if selfName and selfName ~= L"" then
		ownPartyBuffTypeByName[selfName] = GameData.BuffTargetType.SELF
	end

	return ownPartyTargetEvents, ownPartySlotByName, ownPartyBuffTypeByName
end

local function pushPlayer(playersByName, ownPartyTargetEvents, ownPartyBuffTypeByName, name, health, careerLine, partyIndex, online)
	name = fixString(name)
	if not name or name == L"" then
		return
	end
	if online == false then
		return
	end

	local normalizedHealth = clampHealthPercent(health)
	local targetEvent = ownPartyTargetEvents[name]
	local buffTargetType = ownPartyBuffTypeByName and ownPartyBuffTypeByName[name]
	local existing = playersByName[name]

	if not existing then
		playersByName[name] = {
			index = partyIndex or 0,
			name = name,
			health = normalizedHealth,
			careerLine = careerLine,
			archeType = ArcheType[careerLine] or DPS,
			distance = 999999,
			targetEvent = targetEvent,
			partyIndex = partyIndex,
			buffTargetType = buffTargetType,
			hasLOS = true,
			alreadyGuarded = false,
			guardBySelf = false,
			guardByOther = false,
			guardStateKnown = false,
		}
		return
	end

	if normalizedHealth < existing.health then
		existing.health = normalizedHealth
	end
	if partyIndex and partyIndex > 0 then
		existing.index = partyIndex
		existing.partyIndex = partyIndex
	end
	if targetEvent then
		existing.targetEvent = targetEvent
	end
	if buffTargetType ~= nil then
		existing.buffTargetType = buffTargetType
	end
	if careerLine then
		existing.careerLine = careerLine
		existing.archeType = ArcheType[careerLine] or DPS
	end
end

local function isSelfName(name)
	local selfName = getSelfName()
	return name ~= nil and name ~= L"" and selfName ~= nil and name == selfName
end

local function resolveTargetEvent(player)
	if not player or isSelfName(player.name) then
		return nil
	end
	local targetEvent = player.targetEvent
	if not targetEvent or targetEvent == SystemData.Events.TARGET_SELF then
		return nil
	end
	return targetEvent
end

local function resolveLiveTargetEvent(name)
	if name == nil or name == L"" or isSelfName(name) then
		return nil
	end
	local events = getOwnPartyTargetEvents()
	EZGuard.OwnPartyTargetEvents = events
	local targetEvent = events[name]
	if not targetEvent or targetEvent == SystemData.Events.TARGET_SELF then
		return nil
	end
	return targetEvent
end

local function isGuardAbilityButton(button)
	local guardAbilityId = getGuardAbilityId()
	return button
		and guardAbilityId
		and button.m_ActionType == GameData.PlayerActions.DO_ABILITY
		and button.m_ActionId == guardAbilityId
end

local function getGuardButton()
	local slot = EZGuard.GuardButtonState.hotbarSlot
	if not slot or not ActionBars then
		return nil
	end
	local hbar, buttonid = ActionBars:BarAndButtonIdFromSlot(slot)
	if hbar and buttonid and hbar.m_Buttons then
		return hbar.m_Buttons[buttonid]
	end
	return nil
end

local function setGuardButtonGlow(button, glowLevel)
	if not button or not button.m_Windows or not button.m_Windows[6] then
		return
	end
	if glowLevel and glowLevel > 0 then
		button.m_Windows[6]:StopAnimation(true)
		button.m_Windows[6]:SetAnimationTexture("anim_fury_" .. glowLevel)
		button.m_Windows[6]:StartAnimation(0, true, false, 0)
	else
		button.m_Windows[6]:StopAnimation(true)
	end
end

local function setGuardButtonActiveOverlay(button, enabled)
	if not button or not button.m_Windows or not button.m_Windows[7] then
		return
	end
	local overlay = button.m_Windows[7]
	overlay:Show(true)
	if enabled then
		overlay:SetText("<icon00057>")
	else
		overlay:SetText("<icon00058>")
	end
end

local function clearGuardButtonAppearance(button)
	if not button then
		return
	end
	setGuardButtonGlow(button, 0)
	if button.m_Windows and button.m_Windows[7] then
		button.m_Windows[7]:SetText("")
		button.m_Windows[7]:Show(false)
	end
end

----------------------------------------------------------------
-- EZGuard
----------------------------------------------------------------

function EZGuard.NormalizeSettings(settings)
	return normalizeSettings(settings or EZGuard.Settings)
end

EZGuard.DefaultSettings = {
	version = VERSION,
	enabled = true,
	guardDistance = DEFAULT_GUARD_DISTANCE,
	burnEffects = true,
	autoTarget = false,
	rangeCheck = true,
	debugLog = false,
}

EZGuard.Party = {}
EZGuard.PlayerDistances = {}
EZGuard.OwnPartyTargetEvents = {}
EZGuard.PlayerHealthHistory = {}
EZGuard.RefreshState = {
	playersDirty = true,
	transientDirty = true,
	targetDirty = true,
	nextPlayersSnapshotTime = 0,
	nextTransientRefreshTime = 0,
	nextTargetRefreshTime = 0,
}
EZGuard.AutoTargetState = {
	pendingName = L"",
	lastBroadcastName = L"",
	nextAllowedTime = 0,
	lastLogKey = "",
}
EZGuard.GuardButtonState = {
	hotbarSlot = nil,
	glowLevel = 0,
	appliedGlowLevel = nil,
	appliedButton = nil,
}
EZGuard.CurrentFriendlyTarget = {
	name = L"",
	healthPercent = 0,
}
EZGuard.CurrentGuardTarget = {
	index = 0,
	name = L"",
	healthPercent = 0,
}
EZGuard.NewGuardTarget = {
	index = 0,
	name = L"",
	healthPercent = 0,
	distance = 999999,
	targetEvent = nil,
	partyIndex = 0,
}
EZGuard.GuardIntent = {
	index = 0,
	name = L"",
	healthPercent = 0,
	distance = 999999,
	targetEvent = nil,
	partyIndex = 0,
}
EZGuard.GuardPressState = {
	active = false,
	pending = false,
	intentName = L"",
	friendlyBefore = L"",
	windowName = nil,
	slot = nil,
	expiresAt = 0,
}
EZGuard.PrimaryGuardee = {
	name = L"",
	archeType = nil,
}
EZGuard.SelectionState = {
	mode = "idle",
	reason = "Waiting for party",
	partyKey = "",
	pendingName = L"",
	pendingSince = 0,
	idleSince = 0,
	stabilizeUntil = 0,
	primaryOutSince = 0,
	primaryCoveredSince = 0,
}

local function resetRuntimeState()
	EZGuard.Party = {}
	EZGuard.PlayerDistances = {}
	EZGuard.OwnPartyTargetEvents = {}
	EZGuard.PlayerHealthHistory = {}
	EZGuard.CurrentFriendlyTarget.name = L""
	EZGuard.CurrentFriendlyTarget.healthPercent = 0
	EZGuard.CurrentGuardTarget.index = 0
	EZGuard.CurrentGuardTarget.name = L""
	EZGuard.CurrentGuardTarget.healthPercent = 0
	EZGuard.NewGuardTarget.index = 0
	EZGuard.NewGuardTarget.name = L""
	EZGuard.NewGuardTarget.healthPercent = 0
	EZGuard.NewGuardTarget.distance = 999999
	EZGuard.NewGuardTarget.targetEvent = nil
	EZGuard.NewGuardTarget.partyIndex = 0
	EZGuard.GuardIntent.index = 0
	EZGuard.GuardIntent.name = L""
	EZGuard.GuardIntent.healthPercent = 0
	EZGuard.GuardIntent.distance = 999999
	EZGuard.GuardIntent.targetEvent = nil
	EZGuard.GuardIntent.partyIndex = 0
	EZGuard.GuardPressState.active = false
	EZGuard.GuardPressState.pending = false
	EZGuard.GuardPressState.intentName = L""
	EZGuard.GuardPressState.friendlyBefore = L""
	EZGuard.GuardPressState.windowName = nil
	EZGuard.GuardPressState.slot = nil
	EZGuard.GuardPressState.expiresAt = 0
	EZGuard.PrimaryGuardee.name = L""
	EZGuard.PrimaryGuardee.archeType = nil
	EZGuard.SelectionState.mode = "idle"
	EZGuard.SelectionState.reason = "Waiting for party"
	EZGuard.SelectionState.partyKey = ""
	EZGuard.SelectionState.pendingName = L""
	EZGuard.SelectionState.pendingSince = 0
	EZGuard.SelectionState.idleSince = 0
	EZGuard.SelectionState.stabilizeUntil = 0
	EZGuard.SelectionState.primaryOutSince = 0
	EZGuard.SelectionState.primaryCoveredSince = 0
	EZGuard.AutoTargetState.pendingName = L""
	EZGuard.AutoTargetState.lastBroadcastName = L""
	EZGuard.AutoTargetState.nextAllowedTime = 0
	EZGuard.AutoTargetState.lastLogKey = ""
	EZGuard.GuardButtonState.glowLevel = 0
	EZGuard.GuardButtonState.appliedGlowLevel = nil
	EZGuard.GuardButtonState.appliedButton = nil
	clearScenarioHitHp()
	markAllDirty()
	timeLeft = 0
	gatedCleanupElapsed = 0
	EZGuard.RefreshGuardButtonAppearance()
end

function EZGuard.Initialize()
	EZGuard.Settings = initializeSettings(EZGuard.Settings)
	registerSlashCommands()
	installChatLinkHook()

	if not loadingEndEventRegistered then
		RegisterEventHandler(SystemData.Events.LOADING_END, "EZGuard.LOADING_END")
		loadingEndEventRegistered = true
	end

	-- Apply tank/hooks/events immediately; LOADING_END repeats this after zoning.
	EZGuard.LOADING_END()
end

local function setHotbarEventRegistered(shouldRegister)
	if shouldRegister and not hotbarEventRegistered then
		RegisterEventHandler(SystemData.Events.PLAYER_HOT_BAR_UPDATED, "EZGuard.PLAYER_HOT_BAR_UPDATED")
		hotbarEventRegistered = true
	elseif hotbarEventRegistered and not shouldRegister then
		UnregisterEventHandler(SystemData.Events.PLAYER_HOT_BAR_UPDATED, "EZGuard.PLAYER_HOT_BAR_UPDATED")
		hotbarEventRegistered = false
	end
end

function EZGuard.OnShutdown()
	uninstallChatLinkHook()
	uninstallActionButtonHooks()
	EZGuard.RegisterEventHandlers(false)
	setHotbarEventRegistered(false)
	if loadingEndEventRegistered then
		UnregisterEventHandler(SystemData.Events.LOADING_END, "EZGuard.LOADING_END")
		loadingEndEventRegistered = false
	end
end

function EZGuard.RegisterEventHandlers(enabled)
	local shouldRegister = enabled and isTank

	if shouldRegister and not activeEventsRegistered then
		RegisterEventHandler(SystemData.Events.PLAYER_TARGET_UPDATED, "EZGuard.PLAYER_TARGET_UPDATED")
		RegisterEventHandler(SystemData.Events.PLAYER_TARGET_HIT_POINTS_UPDATED, "EZGuard.PLAYER_TARGET_HIT_POINTS_UPDATED")
		RegisterEventHandler(SystemData.Events.PLAYER_EFFECTS_UPDATED, "EZGuard.PLAYER_EFFECTS_UPDATED")
		RegisterEventHandler(SystemData.Events.PLAYER_TARGET_EFFECTS_UPDATED, "EZGuard.PLAYER_TARGET_EFFECTS_UPDATED")
		RegisterEventHandler(SystemData.Events.GROUP_UPDATED, "EZGuard.GROUP_UPDATED")
		RegisterEventHandler(SystemData.Events.GROUP_STATUS_UPDATED, "EZGuard.GROUP_STATUS_UPDATED")
		RegisterEventHandler(SystemData.Events.GROUP_EFFECTS_UPDATED, "EZGuard.GROUP_EFFECTS_UPDATED")
		RegisterEventHandler(SystemData.Events.SCENARIO_GROUP_UPDATED, "EZGuard.SCENARIO_GROUP_UPDATED")
		RegisterEventHandler(SystemData.Events.SCENARIO_PLAYERS_LIST_GROUPS_UPDATED, "EZGuard.SCENARIO_ROSTER_REFRESHED")
		RegisterEventHandler(SystemData.Events.SCENARIO_PLAYERS_LIST_RESERVATIONS_UPDATED, "EZGuard.SCENARIO_ROSTER_REFRESHED")
		RegisterEventHandler(SystemData.Events.SCENARIO_GROUP_JOIN, "EZGuard.SCENARIO_ROSTER_REFRESHED")
		RegisterEventHandler(SystemData.Events.SCENARIO_GROUP_LEAVE, "EZGuard.SCENARIO_ROSTER_REFRESHED")
		RegisterEventHandler(SystemData.Events.SCENARIO_PLAYER_HITS_UPDATED, "EZGuard.SCENARIO_PLAYER_HITS_UPDATED")
		RegisterEventHandler(SystemData.Events.BATTLEGROUP_UPDATED, "EZGuard.GROUP_UPDATED")
		RegisterEventHandler(SystemData.Events.BATTLEGROUP_MEMBER_UPDATED, "EZGuard.GROUP_UPDATED")
		activeEventsRegistered = true
		markAllDirty()
	elseif activeEventsRegistered and not shouldRegister then
		UnregisterEventHandler(SystemData.Events.PLAYER_TARGET_UPDATED, "EZGuard.PLAYER_TARGET_UPDATED")
		UnregisterEventHandler(SystemData.Events.PLAYER_TARGET_HIT_POINTS_UPDATED, "EZGuard.PLAYER_TARGET_HIT_POINTS_UPDATED")
		UnregisterEventHandler(SystemData.Events.PLAYER_EFFECTS_UPDATED, "EZGuard.PLAYER_EFFECTS_UPDATED")
		UnregisterEventHandler(SystemData.Events.PLAYER_TARGET_EFFECTS_UPDATED, "EZGuard.PLAYER_TARGET_EFFECTS_UPDATED")
		UnregisterEventHandler(SystemData.Events.GROUP_UPDATED, "EZGuard.GROUP_UPDATED")
		UnregisterEventHandler(SystemData.Events.GROUP_STATUS_UPDATED, "EZGuard.GROUP_STATUS_UPDATED")
		UnregisterEventHandler(SystemData.Events.GROUP_EFFECTS_UPDATED, "EZGuard.GROUP_EFFECTS_UPDATED")
		UnregisterEventHandler(SystemData.Events.SCENARIO_GROUP_UPDATED, "EZGuard.SCENARIO_GROUP_UPDATED")
		UnregisterEventHandler(SystemData.Events.SCENARIO_PLAYERS_LIST_GROUPS_UPDATED, "EZGuard.SCENARIO_ROSTER_REFRESHED")
		UnregisterEventHandler(SystemData.Events.SCENARIO_PLAYERS_LIST_RESERVATIONS_UPDATED, "EZGuard.SCENARIO_ROSTER_REFRESHED")
		UnregisterEventHandler(SystemData.Events.SCENARIO_GROUP_JOIN, "EZGuard.SCENARIO_ROSTER_REFRESHED")
		UnregisterEventHandler(SystemData.Events.SCENARIO_GROUP_LEAVE, "EZGuard.SCENARIO_ROSTER_REFRESHED")
		UnregisterEventHandler(SystemData.Events.SCENARIO_PLAYER_HITS_UPDATED, "EZGuard.SCENARIO_PLAYER_HITS_UPDATED")
		UnregisterEventHandler(SystemData.Events.BATTLEGROUP_UPDATED, "EZGuard.GROUP_UPDATED")
		UnregisterEventHandler(SystemData.Events.BATTLEGROUP_MEMBER_UPDATED, "EZGuard.GROUP_UPDATED")
		activeEventsRegistered = false
		resetRuntimeState()
	end
end

function EZGuard.LOADING_END()
	LOCAL_PLAYER_NAME = GameData.Player.name
	cachedSelfName = fixString(LOCAL_PLAYER_NAME)
	isTank = checkIsTank()
	registerSlashCommands()
	installChatLinkHook()
	if isTank then
		installActionButtonHooks()
		setHotbarEventRegistered(true)
		EZGuard.RegisterEventHandlers(EZGuard.Settings.enabled)
		if isAddonActive() then
			markAllDirty()
		else
			resetRuntimeState()
		end
		EZGuard.RefreshGuardHotbarSlot()
	else
		uninstallActionButtonHooks()
		setHotbarEventRegistered(false)
		EZGuard.RegisterEventHandlers(false)
	end
end

function EZGuard.PLAYER_TARGET_UPDATED()
	refreshFriendlyTargetState()
	if EZGuard.CurrentFriendlyTarget.name == EZGuard.AutoTargetState.pendingName then
		EZGuard.AutoTargetState.pendingName = L""
		EZGuard.AutoTargetState.nextAllowedTime = 0
	end
	markTargetDirty()
	if EZGuard.TryCompletePendingGuard then
		EZGuard.TryCompletePendingGuard()
	end
end

function EZGuard.PLAYER_TARGET_HIT_POINTS_UPDATED()
	markTargetDirty()
end

function EZGuard.PLAYER_EFFECTS_UPDATED()
	markTargetDirty()
end

function EZGuard.PLAYER_TARGET_EFFECTS_UPDATED()
	markTargetDirty()
	EZGuard.RefreshState.transientDirty = true
end

function EZGuard.GROUP_UPDATED()
	markPlayersDirty()
end

function EZGuard.GROUP_STATUS_UPDATED()
	markPlayersDirty()
end

function EZGuard.GROUP_EFFECTS_UPDATED()
	EZGuard.RefreshState.transientDirty = true
end

function EZGuard.SCENARIO_GROUP_UPDATED()
	clearScenarioHitHp()
	markPlayersDirty()
end

function EZGuard.SCENARIO_ROSTER_REFRESHED()
	clearScenarioHitHp()
	markPlayersDirty()
end

function EZGuard.SCENARIO_PLAYER_HITS_UPDATED(groupIndex, groupSlotNum, hits)
	local gi = tonumber(groupIndex)
	local mi = tonumber(groupSlotNum)
	if gi ~= nil and mi ~= nil then
		m_scenarioHitHp[gi] = m_scenarioHitHp[gi] or {}
		m_scenarioHitHp[gi][mi] = tonumber(hits)
	end
	markPlayersDirty()
end

function EZGuard.PLAYER_HOT_BAR_UPDATED()
	EZGuard.RefreshGuardHotbarSlot()
end

function EZGuard.OnUpdate(elapsed)
	if not isTank then
		return
	end

	currentTime = currentTime + elapsed
	if isAddonActive() then
		if EZGuard.TryCompletePendingGuard then
			EZGuard.TryCompletePendingGuard()
		end
		if EZGuard.Settings.autoTarget and EZGuard.AutoTarget then
			EZGuard.AutoTarget()
		end
	elseif EZGuard.GuardPressState.pending or EZGuard.GuardPressState.active then
		EZGuard.GuardPressState.pending = false
		EZGuard.GuardPressState.active = false
	end
	gatedCleanupElapsed = gatedCleanupElapsed + elapsed
	timeLeft = timeLeft - elapsed
	if timeLeft > 0 then
		return
	end
	timeLeft = TIME_DELAY

	local cleanupElapsed = gatedCleanupElapsed
	gatedCleanupElapsed = 0
	decayPlayerHealthHistory(cleanupElapsed)
	cleanupPlayerHealthHistory()

	EZGuard.RefreshGuardButtonAppearance()

	if not isAddonActive() then
		return
	end

	if EZGuard.RefreshState.targetDirty or currentTime >= EZGuard.RefreshState.nextTargetRefreshTime then
		refreshGuardTargetState()
	end

	if EZGuard.RefreshState.playersDirty
		or #EZGuard.Party == 0
		or currentTime >= EZGuard.RefreshState.nextPlayersSnapshotTime
	then
		EZGuard.RefreshPlayersSnapshot()
	end

	if EZGuard.RefreshState.transientDirty
		or currentTime >= EZGuard.RefreshState.nextTransientRefreshTime
	then
		EZGuard.RefreshPlayersTransientState()
	end

	EZGuard.SelectHurtPlayer()

	EZGuard.UpdateButtonGlow()
	EZGuard.AutoTarget()
end

function EZGuard.RefreshGuardHotbarSlot()
	local abilityId = getGuardAbilityId()
	local previousSlot = EZGuard.GuardButtonState.hotbarSlot
	local previousButton = getGuardButton()
	local newSlot = nil

	if abilityId then
		for slot = 1, 60 do
			local _, actionId = GetHotbarData(slot)
			if actionId == abilityId then
				newSlot = slot
				break
			end
		end
	end

	EZGuard.GuardButtonState.hotbarSlot = newSlot
	hasGuard = newSlot ~= nil
	EZGuard.GuardButtonState.appliedGlowLevel = nil
	EZGuard.GuardButtonState.appliedButton = nil

	if previousButton and previousSlot ~= newSlot then
		clearGuardButtonAppearance(previousButton)
	end

	EZGuard.RefreshGuardButtonAppearance()
end

function EZGuard.Print(message)
	local line = getChatPrefixWString(true) .. toWString(message)
	if EA_ChatWindow and type(EA_ChatWindow.Print) == "function" then
		EA_ChatWindow.Print(line, SystemData.SystemLogFilters.GENERAL)
	elseif type(TextLogAddEntry) == "function" then
		TextLogAddEntry("System", SystemData.SystemLogFilters.GENERAL, line)
	end
end

local function plainText(value)
	if value == nil then
		return ""
	end
	if type(value) == "string" then
		return value
	end
	if type(WStringToString) == "function" then
		local ok, converted = pcall(WStringToString, value)
		if ok and type(converted) == "string" then
			return converted
		end
	end
	return tostring(value)
end

local function debugLogEnabled()
	return EZGuard.Settings and EZGuard.Settings.debugLog == true
end

local function debugLog(text)
	if not debugLogEnabled() then
		return
	end
	local line = L"[EZGuard] " .. toWString(text)
	if type(DEBUG) == "function" then
		DEBUG(line)
		return
	end
	if type(LogLuaMessage) == "function" and SystemData and SystemData.UiLogFilters then
		LogLuaMessage("Lua", SystemData.UiLogFilters.DEBUG, line)
	end
end

function EZGuard.ToggleEnabled()
	if EZGuard.Settings.enabled then
		EZGuard.Disable()
	else
		EZGuard.Enable()
	end
end

-- Sync handlers/appearance from the current Settings.enabled flag.
-- Used by the settings window after it mutates Settings (Enable/Disable early-return would skip).
function EZGuard.ApplyEnabledState()
	local enabled = EZGuard.Settings and EZGuard.Settings.enabled
	EZGuard.RegisterEventHandlers(enabled)
	if enabled then
		markAllDirty()
	end
	EZGuard.RefreshGuardButtonAppearance()
end

function EZGuard.Enable()
	local wasEnabled = EZGuard.Settings.enabled
	EZGuard.Settings.enabled = true
	EZGuard.ApplyEnabledState()
	if not wasEnabled then
		EZGuard.Print(L"--- <icon57> Enabled")
	end
end

function EZGuard.Disable()
	local wasEnabled = EZGuard.Settings.enabled
	EZGuard.Settings.enabled = false
	EZGuard.ApplyEnabledState()
	if wasEnabled then
		EZGuard.Print(L"--- <icon58> Disabled")
	end
end

function EZGuard.UpdateButtonGlow()
	local shouldGlow = EZGuard.Settings.burnEffects
		and EZGuard.NewGuardTarget.name ~= L""
		and resolveTargetEvent(EZGuard.NewGuardTarget)
		and EZGuard.NewGuardTarget.name ~= EZGuard.CurrentGuardTarget.name

	local glowLevel = shouldGlow and 2 or 0
	if glowLevel == EZGuard.GuardButtonState.glowLevel then
		return
	end

	EZGuard.GuardButtonState.glowLevel = glowLevel
	EZGuard.RefreshGuardButtonAppearance()
end

function EZGuard.RefreshGuardButtonAppearance()
	local button = getGuardButton()
	if not button then
		EZGuard.GuardButtonState.appliedButton = nil
		EZGuard.GuardButtonState.appliedGlowLevel = nil
		return
	end

	local settingsEnabled = EZGuard.Settings and EZGuard.Settings.enabled == true
	local glowLevel = settingsEnabled and EZGuard.GuardButtonState.glowLevel or 0
	-- Rewrite every refresh: stock hotbar updates can hide or replace the count label.
	setGuardButtonActiveOverlay(button, settingsEnabled)
	if EZGuard.GuardButtonState.appliedButton == button
		and EZGuard.GuardButtonState.appliedGlowLevel == glowLevel
	then
		return
	end

	setGuardButtonGlow(button, glowLevel)
	EZGuard.GuardButtonState.appliedGlowLevel = glowLevel
	EZGuard.GuardButtonState.appliedButton = button
end

function EZGuard.AutoTarget()
	if not EZGuard.Settings.autoTarget
		or EZGuard.NewGuardTarget.name == L""
		or isSelfName(EZGuard.NewGuardTarget.name)
		or EZGuard.NewGuardTarget.name == EZGuard.CurrentGuardTarget.name
	then
		if EZGuard.NewGuardTarget.name == L""
			or EZGuard.NewGuardTarget.name == EZGuard.CurrentGuardTarget.name
		then
			EZGuard.AutoTargetState.lastBroadcastName = L""
			EZGuard.AutoTargetState.pendingName = L""
		end
		return
	end

	-- Keep targeting the suggested ally until that ally is the friendly target.
	-- PLAYER_TARGET_UPDATED already maintains CurrentFriendlyTarget.
	if EZGuard.GuardPressState.pending then
		return
	end
	if EZGuard.CurrentFriendlyTarget.name == EZGuard.NewGuardTarget.name then
		EZGuard.AutoTargetState.lastBroadcastName = EZGuard.NewGuardTarget.name
		return
	end

	EZGuard.TryAutoTarget(EZGuard.NewGuardTarget)
end

function EZGuard.TryAutoTarget(player, force)
	if not player or isSelfName(player.name) then
		debugLog("autotarget skip=self")
		return
	end

	if not force
		and EZGuard.AutoTargetState.pendingName == player.name
		and currentTime < EZGuard.AutoTargetState.nextAllowedTime
	then
		return
	end

	local targetEvent = resolveLiveTargetEvent(player.name) or resolveTargetEvent(player)
	if not targetEvent then
		debugLog("autotarget skip=no-target name=" .. plainText(player.name))
		return
	end
	player.targetEvent = targetEvent

	local logKey = plainText(player.name) .. "|" .. tostring(targetEvent) .. "|" .. plainText(EZGuard.CurrentFriendlyTarget.name)
	if EZGuard.AutoTargetState.lastLogKey ~= logKey then
		EZGuard.AutoTargetState.lastLogKey = logKey
		debugLog(
			"autotarget name="
				.. plainText(player.name)
				.. " event="
				.. tostring(targetEvent)
				.. " friendly="
				.. plainText(EZGuard.CurrentFriendlyTarget.name)
		)
	end
	BroadcastEvent(targetEvent)
	EZGuard.AutoTargetState.lastBroadcastName = player.name
	EZGuard.AutoTargetState.pendingName = player.name
	EZGuard.AutoTargetState.nextAllowedTime = currentTime + PARTY_AUTO_TARGET_THROTTLE
end

local function clearGuardPressState()
	EZGuard.GuardPressState.active = false
	EZGuard.GuardPressState.pending = false
	EZGuard.GuardPressState.intentName = L""
	EZGuard.GuardPressState.friendlyBefore = L""
	EZGuard.GuardPressState.windowName = nil
	EZGuard.GuardPressState.slot = nil
	EZGuard.GuardPressState.expiresAt = 0
end

local function getGuardPressCooldown(button)
	local slot = EZGuard.GuardPressState.slot
	if not slot and button and button.GetSlot then
		slot = button:GetSlot()
	end
	if not slot then
		slot = EZGuard.GuardButtonState.hotbarSlot
	end
	if not slot then
		return 0
	end
	return tonumber(GetHotbarCooldown(slot)) or 0
end

local function getGuardActionWindowName(button)
	if button and button.GetName then
		return button:GetName() .. "Action"
	end
	local guardButton = getGuardButton()
	if guardButton and guardButton.GetName then
		return guardButton:GetName() .. "Action"
	end
	if SystemData and SystemData.ActiveWindow then
		return SystemData.ActiveWindow.name
	end
	return nil
end

local function logGuardPress(stage, fireState)
	debugLog(
		"guard press "
			.. stage
			.. " intent="
			.. (plainText(EZGuard.GuardPressState.intentName) ~= "" and plainText(EZGuard.GuardPressState.intentName) or "-")
			.. " friendlyBefore="
			.. (plainText(EZGuard.GuardPressState.friendlyBefore) ~= "" and plainText(EZGuard.GuardPressState.friendlyBefore) or "-")
			.. " friendly="
			.. (plainText(EZGuard.CurrentFriendlyTarget.name) ~= "" and plainText(EZGuard.CurrentFriendlyTarget.name) or "-")
			.. " fire="
			.. tostring(fireState)
	)
end

local function refreshGuardDecision()
	EZGuard.RefreshPlayersSnapshot()
	EZGuard.RefreshPlayersTransientState()
	refreshFriendlyTargetState()
	refreshGuardTargetState()
	EZGuard.SelectHurtPlayer()
end

function EZGuard.BeginGuardPress(button)
	local state = EZGuard.GuardPressState
	state.pending = false
	state.active = true
	state.slot = button and button.GetSlot and button:GetSlot() or EZGuard.GuardButtonState.hotbarSlot
	state.windowName = getGuardActionWindowName(button)
	state.expiresAt = 0

	refreshFriendlyTargetState()
	state.friendlyBefore = EZGuard.CurrentFriendlyTarget.name
	refreshGuardDecision()

	local intent = EZGuard.GuardIntent
	state.intentName = intent.name or L""
	if state.intentName ~= L"" and not isSelfName(state.intentName) then
		local liveEvent = resolveLiveTargetEvent(state.intentName)
		if liveEvent then
			intent.targetEvent = liveEvent
			EZGuard.TryAutoTarget(intent, true)
		end
	end

	refreshFriendlyTargetState()
	logGuardPress("down", "pending-target")
end

function EZGuard.HandleGuardRelease(button)
	if not EZGuard.Settings or not EZGuard.Settings.enabled then
		clearGuardPressState()
		return false
	end
	if not EZGuard.GuardPressState.active then
		EZGuard.BeginGuardPress(button)
	end

	local state = EZGuard.GuardPressState
	state.windowName = getGuardActionWindowName(button) or state.windowName
	refreshFriendlyTargetState()

	local intentName = state.intentName
	if intentName == nil or intentName == L"" or isSelfName(intentName) then
		logGuardPress("up", "stock")
		clearGuardPressState()
		return false
	end

	local friendly = EZGuard.CurrentFriendlyTarget.name
	local cooldown = getGuardPressCooldown(button)
	if friendly == intentName then
		if cooldown > 0 then
			logGuardPress("up", "cooldown")
		else
			logGuardPress("up", "yes")
		end
		clearGuardPressState()
		return false
	end

	if cooldown > 0 then
		logGuardPress("up", "hold-cooldown")
		clearGuardPressState()
		return true
	end

	state.pending = true
	state.expiresAt = currentTime + GUARD_PRESS_TIMEOUT
	local intent = EZGuard.GuardIntent
	if intent.name == intentName then
		EZGuard.TryAutoTarget(intent, true)
	end
	logGuardPress("up", "hold")
	return true
end

function EZGuard.TryCompletePendingGuard()
	local state = EZGuard.GuardPressState
	if not state.pending then
		return
	end
	if not isAddonActive() then
		logGuardPress("cancel", "disabled")
		clearGuardPressState()
		return
	end
	if currentTime >= (state.expiresAt or 0) then
		logGuardPress("timeout", "no")
		clearGuardPressState()
		return
	end

	refreshFriendlyTargetState()
	local intentName = state.intentName
	if intentName == nil or intentName == L"" or isSelfName(intentName) then
		logGuardPress("cancel", "no-intent")
		clearGuardPressState()
		return
	end

	if EZGuard.CurrentFriendlyTarget.name ~= intentName then
		local intent = EZGuard.GuardIntent
		if intent.name ~= intentName then
			intent = { name = intentName }
		end
		EZGuard.TryAutoTarget(intent, false)
		return
	end

	if getGuardPressCooldown() > 0 then
		logGuardPress("cancel", "cooldown")
		clearGuardPressState()
		return
	end

	local windowName = state.windowName
	if windowName and DoesWindowExist(windowName) then
		WindowGameAction(windowName)
		logGuardPress("deferred", "yes")
	else
		logGuardPress("deferred", "no-window")
	end
	clearGuardPressState()
end

function refreshFriendlyTargetState()
	EZGuard.CurrentFriendlyTarget.name, EZGuard.CurrentFriendlyTarget.healthPercent = EZGuard.GetFriendlyTarget()
	EZGuard.RefreshState.targetDirty = false
	EZGuard.RefreshState.nextTargetRefreshTime = currentTime + TARGET_REFRESH_INTERVAL
end

function refreshGuardTargetState()
	if EZGuard.IsGuardingTarget(GameData.BuffTargetType.SELF) then
		if EZGuard.IsGuardingTarget(GameData.BuffTargetType.TARGET_FRIENDLY)
			and EZGuard.CurrentFriendlyTarget.name ~= getSelfName()
			and EZGuard.CurrentFriendlyTarget.name ~= L""
		then
			EZGuard.CurrentGuardTarget.name = EZGuard.CurrentFriendlyTarget.name
			EZGuard.CurrentGuardTarget.healthPercent = EZGuard.CurrentFriendlyTarget.healthPercent
		end
	else
		EZGuard.CurrentGuardTarget.index = 0
		EZGuard.CurrentGuardTarget.name = L""
		EZGuard.CurrentGuardTarget.healthPercent = 0
	end

	EZGuard.RefreshState.targetDirty = false
	EZGuard.RefreshState.nextTargetRefreshTime = currentTime + TARGET_REFRESH_INTERVAL
end

function EZGuard.IsGuardingTarget(targetType)
	local buffs = GetBuffs(targetType)
	if type(buffs) ~= "table" then
		return false
	end

	local guardAbilityId = getGuardAbilityId()
	if not guardAbilityId then
		return false
	end

	for _, effect in pairs(buffs) do
		if effect.castByPlayer and (effect.abilityId == guardAbilityId or effectIsGuard(effect)) then
			return true
		end
	end
	return false
end

function EZGuard.GetFriendlyTarget()
	TargetInfo:UpdateFromClient()
	local target = TargetInfo.m_Units[TargetInfo.FRIENDLY_TARGET]
	-- entityid == 0 means the friendly slot is empty. That is not a self target.
	if target and not target.isNPC and target.name ~= L"" and (target.entityid or 0) ~= 0 then
		return fixString(target.name), clampHealthPercent(target.healthPercent)
	end
	return L"", 0
end

function EZGuard.BuildFriendlyPlayersSnapshot()
	local playersByName = {}
	local players = {}
	local ownPartyTargetEvents, ownPartySlotByName, ownPartyBuffTypeByName = getOwnPartyTargetEvents()

	EZGuard.OwnPartyTargetEvents = ownPartyTargetEvents

	local usedScenarioRoster = false
	if (GameData.Player.isInScenario or GameData.Player.isInSiege) and GameData.GetScenarioPlayerGroups then
		local scenarioPlayers = GameData.GetScenarioPlayerGroups() or {}
		local playerRealm = GameData.Player.realm
		for _, playerData in ipairs(scenarioPlayers) do
			if playerData and playerData.name and playerData.name ~= L"" then
				if playerData.realm == nil or playerRealm == nil or playerData.realm == playerRealm then
					local playerName = fixString(playerData.name)
					local partyIndex = ownPartySlotByName[playerName]
					if partyIndex then
						local health = playerData.health
						if health == nil then
							health = playerData.healthPercent
						end
						health = mergeScenarioHitHealth(playerData, health)
						if health ~= nil then
							local careerLine = playerData.careerId and CareerIDsToLines[playerData.careerId] or playerData.careerLine
							pushPlayer(
								playersByName,
								ownPartyTargetEvents,
								ownPartyBuffTypeByName,
								playerData.name,
								health,
								careerLine,
								partyIndex
							)
							usedScenarioRoster = true
						end
					end
				end
			end
		end
	end

	if not usedScenarioRoster then
		if IsWarBandActive and IsWarBandActive() then
			-- Own warband party only (same filter as scenario / SelectHurtPlayer).
			local selfName = getSelfName()
			local warbandPartyIndex = PartyUtils.IsPlayerInWarband and PartyUtils.IsPlayerInWarband(selfName)
			local warbandParty = warbandPartyIndex and PartyUtils.GetWarbandParty and PartyUtils.GetWarbandParty(warbandPartyIndex)
			local partyData = (warbandParty and warbandParty.players) or {}
			for index, playerData in ipairs(partyData) do
				local health = playerData.healthPercent
				local online = playerData.online
				local distant = playerData.isDistant
				if GetWarbandMemberStatus and warbandPartyIndex then
					health, online, distant = readLiveMemberStatus(
						GetWarbandMemberStatus(warbandPartyIndex, index),
						health,
						online,
						distant
					)
				end
				if distant ~= true then
					pushPlayer(
						playersByName,
						ownPartyTargetEvents,
						ownPartyBuffTypeByName,
						playerData.name,
						health,
						playerData.careerLine,
						index,
						online
					)
				end
			end
		else
			local partyData = PartyUtils.GetPartyData() or {}
			for index, playerData in ipairs(partyData) do
				local health = playerData.healthPercent
				local online = playerData.online
				local distant = playerData.isDistant
				if GetGroupMemberStatusData then
					health, online, distant = readLiveMemberStatus(
						GetGroupMemberStatusData(index),
						health,
						online,
						distant
					)
				end
				if distant ~= true then
					pushPlayer(
						playersByName,
						ownPartyTargetEvents,
						ownPartyBuffTypeByName,
						playerData.name,
						health,
						playerData.careerLine,
						index,
						online
					)
				end
			end
		end
	end

	for _, player in pairs(playersByName) do
		if player.name == EZGuard.CurrentGuardTarget.name then
			EZGuard.CurrentGuardTarget.index = player.index or player.partyIndex or 0
		end
		updatePlayerHealthHistory(player)
		players[#players + 1] = player
	end
	cleanupPlayerHealthHistory(players)

	return players
end

function EZGuard.RefreshPlayersSnapshot()
	EZGuard.Party = EZGuard.BuildFriendlyPlayersSnapshot()
	EZGuard.RefreshState.playersDirty = false
	EZGuard.RefreshState.transientDirty = true
	EZGuard.RefreshState.nextPlayersSnapshotTime = currentTime + SNAPSHOT_FALLBACK_INTERVAL
end

function EZGuard.SetPlayersDistance(players)
	local defaultDistance = 999999
	local playerDistances = {}

	if not EZGuard.Settings.rangeCheck then
		for i = 1, #players do
			players[i].distance = 0
		end
		EZGuard.PlayerDistances = playerDistances
		return players
	end

	local pending = {}
	local pendingCount = 0
	for i = 1, #players do
		local name = players[i].name
		if name ~= nil and name ~= L"" and pending[name] == nil and resolveTargetEvent(players[i]) then
			pending[name] = true
			pendingCount = pendingCount + 1
		end
	end

	if pendingCount > 0 then
		for i = 1, MAX_MAP_POINTS do
			local mpd = GetMapPointData("EA_Window_OverheadMapMapDisplay", i)
			if mpd and MapPointTypeFilter[mpd.pointType] and mpd.name then
				local key = fixString(mpd.name)
				if key then
					playerDistances[key] = mathFloor((mpd.distance or defaultDistance) * DISTANCE_FIX_COEFFICIENT)
					if pending[key] then
						pending[key] = nil
						pendingCount = pendingCount - 1
						if pendingCount <= 0 then
							break
						end
					end
				end
			end
		end
	end

	for i = 1, #players do
		local name = players[i].name
		players[i].distance = (name and playerDistances[name]) or defaultDistance
	end

	EZGuard.PlayerDistances = playerDistances
	return players
end

-- Limited LOS check, same pattern as WarTriage: only the current friendly target can be known for certain.
function EZGuard.SetPlayersLOS(players)
	local guardAbilityId = getGuardAbilityId()
	local target = EZGuard.CurrentFriendlyTarget.name
	local canProbeLos = guardAbilityId and target ~= L"" and not isSelfName(target)

	for i = 1, #players do
		if canProbeLos and target == players[i].name and players[i].health > 0 then
			players[i].hasLOS = IsTargetValid(guardAbilityId)
		else
			players[i].hasLOS = true
		end
	end
	return players
end

-- Best-effort Guarded hint only. GetBuffs has no caster name, so this cannot say
-- which tank is guarding the ally. Unknown state is treated as unguarded.
function EZGuard.SetPlayersGuardCoverage(players)
	local friendlyName = EZGuard.CurrentFriendlyTarget.name
	for i = 1, #players do
		local player = players[i]
		local buffs = nil
		if player.buffTargetType ~= nil then
			buffs = GetBuffs(player.buffTargetType)
		end
		if type(buffs) ~= "table" and friendlyName ~= L"" and player.name == friendlyName then
			buffs = GetBuffs(GameData.BuffTargetType.TARGET_FRIENDLY)
		end
		player.guardBySelf = false
		player.guardByOther = false
		if type(buffs) == "table" then
			player.guardStateKnown = true
			for _, effect in pairs(buffs) do
				if effectIsGuard(effect) then
					if effect.castByPlayer then
						player.guardBySelf = true
					else
						player.guardByOther = true
					end
				end
			end
			player.alreadyGuarded = player.guardBySelf or player.guardByOther
		else
			player.guardStateKnown = false
			player.alreadyGuarded = false
		end
	end
	return players
end

function EZGuard.RefreshPlayersTransientState()
	local players = EZGuard.Party or {}
	if #players == 0 then
		EZGuard.PlayerDistances = {}
		EZGuard.RefreshState.transientDirty = false
		EZGuard.RefreshState.nextTransientRefreshTime = currentTime + TRANSIENT_REFRESH_INTERVAL
		return players
	end

	players = EZGuard.SetPlayersDistance(players)
	players = EZGuard.SetPlayersLOS(players)
	players = EZGuard.SetPlayersGuardCoverage(players)
	EZGuard.Party = players
	EZGuard.RefreshState.transientDirty = false
	EZGuard.RefreshState.nextTransientRefreshTime = currentTime + TRANSIENT_REFRESH_INTERVAL
	return players
end

local function findPlayerByName(players, name)
	if not name or name == L"" then
		return nil
	end
	for i = 1, #players do
		if players[i].name == name then
			return players[i]
		end
	end
	return nil
end

local function isEligibleGuardCandidate(player, selfName)
	return player
		and player.name ~= selfName
		and resolveTargetEvent(player)
		and player.health > 0
		and player.hasLOS ~= false
		and player.distance <= EZGuard.Settings.guardDistance
end

local function updateRollingCombatStats(players)
	for i = 1, #players do
		local player = players[i]
		local history = getPlayerHealthHistory(player.name)
		if history then
			history.shareSeconds = (history.shareSeconds or 0) * ROLLING_DECAY
			history.pressureSeconds = (history.pressureSeconds or 0) * ROLLING_DECAY
			if (player.distance or 999999) <= GUARD_SHARE_RANGE then
				history.shareSeconds = history.shareSeconds + TIME_DELAY
			end
			if playerUnderPressure(player) then
				history.pressureSeconds = history.pressureSeconds + TIME_DELAY
			end
		end
	end
end

local function primaryClass(player)
	if not player then
		return 99
	end
	local covered = player.guardByOther == true
	local unknown = player.guardStateKnown ~= true
	if isMeleeDpsArchetype(player.archeType) then
		if covered then
			return 5
		elseif unknown then
			return 3
		end
		return 1
	elseif isDpsArchetype(player.archeType) then
		if covered then
			return 6
		elseif unknown then
			return 4
		end
		return 2
	elseif player.archeType == HEALER then
		return 7
	end
	return 8
end

local function isBetterPrimaryCandidate(candidate, current)
	if not candidate then
		return false
	end
	if not current then
		return true
	end

	local candidateClass = primaryClass(candidate)
	local currentClass = primaryClass(current)
	if candidateClass ~= currentClass then
		return candidateClass < currentClass
	end

	local candidateHistory = EZGuard.PlayerHealthHistory[candidate.name]
	local currentHistory = EZGuard.PlayerHealthHistory[current.name]
	local candidateShare = candidateHistory and candidateHistory.shareSeconds or 0
	local currentShare = currentHistory and currentHistory.shareSeconds or 0
	if math.abs(candidateShare - currentShare) >= 2 then
		return candidateShare > currentShare
	end

	local candidatePressure = candidateHistory and candidateHistory.pressureSeconds or 0
	local currentPressure = currentHistory and currentHistory.pressureSeconds or 0
	if math.abs(candidatePressure - currentPressure) >= 2 then
		return candidatePressure > currentPressure
	end

	if candidate.name == EZGuard.PrimaryGuardee.name then
		return true
	end
	if current.name == EZGuard.PrimaryGuardee.name then
		return false
	end
	if (candidate.distance or 999999) ~= (current.distance or 999999) then
		return (candidate.distance or 999999) < (current.distance or 999999)
	end
	return (candidate.partyIndex or 0) < (current.partyIndex or 0)
end

local function buildPartyKey(players, selfName)
	local names = {}
	if selfName and selfName ~= L"" then
		names[#names + 1] = plainText(selfName)
	end
	for i = 1, #players do
		if not isSelfName(players[i].name) then
			names[#names + 1] = plainText(players[i].name)
		end
	end
	table.sort(names)
	return table.concat(names, ",")
end

local function choosePrimaryCandidate(players, selfName)
	local best = nil
	for i = 1, #players do
		local player = players[i]
		if isEligibleGuardCandidate(player, selfName) then
			if isBetterPrimaryCandidate(player, best) then
				best = player
			end
		end
	end
	if not best then
		return nil
	end

	-- Two tanks in the same party should not both default to the same DPS
	-- when more than one suitable DPS is available.
	local tanks = { plainText(selfName) }
	for i = 1, #players do
		if players[i].archeType == TANK and not isSelfName(players[i].name) then
			tanks[#tanks + 1] = plainText(players[i].name)
		end
	end
	table.sort(tanks)
	local myIndex = 1
	local selfPlain = plainText(selfName)
	for i = 1, #tanks do
		if tanks[i] == selfPlain then
			myIndex = i
			break
		end
	end

	local preferredClass = primaryClass(best)
	local peers = {}
	for i = 1, #players do
		local player = players[i]
		if isEligibleGuardCandidate(player, selfName) and primaryClass(player) == preferredClass then
			peers[#peers + 1] = player
		end
	end
	if #tanks > 1 and #peers > 1 then
		table.sort(peers, function(a, b)
			return plainText(a.name) < plainText(b.name)
		end)
		return peers[((myIndex - 1) % #peers) + 1]
	end
	return best
end

local function refreshPrimaryGuardee(players, selfName)
	local state = EZGuard.SelectionState
	local partyKey = buildPartyKey(players, selfName)
	local partyChanged = partyKey ~= state.partyKey
	state.partyKey = partyKey

	local currentPrimary = findPlayerByName(players, EZGuard.PrimaryGuardee.name)
	local primaryMissing = EZGuard.PrimaryGuardee.name ~= L"" and currentPrimary == nil
	local primaryEligible = isEligibleGuardCandidate(currentPrimary, selfName)

	if primaryEligible then
		if (currentPrimary.distance or 999999) > GUARD_SHARE_RANGE then
			if state.primaryOutSince == 0 then
				state.primaryOutSince = currentTime
			end
		else
			state.primaryOutSince = 0
		end
		if currentPrimary.guardByOther then
			if state.primaryCoveredSince == 0 then
				state.primaryCoveredSince = currentTime
			end
		else
			state.primaryCoveredSince = 0
		end
	else
		state.primaryOutSince = 0
		state.primaryCoveredSince = 0
	end

	local shouldReassign = partyChanged or primaryMissing or EZGuard.PrimaryGuardee.name == L""
	if primaryEligible then
		local best = choosePrimaryCandidate(players, selfName)
		if best
			and not currentPrimary.guardByOther
			and primaryClass(best) < primaryClass(currentPrimary)
		then
			shouldReassign = true
		end
		if state.primaryCoveredSince > 0 and (currentTime - state.primaryCoveredSince) >= PRIMARY_COVERED_SECONDS then
			shouldReassign = true
		end
		if state.primaryOutSince > 0 and (currentTime - state.primaryOutSince) >= PRIMARY_OUT_OF_RANGE_SECONDS then
			shouldReassign = true
		end
	elseif EZGuard.PrimaryGuardee.name ~= L"" and not primaryMissing then
		-- Dead or temporarily unavailable: keep the assignment, but do not force it.
		shouldReassign = false
	else
		shouldReassign = true
	end

	if shouldReassign then
		local chosen = choosePrimaryCandidate(players, selfName)
		if chosen then
			EZGuard.PrimaryGuardee.name = chosen.name
			EZGuard.PrimaryGuardee.archeType = chosen.archeType
		elseif primaryMissing or partyChanged then
			EZGuard.PrimaryGuardee.name = L""
			EZGuard.PrimaryGuardee.archeType = nil
		end
		state.primaryOutSince = 0
		state.primaryCoveredSince = 0
	elseif currentPrimary then
		EZGuard.PrimaryGuardee.archeType = currentPrimary.archeType
	end
end

local function candidateSkipReason(player, selfName)
	if not player then
		return "missing"
	end
	if player.name == selfName then
		return "self"
	end
	if not resolveTargetEvent(player) then
		return "no-target"
	end
	if not (player.health > 0) then
		return "dead"
	end
	if player.hasLOS == false then
		return "los"
	end
	if player.distance > EZGuard.Settings.guardDistance then
		return "range"
	end
	return "ok"
end

local function coverLabel(player)
	if not player or player.guardStateKnown ~= true then
		return "unk"
	end
	if player.guardBySelf and player.guardByOther then
		return "both"
	end
	if player.guardBySelf then
		return "self"
	end
	if player.guardByOther then
		return "other"
	end
	return "none"
end

local function formatCandidateDebug(player, selfName)
	local history = player and EZGuard.PlayerHealthHistory[player.name]
	local damageRate = history and history.damageRate or 0
	local skip = candidateSkipReason(player, selfName)
	local pressure = playerUnderPressure(player) and "press" or "idle"
	local emergency = playerIsEmergency(player) and "em" or "-"
	return string.format(
		"%s:%s hp=%d proj=%d d=%d los=%s cover=%s rate=%.1f need=%.1f %s %s %s",
		plainText(player.name),
		tostring(player.archeType or "?"),
		tonumber(player.health) or 0,
		mathFloor(getProjectedHealth(player) + 0.5),
		mathFloor((tonumber(player.distance) or 0) + 0.5),
		player.hasLOS == false and "0" or "1",
		coverLabel(player),
		damageRate,
		getPlayerNeedScore(player),
		pressure,
		emergency,
		skip
	)
end

local function logSelectionDecision(players, selfName, recommended)
	if not debugLogEnabled() then
		return
	end

	local pickName = recommended and plainText(recommended.name) or "-"
	local currentName = plainText(EZGuard.CurrentGuardTarget.name)
	if currentName == "" then
		currentName = "-"
	end
	local switchName = plainText(EZGuard.NewGuardTarget.name)
	if switchName == "" then
		switchName = "-"
	end
	local primaryName = plainText(EZGuard.PrimaryGuardee.name)
	if primaryName == "" then
		primaryName = "-"
	end

	local parts = {
		string.format(
			"sel mode=%s pick=%s switch=%s cur=%s primary=%s reason=%s distLimit=%s party=%d",
			tostring(EZGuard.SelectionState.mode or "idle"),
			pickName,
			switchName,
			currentName,
			primaryName,
			tostring(EZGuard.SelectionState.reason or ""),
			tostring(EZGuard.Settings.guardDistance),
			#players
		)
	}
	for i = 1, #players do
		parts[#parts + 1] = formatCandidateDebug(players[i], selfName)
	end

	local key = table.concat(parts, " | ")
	if key == lastSelectionLogKey and (currentTime - lastSelectionLogTime) < SELECTION_LOG_HEARTBEAT then
		return
	end
	lastSelectionLogKey = key
	lastSelectionLogTime = currentTime
	debugLog(key)
end

local function clearTargetRecord(target)
	target.index = 0
	target.name = L""
	target.healthPercent = 0
	target.distance = 999999
	target.targetEvent = nil
	target.partyIndex = 0
end

local function copyTargetRecord(target, player, targetEvent)
	target.index = player.index or player.partyIndex or 0
	target.name = player.name
	target.healthPercent = player.health
	target.distance = player.distance
	target.targetEvent = targetEvent or player.targetEvent
	target.partyIndex = player.partyIndex or player.index or 0
end

local function setRecommendedTarget(player)
	clearTargetRecord(EZGuard.NewGuardTarget)
	clearTargetRecord(EZGuard.GuardIntent)

	local liveEvent = player and resolveLiveTargetEvent(player.name)
	local targetEvent = liveEvent or (player and resolveTargetEvent(player))
	if player and not isSelfName(player.name) and targetEvent then
		copyTargetRecord(EZGuard.GuardIntent, player, targetEvent)
		if player.name ~= EZGuard.CurrentGuardTarget.name then
			copyTargetRecord(EZGuard.NewGuardTarget, player, targetEvent)
		end
	end
end

local function refreshAssignmentWindow()
	if EZGuard_Config and type(EZGuard_Config.RefreshAssignment) == "function" then
		if DoesWindowExist("EZGuardConfig") and WindowGetShowing("EZGuardConfig") then
			EZGuard_Config.RefreshAssignment()
		end
	end
end

function EZGuard.GetAssignmentStatus()
	local primary = plainText(EZGuard.PrimaryGuardee.name)
	local primaryRole = archetypeLabel(EZGuard.PrimaryGuardee.archeType)
	local guarding = plainText(EZGuard.CurrentGuardTarget.name)
	if primary == "" then
		primary = "None"
		primaryRole = ""
	end
	if guarding == "" then
		guarding = "None"
	end
	return {
		primary = primary,
		primaryRole = primaryRole,
		guarding = guarding,
		reason = EZGuard.SelectionState.reason or "",
		mode = EZGuard.SelectionState.mode or "idle",
	}
end

function EZGuard.SelectHurtPlayer()
	local players = EZGuard.Party or {}
	local selfName = getSelfName()
	local state = EZGuard.SelectionState
	local currentGuard = findPlayerByName(players, EZGuard.CurrentGuardTarget.name)
	local recommended = nil
	local mode = "primary"
	local reason = "Default to primary guardee"

	updateRollingCombatStats(players)
	refreshPrimaryGuardee(players, selfName)

	local emergencyPick = nil
	local pressurePick = nil
	for i = 1, #players do
		local player = players[i]
		if isEligibleGuardCandidate(player, selfName) then
			if playerIsEmergency(player) and isBetterNeedCandidate(player, emergencyPick) then
				emergencyPick = player
			end
			if playerUnderPressure(player) and isBetterNeedCandidate(player, pressurePick) then
				pressurePick = player
			end
		end
	end

	if emergencyPick then
		recommended = emergencyPick
		mode = "emergency"
		reason = "Emergency protection"
	elseif pressurePick then
		recommended = pressurePick
		mode = "pressure"
		reason = "Active damage pressure"
	elseif isEligibleGuardCandidate(currentGuard, selfName)
		and (playerUnderPressure(currentGuard) or currentTime < (state.stabilizeUntil or 0))
	then
		recommended = currentGuard
		mode = "stabilize"
		reason = "Holding current guardee"
	else
		local primary = findPlayerByName(players, EZGuard.PrimaryGuardee.name)
		if isEligibleGuardCandidate(primary, selfName) then
			recommended = primary
			mode = "primary"
			reason = "Primary guardee"
		else
			recommended = choosePrimaryCandidate(players, selfName)
			mode = "fallback"
			if #players == 0 then
				reason = "Waiting for party"
			else
				reason = "Primary unavailable"
			end
		end
	end

	if currentGuard and playerUnderPressure(currentGuard) then
		state.stabilizeUntil = currentTime + STABILIZE_SECONDS
	end

	local anyonePressed = emergencyPick ~= nil or pressurePick ~= nil
	if anyonePressed then
		state.idleSince = 0
	elseif (state.idleSince or 0) == 0 then
		state.idleSince = currentTime
	end

	local currentEligible = isEligibleGuardCandidate(currentGuard, selfName)
	local accepted = recommended
	if recommended and currentEligible and recommended.name ~= currentGuard.name then
		local currentNeed = getPlayerNeedScore(currentGuard)
		local nextNeed = getPlayerNeedScore(recommended)
		local currentEmergency = playerIsEmergency(currentGuard)
		local emergencySwitch = mode == "emergency" and not currentEmergency
		local justified = emergencySwitch
		if not justified and (mode == "pressure" or mode == "emergency") then
			local margin = SWITCH_MARGIN
			if playerUnderPressure(currentGuard) or currentEmergency then
				margin = SWITCH_HOLD_MARGIN
			end
			justified = nextNeed >= currentNeed + margin
		elseif not justified and (mode == "primary" or mode == "fallback") then
			justified = not playerUnderPressure(currentGuard)
				and currentTime >= (state.stabilizeUntil or 0)
				and (state.idleSince or 0) > 0
				and (currentTime - state.idleSince) >= PRIMARY_RETURN_SECONDS
		end

		if not justified then
			accepted = currentGuard
			mode = "hold"
			reason = "Switch not justified"
			state.pendingName = L""
			state.pendingSince = 0
		elseif not emergencySwitch then
			if state.pendingName ~= recommended.name then
				state.pendingName = recommended.name
				state.pendingSince = currentTime
			end
			if (currentTime - (state.pendingSince or currentTime)) < SWITCH_CONFIRM_SECONDS then
				accepted = currentGuard
				mode = "hold"
				reason = "Confirming switch"
			else
				state.pendingName = L""
				state.pendingSince = 0
			end
		else
			state.pendingName = L""
			state.pendingSince = 0
		end
	else
		state.pendingName = L""
		state.pendingSince = 0
	end

	if not currentEligible then
		accepted = recommended
	elseif not accepted then
		accepted = currentGuard
	end

	state.mode = mode
	state.reason = reason
	setRecommendedTarget(accepted)
	logSelectionDecision(players, selfName, accepted)
	refreshAssignmentWindow()
end

function installActionButtonHooks()
	if actionButtonHooksInstalled or not ActionButton or not isTank then
		return
	end

	orgActionButtonOnLButtonDown = ActionButton.OnLButtonDown
	function ActionButton.OnLButtonDown(self, flags, x, y)
		if isGuardAbilityButton(self) and flagsHaveControl(flags) then
			guardToggleClick = true
			EZGuard.ToggleEnabled()
			return
		end
		guardToggleClick = false
		if isGuardAbilityButton(self)
			and flags == SystemData.ButtonFlags.GAME_ACTION
			and EZGuard.Settings
			and EZGuard.Settings.enabled
		then
			EZGuard.BeginGuardPress(self)
		end
		return orgActionButtonOnLButtonDown(self, flags, x, y)
	end

	orgActionButtonOnLButtonUp = ActionButton.OnLButtonUp
	function ActionButton.OnLButtonUp(self, flags, x, y)
		if isGuardAbilityButton(self) and (guardToggleClick or flagsHaveControl(flags)) then
			guardToggleClick = false
			return
		end
		if isGuardAbilityButton(self)
			and flags == SystemData.ButtonFlags.GAME_ACTION
			and EZGuard.Settings
			and EZGuard.Settings.enabled
			and EZGuard.HandleGuardRelease(self)
		then
			return
		end
		return orgActionButtonOnLButtonUp(self, flags, x, y)
	end

	orgActionButtonUpdateBurning = ActionButton.UpdateBurning
	function ActionButton.UpdateBurning(self, previousResource, currentResource)
		if not isGuardAbilityButton(self) then
			orgActionButtonUpdateBurning(self, previousResource, currentResource)
		end
	end

	orgActionButtonUpdateInventory = ActionButton.UpdateInventory
	function ActionButton.UpdateInventory(self)
		if isGuardAbilityButton(self) then
			EZGuard.RefreshGuardButtonAppearance()
		else
			orgActionButtonUpdateInventory(self)
		end
	end

	actionButtonHooksInstalled = true
end

function uninstallActionButtonHooks()
	if not actionButtonHooksInstalled or not ActionButton then
		return
	end

	if orgActionButtonOnLButtonDown then
		ActionButton.OnLButtonDown = orgActionButtonOnLButtonDown
	end
	if orgActionButtonOnLButtonUp then
		ActionButton.OnLButtonUp = orgActionButtonOnLButtonUp
	end
	if orgActionButtonUpdateBurning then
		ActionButton.UpdateBurning = orgActionButtonUpdateBurning
	end
	if orgActionButtonUpdateInventory then
		ActionButton.UpdateInventory = orgActionButtonUpdateInventory
	end

	orgActionButtonOnLButtonDown = nil
	orgActionButtonOnLButtonUp = nil
	orgActionButtonUpdateBurning = nil
	orgActionButtonUpdateInventory = nil
	actionButtonHooksInstalled = false
end
