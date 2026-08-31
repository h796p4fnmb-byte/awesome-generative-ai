--!strict
--[[
	Vehicles — chassis definitions.

	Vehicles are generated from these numbers at runtime (see World/VehicleKit),
	so adding a new car is a config entry, not a modelling job. Fuel capacity
	and burn rate are the real balance levers: a fast car with a small tank is
	a decision, not an upgrade.
]]

export type VehicleClass = "bike" | "car" | "suv" | "van" | "truck" | "armored" | "police"

export type Vehicle = {
	id: string,
	name: string,
	class: VehicleClass,
	desc: string,

	-- performance
	topSpeed: number, -- studs/sec
	acceleration: number, -- torque scalar
	handling: number, -- max steer angle, degrees
	mass: number, -- affects ramming and stopping distance

	-- resources
	fuelCapacity: number, -- litres
	fuelBurn: number, -- multiplier on Game.Vehicle burn rates
	health: number,
	armor: number, -- fraction of bullet damage ignored

	-- storage & crew
	seats: number,
	trunkSlots: number,

	-- economy
	price: number, -- from a dealer, when one is open
	partsToRepair: number, -- repair kits needed from a wreck
	spawnWeight: number, -- how often it appears as an abandoned wreck
	districts: { string }, -- where it can spawn abandoned

	-- generation
	bodySize: Vector3,
	wheelRadius: number,
	color: Color3,
}

local definitions: { Vehicle } = {
	{
		id = "veh_dirtbike",
		name = "Dirt Bike",
		class = "bike",
		desc = "Fits through the gaps. Offers nothing when someone shoots at you.",
		topSpeed = 96, acceleration = 5200, handling = 38, mass = 220,
		fuelCapacity = 12, fuelBurn = 0.55, health = 180, armor = 0,
		seats = 1, trunkSlots = 2,
		price = 14000, partsToRepair = 1, spawnWeight = 18,
		districts = { "suburbs", "industrial", "downtown" },
		bodySize = Vector3.new(2.4, 2.0, 6.0), wheelRadius = 1.5,
		color = Color3.fromRGB(180, 70, 40),
	},
	{
		id = "veh_sedan",
		name = "City Sedan",
		class = "car",
		desc = "The most common thing on any street. Nobody looks twice.",
		topSpeed = 78, acceleration = 6800, handling = 30, mass = 1400,
		fuelCapacity = 45, fuelBurn = 1.0, health = 420, armor = 0.05,
		seats = 4, trunkSlots = 8,
		price = 22000, partsToRepair = 2, spawnWeight = 30,
		districts = { "suburbs", "downtown", "industrial" },
		bodySize = Vector3.new(6.4, 3.4, 14.5), wheelRadius = 1.8,
		color = Color3.fromRGB(150, 155, 160),
	},
	{
		id = "veh_muscle",
		name = "Muscle Car",
		class = "car",
		desc = "Fast, loud, and every NPC in the district hears you coming.",
		topSpeed = 118, acceleration = 9800, handling = 26, mass = 1650,
		fuelCapacity = 50, fuelBurn = 1.6, health = 450, armor = 0.05,
		seats = 2, trunkSlots = 6,
		price = 68000, partsToRepair = 3, spawnWeight = 8,
		districts = { "downtown", "suburbs" },
		bodySize = Vector3.new(6.8, 3.2, 15.6), wheelRadius = 1.9,
		color = Color3.fromRGB(120, 30, 34),
	},
	{
		id = "veh_suv",
		name = "Armoured SUV",
		class = "suv",
		desc = "Heavy doors. The reason crews survive the drive home.",
		topSpeed = 84, acceleration = 8200, handling = 27, mass = 2400,
		fuelCapacity = 70, fuelBurn = 1.5, health = 720, armor = 0.28,
		seats = 5, trunkSlots = 12,
		price = 145000, partsToRepair = 4, spawnWeight = 6,
		districts = { "downtown", "military" },
		bodySize = Vector3.new(7.4, 4.6, 16.0), wheelRadius = 2.2,
		color = Color3.fromRGB(38, 40, 44),
	},
	{
		id = "veh_van",
		name = "Panel Van",
		class = "van",
		desc = "Slow, thirsty, and the only thing that fits a full crew's haul.",
		topSpeed = 68, acceleration = 6000, handling = 22, mass = 2600,
		fuelCapacity = 80, fuelBurn = 1.4, health = 600, armor = 0.1,
		seats = 3, trunkSlots = 20,
		price = 52000, partsToRepair = 3, spawnWeight = 14,
		districts = { "industrial", "suburbs", "downtown" },
		bodySize = Vector3.new(7.0, 6.0, 17.5), wheelRadius = 2.0,
		color = Color3.fromRGB(210, 210, 205),
	},
	{
		id = "veh_pickup",
		name = "Work Truck",
		class = "truck",
		desc = "Will go anywhere. Will not go there quickly.",
		topSpeed = 72, acceleration = 7400, handling = 25, mass = 2800,
		fuelCapacity = 75, fuelBurn = 1.35, health = 680, armor = 0.12,
		seats = 3, trunkSlots = 14,
		price = 46000, partsToRepair = 3, spawnWeight = 16,
		districts = { "industrial", "suburbs", "military" },
		bodySize = Vector3.new(7.2, 5.0, 17.0), wheelRadius = 2.3,
		color = Color3.fromRGB(74, 90, 70),
	},
	{
		id = "veh_police",
		name = "Patrol Cruiser",
		class = "police",
		desc = "Sirens still work. Using them is a choice.",
		topSpeed = 104, acceleration = 8800, handling = 31, mass = 1700,
		fuelCapacity = 60, fuelBurn = 1.25, health = 520, armor = 0.15,
		seats = 4, trunkSlots = 8,
		price = 98000, partsToRepair = 3, spawnWeight = 5,
		districts = { "downtown", "suburbs" },
		bodySize = Vector3.new(6.6, 3.6, 15.2), wheelRadius = 1.9,
		color = Color3.fromRGB(226, 226, 230),
	},
	{
		id = "veh_apc",
		name = "Delta APC",
		class = "armored",
		desc = "Eight tonnes of nobody-argues. Drinks fuel like it is free.",
		topSpeed = 62, acceleration = 11000, handling = 18, mass = 5200,
		fuelCapacity = 120, fuelBurn = 2.4, health = 1600, armor = 0.55,
		seats = 6, trunkSlots = 16,
		price = 480000, partsToRepair = 6, spawnWeight = 2,
		districts = { "military" },
		bodySize = Vector3.new(9.0, 6.4, 20.0), wheelRadius = 2.8,
		color = Color3.fromRGB(72, 78, 58),
	},
}

local Vehicles = {}
Vehicles.List = definitions

Vehicles.ById = {} :: { [string]: Vehicle }
for _, vehicle in ipairs(definitions) do
	Vehicles.ById[vehicle.id] = vehicle
end

function Vehicles.get(id: string): Vehicle?
	return Vehicles.ById[id]
end

--- Weighted spawn table for abandoned wrecks in a district.
function Vehicles.spawnTableFor(districtId: string): { { weight: number, value: string } }
	local out = {}
	for _, vehicle in ipairs(definitions) do
		if table.find(vehicle.districts, districtId) then
			table.insert(out, { weight = vehicle.spawnWeight, value = vehicle.id })
		end
	end
	return out
end

return Vehicles
