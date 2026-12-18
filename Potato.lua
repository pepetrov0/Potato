-- Potato: your graphics settings, per location. Loaded on arrival, after combat and on /reload;
-- saved only when you say so. In combat, only inside instances, particles are lowered.
-- fixed in combat: below SHORT particles are lowered a level at a time, below POOR straight to the lowest
local SHORT, POOR = 60, 30
local ASK_AGAIN = 60 -- seconds before asking again to raise view distance
local COMBAT_SECONDS, COMBAT_COOLDOWN = 2, 5
local COMBAT_PAUSE = 60 -- no loading screen this soon after a fight
local OVERRULED = 2 -- times something else may change particles in a fight before Potato gives up
local TAG = "|cff33ff99Potato|r"

-- the game's presets are Low > Fair > Good > High > Ultra; levels hold the values they set
local PRESETS = { "Low", "Fair", "Good", "High", "Ultra" }
local SETTINGS = {
	{ "groundEffectDensity", "clutter density", { 16, 24, 48, 56, 64 }, PRESETS },
	{ "groundEffectDist", "clutter radius", { 70, 80, 120, 130, 140 }, PRESETS },
	-- particles: Low is just above the preset's 0.1, which this client silently ignores from SetCVar
	{ "particleDensity", "particles", { 0.1000001, 0.4, 0.6, 0.8, 1 }, PRESETS },
	{ "extShadowQuality", "shadows", { 0, 0, 1, 4, 5 }, PRESETS },
	{ "environmentDetail", "environment detail", { 0.5, 0.75, 1, 1.25, 1.5 }, PRESETS },
	{ "farclip", "view distance", { 177, 507, 727, 1057, 1277 }, PRESETS, loads = true },
}
local PARTICLES, VIEW = SETTINGS[3], SETTINGS[6]
for _, s in ipairs(SETTINGS) do s.title = (s[2]:gsub("^%l", string.upper)) end -- built once, not per message

local expected = {} -- what Potato last set or accepted; anything else is the player's change
local undo, undoAt = {}, {} -- the value before Potato's last set: going straight back to it is not the player
local UNDONE_WITHIN = 5 -- seconds
local pending -- a change waiting for the player's answer
local seen = {} -- last tick's readings, so a slider still being dragged is not saved
local here -- the location whose settings are applied
local arrived, viewWaiting, asking, combatEnded
local nextAsk = 0
local tick, slow, cooldown, raisedFrom = 0, 0, 0, nil
local overruled, fightStart, trail = 0, 0, {} -- this fight only

local function say(text)
	DEFAULT_CHAT_FRAME:AddMessage(TAG .. " " .. text)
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

local function frozen()
	return InCombatLockdown() or (combatEnded ~= nil and GetTime() - combatEnded < COMBAT_PAUSE)
end

-- subzone and, only inside an instance, group size; falling back to the zone's
local function location()
	local raid, group = GetNumRaidMembers(), "solo"
	if IsInInstance() then
		group = raid > 15 and "raid25" or raid > 0 and "raid10" or GetNumPartyMembers() > 0 and "party" or "solo"
	end
	local zone = GetRealZoneText() or ""
	return zone .. "|" .. (GetSubZoneText() or "") .. "|" .. group, zone .. "|*|" .. group
end

local function copy(t)
	local result = {}
	if t then for k, v in pairs(t) do result[k] = v end end
	return result
end

-- a location key as readable text; subzone may be empty
local function placeName(key)
	return (key:gsub("|+", ", "))
end

local function overrides(key, zoneKey)
	return PotatoDB.places[key] or PotatoDB.places[zoneKey]
end

local want = {} -- reused by every wanted(): read it at once, never keep it
local function wanted()
	local own = overrides(location())
	for _, s in ipairs(SETTINGS) do
		want[s[1]] = own and own[s[1]] or PotatoDB.baseline[s[1]]
	end
	return want
end

-- what a place keeps: the entry for base, with whichever of the given settings differ from the baseline
local function merged(base, values)
	local entry = copy(base)
	for cvar, value in pairs(values) do
		if same(value, PotatoDB.baseline[cvar]) then entry[cvar] = nil else entry[cvar] = value end
	end
	return entry
end

-- remember a change for the location (keepForScope may widen it to the zone)
local function save(key, zoneKey, values)
	PotatoDB.places[key] = merged(overrides(key, zoneKey), values)
