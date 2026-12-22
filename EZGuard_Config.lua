----------------------------------------------------------------
-- EZGuard_Config
-- Native settings window, CustomUI / stock EA chrome.
----------------------------------------------------------------

EZGuard_Config = {}

local c_WIN = "EZGuardConfig"
local c_GENERAL = "EZGuardConfigGeneral"
local c_ASSIGN = "EZGuardConfigAssignment"

local function EnsureSettings()
	EZGuard.Settings = EZGuard.Settings or {}
	return EZGuard.Settings
end

local function ReadNumber(windowName, fallback)
	if not DoesWindowExist(windowName) then
		return fallback
	end
	local text = TextEditBoxGetText(windowName)
	local n = tonumber(text)
	if n == nil and type(text) == "wstring" then
		if type(WStringToString) == "function" then
			n = tonumber(WStringToString(text))
		else
			n = tonumber(tostring(text))
		end
	end
	if n == nil then
		return fallback
	end
	return n
end

local function FillNumber(windowName, value)
	if DoesWindowExist(windowName) then
		TextEditBoxSetText(windowName, towstring(tostring(value)))
	end
end

function EZGuard_Config.RefreshAssignment()
	if not DoesWindowExist(c_ASSIGN) then
		return
	end
	local status = nil
	if EZGuard and type(EZGuard.GetAssignmentStatus) == "function" then
		status = EZGuard.GetAssignmentStatus()
	end
	status = status or {}
	local primary = status.primary or "None"
	if status.primaryRole and status.primaryRole ~= "" and primary ~= "None" then
		primary = primary .. " (" .. status.primaryRole .. ")"
	end
	LabelSetText(c_ASSIGN .. "PrimaryValue", towstring(primary))
	LabelSetText(c_ASSIGN .. "GuardingValue", towstring(status.guarding or "None"))
	LabelSetText(c_ASSIGN .. "ReasonValue", towstring(status.reason or "Waiting for party"))
end

function EZGuard_Config.Initialize()
	local version = (EZGuard.Settings and EZGuard.Settings.version) or "1.38"
	LabelSetText(c_WIN .. "TitleBarText", L"EZGuard v" .. towstring(tostring(version)))
	LabelSetText(c_GENERAL .. "Title", L"General")
	LabelSetText(
		c_GENERAL .. "Info",
		L"Guards the ally who needs protection most, then returns to a primary DPS, preferably melee. Ctrl-click the guard ability to toggle EZGuard."
	)
	LabelSetText(c_GENERAL .. "EnabledLabel", L"Enabled")
	LabelSetText(c_GENERAL .. "AutoTargetLabel", L"Auto Target")
	LabelSetText(c_GENERAL .. "BurnEffectsLabel", L"Burn Effect")
	LabelSetText(c_GENERAL .. "RangeCheckLabel", L"Range Check (map distance)")
	LabelSetText(c_GENERAL .. "DebugLogLabel", L"Selection log (uilog)")
	LabelSetText(c_GENERAL .. "DistanceLabel", L"Guard Distance (ft)")
	ButtonSetCheckButtonFlag(c_GENERAL .. "EnabledButton", true)
	ButtonSetCheckButtonFlag(c_GENERAL .. "AutoTargetButton", true)
	ButtonSetCheckButtonFlag(c_GENERAL .. "BurnEffectsButton", true)
	ButtonSetCheckButtonFlag(c_GENERAL .. "RangeCheckButton", true)
	ButtonSetCheckButtonFlag(c_GENERAL .. "DebugLogButton", true)

	LabelSetText(c_ASSIGN .. "Title", L"Guard Assignment")
	LabelSetText(
		c_ASSIGN .. "Info",
		L"Read-only. EZGuard picks the primary guardee from the current party."
	)
	LabelSetText(c_ASSIGN .. "PrimaryLabel", L"Primary")
	LabelSetText(c_ASSIGN .. "GuardingLabel", L"Guarding")
	LabelSetText(c_ASSIGN .. "ReasonLabel", L"Reason")
	EZGuard_Config.RefreshAssignment()

	ButtonSetText(c_WIN .. "OkayButton", L"Okay")
	ButtonSetText(c_WIN .. "ApplyButton", L"Apply")
	ButtonSetText(c_WIN .. "CancelButton", L"Cancel")
end

