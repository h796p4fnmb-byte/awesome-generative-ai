--!strict
--[[
	Weapons — ballistic stats, keyed by the item id from Items.luau.

	The design rule for BLACKOUT combat: fights are short, ammo is scarce, and
	noise is a cost. Every gun is loud enough to be heard across a district
	(see Game.Presence.Gunshot), so pulling the trigger is always a decision
	about who else is listening, not just about the person in front of you.
]]

export type Weapon = {
	id: string, -- matches Items id
	slot: "primary" | "secondary" | "melee",
	damage: number,
	rpm: number, -- rounds per minute
	magazine: number,
	reload: number, -- seconds
	spread: number, -- degrees of cone at rest
	spreadMoving: number,
	recoil: number, -- vertical kick per shot, degrees
	range: number, -- studs before damage falloff starts
	falloff: number, -- fraction of damage at max range
	ammo: string?, -- item id consumed, nil for melee
	automatic: boolean,
	pellets: number, -- >1 for shotguns
	suppressed: boolean,
	swing: number?, -- melee swing time
	reach: number?, -- melee reach in studs
	armorPierce: number, -- 0..1 fraction ignoring armour
}

local definitions: { Weapon } = {
	-- melee: silent, and the only weapon that never runs out
	{ id = "wp_pipe", slot = "melee", damage = 32, rpm = 70, magazine = 0, reload = 0,
		spread = 0, spreadMoving = 0, recoil = 0, range = 0, falloff = 1, ammo = nil,
		automatic = false, pellets = 1, suppressed = true, swing = 0.85, reach = 7, armorPierce = 0.1 },
	{ id = "wp_crowbar", slot = "melee", damage = 40, rpm = 62, magazine = 0, reload = 0,
		spread = 0, spreadMoving = 0, recoil = 0, range = 0, falloff = 1, ammo = nil,
		automatic = false, pellets = 1, suppressed = true, swing = 0.95, reach = 7.5, armorPierce = 0.15 },
	{ id = "wp_machete", slot = "melee", damage = 55, rpm = 80, magazine = 0, reload = 0,
		spread = 0, spreadMoving = 0, recoil = 0, range = 0, falloff = 1, ammo = nil,
		automatic = false, pellets = 1, suppressed = true, swing = 0.7, reach = 8, armorPierce = 0.25 },

	-- sidearms
	{ id = "wp_pistol9", slot = "secondary", damage = 24, rpm = 340, magazine = 15, reload = 1.9,
		spread = 1.1, spreadMoving = 2.6, recoil = 0.9, range = 110, falloff = 0.55, ammo = "am_pistol",
		automatic = false, pellets = 1, suppressed = false, armorPierce = 0.1 },
	{ id = "wp_revolver", slot = "secondary", damage = 62, rpm = 140, magazine = 6, reload = 3.2,
		spread = 1.4, spreadMoving = 3.4, recoil = 3.1, range = 140, falloff = 0.7, ammo = "am_magnum",
		automatic = false, pellets = 1, suppressed = false, armorPierce = 0.35 },

	-- primaries
	{ id = "wp_smg", slot = "primary", damage = 21, rpm = 780, magazine = 32, reload = 2.4,
		spread = 1.8, spreadMoving = 3.2, recoil = 0.7, range = 90, falloff = 0.4, ammo = "am_pistol",
		automatic = true, pellets = 1, suppressed = false, armorPierce = 0.05 },
	{ id = "wp_shotgun", slot = "primary", damage = 13, rpm = 75, magazine = 6, reload = 4.0,
		spread = 4.5, spreadMoving = 6.0, recoil = 4.2, range = 45, falloff = 0.25, ammo = "am_shell",
		automatic = false, pellets = 8, suppressed = false, armorPierce = 0.05 },
	{ id = "wp_ar", slot = "primary", damage = 29, rpm = 620, magazine = 30, reload = 2.7,
		spread = 1.3, spreadMoving = 3.0, recoil = 1.3, range = 220, falloff = 0.6, ammo = "am_rifle",
		automatic = true, pellets = 1, suppressed = false, armorPierce = 0.2 },
	{ id = "wp_dmr", slot = "primary", damage = 68, rpm = 240, magazine = 20, reload = 3.1,
		spread = 0.35, spreadMoving = 3.8, recoil = 2.8, range = 420, falloff = 0.85, ammo = "am_762",
		automatic = false, pellets = 1, suppressed = false, armorPierce = 0.45 },
	{ id = "wp_lmg", slot = "primary", damage = 27, rpm = 700, magazine = 100, reload = 6.5,
		spread = 2.6, spreadMoving = 5.5, recoil = 1.6, range = 260, falloff = 0.55, ammo = "am_762",
		automatic = true, pellets = 1, suppressed = false, armorPierce = 0.3 },

	-- the one gun that changes how night feels: quiet, and it should be rare
	{ id = "wp_prototype", slot = "primary", damage = 46, rpm = 450, magazine = 24, reload = 2.2,
		spread = 0.6, spreadMoving = 1.6, recoil = 0.5, range = 300, falloff = 0.8, ammo = "am_arc",
		automatic = true, pellets = 1, suppressed = true, armorPierce = 0.6 },
}

local Weapons = {}
Weapons.List = definitions

Weapons.ById = {} :: { [string]: Weapon }
for _, weapon in ipairs(definitions) do
	Weapons.ById[weapon.id] = weapon
end

function Weapons.get(id: string): Weapon?
	return Weapons.ById[id]
end

function Weapons.isWeapon(id: string): boolean
	return Weapons.ById[id] ~= nil
end

--- Seconds between shots.
function Weapons.fireInterval(weapon: Weapon): number
	return 60 / math.max(1, weapon.rpm)
end

--- Damage at `distance`, applying linear falloff past `range` out to 2x range.
function Weapons.damageAtRange(weapon: Weapon, distance: number): number
	if distance <= weapon.range then
		return weapon.damage
	end
	local over = math.clamp((distance - weapon.range) / weapon.range, 0, 1)
	return weapon.damage * (1 - over * (1 - weapon.falloff))
end

return Weapons
