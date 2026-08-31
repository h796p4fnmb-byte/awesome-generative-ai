--!strict
--[[
	WorldService — owns the generated city and the state of the power grid.

	It is the only service that touches world geometry. Everything else asks it
	questions ("what district is this position in?", "is this inside the safe
	zone?") or tells it to change state ("cut power to Downtown").
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Signal = require(Blackout.Lib.Signal)

local CityGenerator = require(script.Parent.Parent.World.CityGenerator)

local log = Log.new("WorldService")

local WorldService = {
	Name = "WorldService",
	Priority = 15,
}

WorldService.PowerChanged = Signal.new()

local manifest: CityGenerator.Manifest = nil :: any
local containersById: { [string]: CityGenerator.ContainerRecord } = {}
local extractionById: { [string]: any } = {}
local powerByDistrict: { [string]: boolean } = {}
local seed = 0

-- ---------------------------------------------------------------------------

--- Toggling every light in a district in one frame causes a visible hitch on
--- a busy server, so lights are switched in slices across several frames.
local function setLightsEnabled(districtId: string?, enabled: boolean)
	local lights = CollectionService:GetTagged("GridLight")
	local processed = 0

	for _, model in ipairs(lights) do
		if not model:IsDescendantOf(workspace) then
			continue
		end
		local matches = districtId == nil
		if not matches then
			local district = Config.Districts.atPosition(model:GetPivot().Position)
			matches = district ~= nil and district.id == districtId
		end
		if matches then
			local lamp = model:FindFirstChild("Lamp") :: BasePart?
			if lamp then
				local light = lamp:FindFirstChildOfClass("PointLight")
				if light then
					light.Enabled = enabled
				end
				lamp.Material = enabled and Enum.Material.Neon or Enum.Material.SmoothPlastic
				lamp.Color = enabled and Color3.fromRGB(240, 226, 186) or Color3.fromRGB(60, 58, 54)
			end
			processed += 1
			if processed % 40 == 0 then
				task.wait()
			end
		end
	end
end

local function setWindowsLit(lit: boolean)
	local windows = CollectionService:GetTagged("GridWindow")
	for index, window in ipairs(windows) do
		if window:IsA("BasePart") then
			window.Material = lit and Enum.Material.Neon or Enum.Material.Glass
			window.Color = lit and Color3.fromRGB(224, 208, 150) or Color3.fromRGB(24, 26, 32)
		end
		if index % 80 == 0 then
			task.wait()
		end
	end
end

-- ---------------------------------------------------------------------------
-- queries
-- ---------------------------------------------------------------------------

function WorldService:GetManifest(): CityGenerator.Manifest
	return manifest
end

function WorldService:GetSeed(): number
	return seed
end

function WorldService:GetContainer(containerId: string): CityGenerator.ContainerRecord?
	return containersById[containerId]
end

function WorldService:GetContainers(): { CityGenerator.ContainerRecord }
	return manifest.containers
end

function WorldService:GetExtractionPoint(pointId: string): any
	return extractionById[pointId]
end

function WorldService:GetExtractionPoints(): { any }
	return manifest.extractionPoints
end

function WorldService:GetVehicleNodes(): { any }
	return manifest.vehicleNodes
end

function WorldService:GetNpcSpawns(districtId: string): { Vector3 }
	return manifest.npcSpawns[districtId] or {}
end

function WorldService:DistrictAt(position: Vector3)
	return Config.Districts.atPosition(position)
end

--- The safe zone is the one place PvP and NPCs cannot reach the player, and
--- it closes entirely during a Total Blackout.
function WorldService:IsInSafeZone(position: Vector3): boolean
	local zone = manifest.safeZone
	if zone.radius <= 0 then
		return false
	end
	local flat = Vector3.new(position.X - zone.position.X, 0, position.Z - zone.position.Z)
	return flat.Magnitude <= zone.radius
end

function WorldService:GetSafeZone()
	return manifest.safeZone
end

--- A spawn point inside the safe zone, chosen round-robin so a full server
--- does not stack twelve players on one pad.
local spawnCursor = 0
function WorldService:GetSpawnCFrame(): CFrame
	local points = manifest.spawnPoints
	if #points == 0 then
		return CFrame.new(0, 20, 0)
	end
	spawnCursor = spawnCursor % #points + 1
	return points[spawnCursor] * CFrame.new(math.random(-4, 4), 0, math.random(-4, 4))
end

function WorldService:GetHideoutPlot(index: number): CFrame?
	return manifest.hideoutPlots[index]
end

-- ---------------------------------------------------------------------------
-- power
-- ---------------------------------------------------------------------------

function WorldService:IsPowered(districtId: string): boolean
	return powerByDistrict[districtId] == true
end

--- Cuts or restores power to one district, or to the whole city with nil.
function WorldService:SetPower(districtId: string?, powered: boolean)
	if districtId then
		if powerByDistrict[districtId] == powered then
			return
		end
		powerByDistrict[districtId] = powered
	else
		local changed = false
		for _, district in ipairs(Config.Districts.List) do
			if powerByDistrict[district.id] ~= powered then
				powerByDistrict[district.id] = powered
				changed = true
			end
		end
		if not changed then
			return
		end
	end

	task.spawn(setLightsEnabled, districtId, powered)
	if districtId == nil then
		task.spawn(setWindowsLit, powered)
	end

	Net.fireAll(Remotes.ToClient.POWER_CHANGED, districtId, powered)
	WorldService.PowerChanged:Fire(districtId, powered)
	log:debug(`power {powered and "restored" or "cut"}: {districtId or "citywide"}`)
end

-- ---------------------------------------------------------------------------

function WorldService:Init()
	-- A private server can pin a seed by setting the attribute before start;
	-- otherwise the layout is random per server.
	local override = workspace:GetAttribute("WorldSeed")
	seed = typeof(override) == "number" and override or math.random(1, 2 ^ 31 - 1)

	Net.handle(Remotes.Request.GET_WORLD_SEED, function()
		if not manifest then
			return { seed = seed } -- city still generating; client retries
		end
		return {
			seed = seed,
			safeZone = { x = manifest.safeZone.position.X, z = manifest.safeZone.position.Z, r = manifest.safeZone.radius },
			extractionPoints = (function()
				local out = {}
				for _, point in ipairs(manifest.extractionPoints) do
					table.insert(out, {
						id = point.id,
						name = point.name,
						districtId = point.districtId,
						x = point.position.X,
						y = point.position.Y,
						z = point.position.Z,
					})
				end
				return out
			end)(),
		}
	end)
end

function WorldService:Start()
	manifest = CityGenerator.build(seed)

	for _, record in ipairs(manifest.containers) do
		containersById[record.id] = record
	end
	for _, point in ipairs(manifest.extractionPoints) do
		extractionById[point.id] = point
	end

	-- The city starts the round with power on. CycleService takes it away.
	for _, district in ipairs(Config.Districts.List) do
		powerByDistrict[district.id] = district.id ~= "underground"
	end

	workspace:SetAttribute("WorldSeed", seed)
	log:info(`world ready (seed {seed})`)
end

return WorldService
