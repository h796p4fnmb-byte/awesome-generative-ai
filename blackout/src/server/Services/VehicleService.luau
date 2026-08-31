--!strict
--[[
	VehicleService — cars, and the fuel that makes them a decision.

	A vehicle is the difference between "I found something valuable in Downtown"
	and "I got it home". It is also the loudest thing you can be sitting in:
	an engine at night generates more presence than a flashlight.

	Fuel is the balance lever the whole system rests on. Every tank is finite,
	jerry cans are heavy, and at some point every player has the thought the
	design is aiming for: do I burn my last twenty litres getting out tonight,
	or save it for tomorrow?
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Rng = require(Blackout.Lib.Rng)
local Trove = require(Blackout.Lib.Trove)
local Types = require(Blackout.Types)

local Registry = require(script.Parent.Parent.Registry)
local VehicleKit = require(script.Parent.Parent.World.VehicleKit)

local log = Log.new("VehicleService")

local Vehicles = Config.Vehicles
local GameConfig = Config.Game

local VehicleService = {
	Name = "VehicleService",
	Priority = 50,
}

type Live = {
	plate: string,
	definitionId: string,
	handle: VehicleKit.Handle,
	fuel: number,
	condition: number, -- repair kits still needed; 0 = driveable
	locked: boolean,
	ownerUserId: number?,
	trunk: { Types.Stack },
	lastUsedAt: number,
	headlights: boolean,
	trove: any,
}

local live: { [string]: Live } = {}
local plateCounter = 0
local rng = Rng.new()

-- ---------------------------------------------------------------------------

local function vehicleFolder(): Folder
	local existing = workspace:FindFirstChild("Vehicles")
	if existing then
		return existing :: Folder
	end
	local folder = Instance.new("Folder")
	folder.Name = "Vehicles"
	folder.Parent = workspace
	return folder
end

local function newPlate(): string
	plateCounter += 1
	return string.format("%s%03d", string.char(rng:int(65, 90)), plateCounter % 1000)
end

local function activeCount(): number
	local count = 0
	for _ in pairs(live) do
		count += 1
	end
	return count
end

--- Spawns one vehicle. `abandoned` vehicles start broken and dry, which is
--- what makes a working car worth something.
function VehicleService:Spawn(definitionId: string, cframe: CFrame, abandoned: boolean, ownerUserId: number?): string?
	if activeCount() >= GameConfig.Vehicle.MaxActivePerServer then
		return nil
	end
	local definition = Vehicles.get(definitionId)
	if not definition then
		return nil
	end

	local plate = newPlate()
	local handle = VehicleKit.create(definitionId, cframe, plate, definition)
	if not handle then
		return nil
	end

	handle.model.Parent = vehicleFolder()

	local trove = Trove.new()
	trove:Add(handle.model)

	local entry: Live = {
		plate = plate,
		definitionId = definitionId,
		handle = handle,
		fuel = abandoned and rng:number(0, definition.fuelCapacity * 0.25) or definition.fuelCapacity,
		condition = abandoned and rng:int(1, definition.partsToRepair) or 0,
		locked = abandoned and rng:chance(0.55) or false,
		ownerUserId = ownerUserId,
		trunk = {},
		lastUsedAt = os.clock(),
		headlights = false,
		trove = trove,
	}
	live[plate] = entry

	handle.model:SetAttribute("Fuel", entry.fuel)
	handle.model:SetAttribute("Condition", entry.condition)
	handle.model:SetAttribute("Locked", entry.locked)

	-- Sitting down is how you claim a car; the seat itself is the interaction.
	trove:Connect(handle.seat:GetPropertyChangedSignal("Occupant"), function()
		local occupant = handle.seat.Occupant
		if not occupant then
			return
		end
		local character = occupant.Parent
		local player = character and Players:GetPlayerFromCharacter(character)
		if not player then
			return
		end
		VehicleService:OnEnter(player, entry)
	end)

	return plate
end

-- ---------------------------------------------------------------------------

function VehicleService:OnEnter(player: Player, entry: Live)
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	if state then
		state.vehiclePlate = entry.plate
	end
	entry.lastUsedAt = os.clock()

	local definition = entry.handle.definition

	if entry.locked and entry.ownerUserId ~= player.UserId then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "Locked",
			body = "Hotwire it. It takes seven seconds and makes noise.",
		})
	elseif entry.condition > 0 then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "This engine is finished",
			body = `Needs {entry.condition} repair kit(s).`,
		})
	elseif entry.fuel <= 0 then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "Empty tank",
			body = "Find a jerry can.",
		})
	end

	Net.fire(player, Remotes.ToClient.VEHICLE_SYNC, {
		plate = entry.plate,
		name = definition.name,
		fuel = entry.fuel,
		fuelCapacity = definition.fuelCapacity,
		condition = entry.condition,
		locked = entry.locked and entry.ownerUserId ~= player.UserId,
		headlights = entry.headlights,
		trunkSlots = definition.trunkSlots,
	})
