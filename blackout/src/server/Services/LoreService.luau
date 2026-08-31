--!strict
--[[
	LoreService — the global investigation.

	Every clue a player finds counts twice: once for them, and once for a
	cross-server counter that every BLACKOUT server on the platform is adding
	to. When that counter crosses a threshold, the next chapter unlocks *for
	everyone, permanently*, and the map changes: hatches open, new loot tables
	come online, and eventually the blast door under the city can be breached.

	Implementation notes:
	  * clue counts are batched and flushed on an interval, because 40 servers
	    doing UpdateAsync per clue would blow the DataStore budget instantly
	  * MessagingService announces a chapter unlock to every live server, so
	    players see it happen rather than discovering it on rejoin
	  * a server that cannot reach the DataStore still plays: it falls back to
	    chapter 1 and simply does not contribute
]]

local DataStoreService = game:GetService("DataStoreService")
local MessagingService = game:GetService("MessagingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local CollectionService = game:GetService("CollectionService")
local Config = require(Blackout.Config)
local Format = require(Blackout.Lib.Format)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Signal = require(Blackout.Lib.Signal)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("LoreService")

local Clues = Config.Clues
local LoreConfig = Config.Game.Lore

local LoreService = {
	Name = "LoreService",
	Priority = 90,
}

LoreService.ChapterUnlocked = Signal.new()

local GLOBAL_STORE = "BlackoutGlobal_v1"
local GLOBAL_KEY = "CluesFound"

local store: DataStore? = nil
local globalCount = 0
local chapter = 1
local pending = 0

-- ---------------------------------------------------------------------------

local function applyChapter(newChapter: number, announce: boolean)
	if newChapter <= chapter then
		return
	end
	chapter = newChapter

	local definition = Clues.chapter(chapter)
	if not definition then
		return
	end

	if announce then
		Net.fireAll(Remotes.ToClient.ALERT, {
			kind = "lore",
			title = `CHAPTER {chapter}: {definition.title:upper()}`,
			body = definition.summary,
			duration = 16,
		})
	end

	-- Unlock the world changes this chapter brings.
	local world = Registry.find("WorldService")
	if world then
		local door = world:GetManifest().facilityDoor
		if door then
			local required = door:GetAttribute("RequiresChapter")
			if typeof(required) == "number" and chapter >= required then
				door:SetAttribute("Unlocked", true)
				local reader = door:FindFirstChild("Reader") :: BasePart?
				if reader then
					reader.Color = Color3.fromRGB(80, 220, 120)
				end
			end
		end
	end

	LoreService.ChapterUnlocked:Fire(chapter, definition)
	log:info(`chapter {chapter} unlocked: {definition.title}`)
end

local function syncTo(player: Player)
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	local found = {}
	if profile then
		for clueId in pairs(profile.clues) do
			found[clueId] = true
		end
	end

	local definition = Clues.chapter(chapter)
	Net.fire(player, Remotes.ToClient.LORE_SYNC, {
		chapter = chapter,
		chapterTitle = definition and definition.title or "",
		chapterSummary = definition and definition.summary or "",
		globalCount = globalCount + pending,
		progress = Clues.chapterProgress(globalCount + pending),
		threshold = definition and definition.threshold or 0,
		found = found,
		personalCount = profile and profile.stats.cluesFound or 0,
	})
end

--- Pushes this server's pending clue count into the global tally.
local function flush()
	if pending <= 0 or not store then
		return
	end
	local amount = pending
	pending = 0

	local ok, result = pcall(function()
		return (store :: DataStore):IncrementAsync(GLOBAL_KEY, amount)
	end)

	if not ok then
		pending += amount -- try again next flush
		log:warn(`global clue flush failed, {pending} pending`)
		return
	end

	globalCount = typeof(result) == "number" and result or globalCount + amount

	local unlocked = Clues.chapterForGlobalCount(globalCount)
	if unlocked > chapter then
		applyChapter(unlocked, true)
		pcall(function()
			MessagingService:PublishAsync(LoreConfig.BroadcastTopic, {
				chapter = unlocked,
				count = globalCount,
			})
		end)
	end
end

-- ---------------------------------------------------------------------------

function LoreService:GetChapter(): number
	return chapter
end

function LoreService:GetGlobalCount(): number
	return globalCount + pending
end

--- Credits a clue. A clue a player has already found is worth nothing to them
--- and nothing to the global count, so farming one container is pointless.
function LoreService:RecordClue(player: Player, clueId: string): boolean
	local clue = Clues.get(clueId)
	if not clue then
		return false
	end

	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile or profile.clues[clueId] then
		return false
	end

	data:Update(player, function(saved)
		saved.clues[clueId] = true
		saved.stats.cluesFound += 1
		saved.bank += clue.rewardCash
		saved.xp += clue.rewardXp
	end)
	data:Flush(player)
	data:Sync(player)

	pending += 1

	Net.fire(player, Remotes.ToClient.NOTIFY, {
		kind = "rare",
		title = `CLUE: {clue.title}`,
		body = clue.body,
		duration = 14,
	})
	Net.fire(player, Remotes.ToClient.NOTIFY, {
		kind = "good",
		title = "Investigation advanced",
		body = `{Format.money(clue.rewardCash)} \u{00B7} +{clue.rewardXp} XP`,
	})

	syncTo(player)
	log:info(`{player.Name} found clue {clueId}`)
	return true
end

function LoreService:Init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(GLOBAL_STORE)
	end)
	store = ok and result or nil

	Net.handle(Remotes.Request.GET_LORE, function(player: Player)
		local definition = Clues.chapter(chapter)
		local data = Registry.get("DataService")
		local profile = data:Get(player)

		local entries = {}
		for _, clue in ipairs(Clues.List) do
			local found = profile ~= nil and profile.clues[clue.id] == true
			table.insert(entries, {
				id = clue.id,
				chapter = clue.chapter,
				title = found and clue.title or "\u{2014}\u{2014}\u{2014}",
				body = found and clue.body or "Not yet recovered.",
				district = clue.districtId,
				found = found,
				locked = clue.chapter > chapter,
			})
		end

		return {
			chapter = chapter,
			chapterTitle = definition and definition.title or "",
			chapterSummary = definition and definition.summary or "",
			unlocks = definition and definition.unlocks or {},
			globalCount = globalCount + pending,
			progress = Clues.chapterProgress(globalCount + pending),
			entries = entries,
		}
	end)

	Net.on(Remotes.ToServer.CLUE_COLLECT, function(player: Player, clueId: any)
		if typeof(clueId) == "string" then
			LoreService:RecordClue(player, clueId)
		end
	end)
