-- lower below the minimum (/potato min); raise when the next notch should still leave MARGIN above it,
-- or, until that setting's cost is learned, above minimum + HEADROOM. At the cap (/potato cap) is always spare
local TARGET, HEADROOM, MARGIN = 60, 20, 5
local CAP, CAP_SLACK, CAP_MAX = 100, 2, 300
local BAD_SHARE = 0.7 -- share of the tolerance window below the minimum that lowers
local TARGET_MIN, TARGET_MAX = 20, 200
-- window judged before lowering (/potato tolerance); raising waits twice as long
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
local wait, tick, window, high = GRACE, 0, {}, 0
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

local function apply(mayLoad)
	local changes = {}
	noticed = false
	if mayLoad then pending = false end
	local hold = frozen()
	for _, s in ipairs(SETTINGS) do
		local value, changed, old = s.ladder[s.index]
		if LOADS[s[1]] and value > tonumber(GetCVar(s[1])) + 0.006 and (hold or not mayLoad) then
			pending = pending or mayLoad
		else
			changed, old = set(s[1], value)
		end
		if changed then table.insert(changes, string.format("%s: %s -> %s", capital(s[2]), word(s, old), word(s, value))) end
	end
	return table.concat(changes, ", ")
end

-- learning: how much FPS one notch of each setting is worth, in and out of combat
local SETTLE, MEASURE, TRUSTED_AFTER, MEMORY = 2, 4, 5, 20 -- settle + measure must fit a quick reaction
local recent, peak, meter = {}, 0, 0
local trial -- the change being measured

local function mean(list)
	local sum = 0
	for _, x in ipairs(list) do sum = sum + x end
	return sum / #list
end

local function groupSize()
	local raid = GetNumRaidMembers()
	if raid > 15 then return "raid25" end
	if raid > 0 then return "raid10" end
	return GetNumPartyMembers() > 0 and "party" or "solo"
end

