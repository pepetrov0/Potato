-- Potato: your graphics settings for the open world and for instances. Loaded on entering either, after combat and on /reload;
-- saved only when you say so.
local ASK_AGAIN = 60 -- seconds before asking again to raise view distance
local AFTER_DEATH = 300 -- seconds before asking to raise view distance after releasing from an instance
local COMBAT_PAUSE = 60 -- no loading screen this soon after a fight
local TAG = "|cff33ff99Potato|r"

-- the levels are the values the game's presets set
local SETTINGS = {
	{ "groundEffectDensity", "clutter density", { 16, 24, 48, 56, 64 } },
	{ "groundEffectDist", "clutter radius", { 70, 80, 120, 130, 140 } },
	-- particles: the lowest is just above the preset's 0.1, which this client silently ignores from SetCVar
	{ "particleDensity", "particles", { 0.1000001, 0.4, 0.6, 0.8, 1 }, floor = 0.1000001 },
	{ "extShadowQuality", "shadows", { 0, 0, 1, 4, 5 } },
	{ "environmentDetail", "environment detail", { 0.5, 0.75, 1, 1.25, 1.5 } },
	{ "farclip", "view distance", { 177, 507, 727, 1057, 1277 } },
}
local VIEW = SETTINGS[6] -- raising it shows a loading screen
for _, s in ipairs(SETTINGS) do s.title = (s[2]:gsub("^%l", string.upper)) end -- built once, not per message

local expected = {} -- what Potato last set or accepted; anything else is the player's change
local undo, undoAt = {}, {} -- the value before Potato's last set: going straight back to it is not the player
local UNDONE_WITHIN = 5 -- seconds
local pending -- a change waiting for the player's answer
local seen = {} -- last tick's readings, so a slider still being dragged is not saved
local NAMES = { world = "the open world", instance = "instances" }
local here -- the profile whose settings are applied
local arrived, viewWaiting, asking, combatEnded
local nextAsk = 0
local tick = 0

local function say(text)
	DEFAULT_CHAT_FRAME:AddMessage(TAG .. " " .. text)
end

local function read(s) return tonumber(GetCVar(s[1])) end
local function same(a, b) return math.abs(a - b) < 0.006 end
local function higher(a, b) return a > b and not same(a, b) end
local function rounded(x) return math.floor(x * 100 + 0.5) / 100 end

local function frozen()
	return InCombatLockdown() or (combatEnded ~= nil and GetTime() - combatEnded < COMBAT_PAUSE)
end

-- 5-man dungeons and arenas count as the open world; raids and battlegrounds are instances
local function profile()
	local inside, kind = IsInInstance()
	return inside and kind ~= "party" and kind ~= "arena" and "instance" or "world"
end

local function wanted()
	return PotatoDB.profiles[profile()]
end

