-- Potato: your graphics settings, per location. Out of combat nothing changes on its own except
-- on arrival; in combat only particles are lowered, and put back afterwards.
local TARGET = 60 -- default for /potato tune only
-- fixed in combat: below SHORT particles are lowered a level at a time, below POOR straight to the lowest
local SHORT, POOR = 60, 30
local ASK_AGAIN = 60 -- seconds before asking again to raise view distance
local SETTLE, MEASURE = 6, 5 -- seconds skipped after a change (the game redraws clutter, shadows and distances), then averaged
local COMBAT_SECONDS, COMBAT_COOLDOWN = 2, 5
local COMBAT_PAUSE = 60 -- no loading screen this soon after a fight
local WORTH = 0.01 -- tuning never gives up a setting that buys less than this
local LOG_EVERY, LOG_MAX = 10, 360
local TAG = "|cff33ff99Potato|r"

-- the game's presets are Low > Fair > Good > High > Ultra; levels hold the values they set
local PRESETS = { "Low", "Fair", "Good", "High", "Ultra" }
local SETTINGS = {
	{ "groundEffectDensity", "clutter density", { 16, 24, 48, 56, 64 }, PRESETS },
	{ "groundEffectDist", "clutter radius", { 70, 80, 120, 130, 140 }, PRESETS },
	{ "particleDensity", "particles", { 0.1, 0.4, 0.6, 0.8, 1 }, PRESETS },
	{ "extShadowQuality", "shadows", { 0, 1, 2, 4, 5 }, PRESETS },
	{ "environmentDetail", "environment detail", { 0.5, 0.75, 1, 1.25, 1.5 }, PRESETS },
	{ "farclip", "view distance", { 177, 507, 727, 1057, 1277 }, PRESETS, loads = true },
}
local PARTICLES = SETTINGS[3]

local expected = {} -- what Potato last set or accepted; anything else is the player's change
local seen = {} -- last tick's readings, so a slider still being dragged is not saved
local here -- the location whose settings are applied
local arrived, viewWaiting, asking, combatEnded, tune, tuneKind, restoreTo, recommendation
local nextAsk = 0
local tick, slow, cooldown, raisedFrom = 0, 0, 0, nil
local logSum, logCount, logMin = 0, 0, nil

local function say(text)
	DEFAULT_CHAT_FRAME:AddMessage(TAG .. " " .. text)
end

local function record(entry)
	table.insert(PotatoDB.log, date("%Y-%m-%d %H:%M:%S") .. " " .. entry)
	while #PotatoDB.log > LOG_MAX do table.remove(PotatoDB.log, 1) end
end

local function read(s) return tonumber(GetCVar(s[1])) end
local function same(a, b) return math.abs(a - b) < 0.006 end
local function rounded(x) return math.floor(x * 100 + 0.5) / 100 end

local function word(s, value)
	for i, level in ipairs(s[3]) do
		if same(level, value) then return s[4][i] end
	end
	return "Custom"
end

local function name(s) return (s[2]:gsub("^%l", string.upper)) end

local function floorFPS()
	return (PotatoDB.target or TARGET) - 0.5 -- readings at a frame limit hover just under it
end

local function frozen()
	return InCombatLockdown() or (combatEnded ~= nil and GetTime() - combatEnded < COMBAT_PAUSE)
end

-- subzone and group size, falling back to the zone's
local function location()
	local raid = GetNumRaidMembers()
	local group = raid > 15 and "raid25" or raid > 0 and "raid10" or GetNumPartyMembers() > 0 and "party" or "solo"
	local zone = GetRealZoneText() or ""
	return zone .. "|" .. (GetSubZoneText() or "") .. "|" .. group, zone .. "|*|" .. group
end

local function copy(t)
	local result = {}
	for k, v in pairs(t or {}) do result[k] = v end
	return result
end

-- a location key as readable text; subzone may be empty
local function placeName(key)
	return (key:gsub("|+", ", "))
end

local function overrides(key, zoneKey)
	return PotatoDB.places[key] or PotatoDB.places[zoneKey]
end

local function wanted()
	local values = copy(PotatoDB.baseline)
	for k, v in pairs(overrides(location()) or {}) do values[k] = v end
	return values
end

