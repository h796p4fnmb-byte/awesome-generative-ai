--!strict
--[[
	ExtractionService — the feature the entire game is built around.

	Finding a $250,000 chip is not the moment. Deciding how to get it home is
	the moment. So extraction is deliberately:

	  * slow, and slower the richer your bag is
	  * loud: it spikes your presence, which is what the Stalker and every NPC
	    patrol navigate by
	  * public: above a value threshold the whole server is told where you are
	    standing and roughly what you are carrying
	  * cancellable by a single bullet

	Succeeding moves the bag into the stash, which is the only place in the
	game that is genuinely safe. Failing costs the run, never the account.
]]

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Format = require(Blackout.Lib.Format)
local Inventory = require(Blackout.Data.Inventory)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Signal = require(Blackout.Lib.Signal)
local Types = require(Blackout.Types)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("ExtractionService")

local Items = Config.Items
local GameConfig = Config.Game
local Progression = Config.Progression
local Hideout = Config.Hideout

local ExtractionService = {
	Name = "ExtractionService",
	Priority = 40,
}

--- (player, summary) after a successful extraction.
ExtractionService.Extracted = Signal.new()
ExtractionService.ExtractionStarted = Signal.new()
ExtractionService.ExtractionCancelled = Signal.new()

local PAD_RADIUS = 16

type Session = {
	player: Player,
	pointId: string,
	pointName: string,
	position: Vector3,
	startedAt: number,
	duration: number,
	value: number,
	announced: boolean,
	atHideout: boolean,
}

local sessions: { [Player]: Session } = {}
local cooldowns: { [string]: number } = {} -- "userId:pointId" -> os.clock()
local firstExtractionToday: { [Player]: number } = {}

-- ---------------------------------------------------------------------------

local function bagValue(player: Player): number
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	if not state then
		return 0
	end
	return Inventory.value(state.bag.slots) + state.bag.cash
end

--- How long this bag takes to secure. Rich bags are slow bags.
local function durationFor(player: Player, value: number, atHideout: boolean): number
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)

	local extraction = GameConfig.Extraction
	local seconds = extraction.BaseTime + (value / 10000) * extraction.SecondsPerTenThousand

	if state then
		seconds *= 1 + (state.perkStats.extractSpeed or 0)
		seconds *= 1 + (state.perkStats.crewExtractSpeed or 0)
	end

	local cycle = Registry.find("CycleService")
	if cycle and cycle:IsBlackout() then
		seconds *= 1.5 -- nothing is easy during a Total Blackout
	end

	if atHideout then
		seconds *= 0.5 -- your own door is the safest exit, and it is quicker
	end

	return math.clamp(seconds, 3, extraction.MaxTime)
end

local function alertThresholdFor(player: Player): number
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	local base = GameConfig.Extraction.AlertValueThreshold
	if state then
		base += state.perkStats.extractAlertThreshold or 0
	end
	return base
end

-- ---------------------------------------------------------------------------
-- the payout
-- ---------------------------------------------------------------------------