end

-- scope "zone", the default: the whole zone takes the subzone's settings, and the zone's other subzones
-- (same group size) are forgotten. Scope "subzone" keeps a change to its subzone.
local function keepForScope(key, zoneKey)
	if PotatoDB.scope == "subzone" or key:find("||", 1, true) then return end -- no subzone: this is already the zone
	local places = PotatoDB.places
	places[zoneKey] = copy(places[key])
	local prefix, suffix = zoneKey:match("^[^|]*") .. "|", zoneKey:match("|[^|]*$")
	for k in pairs(places) do
		if k ~= zoneKey and k:sub(1, #prefix) == prefix and k:sub(-#suffix) == suffix then places[k] = nil end
	end
	return true
end

-- sets one setting; returns a description if it changed
local function put(s, value)
	local old = read(s)
	-- a saved 0.1 (rounded) would be ignored, then mistaken for the player's change
	if s == PARTICLES and not same(old, value) then value = math.max(value, s[3][1]) end
	expected[s[1]] = value
	if same(old, value) then return end
	undo[s[1]], undoAt[s[1]] = old, GetTime()
	SetCVar(s[1], value)
	return string.format("%s: %s -> %s", s.title, word(s, old), word(s, value))
end

StaticPopupDialogs["POTATO_VIEW"] = {
	text = "Potato: ready to raise view distance to %s? This shows a loading screen.",
	button1 = "Raise",
	button2 = "No",
	OnAccept = function()
		asking = false
		if frozen() then return end
		viewWaiting = false
		put(VIEW, wanted()[VIEW[1]])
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
	local value = wanted()[VIEW[1]]
	if value > read(VIEW) + 0.006 then
		asking = true
		StaticPopup_Show("POTATO_VIEW", word(VIEW, value))
	else
		viewWaiting = false
	end
end

-- mayLoad: the player asked for this, so view distance can rise without a question
local function apply(values, why, mayLoad)
	local changes -- allocated only when something changes
	viewWaiting = false
	hideViewQuestion()
	for _, s in ipairs(SETTINGS) do
		local value = values[s[1]]
		if s.loads and value > read(s) + 0.006 and (frozen() or not mayLoad) then
			expected[s[1]] = read(s)
			viewWaiting = true
		else
			local change = put(s, value)
			if change then
				changes = changes or {}
				changes[#changes + 1] = change
			end
		end
	end
	if changes then
		local text = why .. ". " .. table.concat(changes, ", ") .. "."
		say(text)
	end
	if not mayLoad then askView() end
end

local function savedText(key)
	if PotatoDB.scope == "subzone" or key:find("||", 1, true) then return placeName(key) end
	return "all of " .. key:match("^[^|]*")
end

local function described(values)
	local list = {}
	for _, s in ipairs(SETTINGS) do
		if values[s[1]] then list[#list + 1] = s.title .. ": " .. word(s, values[s[1]]) end
	end
	return table.concat(list, ", ")
end

StaticPopupDialogs["POTATO_SAVE"] = {
	text = "Potato: save %s for %s?",
	button1 = "Save",
	button2 = "No",
	OnAccept = function()
		if not pending then return end
		local key, zoneKey, values = pending.key, pending.zoneKey, pending.values
		pending = nil
		save(key, zoneKey, values)
		keepForScope(key, zoneKey)
		say("Settings saved for " .. savedText(key) .. ". " .. described(values) .. ".")
		apply(wanted(), "Loaded this place's settings")
	end,
	OnCancel = function() pending = nil end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
}

local function dropQuestion()
	pending = nil
	StaticPopup_Hide("POTATO_SAVE")
end

-- shows the question about a change; never in combat
local function askSave()
	if not pending or pending.shown or InCombatLockdown() then return end
	pending.shown = true
	StaticPopup_Show("POTATO_SAVE", described(pending.values), savedText(pending.key))
end

-- the player's own changes are offered for saving
local function keepChanges(settledOnly)
	if not here then return end
	local changed -- allocated only on a change: this runs every second
	for _, s in ipairs(SETTINGS) do
		local value = read(s)
		-- while combat has particles lowered, their value is Potato's, not the player's
		if not (s == PARTICLES and raisedFrom) and expected[s[1]] and not same(value, expected[s[1]]) then
			if settledOnly and not (seen[s[1]] and same(value, seen[s[1]])) then
				-- still settling
			elseif undo[s[1]] and same(value, undo[s[1]]) and GetTime() - undoAt[s[1]] < UNDONE_WITHIN then
				expected[s[1]], undo[s[1]] = value, nil
				say(s.title .. " went back to " .. word(s, value) .. " right after Potato changed it.")
			else
				expected[s[1]] = value
				changed = changed or {}
				changed[s[1]] = rounded(value)
			end
		end
		seen[s[1]] = value
	end
	if not changed then return end
	if pending and pending.key ~= here[1] then dropQuestion() end
	pending = pending or { key = here[1], zoneKey = here[2], values = {} }
	local saved = overrides(here[1], here[2])
	for cvar, value in pairs(changed) do
		-- putting a setting back to what is saved leaves nothing to ask about
		local old = saved and saved[cvar] or PotatoDB.baseline[cvar]
		if same(value, old) then pending.values[cvar] = nil else pending.values[cvar] = value end
	end
	StaticPopup_Hide("POTATO_SAVE") -- shown again with the new list
	pending.shown = false
	if not next(pending.values) then pending = nil end
	askSave()
end

local function arrive(why)
	local key, zoneKey = location()
	here = here or {}
	here[1], here[2], raisedFrom, slow = key, zoneKey, nil, 0
	apply(wanted(), why or (overrides(key, zoneKey) and "Loaded this place's settings" or "Back to the baseline"))
end

local function nextLevel(s, direction)
	local value, levels = read(s), s[3]
	for i = 1, #levels do
		local level = levels[direction > 0 and i or #levels + 1 - i]
		if (level - value) * direction > 0.006 then return level end
	end
end

-- one entry of the report about this fight
local function note(fps, text, ...)
	trail[#trail + 1] = string.format("+%.0fs %.0f fps " .. text, GetTime() - fightStart, fps, ...)
end

-- circuit breaker: something else keeps changing particles, so stop fighting it until the next fight
local function watch(fps)
	if not raisedFrom or overruled >= OVERRULED then return end
	local value, set = read(PARTICLES), expected[PARTICLES[1]]
	if same(value, set) then return end
	note(fps, "found %.2f, had %.2f", value, set)
	expected[PARTICLES[1]] = value
	overruled = overruled + 1
	if overruled < OVERRULED then return end
	PotatoDB.report = string.format("Potato %s, %s, %s, raid %d, before the fight %.2f; %s",
		GetAddOnMetadata("Potato", "Version"), date("%Y-%m-%d %H:%M"), (location()), GetNumRaidMembers(),
		raisedFrom, table.concat(trail, "; "))
	say("|cffff2020Something else keeps changing particles.|r Leaving them alone until the next fight.")
	say(PotatoDB.report)
end

-- particles are the one thing lowered mid-fight, and they come back afterwards
local function combatStep(fps)
	local level
	if fps < POOR then
		level = PARTICLES[3][1] -- at once, whatever the cooldown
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
	note(fps, "set %.2f", level)
	say(string.format("In combat (%.0f FPS). %s.", fps, change))
	slow, cooldown = 0, COMBAT_COOLDOWN
end

-- /potato group N: particles are only touched with N or more players in the group, yourself included
local function bigEnough()
	local raid = GetNumRaidMembers()
	return (raid > 0 and raid or GetNumPartyMembers() + 1) >= (PotatoDB.group or 0)
end

local function second(fps)
	if arrived then
		arrived = false
		local key = location()
		if not here or here[1] ~= key then
			keepChanges(false) -- a change made just before leaving
			arrive()
			return
		end
	end
	-- the restore after combat is checked until it has stuck; only then are particles the player's again
	if raisedFrom and not InCombatLockdown() and not put(PARTICLES, raisedFrom) then raisedFrom = nil end
	keepChanges(true)
	askSave()
	askView()
	if InCombatLockdown() and IsInInstance() and bigEnough() then
		watch(fps)
		if overruled < OVERRULED then combatStep(fps) end
	end
end

local function snap()
	local baseline, list = {}, {}
	for _, s in ipairs(SETTINGS) do
		local value = s == PARTICLES and raisedFrom or read(s) -- not the combat value
		baseline[s[1]] = rounded(value)
		expected[s[1]] = read(s)
		list[#list + 1] = s.title .. ": " .. word(s, value)
	end
	PotatoDB.baseline = baseline
	dropQuestion()
	local key, zoneKey = location()
	PotatoDB.places[key] = nil
	if PotatoDB.places[zoneKey] then PotatoDB.places[zoneKey] = {} end
	here = { key, zoneKey }
	say("Baseline saved: " .. table.concat(list, ", ") .. ".")
end

local commands = {
	snap = snap,
	forget = function(argument)
		dropQuestion()
		local key, zoneKey = location()
		if argument == "all" then
			PotatoDB.places = {}
		else
			PotatoDB.places[key], PotatoDB.places[zoneKey] = nil, nil
		end
		say(argument == "all" and "Forgot every place." or "Forgot this place.")
		if not PotatoDB.off then arrive() end
	end,
	scope = function(argument)
		if argument == "zone" or argument == "subzone" then
			PotatoDB.scope = argument
			say("Changes now apply to the " .. argument .. ".")
		else
			say("Changes apply to the " .. (PotatoDB.scope or "zone") .. ". /potato scope zone | subzone")
		end
	end,
	group = function(argument)
		local count = tonumber(argument)
		if count and count >= 0 and count < 40 and count % 1 == 0 then PotatoDB.group = count end
		say(string.format("Particles are lowered in instance fights with %d or more players. /potato group 0-39", PotatoDB.group or 0))
	end,
	log = function()
		say(PotatoDB.report or "Nothing logged.")
	end,
	off = function()
		dropQuestion()
		apply(PotatoDB.baseline, "Back to the baseline", true)
		PotatoDB.off, here, raisedFrom = true, nil, nil
		say(viewWaiting and "Off. View distance stays as it is, this soon after combat." or "Off.")
		viewWaiting = false
	end,
	on = function()
		PotatoDB.off = nil
		say("On.")
		arrive()
	end,
}

SLASH_POTATO1 = "/potato"
SlashCmdList["POTATO"] = function(msg)
	local command, argument = msg:lower():match("^%s*(%S*)%s*(.-)%s*$")
	if commands[command] then return commands[command](argument) end
	-- no command: what is saved for where you stand
	local key, zoneKey = location()
	local source = PotatoDB.places[key] and "saved for this spot"
		or PotatoDB.places[zoneKey] and "from this zone" or "your baseline"
	local values, list = wanted(), {}
	for _, s in ipairs(SETTINGS) do
		list[#list + 1] = s.title .. ": " .. word(s, values[s[1]])
	end
	say(string.format("%s (%s)%s. %s.", placeName(key), source, PotatoDB.off and ", Potato is off" or "", table.concat(list, ", ")))
	say("/potato snap | forget [all] | scope zone|subzone | group N | log | on | off")
end

local frame = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
	"ZONE_CHANGED_NEW_AREA", "PARTY_MEMBERS_CHANGED", "RAID_ROSTER_UPDATE", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
	frame:RegisterEvent(event)
end
frame:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGIN" then
		PotatoDB = PotatoDB or {}
		PotatoDB.places = PotatoDB.places or {}
		PotatoDB.log = nil -- old FPS log, no longer kept
		if not PotatoDB.baseline then snap() end
		here, arrived = nil, true
	elseif not (PotatoDB and PotatoDB.baseline) then
		return
	elseif event == "PLAYER_REGEN_DISABLED" then
		hideViewQuestion()
		StaticPopup_Hide("POTATO_SAVE") -- asked again after the fight
		if pending then pending.shown = false end
		slow, cooldown = 0, 0
		overruled, fightStart = 0, GetTime()
		wipe(trail)
	elseif event == "PLAYER_REGEN_ENABLED" then
		combatEnded = GetTime()
		if not PotatoDB.off then
			keepChanges(false) -- a change made during the fight is still asked about
			local lowered = raisedFrom
			raisedFrom = nil
			apply(wanted(), "After combat")
			if lowered then raisedFrom = expected[PARTICLES[1]] end
		end
	else
		arrived = true
	end
end)
frame:SetScript("OnUpdate", function(_, elapsed)
	tick = tick + elapsed
	if tick < 1 or not (PotatoDB and PotatoDB.baseline) then return end
	tick = 0
	if not PotatoDB.off then second(GetFramerate()) end
end)
