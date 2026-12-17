-- lower below the target (/potato fps), raise above target + HEADROOM
local TARGET, HEADROOM = 60, 20
local TARGET_MIN, TARGET_MAX = 20, 200
-- seconds of low FPS before lowering (/potato tolerance); raising waits twice as long
local TOLERANCE, TOLERANCE_MAX = 30, 120
-- a big miss is acted on quickly: below target * URGENT_LOW, or above target * URGENT_HIGH
local URGENT_LOW, URGENT_HIGH = 2 / 3, 1.5
local URGENT_LOW_SECONDS, URGENT_HIGH_SECONDS, URGENT_COOLDOWN = 2, 5, 5
local MAX_STEP = 3 -- notches per change
local GRACE, COOLDOWN = 15, 15 -- seconds ignored after a loading screen / after a change
local LOG_EVERY, LOG_MAX = 10, 360 -- one hour of history
local TAG = "|cff33ff99Potato|r"

-- levels go from lowest to highest
local SETTINGS = {
	{ "groundEffectDensity", "clutter density", { 24, 40, 56, 64 }, words = { "Low", "Medium", "High", "Ultra" } },
	{ "groundEffectDist", "clutter radius", { 80, 105, 130, 140 }, words = { "Low", "Medium", "High", "Ultra" } },
	{ "particleDensity", "particles", { 0.4, 0.7, 1 }, words = { "Low", "Medium", "High" } },
	{ "extShadowQuality", "shadows", { 1, 2, 3, 4, 5 }, words = { "Very Low", "Low", "Medium", "High", "Ultra" } },
	{ "environmentDetail", "environment detail", { 0.75, 1, 1.25, 1.5 }, words = { "Low", "Medium", "High", "Ultra" } },
	{ "farclip", "view distance", { 727, 897, 1057, 1277 }, words = { "Low", "Medium", "High", "Ultra" } },
}

-- indices into SETTINGS, first to be sacrificed first
local ORDER = {
	combat = { 3, 1, 2, 4, 5, 6 }, -- spell effects are the usual cost
	calm = { 1, 2, 5, 3, 4, 6 }, -- roaming: ground clutter, then environment detail
}

-- position counts the notches above everything-lowest; START is the baseline's
local START, TOP, position
-- binary search bounds: highest position seen with FPS to spare, lowest seen too heavy
local spare, heavy

local function build(baseline)
	START, TOP = 0, 0
	for _, s in ipairs(SETTINGS) do
		local base = baseline[s[1]]
		s.ladder = { base }
		for _, level in ipairs(s[3]) do
			if math.abs(level - base) > 0.001 then table.insert(s.ladder, level) end
		end
		table.sort(s.ladder)
		for i, level in ipairs(s.ladder) do
			if level == base then s.base = i end
		end
		s.index = s.base
		START, TOP = START + s.base - 1, TOP + #s.ladder - 1
	end
	position, spare, heavy = START, -1, TOP + 1
end

local SNAP_TIME = 30 -- seconds to /potato snap a manual change before it can be undone
-- raising these shows a loading screen: never in combat or shortly after (lowering is fine)
local LOADS = { farclip = true }
local COMBAT_PAUSE = 60
local combatEnded
local forget -- combat ended, search bounds not yet cleared
local pending -- one of them is waiting for that pause to end
local noticed -- a manual change has been announced
local wait, tick, low, high = GRACE, 0, 0, 0
local urgentLow, urgentHigh = 0, 0
local logTime, logSum, logCount, logMin = 0, 0, 0, nil

-- FPS sitting at the background cap: either alt-tabbed or really that slow, so ask
local ASK_AFTER = 5
local atCap, playing = 0, false
local answered -- when the popup was shown or answered; nil until asked
StaticPopupDialogs["POTATO_BACKGROUND"] = {
	text = "Potato: FPS is very low. Are you playing, or is the game in the background?",
	button1 = "I'm playing",
	button2 = "In background",
	OnAccept = function() playing, answered = true, GetTime() end,
	OnCancel = function() answered = GetTime() end,
	timeout = 30, -- no answer means background
	whileDead = 1,
	hideOnEscape = 1,
}

-- true while the reading should be ignored
local function inBackground(fps)
	local cap = tonumber(GetCVar("maxFPSBk")) or 0
	if cap > 0 and math.abs(fps - cap) < 1.5 then
		if InCombatLockdown() or playing then return false end
		atCap = atCap + 1
		if atCap == ASK_AFTER and not answered then
			answered = GetTime()
			StaticPopup_Show("POTATO_BACKGROUND")
		end
		return true
	end
	if not answered then
		atCap = 0
	elseif fps > cap then
		StaticPopup_Hide("POTATO_BACKGROUND") -- the player is back
		-- the answer holds for at least a tolerance window
		if GetTime() - answered >= (PotatoDB.tolerance or TOLERANCE) then
			atCap, playing, answered = 0, false, nil
		end
	end
	return false
