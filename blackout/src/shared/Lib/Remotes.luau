--!strict
--[[
	Remotes — the complete list of network routes.

	BLACKOUT multiplexes every message over three instances (one RemoteEvent,
	one UnreliableRemoteEvent, one RemoteFunction) rather than creating dozens
	of remotes. Routes are declared here as constants so a typo is a nil index
	at startup instead of a message that silently goes nowhere.
]]

local Remotes = {
	-- ---------------------------------------------------------------- server -> client
	ToClient = {
		PROFILE_SYNC = "ProfileSync", -- full persistent profile
		PROFILE_PATCH = "ProfilePatch", -- { path = value } shallow patch
		BAG_SYNC = "BagSync", -- the at-risk run inventory
		PHASE_CHANGED = "PhaseChanged", -- day / dusk / night / blackout
		POWER_CHANGED = "PowerChanged", -- per-district grid state
		NOTIFY = "Notify", -- corner toast
		ALERT = "Alert", -- full-width server-wide banner
		KILL_FEED = "KillFeed",
		EXTRACTION_PROGRESS = "ExtractionProgress",
		LOOT_WINDOW = "LootWindow", -- container contents opened
		LOOT_WINDOW_CLOSE = "LootWindowClose",
		STALKER_CUE = "StalkerCue", -- footsteps / breath / light flicker
		DAMAGE_TAKEN = "DamageTaken",
		HIT_CONFIRM = "HitConfirm",
		SHOP_CATALOG = "ShopCatalog",
		CREW_SYNC = "CrewSync",
		HIDEOUT_SYNC = "HideoutSync",
		VEHICLE_SYNC = "VehicleSync",
		MISSION_SYNC = "MissionSync",
		LORE_SYNC = "LoreSync",
		BLACK_BOX = "BlackBox", -- spawn / pickup / extraction updates
		SOUND_CUE = "SoundCue",
		SPECTATE = "Spectate",

		-- Reserved: see the note in ToServer below.
		MAP_PING = "MapPing",
	},

	-- ---------------------------------------------------------------- client -> server
	ToServer = {
		READY = "Ready", -- client finished loading
		REQUEST_SPAWN = "RequestSpawn",
		INTERACT_CANCEL = "InteractCancel",
		LOOT_TAKE = "LootTake",
		LOOT_TAKE_ALL = "LootTakeAll",
		BAG_DROP = "BagDrop",
		BAG_EQUIP = "BagEquip",
		BAG_USE = "BagUse",
		STASH_DEPOSIT = "StashDeposit",
		STASH_WITHDRAW = "StashWithdraw",
		EXTRACT_START = "ExtractStart",
		EXTRACT_CANCEL = "ExtractCancel",
		FIRE_WEAPON = "FireWeapon",
		RELOAD = "Reload",
		MELEE = "Melee",
		SET_FLASHLIGHT = "SetFlashlight",
		SET_SPRINT = "SetSprint",
		SET_CROUCH = "SetCrouch",
		VEHICLE_ACTION = "VehicleAction", -- hotwire / refuel / repair / lock
		SHOP_BUY = "ShopBuy",
		SHOP_SELL = "ShopSell",
		HIDEOUT_UPGRADE = "HideoutUpgrade",
		CREW_ACTION = "CrewAction", -- create / invite / accept / leave / kick / deposit
		CREW_CLAIM = "CrewClaim",
		MISSION_ACTION = "MissionAction", -- accept / abandon / turn in
		CLUE_COLLECT = "ClueCollect",
		COSMETIC_EQUIP = "CosmeticEquip",
		COSMETIC_PURCHASE = "CosmeticPurchase",
		PERK_BUY = "PerkBuy",

		-- Reserved: declared so the client and server agree on the name, but
		-- deliberately unhandled today. Interaction itself does NOT go through
		-- a route: it rides ProximityPrompt.Triggered, which the engine already
		-- validates, and each service re-checks distance server-side.
		-- See docs/ROADMAP.md.
		EMOTE = "Emote",
		PING_MAP = "PingMap",
		HIDEOUT_PLACE = "HideoutPlace",
		VEHICLE_ENTER = "VehicleEnter",
		VEHICLE_EXIT = "VehicleExit",
	},

	-- ---------------------------------------------------------------- request / response
	Request = {
		GET_PROFILE = "GetProfile",
		GET_SHOP = "GetShop",
		GET_CREW = "GetCrew",
		GET_LORE = "GetLore",
		GET_WORLD_SEED = "GetWorldSeed",
	},
}

return Remotes
