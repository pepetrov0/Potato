-- Potato: your graphics settings, per location. Out of combat nothing changes on its own except
-- on arrival; in combat only particles are lowered, and put back afterwards.
-- fixed in combat: below SHORT particles are lowered a level at a time, below POOR straight to the lowest
local SHORT, POOR = 60, 30
local ASK_AGAIN = 60 -- seconds before asking again to raise view distance
local COMBAT_SECONDS, COMBAT_COOLDOWN = 2, 5
local COMBAT_PAUSE = 60 -- no loading screen this soon after a fight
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
local PARTICLES, VIEW = SETTINGS[3], SETTINGS[6]
for _, s in ipairs(SETTINGS) do s.title = (s[2]:gsub("^%l", string.upper)) end -- built once, not per message

local expected = {} -- what Potato last set or accepted; anything else is the player's change
local seen = {} -- last tick's readings, so a slider still being dragged is not saved
local here -- the location whose settings are applied
local arrived, viewWaiting, asking, combatEnded
local nextAsk = 0
local tick, slow, cooldown, raisedFrom = 0, 0, 0, nil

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

local function wanted()
	local values, own = copy(PotatoDB.baseline), overrides(location())
	if own then for k, v in pairs(own) do values[k] = v end end
	return values
end

-- what a place keeps: the entry for base, with whichever of the given settings differ from the baseline
local function merged(base, values)
	local entry = copy(base)
	for cvar, value in pairs(values) do
		if same(value, PotatoDB.baseline[cvar]) then entry[cvar] = nil else entry[cvar] = value end
	end
	return entry
end

-- remember a change for the location only; the player is then asked about the zone
local function save(key, zoneKey, values)
	PotatoDB.places[key] = merged(overrides(key, zoneKey), values)
end

local pending -- { key, zoneKey, values }: saved for a subzone, the zone question is still open

local function dropZoneQuestion()
	pending = nil
	StaticPopup_Hide("POTATO_ZONE")
end

-- the answer to the zone question; the subzone already has the change
local function zoneChoice(dropSubzones)
	local p = pending
	pending = nil
	if not p then return end
	local places = PotatoDB.places
	local zone = p.zoneKey:match("^[^|]*")
	if dropSubzones then
		places[p.zoneKey] = copy(places[p.key])
		local prefix, suffix = zone .. "|", p.zoneKey:match("|[^|]*$")
		for k in pairs(places) do
			if k ~= p.zoneKey and k:sub(1, #prefix) == prefix and k:sub(-#suffix) == suffix then places[k] = nil end
		end
	else
		places[p.zoneKey] = merged(places[p.zoneKey], p.values)
	end
	say(string.format("Settings saved for all of %s%s.", zone, dropSubzones and ", subzone settings dropped" or ""))
end

-- Escape and the timeout answer "subzone only", which is already done
StaticPopupDialogs["POTATO_ZONE"] = {
	text = "Potato: settings saved for %s.\nUse them for the rest of %s too?",
	button1 = "Subzone and zone",
	button2 = "Subzone only",
	button3 = "Zone, drop subzones",
	OnAccept = function() zoneChoice(false) end,
	OnCancel = function() pending = nil end,
	OnAlt = function() zoneChoice(true) end,
	timeout = 60,
	whileDead = 1,
	hideOnEscape = 1,
}

-- a settled change at a named subzone: keep the open question's values current, or ask
local function askZone(key, zoneKey, values)
	if key:find("||", 1, true) then return end -- no subzone: this is already the zone
	if pending and pending.key == key then
		for k, v in pairs(values) do pending.values[k] = v end
		return
	end
	pending = { key = key, zoneKey = zoneKey, values = values }
	StaticPopup_Show("POTATO_ZONE", key:match("^[^|]*|([^|]*)"), zoneKey:match("^[^|]*"))
end

-- sets one setting; returns a description if it changed
local function put(s, value)
	local old = read(s)
	expected[s[1]] = value
	if same(old, value) then return end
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
			list[#list + 1] = s.title .. ": " .. word(s, value)
			if s == PARTICLES then raisedFrom = nil end
		end
		seen[s[1]] = value
	end
	if #list > 0 then
		save(here[1], here[2], changed)
		say("Settings saved for " .. placeName(here[1]) .. ". " .. table.concat(list, ", ") .. ".")
		if settledOnly then askZone(here[1], here[2], changed) end
	end
end

local function arrive(why)
	dropZoneQuestion()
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
	say(string.format("In combat (%.0f FPS). %s.", fps, change))
	slow, cooldown = 0, COMBAT_COOLDOWN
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
	keepChanges(true)
	askView()
	if InCombatLockdown() then combatStep(fps) end
end

local function snap()
	local baseline, list = {}, {}
	for _, s in ipairs(SETTINGS) do
		baseline[s[1]] = rounded(read(s))
		expected[s[1]] = read(s)
		list[#list + 1] = s.title .. ": " .. word(s, read(s))
	end
	PotatoDB.baseline = baseline
	dropZoneQuestion()
	local key, zoneKey = location()
	PotatoDB.places[key] = nil
	if PotatoDB.places[zoneKey] then PotatoDB.places[zoneKey] = {} end
	here = { key, zoneKey }
	say("Baseline saved: " .. table.concat(list, ", ") .. ".")
end

local commands = {
	snap = snap,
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
	say("/potato snap | forget [all] | on | off")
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
		dropZoneQuestion()
		slow, cooldown = 0, 0
	elseif event == "PLAYER_REGEN_ENABLED" then
		combatEnded = GetTime()
		if raisedFrom and not PotatoDB.off then
			local change = put(PARTICLES, raisedFrom)
			if change then say("After combat. " .. change .. ".") end
		end
		raisedFrom = nil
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