function EZGuard_Config.UpdateFromSettings()
	local s = EnsureSettings()
	if EZGuard.NormalizeSettings then
		EZGuard.NormalizeSettings(s)
	end
	ButtonSetPressedFlag(c_GENERAL .. "EnabledButton", s.enabled == true)
	ButtonSetPressedFlag(c_GENERAL .. "AutoTargetButton", s.autoTarget == true)
	ButtonSetPressedFlag(c_GENERAL .. "BurnEffectsButton", s.burnEffects == true)
	ButtonSetPressedFlag(c_GENERAL .. "RangeCheckButton", s.rangeCheck == true)
	ButtonSetPressedFlag(c_GENERAL .. "DebugLogButton", s.debugLog == true)
	FillNumber(c_GENERAL .. "DistanceEdit", s.guardDistance)
	EZGuard_Config.RefreshAssignment()
end

function EZGuard_Config.ApplyCurrent()
	local s = EnsureSettings()
	s.enabled = ButtonGetPressedFlag(c_GENERAL .. "EnabledButton") == true
	s.autoTarget = ButtonGetPressedFlag(c_GENERAL .. "AutoTargetButton") == true
	s.burnEffects = ButtonGetPressedFlag(c_GENERAL .. "BurnEffectsButton") == true
	s.rangeCheck = ButtonGetPressedFlag(c_GENERAL .. "RangeCheckButton") == true
	s.debugLog = ButtonGetPressedFlag(c_GENERAL .. "DebugLogButton") == true
	s.guardDistance = ReadNumber(c_GENERAL .. "DistanceEdit", s.guardDistance)
	if EZGuard.NormalizeSettings then
		EZGuard.NormalizeSettings(s)
	end
	if EZGuard.RefreshState then
		EZGuard.RefreshState.playersDirty = true
		EZGuard.RefreshState.transientDirty = true
		EZGuard.RefreshState.targetDirty = true
		EZGuard.RefreshState.nextPlayersSnapshotTime = 0
		EZGuard.RefreshState.nextTransientRefreshTime = 0
		EZGuard.RefreshState.nextTargetRefreshTime = 0
	end
	if EZGuard.ApplyEnabledState then
		EZGuard.ApplyEnabledState()
	end
end

function EZGuard_Config.OnShown()
	if type(WindowUtils) == "table" and type(WindowUtils.OnShown) == "function" then
		WindowUtils.OnShown()
	end
	EZGuard_Config.UpdateFromSettings()
end

local function EnsureConfigWindow()
	if type(DoesWindowExist) ~= "function" or not DoesWindowExist(c_WIN) then
		if type(CreateWindow) == "function" then
			CreateWindow(c_WIN, false)
		end
	end
	if type(DoesWindowExist) ~= "function" or not DoesWindowExist(c_WIN) then
		if EZGuard.Print then
			EZGuard.Print(L"Config window is not available.")
		end
		return false
	end
	return true
end

function EZGuard_Config.Open()
	if not EnsureConfigWindow() then
		return
	end
	WindowSetShowing(c_WIN, true)
	EZGuard_Config.UpdateFromSettings()
end

function EZGuard_Config.Show()
	if not EnsureConfigWindow() then
		return
	end
	if type(WindowUtils) == "table" and type(WindowUtils.ToggleShowing) == "function" then
		WindowUtils.ToggleShowing(c_WIN)
		return
	end
	WindowSetShowing(c_WIN, not WindowGetShowing(c_WIN))
end

function EZGuard_Config.OnOkay()
	EZGuard_Config.ApplyCurrent()
	WindowSetShowing(c_WIN, false)
end

function EZGuard_Config.OnApply()
	EZGuard_Config.ApplyCurrent()
	EZGuard_Config.UpdateFromSettings()
end

function EZGuard_Config.OnCancel()
	WindowSetShowing(c_WIN, false)
end

function EZGuard_Config.OnToggleEnabled()
	EA_LabelCheckButton.Toggle()
end

function EZGuard_Config.OnToggleAutoTarget()
	EA_LabelCheckButton.Toggle()
end

function EZGuard_Config.OnToggleBurnEffects()
	EA_LabelCheckButton.Toggle()
end

function EZGuard_Config.OnToggleRangeCheck()
	EA_LabelCheckButton.Toggle()
end

function EZGuard_Config.OnToggleDebugLog()
	EA_LabelCheckButton.Toggle()
end

function EZGuard_Config.Slash(input)
	EZGuard_Config.Show()
end
