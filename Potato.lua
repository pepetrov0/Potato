-- lower below the target (/potato fps), raise above target + HEADROOM
local TARGET, HEADROOM = 60, 20
local TARGET_MIN, TARGET_MAX = 20, 200
-- seconds of low FPS before lowering (/potato tolerance); raising waits twice as long
local TOLERANCE, TOLERANCE_MAX = 5, 120
local GRACE, COOLDOWN = 15, 15 -- seconds ignored after a loading screen / after a change
local LOG_EVERY, LOG_MAX = 10, 360 -- one hour of history
local TAG = "|cff33ff99Potato|r"

-- first to be sacrificed comes first; levels go from lowest to highest
local SETTINGS = {
	{ "groundEffectDensity", "clutter density", { 24, 40, 56, 64 }, words = { "Low", "Medium", "High", "Ultra" } },
	{ "groundEffectDist", "clutter radius", { 80, 105, 130, 140 }, words = { "Low", "Medium", "High", "Ultra" } },
	{ "particleDensity", "particles", { 0.4, 0.7, 1 }, words = { "Low", "Medium", "High" } },
	{ "extShadowQuality", "shadows", { 1, 2, 3, 4, 5 }, words = { "Very Low", "Low", "Medium", "High", "Ultra" } },
	{ "environmentDetail", "environment detail", { 0.75, 1, 1.25, 1.5 }, words = { "Low", "Medium", "High", "Ultra" } },
	{ "farclip", "view distance", { 727, 897, 1057, 1277 }, words = { "Low", "Medium", "High", "Ultra" } },
}

-- one scale of notches: position 0 is everything lowest, each rung raises one setting one level;
-- START is the position that equals the player's baseline
local rungs, floor = {}, {}
local START, TOP, position
-- binary search bounds: highest position seen with FPS to spare, lowest seen too heavy
local spare, heavy

local function build(baseline)
	rungs = {}
	local function add(s, level) table.insert(rungs, { s, level }) end
	-- up to the baseline, most precious first
	for n = #SETTINGS, 1, -1 do
		local s = SETTINGS[n]
		local base = baseline[s[1]]
		floor[s] = math.min(s[3][1], base)
		for _, level in ipairs(s[3]) do
			if level > floor[s] and level < base - 0.001 then add(s, level) end
		end
		if base > floor[s] then add(s, base) end
	end
	START = #rungs
	for n = #SETTINGS, 1, -1 do
		local s = SETTINGS[n]
		for _, level in ipairs(s[3]) do
			if level > baseline[s[1]] + 0.001 then add(s, level) end
		end
	end
	TOP = #rungs
	position, spare, heavy = START, -1, TOP + 1
end

local SNAP_TIME = 30 -- seconds to /potato snap a manual change before it can be undone
-- raising these shows a loading screen: never in combat or shortly after (lowering is fine)
local LOADS = { farclip = true }
local COMBAT_PAUSE = 60
local combatEnded
local pending -- one of them is waiting for that pause to end
local noticed -- a manual change has been announced
local wait, tick, low, high = GRACE, 0, 0, 0
local logTime, logSum, logCount, logMin = 0, 0, 0, nil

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

local function valuesAt(target)
	local values = {}
	for _, s in ipairs(SETTINGS) do values[s] = floor[s] end
	for i = 1, target do values[rungs[i][1]] = rungs[i][2] end
	return values
end

-- true when a setting is no longer what Potato set, i.e. the player changed it
local function drifted()
	for s, value in pairs(valuesAt(position)) do
		if not (pending and LOADS[s[1]]) and math.abs((tonumber(GetCVar(s[1])) or value) - value) > 0.006 then return true end
	end
	return false
end

local function frozen()
	return InCombatLockdown() or (combatEnded ~= nil and GetTime() - combatEnded < COMBAT_PAUSE)
end

local function apply(target)
	local values, changes = valuesAt(target), {}
	noticed, pending = false, false
	local hold = frozen()
	for _, s in ipairs(SETTINGS) do
		local changed, old
		if hold and LOADS[s[1]] and values[s] > tonumber(GetCVar(s[1])) + 0.006 then
			pending = true
		else
			changed, old = set(s[1], values[s])
		end
		if changed then table.insert(changes, string.format("%s: %s -> %s", capital(s[2]), word(s, old), word(s, values[s]))) end
	end
	position = target
	return table.concat(changes, ", ")
end

local function move(target, verb, fps)
	local changes = apply(target)
	local text = string.format("%s (%.0f FPS). %s.", verb, fps, changes)
	if changes ~= "" then
		record(text)
		say(text)
	end
	low, high, wait = 0, 0, COOLDOWN
end

local function lower(fps)
	heavy = position
	if spare >= position then spare = -1 end -- it got heavier here since
	local target = math.max(0, math.floor((spare + position) / 2))
	if target < position then move(target, "Lowered", fps) end
end

local function raise(fps)
	if drifted() then return move(position, "Restored", fps) end
	spare = position
	if heavy <= position then heavy = TOP + 1 end
	local target = math.ceil((position + heavy) / 2)
	if target < heavy and target > position then move(target, "Raised", fps) end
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

	-- a steady reading at the background cap means the window is not focused
	local background = tonumber(GetCVar("maxFPSBk")) or 0
	local target = PotatoDB.target or TARGET
	if fps < target and not (background > 0 and math.abs(fps - background) < 1.5) then
		low = low + 1
	else
		low = 0
	end
	high = fps > target + HEADROOM and high + 1 or 0

	local tolerance = PotatoDB.tolerance or TOLERANCE
	if low >= tolerance then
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
		apply(START)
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
frame:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGIN" then
		PotatoDB = PotatoDB or { log = {} }
		if not PotatoDB.baseline then
			snap()
		else
			build(PotatoDB.baseline)
			if not PotatoDB.off then apply(START) end -- undo last session's tweaks
		end
		return
	end
	if event == "PLAYER_REGEN_ENABLED" then combatEnded = GetTime() end
	if not position then return end
	-- conditions changed: search again
	spare, heavy = -1, TOP + 1
	low, high = 0, 0
	if event ~= "PLAYER_REGEN_ENABLED" then wait = GRACE end
end)
frame:SetScript("OnUpdate", function(_, elapsed)
	if not position then return end
	if pending and not frozen() then
		local changes = apply(position)
		if changes ~= "" then say("Applied after combat. " .. changes .. ".") end
	end
	if PotatoDB.off then return end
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