--- Moves everything from the bag into the stash and the bank. Anything that
--- does not fit stays in the bag, still at risk, which is its own decision:
--- go again, or drop it.
local function settle(player: Player, session: Session)
	local data = Registry.get("DataService")
	local playerService = Registry.get("PlayerService")
	local inventory = Registry.get("InventoryService")
	local state = playerService:GetState(player)
	local profile = data:Get(player)
	if not state or not profile then
		return
	end

	local capacity = inventory:StashCapacity(player)
	local moved: { Types.Stack } = {}
	local overflow: { Types.Stack } = {}

	for _, stack in ipairs(state.bag.slots) do
		if #profile.hideout.stash + #moved < capacity then
			table.insert(moved, stack)
		else
			table.insert(overflow, stack)
		end
	end

	local movedValue = Inventory.value(moved)
	local cash = state.bag.cash
	local total = movedValue + cash

	data:Update(player, function(saved)
		for _, stack in ipairs(moved) do
			table.insert(saved.hideout.stash, stack)
		end
		Inventory.compact(saved.hideout.stash)

		saved.bank += cash
		saved.lifetimeEarned += total
		saved.stats.extractions += 1
		saved.stats.extractedValue += total
		saved.stats.bestExtraction = math.max(saved.stats.bestExtraction, total)

		saved.xp += math.floor((total / 10000) * Progression.XpRewards.extractPerTenThousand)

		local cycle = Registry.find("CycleService")
		local day = cycle and cycle:GetDay() or 1
		if firstExtractionToday[player] ~= day then
			firstExtractionToday[player] = day
			saved.xp += Progression.XpRewards.firstExtractionOfDay
		end
	end)

	state.bag.slots = overflow
	state.bag.cash = 0

	data:Flush(player)
	data:Sync(player)

	local summary = {
		value = total,
		items = #moved,
		overflow = #overflow,
		pointName = session.pointName,
		best = Inventory.mostValuable(moved),
	}

	Net.fire(player, Remotes.ToClient.EXTRACTION_PROGRESS, {
		state = "complete",
		value = total,
		items = #moved,
		overflow = #overflow,
	})

	Net.fire(player, Remotes.ToClient.NOTIFY, {
		kind = "good",
		title = `EXTRACTED \u{2014} {Format.money(total)}`,
		body = #overflow > 0
			and `{#moved} items secured, {#overflow} left in your bag (stash full).`
			or `{#moved} items secured at {session.pointName}.`,
	})

	ExtractionService.Extracted:Fire(player, summary)
	log:info(`{player.Name} extracted {Format.money(total)} at {session.pointName}`)
end

-- ---------------------------------------------------------------------------
-- session control
-- ---------------------------------------------------------------------------

function ExtractionService:IsExtracting(player: Player): boolean
	return sessions[player] ~= nil
end

--- Stops an in-progress extraction. `reason` is shown to the player.
function ExtractionService:Cancel(player: Player, reason: string)
	local session = sessions[player]
	if not session then
		return
	end
	sessions[player] = nil

	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	if state then
		state.extracting = nil
	end

	Net.fire(player, Remotes.ToClient.EXTRACTION_PROGRESS, { state = "cancelled", reason = reason })
	Net.fire(player, Remotes.ToClient.NOTIFY, {
		kind = "warn",
		title = "Extraction cancelled",
		body = reason,
	})
	ExtractionService.ExtractionCancelled:Fire(player, reason)
end

--- Begins an extraction at `pointId`, or at the player's hideout door.
function ExtractionService:Begin(player: Player, pointId: string, atHideout: boolean?): boolean
	if sessions[player] then
		return false
	end

	local playerService = Registry.get("PlayerService")
	local world = Registry.get("WorldService")
	local state = playerService:GetState(player)
	local root = playerService:GetRootPart(player)
	if not state or not root then
		return false
	end

	local position: Vector3
	local pointName: string

	if atHideout then
		position = root.Position
		pointName = "your hideout"
	else
		local point = world:GetExtractionPoint(pointId)
		if not point then
			return false
		end
		if (root.Position - point.position).Magnitude > PAD_RADIUS then
			return false
		end
		position = point.position
		pointName = point.name

		local key = `{player.UserId}:{pointId}`
		local last = cooldowns[key]
		if last and os.clock() - last < GameConfig.Extraction.CooldownAfterUse then
			local remaining = GameConfig.Extraction.CooldownAfterUse - (os.clock() - last)
			Net.fire(player, Remotes.ToClient.NOTIFY, {
				kind = "warn",
				title = "This exit is still hot",
				body = `Try another one, or wait {math.ceil(remaining)}s.`,
			})
			return false
		end
	end

	local value = bagValue(player)
	if value <= 0 then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "Nothing to extract",
			body = "Come back with something worth keeping.",
		})
		return false
	end

	local session: Session = {
		player = player,
		pointId = pointId,
		pointName = pointName,
		position = position,
		startedAt = os.clock(),
		duration = durationFor(player, value, atHideout == true),
		value = value,
		announced = false,
		atHideout = atHideout == true,
	}
	sessions[player] = session
	state.extracting = { pointId = pointId, startedAt = session.startedAt, duration = session.duration }

	Net.fire(player, Remotes.ToClient.EXTRACTION_PROGRESS, {
		state = "started",
		duration = session.duration,
		value = value,
		pointName = pointName,
	})

	-- The server-wide announcement. This is the moment that turns a good run
	-- into a story: thirty players now know roughly where you are and that you
	-- are worth robbing.
	if value >= alertThresholdFor(player) and not atHideout then
		session.announced = true
		local district = Config.Districts.ById[
			(world:GetExtractionPoint(pointId) or {}).districtId or "downtown"
		]
		Net.fireExcept(player, Remotes.ToClient.ALERT, {
			kind = "extraction",
			title = "EXTRACTION IN PROGRESS",
			body = `Somebody is pulling {Format.money(value)} out of {district and district.name or "the city"} `
				.. `at {pointName}.`,
			duration = 10,
			position = { position.X, position.Y, position.Z },
		})
	end

	ExtractionService.ExtractionStarted:Fire(player, session)
	return true
