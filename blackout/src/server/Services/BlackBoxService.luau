--!strict
--[[
	BlackBoxService — the server-wide event.

	One Black Box can exist per Total Blackout. When it spawns, every player on
	the server is told, and from that moment the server has a single shared
	objective and thirty people who all want the same thing.

	The design rules that make it an event rather than a loot drop:
	  * it is heavy (18 kg), so carrying it costs you the rest of your bag
	  * whoever holds it is announced, by district, every twenty seconds
	  * dying drops it exactly where you fell, and everyone is told
	  * extracting it pays out enormously and ends the event for the server
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Format = require(Blackout.Lib.Format)
local Inventory = require(Blackout.Data.Inventory)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Rng = require(Blackout.Lib.Rng)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("BlackBoxService")

local BLACK_BOX_ID = "vl_black_box"
local TRACK_INTERVAL = 20
local REWARD_CASH = 1500000

local BlackBoxService = {
	Name = "BlackBoxService",
	Priority = 95,
}

local active = false
local holder: Player? = nil
local spawnedAt = 0
local nextTrackAt = 0
local rng = Rng.new()

-- ---------------------------------------------------------------------------

local function announce(title: string, body: string, duration: number?)
	Net.fireAll(Remotes.ToClient.ALERT, {
		kind = "blackbox",
		title = title,
		body = body,
		duration = duration or 12,
	})
end

local function findHolder(): Player?
	local playerService = Registry.get("PlayerService")
	for player, state in pairs(playerService:AllStates()) do
		if Inventory.has(state.bag.slots, BLACK_BOX_ID, 1) then
			return player
		end
	end
	return nil
end

--- Picks somewhere deep and awkward: the facility if it is open, otherwise
--- the most dangerous district currently generated.
local function pickSpawnPosition(): Vector3
	local world = Registry.get("WorldService")
	local lore = Registry.find("LoreService")
	local manifest = world:GetManifest()

	if lore and lore:GetChapter() >= 4 and manifest.facilityDoor then
		return manifest.facilityDoor:GetPivot().Position + Vector3.new(0, 2, -60)
	end

	-- Otherwise: a random container position in Downtown or the Undercity.
	local candidates = {}
	for _, record in ipairs(manifest.containers) do
		if record.districtId == "downtown" or record.districtId == "underground" then
			table.insert(candidates, record.position)
		end
	end
	if #candidates == 0 then
		return manifest.safeZone.position + Vector3.new(0, 5, 200)
	end
	return candidates[rng:int(1, #candidates)] + Vector3.new(0, 2, 0)
end

function BlackBoxService:Spawn()
	if active then
		return
	end
	local playerService = Registry.get("PlayerService")
	local count = 0
	for _ in pairs(playerService:AllStates()) do
		count += 1
	end
	if count < Config.Game.Server.MinPlayersForBlackBox then
		log:info(`skipping Black Box: {count} players, need {Config.Game.Server.MinPlayersForBlackBox}`)
		return
	end

	local loot = Registry.get("LootService")
	local position = pickSpawnPosition()
	local stack = Inventory.makeStack(BLACK_BOX_ID, 1)
	if not stack then
		return
	end

	loot:CreateDropBag(position, { stack }, Config.Game.Cycle.BlackoutDuration, "THE BLACK BOX")

	active = true
	holder = nil
	spawnedAt = os.clock()
	nextTrackAt = os.clock() + TRACK_INTERVAL

	local district = Config.Districts.atPosition(position)
	announce(
		"THE BLACK BOX HAS SPAWNED",
		`Somewhere in {district and district.name or "the city"}. One exists. `
			.. `Whoever extracts it names their price.`,
		18
	)
	Net.fireAll(Remotes.ToClient.BLACK_BOX, {
		state = "spawned",
		district = district and district.id or nil,
		position = { position.X, position.Y, position.Z },
	})

	log:info(`Black Box spawned in {district and district.id or "?"}`)
end

function BlackBoxService:End(reason: string)
	if not active then
		return
	end
	active = false
	holder = nil
	Net.fireAll(Remotes.ToClient.BLACK_BOX, { state = "ended", reason = reason })
	log:info(`Black Box event ended: {reason}`)
end

-- ---------------------------------------------------------------------------

function BlackBoxService:Step()
	if not active then
		return
	end

	local now = os.clock()
	local current = findHolder()

	if current ~= holder then
		if current then
			holder = current
			local playerService = Registry.get("PlayerService")
			local state = playerService:GetState(current)
			local district = state and state.districtId and Config.Districts.ById[state.districtId]
			announce(
				"SOMEBODY HAS THE BLACK BOX",
				`{current.DisplayName} is carrying it through {district and district.name or "the city"}. `
					.. `It weighs 18 kilos. They are not moving fast.`,
				12
			)
			Net.fire(current, Remotes.ToClient.NOTIFY, {
				kind = "rare",
				title = "YOU HAVE THE BLACK BOX",
				body = "Every player on this server just found out. Get to an exit.",
				duration = 14,
			})
		elseif holder then
			-- They lost it: died, dropped it, or stashed it in a boot.
			local playerService = Registry.get("PlayerService")
			local root = playerService:GetRootPart(holder)
			local district = root and Config.Districts.atPosition(root.Position)
			announce(
				"THE BLACK BOX IS LOOSE",
				`{holder.DisplayName} lost it{district and ` in {district.name}` or ""}. It is on the ground.`,
				12
			)
			holder = nil
		end
	end

	-- Periodic position broadcast, so the whole server can converge on it.
	if now >= nextTrackAt then
		nextTrackAt = now + TRACK_INTERVAL
		if holder then
			local playerService = Registry.get("PlayerService")
			local state = playerService:GetState(holder)
			local district = state and state.districtId and Config.Districts.ById[state.districtId]
			Net.fireAll(Remotes.ToClient.BLACK_BOX, {
				state = "tracking",
				holder = holder.DisplayName,
				district = state and state.districtId or nil,
				districtName = district and district.name or nil,
			})
		end
	end
end

function BlackBoxService:Init() end

function BlackBoxService:Start()
	local cycle = Registry.get("CycleService")
	local extraction = Registry.get("ExtractionService")
	local data = Registry.get("DataService")

	cycle.PhaseChanged:Connect(function(phase: string)
		if phase == "blackout" then
			task.delay(90, function()
				if cycle:IsBlackout() then
					BlackBoxService:Spawn()
				end
			end)
		elseif active and phase == "dawn" then
			BlackBoxService:End("The grid came back. It went quiet again.")
		end
	end)

	-- Extracting it is the single biggest payday in the game.
	extraction.ExtractionStarted:Connect(function(player: Player)
		local playerService = Registry.get("PlayerService")
		local state = playerService:GetState(player)
		if not state or not Inventory.has(state.bag.slots, BLACK_BOX_ID, 1) then
			return
		end
		announce(
			"THEY ARE EXTRACTING THE BLACK BOX",
			`{player.DisplayName} is on a pad with it right now. You have seconds.`,
			10
		)
	end)

	extraction.Extracted:Connect(function(player: Player)
		if not active then
			return
		end
		local profile = data:Get(player)
		if not profile then
			return
		end
		-- Did the box actually make it into the stash?
		local carried = false
		for _, stack in ipairs(profile.hideout.stash) do
			if stack.id == BLACK_BOX_ID then
				carried = true
				break
			end
		end
		if not carried then
			return
		end

		data:Update(player, function(saved)
			saved.bank += REWARD_CASH
			saved.lifetimeEarned += REWARD_CASH
			saved.stats.blackBoxes += 1
			saved.cosmeticsOwned["cs_wp_blackbox"] = true
		end)
		data:Flush(player)
		data:Sync(player)

		announce(
			"THE BLACK BOX IS GONE",
			`{player.DisplayName} extracted it and walked away with {Format.money(REWARD_CASH)}.`,
			20
		)
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "rare",
			title = "RECOVERED",
			body = `{Format.money(REWARD_CASH)} and the "Recovered" weapon skin. Nobody else got it tonight.`,
			duration = 16,
		})

		BlackBoxService:End(`{player.DisplayName} extracted it.`)
	end)

	Players.PlayerRemoving:Connect(function(player)
		if holder == player then
			holder = nil
		end
	end)
end

return BlackBoxService