-- where a measurement applies, broadest first: combat state, group, zone or instance, spot in it
local function keysFor(state)
	local keys = { state }
	for _, part in ipairs({ groupSize(), GetRealZoneText() or "", GetSubZoneText() or "" }) do
		table.insert(keys, keys[#keys] .. "|" .. part)
	end
	return keys
end

local function context()
	return InCombatLockdown() and "combat" or "calm"
end

-- the most specific entry for a setting that has been measured often enough
local function learnedFor(state, name)
	local keys = keysFor(state)
	for i = #keys, 1, -1 do
		local entry = (PotatoDB.learned[keys[i]] or {})[name]
		if entry and entry.n >= TRUSTED_AFTER then return entry end
	end
end

-- the default order, with the settings measured often enough re-ranked by what they bought
local function orderFor(state)
	local order, slots, known = {}, {}, {}
	for i, n in ipairs(ORDER[state]) do
		order[i] = n
		local entry = not LOADS[SETTINGS[n][1]] and learnedFor(state, SETTINGS[n][1])
		if entry then
			table.insert(slots, i)
			table.insert(known, { n = n, gain = entry.gain, rank = i })
		end
	end
	table.sort(known, function(a, b)
		if a.gain ~= b.gain then return a.gain > b.gain end
		return a.rank < b.rank
	end)
	for i, slot in ipairs(slots) do order[slot] = known[i].n end
	return order
end

local function measure(fps)
	peak = math.max(peak, fps)
	table.insert(recent, fps)
	if #recent > MEASURE then table.remove(recent, 1) end
	if not trial then return end
	trial.age = trial.age + 1
	-- combat, group or place changed: the two readings are not comparable
	local keys = keysFor(context())
	if trial.keys[#trial.keys] ~= keys[#keys] then trial = nil return end
	if trial.age < SETTLE + MEASURE then return end
	local after = mean(recent)
	-- both readings at the FPS ceiling say nothing about the setting
	if math.min(trial.before, after) < peak - 1 then
		local lighter, heavier = after, trial.before
		if not trial.down then lighter, heavier = trial.before, after end
		for _, key in ipairs(trial.keys) do
			PotatoDB.learned[key] = PotatoDB.learned[key] or {}
			local entry = PotatoDB.learned[key][trial.setting] or { n = 0, gain = 0 }
			entry.n = math.min(entry.n + 1, MEMORY)
			entry.gain = entry.gain + ((lighter - heavier) / heavier / trial.notches - entry.gain) / entry.n
			PotatoDB.learned[key][trial.setting] = entry
		end
	end
	trial = nil
end

-- the next setting to move one notch down or up, by what is likely costing FPS right now
local function pick(down, urgent)
	local order = orderFor(context())
	-- first undo what differs from the baseline in the opposite direction, then go past it
	for pass = 1, 2 do
		for n = 1, #order do
			local s = SETTINGS[order[down and n or #order + 1 - n]]
			if down then
				-- view distance is the last resort: never on a quick reaction
				if not (urgent and LOADS[s[1]]) and s.index > (pass == 1 and s.base or 1) then return s end
			elseif not LOADS[s[1]] then -- raising it is the player's call
				if s.index < (pass == 1 and s.base or #s.ladder) then return s end
			end
		end
	end
end

local function move(target, verb, fps, cooldown, urgent)
	local first, notches = nil, 0
	while position ~= target do
		local down = target < position
		local s = pick(down, urgent)
		-- one setting per change, so its effect on FPS can be measured
		if not s or (first and s ~= first) then break end
		first, notches = s, notches + 1
		s.index = s.index + (down and -1 or 1)
		position = position + (down and -1 or 1)
	end
	if not first and verb ~= "Restored" then return end
	trial = nil
	if first and #recent == MEASURE then
		trial = { setting = first[1], notches = notches, down = verb == "Lowered", keys = keysFor(context()), before = mean(recent), age = 0 }
	end
	local changes = apply()
	local text = string.format("%s (%.0f FPS). %s.", verb, fps, changes)
	if changes ~= "" then
		record(text)
		say(text)
	end
	window, high, wait = {}, 0, cooldown or COOLDOWN
end

local function lower(fps, cooldown, urgent)
	heavy = position
	if spare >= position then spare = -1 end -- it got heavier here since
	local target = math.max(0, position - MAX_STEP, math.floor((spare + position) / 2))
	if target < position then move(target, "Lowered", fps, cooldown, urgent) end
end

local SNOOZE = 300 -- seconds before asking again when the popup was ignored
local declined, snoozedUntil, offer = false, 0, nil

StaticPopupDialogs["POTATO_VIEW"] = {
	text = "Potato: there is FPS to spare. Raise view distance to %s? This shows a loading screen.",
	button1 = "Raise",
	button2 = "No",
	OnAccept = function()
		if not offer or frozen() then return end
		local s = offer.setting
		position = position + offer.index - s.index
		s.index, offer, trial = offer.index, nil, nil
		local changes = apply(true)
		record("Raised on request. " .. changes .. ".")
		say("Raised. " .. changes .. ".")
		window, high, wait = {}, 0, COOLDOWN
	end,
	OnCancel = function(_, _, reason)
		offer = nil
		if reason == "clicked" then
			declined = true -- until the zone changes
		else
			snoozedUntil = GetTime() + SNOOZE
		end
	end,
	timeout = 30,
	whileDead = 1,
	hideOnEscape = 1,
}

-- offers to raise view distance: back to the baseline at once, above it only when all else is maxed
local function offerView()
	if offer or declined or GetTime() < snoozedUntil or frozen() then return end
	for _, s in ipairs(SETTINGS) do
		if LOADS[s[1]] then
			local index = s.index < s.base and s.base or (not pick(false) and s.index < #s.ladder and s.index + 1)
			if index and position + 1 < heavy then
				offer = { setting = s, index = index }
				StaticPopup_Show("POTATO_VIEW", word(s, s.ladder[index]))
			end
		end
	end
end

-- the player lowered view distance by hand: take that as its level rather than raising it unasked
local function adoptLowered()
	for _, s in ipairs(SETTINGS) do
		if LOADS[s[1]] then
			local current = tonumber(GetCVar(s[1]))
			while s.index > 1 and s.ladder[s.index] > current + 0.006 do
				s.index, position = s.index - 1, position - 1
			end
		end
	end
end

-- the reading that justifies a raise, and whether it rests on a learned cost
local function raiseLine(minimum)
	local s = pick(false)
	local entry = s and learnedFor(context(), s[1])
	local learned = entry ~= nil
	local line = learned and (minimum + MARGIN) * (1 + math.max(0, entry.gain)) or minimum + HEADROOM
	return math.min(line, (PotatoDB.cap or CAP) - CAP_SLACK), learned
end

local function raise(fps, cooldown)
	if drifted() then
		adoptLowered()
		return move(position, "Restored", fps)
	end
	offerView()
	spare = position
	if heavy <= position then heavy = TOP + 1 end
	local target = math.min(position + MAX_STEP, math.ceil((position + heavy) / 2))
	-- the prediction covers one notch, so take one
	local _, learned = raiseLine(PotatoDB.target or TARGET)
	if learned then target = math.min(target, position + 1) end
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
		noticed, window, high, wait = true, {}, 0, SNAP_TIME
		say(string.format("You changed the settings. Type /potato snap within %d seconds to keep them.", SNAP_TIME))
		return
	end

	local target = PotatoDB.target or TARGET
	local bad = not inBackground(fps) and fps < target
	local tolerance = PotatoDB.tolerance or TOLERANCE
	table.insert(window, bad)
	while #window > tolerance do table.remove(window, 1) end
	local bads = 0
	for _, b in ipairs(window) do bads = bads + (b and 1 or 0) end
	high = fps >= raiseLine(target) and high + 1 or 0

	-- consecutive seconds of a big miss
	urgentLow = (bad and fps <= target * URGENT_LOW) and urgentLow + 1 or 0
	urgentHigh = (high > 0 and fps >= target * URGENT_HIGH) and urgentHigh + 1 or 0
	if urgentLow >= URGENT_LOW_SECONDS then
		urgentLow = 0
		lower(fps, URGENT_COOLDOWN, true)
	elseif urgentHigh >= URGENT_HIGH_SECONDS then
		urgentHigh = 0
		raise(fps, URGENT_COOLDOWN)
	elseif #window >= tolerance and bads >= tolerance * BAD_SHARE then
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
	window, high, wait = {}, 0, COOLDOWN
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
		apply(true)
		say("Off. Your baseline is restored and nothing will be tweaked.")
	elseif command == "on" then
		PotatoDB.off = nil
		spare, heavy, window, high, wait = -1, TOP + 1, {}, 0, COOLDOWN
		say("On.")
	elseif command == "forget" then
		PotatoDB.learned = {}
		say("Forgot what was learned; back to the default order.")
	elseif command == "tolerance" and number and number >= 1 and number <= TOLERANCE_MAX then
		PotatoDB.tolerance = number
		window, high = {}, 0
		say(string.format("Lowers after %s seconds of low FPS, raises after %s seconds of spare FPS.", number, number * 2))
	elseif command == "cap" and number and number > (PotatoDB.target or TARGET) + MARGIN and number <= CAP_MAX then
		PotatoDB.cap = number
		spare, heavy, window, high = -1, TOP + 1, {}, 0
		say(string.format("FPS cap %s: at or near it counts as spare.", number))
	elseif command == "min" and number and number >= TARGET_MIN and number <= TARGET_MAX and number < (PotatoDB.cap or CAP) - MARGIN then
		PotatoDB.target = number
		spare, heavy, window, high = -1, TOP + 1, {}, 0
		say(string.format("Minimum %s FPS: settings are lowered below it.", number))
	else
		local list = {}
		for _, s in ipairs(SETTINGS) do
			table.insert(list, capital(s[2]) .. ": " .. word(s, tonumber(GetCVar(s[1]))))
		end
		say(string.format("%s, minimum %s FPS, cap %s, tolerance %s seconds. %s.", PotatoDB.off and "Off" or "On", PotatoDB.target or TARGET, PotatoDB.cap or CAP, PotatoDB.tolerance or TOLERANCE, table.concat(list, ", ")))
		for _, name in ipairs({ "combat", "calm" }) do
			local order = {}
			for _, n in ipairs(orderFor(name)) do table.insert(order, SETTINGS[n][2]) end
			say(string.format("Lowers first to last (%s): %s.", name, table.concat(order, ", ")))
		end
		say(string.format("/potato on | off | snap | forget | min <%d-%d> | cap <fps> | tolerance <1-%d>", TARGET_MIN, TARGET_MAX, TOLERANCE_MAX))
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
		PotatoDB.learned = PotatoDB.learned or {}
		if not PotatoDB.baseline then
			snap()
		else
			build(PotatoDB.baseline)
			if not PotatoDB.off then apply(true) end -- undo last session's tweaks
		end
		return
	end
	if event == "PLAYER_REGEN_ENABLED" then
		combatEnded, forget = GetTime(), true
		return
	end
	if not position then return end
	if event == "PLAYER_REGEN_DISABLED" then
		window, high, wait = {}, 0, 0 -- react to the fight at once
		offer = nil
		StaticPopup_Hide("POTATO_VIEW")
		return
	end
	-- conditions changed: search again
	declined, snoozedUntil, offer, trial, recent = false, 0, nil, nil, {}
	StaticPopup_Hide("POTATO_VIEW")
	spare, heavy = -1, TOP + 1
	window, high, wait = {}, 0, GRACE
end)
frame:SetScript("OnUpdate", function(_, elapsed)
	if not position then return end
	if pending and not frozen() then
		local changes = apply(true)
		if changes ~= "" then say("Applied after combat. " .. changes .. ".") end
	end
	if PotatoDB.off then return end
	-- measuring runs through the cooldowns, which are exactly when a change takes effect
	meter = meter + elapsed
	if meter >= 1 then
		meter = 0
		measure(GetFramerate())
	end
	-- forget what was too heavy only after a tolerance's worth of quiet, not between pulls
	if forget and not InCombatLockdown() and GetTime() - combatEnded >= (PotatoDB.tolerance or TOLERANCE) then
		forget = false
		spare, heavy, window, high = -1, TOP + 1, {}, 0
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
