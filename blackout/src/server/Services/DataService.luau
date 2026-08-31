--!strict
--[[
	DataService — session-locked profile persistence.

	A player's hideout, bank and progression are the only things in BLACKOUT
	that are never at risk, so losing them to a duplicate session or a failed
	write would undo the whole premise. This service therefore:

	  * takes a session lock in the same UpdateAsync that reads the profile, so
	    two servers can never hold the same profile at once
	  * steals a lock only after it has gone stale (the owning server crashed)
	  * autosaves on a jittered interval, on leave, and on BindToClose
	  * retries writes with backoff and never drops data silently
	  * falls back to an in-memory store in Studio with API access disabled, so
	    the game is still playable offline

	Everything else in the game reads profiles through Get() and mutates them
	through Update(), which marks the profile dirty for the next save.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Blackout = ReplicatedStorage:WaitForChild("Blackout")

local Config = require(Blackout.Config)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Schema = require(Blackout.Data.Schema)
local Signal = require(Blackout.Lib.Signal)
local Types = require(Blackout.Types)

local log = Log.new("DataService")

local STORE_NAME = "BlackoutProfiles_v1"
local LOCK_STALE_AFTER = 90 -- seconds before another server may steal a lock
local LOCK_RETRY_COUNT = 6
local LOCK_RETRY_DELAY = 6
local SAVE_RETRIES = 4

local DataService = {
	Name = "DataService",
	Priority = 10,
}

DataService.ProfileLoaded = Signal.new()
DataService.ProfileReleasing = Signal.new()

type Entry = {
	profile: Types.Profile,
	dirty: boolean,
	loaded: boolean,
	releasing: boolean,
	lastSave: number,
}

local entries: { [Player]: Entry } = {}
local loadingWaiters: { [Player]: { thread } } = {}

local store: DataStore? = nil
local usingMemoryFallback = false
local memoryStore: { [number]: any } = {}

-- ---------------------------------------------------------------------------
-- low level
-- ---------------------------------------------------------------------------

local function keyFor(userId: number): string
	return `Profile_{userId}`
end

--- Runs `fn` with exponential backoff. DataStore failures are transient far
--- more often than they are fatal.
local function withRetry<T>(label: string, attempts: number, fn: () -> T): (boolean, T?)
	local delay = 1
	for attempt = 1, attempts do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		log:warn(`{label} attempt {attempt}/{attempts} failed: {result}`)
		if attempt < attempts then
			task.wait(delay)
			delay = math.min(delay * 2, 16)
		end
	end
	return false, nil
end

--- Reads the profile and claims the session lock atomically.
--- Returns the raw saved table, or nil if another live server holds the lock.
local function claim(userId: number): (any?, boolean)
	if usingMemoryFallback then
		return memoryStore[userId], true
	end

	local blocked = false
	local ok, result = withRetry(`claim {userId}`, 3, function()
		return (store :: DataStore):UpdateAsync(keyFor(userId), function(saved)
			saved = saved or {}
			local lock = saved.__lock

			if lock and lock.jobId ~= game.JobId then
				local age = os.time() - (lock.at or 0)
				if age < LOCK_STALE_AFTER then
					blocked = true
					return nil -- abort the write, leave the lock intact
				end
				log:warn(`stealing stale lock on {userId} (age {age}s, job {lock.jobId})`)
			end

			saved.__lock = { jobId = game.JobId, at = os.time() }
			return saved
		end)
	end)

	if blocked then
		return nil, false
	end
	return ok and result or nil, ok
end

--- Writes the profile and, when `release` is set, drops the session lock.
local function commit(userId: number, profile: Types.Profile, release: boolean): boolean
	if usingMemoryFallback then
		memoryStore[userId] = profile
		return true
	end

	local ok = withRetry(`save {userId}`, SAVE_RETRIES, function()
		return (store :: DataStore):UpdateAsync(keyFor(userId), function(saved)
			-- Refuse to overwrite a profile another server has since claimed.
			if saved and saved.__lock and saved.__lock.jobId ~= game.JobId then
				local age = os.time() - (saved.__lock.at or 0)
				if age < LOCK_STALE_AFTER then
					error(`lock lost to job {saved.__lock.jobId}`)
				end
			end

			local payload = table.clone(profile :: any)
			payload.__lock = release and nil or { jobId = game.JobId, at = os.time() }
			return payload
		end)
	end)

	return ok
end

-- ---------------------------------------------------------------------------
-- loading
-- ---------------------------------------------------------------------------

local function resumeWaiters(player: Player)
	local waiters = loadingWaiters[player]
	loadingWaiters[player] = nil
	if not waiters then
		return
	end
	for _, thread in ipairs(waiters) do
		task.spawn(thread)
	end
end

local function loadProfile(player: Player)
	local userId = player.UserId

	local saved: any = nil
	for attempt = 1, LOCK_RETRY_COUNT do
		local result, ok = claim(userId)
		if ok then
			saved = result
			break
		end
		log:warn(`{player.Name}: profile locked elsewhere, retry {attempt}/{LOCK_RETRY_COUNT}`)
		task.wait(LOCK_RETRY_DELAY)
		if not player.Parent then
			return
		end
	end

	if not player.Parent then
		return
	end

	if saved == nil then
		-- Either a brand-new player, or a lock we could not take. A fresh
		-- profile is correct for the first case and dangerous for the second,
		-- so a player we could not unlock is asked to rejoin instead.
		local exists = false
		if not usingMemoryFallback then
			local ok, existing = pcall(function()
				return (store :: DataStore):GetAsync(keyFor(userId))
			end)
			exists = ok and existing ~= nil
		end
		if exists then
			log:error(`{player.Name}: could not acquire session lock, kicking to protect save`)
			player:Kick("Your save is still open on another server. Please rejoin in a moment.")
			resumeWaiters(player)
			return
		end
	end

	if saved then
		saved.__lock = nil
	end

	local profile, changed = Schema.migrate(saved, userId)
	profile.lastSeen = os.time()

	entries[player] = {
		profile = profile,
		dirty = changed,
		loaded = true,
		releasing = false,
		lastSave = os.clock(),
	}

	log:info(`loaded {player.Name} (level from {profile.xp} xp, bank ${profile.bank})`)
	resumeWaiters(player)
	DataService.ProfileLoaded:Fire(player, profile)

	Net.fire(player, Remotes.ToClient.PROFILE_SYNC, Schema.forClient(profile))
end

local function releaseProfile(player: Player)
	local entry = entries[player]
	if not entry or entry.releasing then
		return
	end
	entry.releasing = true

	DataService.ProfileReleasing:Fire(player, entry.profile)

	entry.profile.lastSeen = os.time()
	local ok = commit(player.UserId, entry.profile, true)
	if ok then
		log:info(`saved and released {player.Name}`)
	else
		log:error(`FAILED to save {player.Name} on exit`)
	end

	entries[player] = nil
end

-- ---------------------------------------------------------------------------
-- public API
-- ---------------------------------------------------------------------------

--- The loaded profile, or nil if it is still loading. Prefer GetAsync in code
--- that runs near join time.
function DataService:Get(player: Player): Types.Profile?
	local entry = entries[player]
	return entry and entry.loaded and entry.profile or nil
end

--- Yields until the profile is available. Returns nil if the player left.
function DataService:GetAsync(player: Player, timeout: number?): Types.Profile?
	local existing = self:Get(player)
	if existing then
		return existing
	end
	if not player.Parent then
		return nil
	end

	local waiters = loadingWaiters[player]
	if not waiters then
		waiters = {}
		loadingWaiters[player] = waiters
	end

	local thread = coroutine.running()
	table.insert(waiters, thread)

	-- The timeout must resume *this* thread, not the timer's own thread, or a
	-- caller waiting on a profile that never loads yields forever.
	local finished = false
	task.delay(timeout or 30, function()
		if finished then
			return
		end
		local list = loadingWaiters[player]
		if list then
			local index = table.find(list, thread)
			if index then
				table.remove(list, index)
			end
		end
		task.spawn(thread)
	end)

	coroutine.yield()
	finished = true
	return self:Get(player)
end

--- Mutates a profile and marks it dirty. The mutation runs inside the call so
--- callers cannot forget to flag the change.
function DataService:Update(player: Player, mutator: (Types.Profile) -> ()): boolean
	local entry = entries[player]
	if not entry or not entry.loaded then
		return false
	end
	local ok, err = pcall(mutator, entry.profile)
	if not ok then
		log:error(`update mutator errored for {player.Name}: {err}`)
		return false
	end
	entry.dirty = true
	return true
end

function DataService:MarkDirty(player: Player)
	local entry = entries[player]
	if entry then
		entry.dirty = true
	end
end

--- Forces a save now. Used before anything irreversible (a big purchase, an
--- extraction of a unique item) so a server crash cannot roll it back.
function DataService:Flush(player: Player): boolean
	local entry = entries[player]
	if not entry or not entry.loaded then
		return false
	end
	entry.dirty = false
	entry.lastSave = os.clock()
	return commit(player.UserId, entry.profile, false)
end

--- Pushes the whole profile to its owner's client.
function DataService:Sync(player: Player)
	local profile = self:Get(player)
	if profile then
		Net.fire(player, Remotes.ToClient.PROFILE_SYNC, Schema.forClient(profile))
	end
end

--- Sends a shallow patch instead of the whole profile, for hot fields like
--- cash that change many times a minute.
function DataService:Patch(player: Player, patch: { [string]: any })
	Net.fire(player, Remotes.ToClient.PROFILE_PATCH, patch)
end

function DataService:IsUsingFallback(): boolean
	return usingMemoryFallback
end

-- ---------------------------------------------------------------------------

function DataService:Init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)

	if ok and result then
		store = result
		-- Probe once so we discover "API access disabled" at boot rather than
		-- on the first player's join.
		local probeOk = pcall(function()
			(result :: DataStore):GetAsync("__probe")
		end)
		if not probeOk then
			usingMemoryFallback = true
		end
	else
		usingMemoryFallback = true
	end

	if usingMemoryFallback then
		log:warn("DataStores unavailable \u{2014} running with in-memory saves. "
			.. "Enable Studio API access to persist progress.")
	end

	Net.handle(Remotes.Request.GET_PROFILE, function(player)
		local profile = DataService:GetAsync(player, 20)
		return profile and Schema.forClient(profile) or nil
	end)
end

function DataService:Start()
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(loadProfile, player)
	end
	Players.PlayerAdded:Connect(function(player)
		task.spawn(loadProfile, player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		task.spawn(releaseProfile, player)
	end)

	-- Autosave loop, jittered per player so 36 saves do not land in the same
	-- second and hit the DataStore budget.
	task.spawn(function()
		while true do
			task.wait(5)
			local interval = Config.Game.Server.AutosaveInterval
			for player, entry in pairs(entries) do
				if entry.loaded and entry.dirty and not entry.releasing then
					local jitter = (player.UserId % 17)
					if os.clock() - entry.lastSave > interval + jitter then
						entry.dirty = false
						entry.lastSave = os.clock()
						task.spawn(function()
							if not commit(player.UserId, entry.profile, false) then
								entry.dirty = true -- try again next cycle
							end
						end)
					end
				end
			end
		end
	end)

	game:BindToClose(function()
		if RunService:IsStudio() and usingMemoryFallback then
			return
		end
		log:warn("server closing \u{2014} flushing all profiles")
		local pending = 0
		for player in pairs(entries) do
			pending += 1
			task.spawn(function()
				releaseProfile(player)
				pending -= 1
			end)
		end
		local deadline = os.clock() + 25
		while pending > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

return DataService