-- remember, for a location, whichever of the given settings differ from the baseline
local function save(key, zoneKey, values)
	local entry = copy(overrides(key, zoneKey))
	for cvar, value in pairs(values) do
		if same(value, PotatoDB.baseline[cvar]) then entry[cvar] = nil else entry[cvar] = value end
	end
	PotatoDB.places[key] = entry
	PotatoDB.places[zoneKey] = PotatoDB.places[zoneKey] or copy(entry)
end

-- sets one setting; returns a description if it changed
local function put(s, value)
	local old = read(s)
	expected[s[1]] = value
	if same(old, value) then return end
	SetCVar(s[1], value)
	return string.format("%s: %s -> %s", name(s), word(s, old), word(s, value))
end

StaticPopupDialogs["POTATO_VIEW"] = {
	text = "Potato: ready to raise view distance to %s? This shows a loading screen.",
	button1 = "Raise",
	button2 = "No",
	OnAccept = function()
		asking = false
		if frozen() then return end
		viewWaiting = false
		for _, s in ipairs(SETTINGS) do
			if s.loads then put(s, wanted()[s[1]]) end
		end
	end,
	OnCancel = function()
		asking, nextAsk = false, GetTime() + ASK_AGAIN
	end,
	timeout = 30,
	whileDead = 1,
	hideOnEscape = 1,
}

local function hideViewQuestion()
	asking = false
	StaticPopup_Hide("POTATO_VIEW")
end

-- asks about a saved view distance that is higher than the current one; never around combat
local function askView()
	if not viewWaiting or asking or frozen() or GetTime() < nextAsk then return end
	for _, s in ipairs(SETTINGS) do
		if s.loads then
			local value = wanted()[s[1]]
			if value > read(s) + 0.006 then
				asking = true
				StaticPopup_Show("POTATO_VIEW", word(s, value))
			else
				viewWaiting = false
			end
		end
	end
end