end

function LoreService:Start()
	-- Read the world state once at boot.
	if store then
		local ok, result = pcall(function()
			return (store :: DataStore):GetAsync(GLOBAL_KEY)
		end)
		if ok and typeof(result) == "number" then
			globalCount = result
		end
	else
		log:warn("global DataStore unavailable; investigation is local to this server")
	end
	applyChapter(Clues.chapterForGlobalCount(globalCount), false)

	-- Another server unlocked a chapter: catch up without a rejoin.
	pcall(function()
		MessagingService:SubscribeAsync(LoreConfig.BroadcastTopic, function(message)
			local payload = (message :: any).Data
			if typeof(payload) == "table" and typeof(payload.chapter) == "number" then
				globalCount = math.max(globalCount, tonumber(payload.count) or globalCount)
				applyChapter(payload.chapter, true)
			end
		end)
	end)

	task.spawn(function()
		while true do
			task.wait(LoreConfig.FlushInterval)
			local ok, err = pcall(flush)
			if not ok then
				log:error(`flush error: {err}`)
			end
		end
	end)

	game:BindToClose(function()
		pcall(flush)
	end)

	Players.PlayerAdded:Connect(function(player)
		task.delay(3, function()
			if player.Parent then
				syncTo(player)
			end
		end)
	end)

	-- The blast door: keycard AND global chapter.
	local function bindDoor(prompt: Instance)
		(prompt :: ProximityPrompt).Triggered:Connect(function(player)
			local model = prompt:FindFirstAncestorOfClass("Model")
			if not model then
				return
			end
			local keycardId = model:GetAttribute("KeycardId")
			local requiredChapter = model:GetAttribute("RequiresChapter")

			if typeof(requiredChapter) == "number" and chapter < requiredChapter then
				Net.fire(player, Remotes.ToClient.NOTIFY, {
					kind = "warn",
					title = "The door does not respond",
					body = "Whatever opens this is not known yet. Keep finding clues.",
				})
				return
			end

			local inventory = Registry.get("InventoryService")
			if typeof(keycardId) == "string" and not inventory:BagHas(player, keycardId, 1) then
				Net.fire(player, Remotes.ToClient.NOTIFY, {
					kind = "warn",
					title = "Access denied",
					body = `You need a {(Config.Items.get(keycardId) or {}).name or "keycard"}.`,
				})
				return
			end

			local slab = model:FindFirstChild("Slab") :: BasePart?
			if slab then
				slab.CanCollide = false
				slab.Transparency = 0.7
				task.delay(20, function()
					if slab.Parent then
						slab.CanCollide = true
						slab.Transparency = 0
					end
				end)
			end
			Net.fire(player, Remotes.ToClient.NOTIFY, {
				kind = "good", title = "Door open", body = "Twenty seconds.",
			})
		end)
	end

	for _, prompt in ipairs(CollectionService:GetTagged("SecurityDoorPrompt")) do
		bindDoor(prompt)
	end
	CollectionService:GetInstanceAddedSignal("SecurityDoorPrompt"):Connect(bindDoor)

	log:info(`investigation at chapter {chapter} ({globalCount} clues worldwide)`)
end

return LoreService