end

local function say(text)
	DEFAULT_CHAT_FRAME:AddMessage(TAG .. " " .. text)
end

local function set(name, value)
	local current = tonumber(GetCVar(name))
	if current and math.abs(current - value) < 0.001 then return false end
	SetCVar(name, value)
	return true, current
end

local function record(entry)
	table.insert(PotatoDB.log, date("%Y-%m-%d %H:%M:%S") .. " " .. entry)
	while #PotatoDB.log > LOG_MAX do table.remove(PotatoDB.log, 1) end
end

local function word(s, value)
	for i, level in ipairs(s[3]) do
		if math.abs(level - value) < 0.001 then return s.words[i] end
	end
	return "Custom"
end

local function capital(text)
	return (text:gsub("^%l", string.upper))
end

-- true when a setting is no longer what Potato set, i.e. the player changed it
local function drifted()
	for _, s in ipairs(SETTINGS) do
		local value = s.ladder[s.index]
		if not (pending and LOADS[s[1]]) and math.abs((tonumber(GetCVar(s[1])) or value) - value) > 0.006 then return true end
	end
	return false
end

local function frozen()
	return InCombatLockdown() or (combatEnded ~= nil and GetTime() - combatEnded < COMBAT_PAUSE)
end

local function apply()
	local changes = {}
	noticed, pending = false, false
	local hold = frozen()
	for _, s in ipairs(SETTINGS) do
		local value, changed, old = s.ladder[s.index]
		if hold and LOADS[s[1]] and value > tonumber(GetCVar(s[1])) + 0.006 then
			pending = true
		else
			changed, old = set(s[1], value)
		end
		if changed then table.insert(changes, string.format("%s: %s -> %s", capital(s[2]), word(s, old), word(s, value))) end
	end
	return table.concat(changes, ", ")
end

