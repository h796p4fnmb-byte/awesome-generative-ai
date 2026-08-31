--!strict
--[[
	Types — the shapes that cross the network or get written to a DataStore.

	Keeping them in one place means the client, the server and the save file
	cannot drift apart silently: if a field changes here, every consumer stops
	type-checking until it is updated.
]]

--- One inventory slot. `uid` is unique per physical item so a specific gun
--- keeps its durability and skin as it moves bag -> ground -> another player.
export type Stack = {
	id: string, -- Items id
	count: number,
	uid: string?, -- unique instance id, for non-stackables
	durability: number?, -- 0..1, weapons and armour
	skin: string?, -- cosmetic id
	ammo: number?, -- rounds currently in the magazine
}

export type Bag = {
	slots: { Stack },
	cash: number, -- un-banked cash, at risk on death
}

export type HideoutState = {
	tier: number,
	decorations: { { id: string, cf: { number } } },
	stash: { Stack },
	placedAt: { number }?, -- world position of this player's plot
	raidedAt: number?,
}

export type CrewRank = "leader" | "officer" | "member"

export type CrewMember = {
	userId: number,
	name: string,
	rank: CrewRank,
	joinedAt: number,
	contributed: number,
}

export type Crew = {
	id: string,
	name: string,
	tag: string, -- 2-4 characters, shown over member heads
	leaderId: number,
	members: { CrewMember },
	bank: number,
	xp: number,
	level: number,
	banner: { emblem: string, primary: { number }, secondary: { number }, motto: string? },
	territories: { string }, -- territory ids currently held
	createdAt: number,
}

export type MissionProgress = {
	id: string,
	acceptedAt: number,
	counters: { number }, -- one per objective
	complete: boolean,
}

export type Profile = {
	version: number,
	userId: number,

	-- wealth
	bank: number, -- safe money
	lifetimeEarned: number,

	-- character
	xp: number,
	perkRanks: { [string]: number },
	spentPerkPoints: number,

	-- persistent storage
	hideout: HideoutState,
	loadout: { [string]: Stack? }, -- equipped gear that survives death

	-- social
	crewId: string?,
	reputation: { [string]: number },

	-- meta
	clues: { [string]: boolean },
	cosmeticsOwned: { [string]: boolean },
	cosmeticsEquipped: { [string]: string },
	missions: { active: { MissionProgress }, completed: { [string]: number }, dailyRoll: { string }, dailyRolledAt: number },
	vehiclesOwned: { { id: string, plate: string, fuel: number, health: number, skin: string? } },
	entitlements: { [string]: boolean }, -- gamepasses / subscription flags

	-- lifetime statistics, shown on the profile screen and used for unlocks
	stats: {
		extractions: number,
		extractedValue: number,
		bestExtraction: number,
		deaths: number,
		playerKills: number,
		npcKills: number,
		nightsSurvived: number,
		blackoutsSurvived: number,
		blackBoxes: number,
		cluesFound: number,
		distanceDriven: number,
		playTime: number,
	},

	firstJoin: number,
	lastSeen: number,
}

--- Phase of the round clock.
export type Phase = "day" | "dusk" | "night" | "dawn" | "blackout"

export type PhaseState = {
	phase: Phase,
	day: number,
	startedAt: number, -- os.clock() on the server
	duration: number,
	nextBlackoutInDays: number,
}

--- A container in the world that can be searched.
export type Container = {
	id: string,
	districtId: string,
	lootTableId: string,
	position: Vector3,
	locked: boolean,
	searchedBy: { [number]: number }, -- userId -> timestamp
	contents: { Stack },
	refreshAt: number,
}

export type ExtractionPoint = {
	id: string,
	name: string,
	districtId: string,
	position: Vector3,
	radius: number,
	openDuringBlackout: boolean,
}

export type DamageInfo = {
	amount: number,
	attackerUserId: number?,
	attackerName: string?,
	weaponId: string?,
	headshot: boolean,
	distance: number,
}

return {}