end

--- Hotwire / repair / refuel / lock / lights, all validated server-side.
function VehicleService:Action(player: Player, plate: string, action: string)
	local entry = live[plate]
	if not entry then
		return
	end

	local playerService = Registry.get("PlayerService")
	local inventory = Registry.get("InventoryService")
	local root = playerService:GetRootPart(player)
	if not root or (root.Position - entry.handle.body.Position).Magnitude > 22 then
		return
	end

	if action == "hotwire" then
		if not entry.locked then
			return
		end
		local hasRig = inventory:BagHas(player, "tl_hotwire", 1)
		local duration = GameConfig.Vehicle.HotwireTime * (hasRig and 0.5 or 1)

		playerService:AddPresence(player, 30)
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "info",
			title = "Hotwiring",
			body = `{math.floor(duration)} seconds. Stay put.`,
		})

		task.delay(duration, function()
			local stillClose = playerService:GetRootPart(player)
			if not stillClose or (stillClose.Position - entry.handle.body.Position).Magnitude > 22 then
				return
			end
			entry.locked = false
			entry.ownerUserId = player.UserId
			entry.handle.model:SetAttribute("Locked", false)
			Net.fire(player, Remotes.ToClient.NOTIFY, {
				kind = "good",
				title = "It's yours now",
				body = entry.handle.definition.name,
			})
		end)
	elseif action == "repair" then
		if entry.condition <= 0 then
			return
		end
		if inventory:RemoveFromBag(player, "tl_repairkit", 1) < 1 then
			Net.fire(player, Remotes.ToClient.NOTIFY, {
				kind = "warn",
				title = "No repair kit",
				body = "Warehouses and garages have them.",
			})
			return
		end
		entry.condition -= 1
		entry.handle.model:SetAttribute("Condition", entry.condition)
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = entry.condition <= 0 and "good" or "info",
			title = entry.condition <= 0 and "Engine turns over" or "Progress",
			body = entry.condition <= 0 and "" or `{entry.condition} kit(s) to go.`,
		})
	elseif action == "lights" then
		entry.headlights = not entry.headlights
		VehicleKit.setHeadlights(entry.handle, entry.headlights)
	elseif action == "lock" then
		if entry.ownerUserId == player.UserId then
			entry.locked = not entry.locked
			entry.handle.model:SetAttribute("Locked", entry.locked)
		end
	end
end

--- Called by InventoryService when a jerry can is used. Returns false if there
--- is no vehicle in reach, so the can is not wasted.
function VehicleService:RefuelNearby(player: Player, litres: number): boolean
	local playerService = Registry.get("PlayerService")
	local root = playerService:GetRootPart(player)
	if not root then
		return false
	end

	for _, entry in pairs(live) do
		if (root.Position - entry.handle.body.Position).Magnitude < 20 then
			local capacity = entry.handle.definition.fuelCapacity
			entry.fuel = math.min(capacity, entry.fuel + litres)
			entry.handle.model:SetAttribute("Fuel", entry.fuel)
			Net.fire(player, Remotes.ToClient.NOTIFY, {
				kind = "good",
				title = "Fuelled",
				body = `{math.floor(entry.fuel)}/{capacity} litres`,
			})
			return true
		end
	end
	return false
end

function VehicleService:GetTrunk(plate: string): { Types.Stack }?
	local entry = live[plate]
	return entry and entry.trunk or nil
end

-- ---------------------------------------------------------------------------