-- the next setting to move one notch down or up, by what is likely costing FPS right now
local function pick(down)
	local order = InCombatLockdown() and ORDER.combat or ORDER.calm
	local hold = frozen()
	-- first undo what differs from the baseline in the opposite direction, then go past it
	for pass = 1, 2 do
		for n = 1, #order do
			local s = SETTINGS[order[down and n or #order + 1 - n]]
			if down then
				if s.index > (pass == 1 and s.base or 1) then return s end
			elseif not (hold and LOADS[s[1]]) then
				if s.index < (pass == 1 and s.base or #s.ladder) then return s end
			end
		end
	end
end

local function move(target, verb, fps, cooldown)
	while position ~= target do
		local down = target < position
		local s = pick(down)
		if not s then break end
		s.index = s.index + (down and -1 or 1)
		position = position + (down and -1 or 1)
	end
	local changes = apply()
	local text = string.format("%s (%.0f FPS). %s.", verb, fps, changes)
	if changes ~= "" then
		record(text)
		say(text)
	end
	low, high, wait = 0, 0, cooldown or COOLDOWN
end

local function lower(fps, cooldown)
	heavy = position
	if spare >= position then spare = -1 end -- it got heavier here since
	local target = math.max(0, position - MAX_STEP, math.floor((spare + position) / 2))
	if target < position then move(target, "Lowered", fps, cooldown) end
end

local function raise(fps, cooldown)
	if drifted() then return move(position, "Restored", fps) end
	spare = position
	if heavy <= position then heavy = TOP + 1 end
	local target = math.min(position + MAX_STEP, math.ceil((position + heavy) / 2))
	if target < heavy and target > position then move(target, "Raised", fps, cooldown) end
end

local function sample(fps)
	logSum, logCount = logSum + fps, logCount + 1
	logMin = math.min(logMin or fps, fps)
	logTime = logTime + 1
	if logTime >= LOG_EVERY then
		record(string.format("avg=%.0f min=%.0f notch=%d/%d %s", logSum / logCount, logMin, position, TOP, GetRealZoneText() or ""))
		logTime, logSum, logCount, logMin = 0, 0, 0, nil
	end

	if not drifted() then
		noticed = false
	elseif not noticed then
		noticed, low, high, wait = true, 0, 0, SNAP_TIME
		say(string.format("You changed the settings. Type /potato snap within %d seconds to keep them.", SNAP_TIME))
		return
	end

	local target = PotatoDB.target or TARGET
	if not inBackground(fps) and fps < target then
		low = low + 1
	else
		low = 0
	end
	high = fps > target + HEADROOM and high + 1 or 0

	local tolerance = PotatoDB.tolerance or TOLERANCE
	-- consecutive seconds of a big miss
	urgentLow = (low > 0 and fps <= target * URGENT_LOW) and urgentLow + 1 or 0
	urgentHigh = (high > 0 and fps >= target * URGENT_HIGH) and urgentHigh + 1 or 0
	if urgentLow >= URGENT_LOW_SECONDS then
		urgentLow = 0
		lower(fps, URGENT_COOLDOWN)
	elseif urgentHigh >= URGENT_HIGH_SECONDS then
		urgentHigh = 0
		raise(fps, URGENT_COOLDOWN)
	elseif low >= tolerance then
		lower(fps)
	elseif high >= tolerance * 2 then
		raise(fps)
	end
end

local function snap()
	local baseline, list = {}, {}
	for _, s in ipairs(SETTINGS) do
		baseline[s[1]] = math.floor(tonumber(GetCVar(s[1])) * 100 + 0.5) / 100
		table.insert(list, capital(s[2]) .. ": " .. word(s, baseline[s[1]]))
	end
	PotatoDB.baseline = baseline
	build(baseline)
	noticed, pending = false, false
	low, high, wait = 0, 0, COOLDOWN
	say("Baseline saved: " .. table.concat(list, ", ") .. ".")
end

SLASH_POTATO1 = "/potato"
SlashCmdList["POTATO"] = function(msg)
	local command, argument = msg:lower():match("^%s*(%S*)%s*(.-)%s*$")
	local number = tonumber(argument)
	if command == "snap" then
		snap()
	elseif command == "off" then
		PotatoDB.off = true
		build(PotatoDB.baseline)
		apply()
		say("Off. Your baseline is restored and nothing will be tweaked.")
	elseif command == "on" then
		PotatoDB.off = nil
		spare, heavy, low, high, wait = -1, TOP + 1, 0, 0, COOLDOWN
		say("On.")
	elseif command == "tolerance" and number and number >= 1 and number <= TOLERANCE_MAX then
		PotatoDB.tolerance = number
		low, high = 0, 0
		say(string.format("Lowers after %s seconds of low FPS, raises after %s seconds of spare FPS.", number, number * 2))
	elseif command == "fps" and number and number >= TARGET_MIN and number <= TARGET_MAX then
		PotatoDB.target = number
		spare, heavy, low, high = -1, TOP + 1, 0, 0
		say(string.format("Target %s FPS: lowers below %s, raises above %s.", number, number, number + HEADROOM))
	else
		local list = {}
		for _, s in ipairs(SETTINGS) do
			table.insert(list, capital(s[2]) .. ": " .. word(s, tonumber(GetCVar(s[1]))))
		end
		say(string.format("%s, target %s FPS, tolerance %s seconds. %s.", PotatoDB.off and "Off" or "On", PotatoDB.target or TARGET, PotatoDB.tolerance or TOLERANCE, table.concat(list, ", ")))
		say(string.format("/potato on | off | snap | fps <%d-%d> | tolerance <1-%d>", TARGET_MIN, TARGET_MAX, TOLERANCE_MAX))
	end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
frame:RegisterEvent("PLAYER_REGEN_ENABLED") -- left combat
frame:RegisterEvent("PLAYER_REGEN_DISABLED") -- entered combat
frame:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGIN" then
		PotatoDB = PotatoDB or { log = {} }
		if not PotatoDB.baseline then
			snap()
		else
			build(PotatoDB.baseline)
			if not PotatoDB.off then apply() end -- undo last session's tweaks
		end
		return
	end
	if event == "PLAYER_REGEN_ENABLED" then
		combatEnded, forget = GetTime(), true
		return
	end
	if not position then return end
	if event == "PLAYER_REGEN_DISABLED" then
		low, high, wait = 0, 0, 0 -- react to the fight at once
		return
	end
	-- conditions changed: search again
	spare, heavy = -1, TOP + 1
	low, high, wait = 0, 0, GRACE
end)
frame:SetScript("OnUpdate", function(_, elapsed)
	if not position then return end
	if pending and not frozen() then
		local changes = apply()
		if changes ~= "" then say("Applied after combat. " .. changes .. ".") end
	end
	if PotatoDB.off then return end
	-- forget what was too heavy only after a tolerance's worth of quiet, not between pulls
	if forget and not InCombatLockdown() and GetTime() - combatEnded >= (PotatoDB.tolerance or TOLERANCE) then
		forget = false
		spare, heavy, low, high = -1, TOP + 1, 0, 0
	end
	if wait > 0 then
		wait = wait - elapsed
		return
	end
	tick = tick + elapsed
	if tick >= 1 then
		tick = 0
		sample(GetFramerate())
	end
end)