-- sets one setting; returns a description if it changed
local function put(s, value)
	local old = read(s)
	-- a saved 0.1 (rounded) would be ignored, then mistaken for the player's change
	if s.floor and not same(old, value) then value = math.max(value, s.floor) end
	expected[s[1]] = value
	if same(old, value) then return end
	undo[s[1]], undoAt[s[1]] = old, GetTime()
	SetCVar(s[1], value)
	return string.format("%s: %s -> %s", s.title, rounded(old), rounded(value))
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
	if higher(value, read(VIEW)) then
		asking = true
		StaticPopup_Show("POTATO_VIEW", rounded(value))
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
		if s == VIEW and higher(value, read(s)) and (frozen() or not mayLoad) then
			expected[s[1]] = read(s)
			viewWaiting = true
		else
			changes[#changes + 1] = put(s, value) -- nil when unchanged
		end
	end
	if #changes > 0 then say(why .. ". " .. table.concat(changes, ", ") .. ".") end
	if not mayLoad then askView() end
end

local function described(values)
	local list = {}
	for _, s in ipairs(SETTINGS) do
		if values[s[1]] then list[#list + 1] = s.title .. ": " .. rounded(values[s[1]]) end
	end
	return table.concat(list, ", ")
end

StaticPopupDialogs["POTATO_SAVE"] = {
	text = "Save current settings for %s?",
	button1 = "Save",
	button2 = "No",
	OnAccept = function()
		if not pending then return end
		local key, values = pending.key, pending.values
		pending = nil
		for cvar, value in pairs(values) do PotatoDB.profiles[key][cvar] = value end
		say("Settings saved for " .. NAMES[key] .. ". " .. described(values) .. ".")
		apply(wanted(), "Loaded the saved settings")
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

-- takes the question off screen; askSave shows it again
local function hideSaveQuestion()
	StaticPopup_Hide("POTATO_SAVE")
	if pending then pending.shown = false end
end

-- shows the question about a change; never in combat
local function askSave()
	if not pending or pending.shown or InCombatLockdown() then return end
	pending.shown = true
	StaticPopup_Show("POTATO_SAVE", NAMES[pending.key])
end

-- the player's own changes are offered for saving
local function keepChanges(settledOnly)
	if not here then return end
	local changed -- allocated only on a change: this runs every second
	for _, s in ipairs(SETTINGS) do
		local value = read(s)
		local settled = not settledOnly or (seen[s[1]] and same(value, seen[s[1]]))
		if settled and expected[s[1]] and not same(value, expected[s[1]]) then
			if undo[s[1]] and same(value, undo[s[1]]) and GetTime() - undoAt[s[1]] < UNDONE_WITHIN then
				expected[s[1]], undo[s[1]] = value, nil
				say(s.title .. " went back to " .. rounded(value) .. " right after Potato changed it.")
			else
				expected[s[1]] = value
				changed = changed or {}
				changed[s[1]] = rounded(value)
			end
		end
		seen[s[1]] = value
	end
	if not changed then return end
	if pending and pending.key ~= here then dropQuestion() end
	pending = pending or { key = here, values = {} }
	for cvar, value in pairs(changed) do
		-- putting a setting back to what is saved leaves nothing to ask about
		if same(value, PotatoDB.profiles[here][cvar]) then pending.values[cvar] = nil else pending.values[cvar] = value end
	end
	hideSaveQuestion() -- shown again with the new list
	if not next(pending.values) then pending = nil end
	askSave()
end

local function arrive()
	here = profile()
	if UnitIsDeadOrGhost("player") then nextAsk = GetTime() + AFTER_DEATH end
	apply(wanted(), "Loaded the settings for " .. NAMES[here])
end

local function second()
	if arrived then
		arrived = false
		if here ~= profile() then
			keepChanges(false) -- a change made just before leaving
			arrive()
			return
		end
	end
	keepChanges(true)
	askSave()
	askView()
end

local commands = {
	off = function()
		dropQuestion()
		apply(PotatoDB.profiles.world, "Back to the open world settings", true)
		PotatoDB.off, here = true, nil
		say(viewWaiting and "Off. View distance stays as it is, this soon after combat." or "Off.")
	end,
	on = function()
		PotatoDB.off = nil
		say("On.")
		arrive()
	end,
}

SLASH_POTATO1 = "/potato"
SlashCmdList["POTATO"] = function(msg)
	local command = msg:lower():match("^%s*(%S*)")
	if commands[command] then return commands[command]() end
	-- no command: what is saved for where you are
	local key = profile()
	say(string.format("Settings for %s%s. %s.", NAMES[key], PotatoDB.off and ", Potato is off" or "", described(wanted())))
	say("/potato on | off")
end

local frame = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
	frame:RegisterEvent(event)
end
frame:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGIN" then
		PotatoDB = PotatoDB or {}
		if not PotatoDB.profiles then
			-- first login, or an older version: its baseline starts both profiles
			local start = PotatoDB.baseline
			if not start then
				start = {}
				for _, s in ipairs(SETTINGS) do start[s[1]] = rounded(read(s)) end
			end
			PotatoDB.profiles = { world = start, instance = CopyTable(start) }
		end
		PotatoDB.baseline, PotatoDB.places, PotatoDB.scope, PotatoDB.log = nil, nil, nil, nil -- older versions
		PotatoDB.group, PotatoDB.report = nil, nil
		here, arrived = nil, true
	elseif not (PotatoDB and PotatoDB.profiles) then
		return
	elseif event == "PLAYER_REGEN_DISABLED" then
		hideViewQuestion()
		hideSaveQuestion() -- asked again after the fight
	elseif event == "PLAYER_REGEN_ENABLED" then
		combatEnded = GetTime()
		if not PotatoDB.off then
			keepChanges(false) -- a change made during the fight is still asked about
			apply(wanted(), "After combat")
		end
	else
		arrived = true
	end
end)
frame:SetScript("OnUpdate", function(_, elapsed)
	tick = tick + elapsed
	if tick < 1 or not (PotatoDB and PotatoDB.profiles) then return end
	tick = 0
	if not PotatoDB.off then second() end
end)