function VehicleService:Step(deltaTime: number)
	local playerService = Registry.get("PlayerService")
	local now = os.clock()

	for plate, entry in pairs(live) do
		local handle = entry.handle
		local seat = handle.seat
		local occupant = seat.Occupant
		local driveable = entry.condition <= 0 and entry.fuel > 0 and not entry.locked

		if occupant then
			entry.lastUsedAt = now
			local throttle = seat.ThrottleFloat
			local steer = seat.SteerFloat

			VehicleKit.applyInput(handle, throttle, steer, driveable)

			-- Fuel burn, and the presence an engine generates.
			if driveable then
				local perkFactor = 1
				local player = Players:GetPlayerFromCharacter(occupant.Parent)
				if player then
					local state = playerService:GetState(player)
					if state then
						perkFactor = 1 + (state.perkStats.fuelBurn or 0)
					end
				end

				local burn = (math.abs(throttle) > 0.05)
						and GameConfig.Vehicle.FuelBurnPerSecondDriving
					or GameConfig.Vehicle.FuelBurnPerSecondIdle
				burn *= handle.definition.fuelBurn * perkFactor * deltaTime
				entry.fuel = math.max(0, entry.fuel - burn)

				if player then
					playerService:AddPresence(
						player,
						GameConfig.Presence.VehicleEngine * deltaTime * math.max(math.abs(throttle), 0.2)
					)
					local data = Registry.find("DataService")
					if data and math.abs(throttle) > 0.05 then
						local speed = handle.body.AssemblyLinearVelocity.Magnitude
						data:Update(player, function(profile)
							profile.stats.distanceDriven += speed * deltaTime
						end)
					end
				end

				if entry.fuel <= 0 then
					handle.model:SetAttribute("Fuel", 0)
					if player then
						Net.fire(player, Remotes.ToClient.NOTIFY, {
							kind = "bad",
							title = "Out of fuel",
							body = "You are walking from here.",
						})
					end
				end
			end
		else
			VehicleKit.applyInput(handle, 0, 0, false)

			-- Retire cars nobody has touched, to keep the physics budget sane.
			if now - entry.lastUsedAt > GameConfig.Vehicle.DespawnUnusedAfter and not entry.ownerUserId then
				entry.trove:Destroy()
				live[plate] = nil
			end
		end
	end
end

function VehicleService:Init()
	Net.on(Remotes.ToServer.VEHICLE_ACTION, function(player: Player, plate: any, action: any)
		if typeof(plate) == "string" and typeof(action) == "string" then
			VehicleService:Action(player, plate, action)
		end
	end)
	Net.setLimit(Remotes.ToServer.VEHICLE_ACTION, 4, 8)
end

function VehicleService:Start()
	local world = Registry.get("WorldService")
	local loot = Registry.get("LootService")

	-- Seed the streets with abandoned vehicles.
	local nodes = world:GetVehicleNodes()
	local spawned = 0
	for _, node in ipairs(nodes) do
		if spawned >= GameConfig.Vehicle.MaxActivePerServer then
			break
		end
		if rng:chance(GameConfig.Vehicle.AbandonedSpawnChancePerNode) then
			local table_ = Vehicles.spawnTableFor(node.districtId)
			if #table_ > 0 then
				local plate = VehicleService:Spawn(rng:weighted(table_), node.cframe + Vector3.new(0, 3, 0), true, nil)
				if plate then
					spawned += 1
				end
			end
		end
	end
	log:info(`{spawned} abandoned vehicles placed`)

	-- Boots are lootable by anyone: a parked car full of loot is an invitation.
	local function bindTrunk(prompt: Instance)
		(prompt :: ProximityPrompt).Triggered:Connect(function(player)
			local model = prompt:FindFirstAncestorOfClass("Model")
			local plate = model and model:GetAttribute("Plate")
			if typeof(plate) ~= "string" then
				return
			end
			local entry = live[plate]
			if not entry then
				return
			end
			local containerId = loot:CreateDropBag(
				(prompt.Parent :: BasePart).Position,
				entry.trunk,
				20,
				`{entry.handle.definition.name} boot`
			)
			loot:Open(player, containerId)
		end)
	end

	for _, prompt in ipairs(CollectionService:GetTagged("TrunkPrompt")) do
		bindTrunk(prompt)
	end
	CollectionService:GetInstanceAddedSignal("TrunkPrompt"):Connect(bindTrunk)
end

return VehicleService