-- mayLoad: the player asked for this, so view distance can rise without a question
local function apply(values, why, mayLoad)
	local changes = {}
	viewWaiting = false
	hideViewQuestion()
	for _, s in ipairs(SETTINGS) do
		local value = values[s[1]]
		if s.loads and value > read(s) + 0.006 and (frozen() or not mayLoad) then
			expected[s[1]] = read(s)
			viewWaiting = true
		else
			changes[#changes + 1] = put(s, value)
		end
	end
	if #changes > 0 then
		local text = why .. ". " .. table.concat(changes, ", ") .. "."
		record(text)
		say(text)
	end
	if not mayLoad then askView() end
end

-- the player's own changes belong to the location they are applied to
local function keepChanges(settledOnly)
	if not here then return end
	local changed, list = {}, {}
	for _, s in ipairs(SETTINGS) do
		local value = read(s)
		if expected[s[1]] and not same(value, expected[s[1]])
			and (not settledOnly or (seen[s[1]] and same(value, seen[s[1]]))) then
			changed[s[1]] = rounded(value)
			expected[s[1]] = value
			list[#list + 1] = name(s) .. ": " .. word(s, value)
			if s == PARTICLES then raisedFrom = nil end
		end
		seen[s[1]] = value
	end
	if #list > 0 then
		save(here[1], here[2], changed)
		say("Settings saved for " .. placeName(here[1]) .. ". " .. table.concat(list, ", ") .. ".")
	end
end

local function arrive(why)
	local key, zoneKey = location()
	here, raisedFrom, slow = { key, zoneKey }, nil, 0
	apply(wanted(), why or (overrides(key, zoneKey) and "Loaded this place's settings" or "Back to the baseline"))
end

local function nextLevel(s, direction)
	local value, levels = read(s), s[3]
	for i = 1, #levels do
		local level = levels[direction > 0 and i or #levels + 1 - i]
		if (level - value) * direction > 0.006 then return level end
	end
end

-- finds the settings that hold the minimum FPS here; runs as a coroutine fed one reading a second
local function findSettings(floor)
	local function reading()
		for _ = 1, SETTLE do coroutine.yield() end
		local sum = 0
		for _ = 1, MEASURE do sum = sum + coroutine.yield() end
		return sum / MEASURE
	end
	local candidates = {}
	for _, s in ipairs(SETTINGS) do
		if not s.loads then candidates[#candidates + 1] = s end
	end
	local fps = reading()
	if fps < floor then
		-- try each setting at its lowest, alone, to see what it buys
		local gain = {}
		for _, s in ipairs(candidates) do
			local old = read(s)
			if old > s[3][1] + 0.006 then
				put(s, s[3][1])
				local lighter = reading()
				put(s, old)
				local before = reading()
				gain[s] = (lighter - before) / before
				say(string.format("%s: lowest gives %+.0f%% FPS.", name(s), gain[s] * 100))
				fps = before
			end
		end
		table.sort(candidates, function(a, b) return (gain[a] or 0) > (gain[b] or 0) end)
		for _, s in ipairs(candidates) do
			while fps < floor and (gain[s] or 0) > WORTH and nextLevel(s, -1) do
				put(s, nextLevel(s, -1))
				fps = reading()
			end
		end
	else
		-- headroom: add one level at a time, undoing whatever costs too much
		while #candidates > 0 do
			for i = #candidates, 1, -1 do
				local s = candidates[i]
				local old, level = read(s), nextLevel(s, 1)
				if level then
					put(s, level)
					fps = reading()
				end
				if not level or fps < floor then
					put(s, old)
					table.remove(candidates, i)
				end
			end
		end
		fps = reading()
	end
	return fps
end

-- view distance only ever goes down while tuning: raising shows a loading screen, so the one raise
-- that may be needed (declining the result) is left to the end
local function findViewDistance(floor)
	local function reading()
		for _ = 1, SETTLE do coroutine.yield() end
		local sum = 0
		for _ = 1, MEASURE do sum = sum + coroutine.yield() end
		return sum / MEASURE
	end
	local view
	for _, s in ipairs(SETTINGS) do
		if s.loads then view = s end
	end
	local fps = reading()
	while fps < floor do
		local level = nextLevel(view, -1)
		if not level then break end
		put(view, level)
		fps = reading()
		-- a pass is confirmed by a second reading, so noise does not stop the search too early
		if fps >= floor then fps = math.min(fps, reading()) end
	end
	return fps
end

-- hands view distance back after a lowered try; raising it is the one thing that shows a loading screen
local function giveBackView(old)
	for _, s in ipairs(SETTINGS) do
		if s.loads and old > read(s) + 0.006 then
			if frozen() then
				expected[s[1]], viewWaiting, nextAsk = read(s), true, 0
			else
				put(s, old)
			end
		end
	end
end

local function stopTuning()
	if not tune then return end
	tune = nil
	for _, s in ipairs(SETTINGS) do
		local old = restoreTo[s[1]]
		if old and s.loads and old > read(s) + 0.006 then
			-- no loading screen unasked: the usual question brings it back
			expected[s[1]], viewWaiting, nextAsk = read(s), true, 0
		elseif old then
			put(s, old)
		end
	end
	say("Stopped; settings are back as they were.")
end

local function tuneStep(fps)
	local ok, result = coroutine.resume(tune, fps)
	if not ok then
		stopTuning()
		say("Tuning failed: " .. tostring(result))
	elseif coroutine.status(tune) == "dead" and tuneKind == "view" then
		tune = nil
		local s, old
		for _, candidate in ipairs(SETTINGS) do
			if candidate.loads then s, old = candidate, restoreTo[candidate[1]] end
		end
		if same(read(s), old) then
			return say(string.format("%.0f FPS with view distance %s: nothing to lower.", result, word(s, old)))
		elseif result < floorFPS() then
			giveBackView(old)
			return say(string.format("Even the lowest view distance gives %.0f FPS here, so it is not the limit; it stays %s.", result, word(s, old)))
		end
		local value = rounded(read(s))
		recommendation = { key = here[1], zoneKey = here[2], values = { [s[1]] = value }, restore = old }
		say(string.format("Recommended here (%.0f FPS). View distance: %s -> %s.", result, word(s, old), word(s, value)))
		StaticPopup_Show("POTATO_TUNE", string.format("%s: %s -> %s\n\n(it is lowered now; No raises it back, with a loading screen)", name(s), word(s, old), word(s, value)))
	elseif coroutine.status(tune) == "dead" then
		tune = nil
		local values, changes, list = {}, {}, {}
		for _, s in ipairs(SETTINGS) do
			if not s.loads then
				local value, old = rounded(read(s)), restoreTo[s[1]]
				values[s[1]] = value
				list[#list + 1] = name(s) .. ": " .. word(s, value)
				if not same(value, old) then
					changes[#changes + 1] = string.format("%s: %s -> %s", name(s), word(s, old), word(s, value))
				end
				put(s, old) -- nothing changes until the player agrees
			end
		end
		if #changes == 0 then
			save(here[1], here[2], values)
			return say(string.format("Your current settings are what I recommend here (%.0f FPS).", result))
		end
		recommendation = { key = here[1], zoneKey = here[2], values = values }
		say(string.format("Recommended here (%.0f FPS). %s.", result, table.concat(list, ", ")))
		StaticPopup_Show("POTATO_TUNE", table.concat(changes, "\n"))
	end
end

StaticPopupDialogs["POTATO_TUNE"] = {
	text = "Potato recommends for this place:\n\n%s",
	button1 = "Use",
	button2 = "No",
	OnAccept = function()
		local r = recommendation
		recommendation = nil
		if not r then return end
		save(r.key, r.zoneKey, r.values)
		if here and here[1] == r.key then
			for _, s in ipairs(SETTINGS) do
				if r.values[s[1]] then put(s, r.values[s[1]]) end
			end
		end
		say("Settings saved for " .. placeName(r.key) .. ".")
	end,
	OnCancel = function()
		local r = recommendation
		recommendation = nil
		if r and r.restore then giveBackView(r.restore) end
	end,
	timeout = 60,
	whileDead = 1,
	hideOnEscape = 1,
}

-- particles are the one thing lowered mid-fight, and they come back afterwards
local function combatStep(fps)
	local level
	if fps < POOR then
		level = SETTINGS[3][3][1] -- at once, whatever the cooldown
		if read(PARTICLES) <= level + 0.006 then return end
	else
		if cooldown > 0 then
			cooldown = cooldown - 1
			return
		end
		slow = fps < SHORT and slow + 1 or 0
		level = slow >= COMBAT_SECONDS and nextLevel(PARTICLES, -1)
		if not level then return end
	end
	raisedFrom = raisedFrom or read(PARTICLES)
	local change = put(PARTICLES, level)
	say(string.format("In combat (%.0f FPS). %s.", fps, change))
	record("combat: " .. change)
	slow, cooldown = 0, COMBAT_COOLDOWN
end

local function log(fps)
	logSum, logCount = logSum + fps, logCount + 1
	logMin = math.min(logMin or fps, fps)
	if logCount < LOG_EVERY then return end
	record(string.format("avg=%.0f min=%.0f %s", logSum / logCount, logMin, (location())))
	logSum, logCount, logMin = 0, 0, nil
end

local function second(fps)
	log(fps)
	if tune then return tuneStep(fps) end
	if arrived then
		arrived = false
		local key = location()
		if not here or here[1] ~= key then
			keepChanges(false) -- a change made just before leaving
			arrive()
			return
		end
	end
	keepChanges(true)
	askView()
	if InCombatLockdown() then combatStep(fps) end
end

local function snap()
	local baseline, list = {}, {}
	for _, s in ipairs(SETTINGS) do
		baseline[s[1]] = rounded(read(s))
		expected[s[1]] = read(s)
		list[#list + 1] = name(s) .. ": " .. word(s, read(s))
	end
	PotatoDB.baseline = baseline
	local key, zoneKey = location()
	PotatoDB.places[key] = nil
	if PotatoDB.places[zoneKey] then PotatoDB.places[zoneKey] = {} end
	here = { key, zoneKey }
	say("Baseline saved: " .. table.concat(list, ", ") .. ".")
end

local commands = {
	snap = snap,
	tune = function(argument)
		local view = argument == "viewdistance"
		if PotatoDB.off or (view and frozen()) or InCombatLockdown() then
			return say("Tuning needs Potato on and no combat" .. (view and ", nor the minute after one." or "."))
		end
		stopTuning()
		keepChanges(false)
		restoreTo, tuneKind = {}, view and "view" or "settings"
		for _, s in ipairs(SETTINGS) do
			if (s.loads and true or false) == view then restoreTo[s[1]] = read(s) end
		end
		local floor = floorFPS()
		tune = coroutine.create(function() return (view and findViewDistance or findSettings)(floor) end)
		coroutine.resume(tune)
		say(string.format("Finding %s for %d FPS here. Stand still; this takes a few minutes.",
			view and "a view distance" or "settings", PotatoDB.target or TARGET))
	end,
	forget = function(argument)
		local key, zoneKey = location()
		if argument == "all" then
			PotatoDB.places = {}
		else
			PotatoDB.places[key], PotatoDB.places[zoneKey] = nil, nil
		end
		say(argument == "all" and "Forgot every place." or "Forgot this place.")
		if not PotatoDB.off then arrive() end
	end,
	off = function()
		apply(PotatoDB.baseline, "Back to the baseline", true)
		PotatoDB.off, here = true, nil
		say(viewWaiting and "Off. View distance stays as it is, this soon after combat." or "Off.")
		viewWaiting = false
	end,
	on = function()
		PotatoDB.off = nil
		say("On.")
		arrive()
	end,
	target = function(argument)
		local n = tonumber(argument)
		if not n or n < 20 or n > 200 then return say("/potato target <20-200>") end
		PotatoDB.target = n
		say(string.format("Target %s FPS for /potato tune.", n))
	end,
	dump = function(argument)
		local entries = PotatoDB.log
		local first = math.max(1, #entries - math.floor(tonumber(argument) or 20) + 1)
		say(string.format("%d of %d log entries:", math.max(0, #entries - first + 1), #entries))
		for i = first, #entries do say((entries[i]:gsub("^%S+ ", ""))) end
	end,
}

SLASH_POTATO1 = "/potato"
SlashCmdList["POTATO"] = function(msg)
	local command, argument = msg:lower():match("^%s*(%S*)%s*(.-)%s*$")
	if command == "snap" or command == "off" or command == "forget" then stopTuning() end
	if commands[command] then return commands[command](argument) end
	-- no command: what is saved for where you stand
	local key, zoneKey = location()
	local source = PotatoDB.places[key] and "saved for this spot"
		or PotatoDB.places[zoneKey] and "from this zone" or "your baseline"
	local values, list = wanted(), {}
	for _, s in ipairs(SETTINGS) do
		list[#list + 1] = name(s) .. ": " .. word(s, values[s[1]])
	end
	say(string.format("%s (%s)%s. %s.", placeName(key), source, PotatoDB.off and ", Potato is off" or "", table.concat(list, ", ")))
	say(string.format("Target %s FPS. /potato tune [viewdistance] | target <fps> | snap | forget [all] | on | off | dump [lines]",
		PotatoDB.target or TARGET))
end

local frame = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
	"ZONE_CHANGED_NEW_AREA", "PARTY_MEMBERS_CHANGED", "RAID_ROSTER_UPDATE", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
	frame:RegisterEvent(event)
end
frame:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGIN" then
		PotatoDB = PotatoDB or { log = {} }
		PotatoDB.places = PotatoDB.places or {}
		-- left over from the self-adjusting version
		PotatoDB.learned, PotatoDB.profiles, PotatoDB.tolerance, PotatoDB.view = nil, nil, nil, nil
		PotatoDB.cap = nil
		if not PotatoDB.baseline then snap() end
		here, arrived = nil, true
	elseif not (PotatoDB and PotatoDB.baseline) then
		return
	elseif event == "PLAYER_REGEN_DISABLED" then
		stopTuning()
		hideViewQuestion()
		if recommendation then
			if recommendation.restore then giveBackView(recommendation.restore) end -- waits for the question
			recommendation = nil
			StaticPopup_Hide("POTATO_TUNE")
		end
		slow, cooldown = 0, 0
	elseif event == "PLAYER_REGEN_ENABLED" then
		combatEnded = GetTime()
		if raisedFrom and not PotatoDB.off then
			local change = put(PARTICLES, raisedFrom)
			if change then say("After combat. " .. change .. ".") end
		end
		raisedFrom = nil
	else
		local key = location()
		if tune and here and key ~= here[1] then stopTuning() end
		arrived = true
	end
end)
frame:SetScript("OnUpdate", function(_, elapsed)
	tick = tick + elapsed
	if tick < 1 or not (PotatoDB and PotatoDB.baseline) then return end
	tick = 0
	if PotatoDB.off then return log(GetFramerate()) end
	second(GetFramerate())
end)
