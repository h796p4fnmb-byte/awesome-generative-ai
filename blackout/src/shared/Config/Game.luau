--!strict
--[[
	Game — global tunables.

	Everything a designer would want to move during a balance pass lives here
	rather than being buried in a service. Values are in studs, seconds and
	kilograms unless noted.
]]

return {
	Version = "0.1.0",

	Server = {
		TargetPlayers = 36, -- 30-40 per server; used for spawn/NPC budgeting
		MinPlayersForBlackBox = 12, -- below this the Black Box does not spawn
		AutosaveInterval = 120,
		LeaderboardRefresh = 60,
	},

	--- The round clock. One "day" is a full pass through these phases.
	Cycle = {
		DayDuration = 900, -- 15 minutes to loot, trade and prepare
		DuskDuration = 60, -- the siren window: "POWER FAILURE IN 60 SECONDS"
		NightDuration = 480, -- 8 minutes of darkness
		DawnDuration = 45, -- power comes back, safe zones re-open

		BlackoutEveryDays = 3, -- a TOTAL BLACKOUT replaces night every N days
		BlackoutDuration = 1200, -- 20 minutes, no safe zone, no respawn

		-- Lighting ClockTime targets per phase, tweened by the client.
		ClockTime = {
			Day = 13,
			Dusk = 17.6,
			Night = 0,
			Dawn = 6.2,
			Blackout = 0,
		},
	},

	--- Carrying capacity. Weight is the real constraint on greed: the best
	--- loot is heavy, and being heavy makes you slow.
	Inventory = {
		BagSlots = 24,
		BaseCarryWeight = 30,
		CarryWeightPerLevel = 0.6,
		OverweightSpeedPenalty = 0.45, -- fraction of walk speed lost when full
		StashSlotsBase = 40,
		StashSlotsPerHideoutTier = 20,
		MaxStackDefault = 20,
	},

	--- Movement. Slow, weighty movement makes darkness frightening; sprinting
	--- is the loud, fast option you pay for with stamina and noise.
	Movement = {
		WalkSpeed = 14,
		SprintSpeed = 22,
		CrouchSpeed = 7,
		JumpPower = 48,
		StaminaMax = 100,
		StaminaDrainSprint = 12, -- per second
		StaminaRegen = 9, -- per second when not sprinting
		StaminaRegenDelay = 1.2,
		StaminaPerJump = 8,
	},

	--- Presence is the heart of the night loop: light and sound are how the
	--- city finds you. Every value below feeds NPC aggro and Stalker targeting.
	Presence = {
		DecayPerSecond = 9,
		Max = 200,
		Flashlight = 26, -- per second while the beam is on
		Sprint = 13,
		Walk = 3,
		Crouch = 0.5,
		Gunshot = 65,
		SuppressedGunshot = 18,
		Melee = 10,
		VehicleEngine = 45,
		DoorBreach = 40,
		LootContainer = 12,
		ExtractionBeacon = 90, -- extracting is loud, and that is the point
		NightMultiplier = 1.35, -- sound carries further with the grid down
	},

	--- Combat is high consequence: short time-to-kill, meaningful healing,
	--- and a corpse that other players can rob.
	Combat = {
		BaseHealth = 100,
		HeadshotMultiplier = 2.2,
		LimbMultiplier = 0.8,
		MaxWeaponRange = 900,
		HitValidationSlack = 12, -- studs of tolerance for lag compensation
		BleedoutDuration = 45, -- downed players can be revived by a crewmate
		ReviveTime = 6,
		RespawnDelay = 8,
		SafeZoneDamageBlock = true,
	},

	--- What death actually costs. Progression is never lost; the run is.
	Death = {
		BagDropRatio = 0.6, -- fraction of carried items dropped
		CashDropRatio = 0.5, -- fraction of un-banked cash dropped
		DuffelLifetime = 300, -- seconds a death bag stays lootable
		DuffelLootTime = 3,
		KeepEquippedWeapon = true, -- your gun is progression, not loot
		InsuranceRefundRatio = 0.35, -- optional, purchased per run
	},

	--- Extraction: the loop the whole game is built around.
	Extraction = {
		BaseTime = 8,
		SecondsPerTenThousand = 0.35, -- richer bags take longer to secure
		MaxTime = 45,
		AlertValueThreshold = 75000, -- above this, the whole server is told
		AlertRadiusStuds = 0, -- 0 = server-wide announcement
		CancelOnDamage = true,
		HideoutAlwaysOpen = true, -- your own hideout is always an exit
		CooldownAfterUse = 90, -- per extraction point, per player
	},

	--- Vehicles. Fuel is a resource you ration across days.
	Vehicle = {
		FuelBurnPerSecondIdle = 0.04,
		FuelBurnPerSecondDriving = 0.22,
		HotwireTime = 7,
		RepairTimePerPart = 4,
		TrunkSlots = 12,
		AbandonedSpawnChancePerNode = 0.35,
		DespawnUnusedAfter = 900,
		MaxActivePerServer = 24,
	},

	--- The thing in the dark.
	Stalker = {
		ActiveDuringNight = true,
		ActiveDuringBlackout = true,
		SpawnDelayIntoNight = 60,
		MinPresenceToHunt = 35, -- stay quiet and dark and it looks elsewhere
		StalkDistance = 90, -- it watches from here before it commits
		CommitDistance = 45,
		AttackDamage = 55,
		AttackCooldown = 2.4,
		Speed = 26,
		StalkSpeed = 13,
		LoseInterestAfter = 40,
		CueInterval = { 6, 14 }, -- random gap between footstep / breath cues
		LightFlickerChance = 0.3,
		DespawnAtDawn = true,
	},

	--- Economy anchors. Item values elsewhere are balanced against these.
	Economy = {
		StartingCash = 250,
		SellRatio = 0.55, -- vendors pay this fraction of item value
		CrewTax = 0.05, -- optional cut a crew takes from member extractions
		DailyMissionReward = 2500,
		EscapeTheCityCost = 5000000, -- the win condition: get rich, get out
		BankInterestPerDay = 0.005,
	},

	--- Reputation gates access to vendors, missions and safe passage.
	Reputation = {
		Min = -1000,
		Max = 1000,
		KillPenalty = -25, -- killing a faction NPC
		MissionReward = 60,
		TradeReward = 5,
		DecayPerDay = -2, -- neglect a faction and it forgets you
	},

	--- Global, cross-server investigation into why the lights went out.
	Lore = {
		CluesPerChapter = 250, -- server contributions needed to advance
		Chapters = 6,
		FlushInterval = 90, -- how often a server pushes its clue tally up
		BroadcastTopic = "BlackoutLore",
	},

	Debug = {
		FastCycle = false, -- 60x clock, for testing phases in Studio
		ShowSpawnMarkers = false,
		GodMode = false,
	},
}