end

-- ---------------------------------------------------------------------------

function ExtractionService:Step()
	local playerService = Registry.get("PlayerService")
	local now = os.clock()

	for player, session in pairs(sessions) do
		local root = playerService:GetRootPart(player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")

		if not root or not humanoid or humanoid.Health <= 0 then
			ExtractionService:Cancel(player, "You went down.")
			continue
		end

		if not session.atHideout and (root.Position - session.position).Magnitude > PAD_RADIUS then
			ExtractionService:Cancel(player, "You left the pad.")
			continue
		end

		-- An extraction beacon is the loudest thing in the city.
		playerService:AddPresence(player, GameConfig.Presence.ExtractionBeacon * (1 / 60))

		local elapsed = now - session.startedAt
		if elapsed >= session.duration then
			sessions[player] = nil
			local state = playerService:GetState(player)
			if state then
				state.extracting = nil
			end
			cooldowns[`{player.UserId}:{session.pointId}`] = now
			settle(player, session)
		else
			Net.fireUnreliable(player, Remotes.ToClient.EXTRACTION_PROGRESS, {
				state = "progress",
				alpha = elapsed / session.duration,
				remaining = session.duration - elapsed,
			})
		end
	end
end

function ExtractionService:Init()
	Net.on(Remotes.ToServer.EXTRACT_START, function(player: Player, pointId: any)
		if typeof(pointId) == "string" then
			ExtractionService:Begin(player, pointId, false)
		end
	end)

	Net.on(Remotes.ToServer.EXTRACT_CANCEL, function(player: Player)
		ExtractionService:Cancel(player, "You stopped.")
	end)

	Net.setLimit(Remotes.ToServer.EXTRACT_START, 2, 4)
end

function ExtractionService:Start()
	-- Wire the pads.
	local function bind(prompt: Instance)
		(prompt :: ProximityPrompt).Triggered:Connect(function(player)
			local model = prompt:FindFirstAncestorOfClass("Model")
			local pointId = model and model:GetAttribute("PointId")
			if typeof(pointId) == "string" then
				if sessions[player] then
					ExtractionService:Cancel(player, "You stopped.")
				else
					ExtractionService:Begin(player, pointId, false)
				end
			end
		end)
	end

	for _, prompt in ipairs(CollectionService:GetTagged("ExtractionPrompt")) do
		bind(prompt)
	end
	CollectionService:GetInstanceAddedSignal("ExtractionPrompt"):Connect(bind)

	-- A bullet cancels an extraction; that is the whole tension of the pad.
	local combat = Registry.find("CombatService")
	if combat and GameConfig.Extraction.CancelOnDamage then
		combat.PlayerDamaged:Connect(function(player: Player)
			if sessions[player] then
				ExtractionService:Cancel(player, "You were shot.")
			end
		end)
	end

	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
		firstExtractionToday[player] = nil
	end)

	log:info(`{#Registry.get("WorldService"):GetExtractionPoints()} extraction points armed`)
end

--- Called by HideoutService when a player walks into their own hideout with a
--- full bag: your own door is always an exit, and it is quicker.
function ExtractionService:ExtractAtHideout(player: Player): boolean
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile then
		return false
	end
	if not Hideout.hasFeature(profile.hideout.tier, "storage") then
		return false
	end
	return ExtractionService:Begin(player, "hideout", true)
end

return ExtractionService
