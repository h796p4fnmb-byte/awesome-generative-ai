--!strict
--[[
	CrewService — permanent player organisations, and the territory they fight
	over.

	Crews persist across servers (a DataStore row per crew), so "THE WOLVES"
	means the same six people tomorrow. Territory does not: it is claimed per
	server, per day, which is what turns a quiet Tuesday into a server-wide
	conflict over one warehouse.

	Territory pays its holders a cut at dawn. That is the whole economic
	argument for holding ground, and the reason another crew will come for it.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Format = require(Blackout.Lib.Format)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Signal = require(Blackout.Lib.Signal)
local Types = require(Blackout.Types)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("CrewService")

local CrewService = {
	Name = "CrewService",
	Priority = 60,
}

CrewService.CrewChanged = Signal.new()
CrewService.TerritoryClaimed = Signal.new()

local CREW_STORE = "BlackoutCrews_v1"
local CREATE_COST = 50000
local MAX_MEMBERS = 6
local CLAIM_TIME = 45
local CLAIM_RADIUS = 60
local TERRITORY_INCOME = 18000 -- per district, per day, split by the crew

local store: DataStore? = nil
local memoryCrews: { [string]: Types.Crew } = {}
local cache: { [string]: Types.Crew } = {}
local invites: { [number]: { crewId: string, from: string, at: number } } = {}

--- Per-server territory: districtId -> { crewId, claimedAt }
local territory: { [string]: { crewId: string, claimedAt: number } } = {}
--- Active claim attempts: districtId -> { crewId, startedAt, players }
local claims: { [string]: { crewId: string, startedAt: number } } = {}

-- ---------------------------------------------------------------------------

local function saveCrew(crew: Types.Crew): boolean
	if not store then
		memoryCrews[crew.id] = crew
		return true
	end
	local ok, err = pcall(function()
		(store :: DataStore):SetAsync(crew.id, crew)
	end)
	if not ok then
		log:error(`failed to save crew {crew.id}: {err}`)
	end
	return ok
end

local function loadCrew(crewId: string): Types.Crew?
	if cache[crewId] then
		return cache[crewId]
	end
	if not store then
		local crew = memoryCrews[crewId]
		if crew then
			cache[crewId] = crew
		end
		return crew
	end
	local ok, result = pcall(function()
		return (store :: DataStore):GetAsync(crewId)
	end)
	if ok and result then
		cache[crewId] = result
		return result
	end
	return nil
end

local function memberIndex(crew: Types.Crew, userId: number): number?
	for index, member in ipairs(crew.members) do
		if member.userId == userId then
			return index
		end
	end
	return nil
end

local function onlineMembers(crew: Types.Crew): { Player }
	local out = {}
	for _, member in ipairs(crew.members) do
		local player = Players:GetPlayerByUserId(member.userId)
		if player then
			table.insert(out, player)
		end
	end
	return out
end

local function syncCrew(crew: Types.Crew)
	local payload = {
		id = crew.id,
		name = crew.name,
		tag = crew.tag,
		leaderId = crew.leaderId,
		members = crew.members,
		bank = crew.bank,
		level = crew.level,
		xp = crew.xp,
		banner = crew.banner,
		territories = crew.territories,
	}
	for _, player in ipairs(onlineMembers(crew)) do
		Net.fire(player, Remotes.ToClient.CREW_SYNC, payload)
	end
	CrewService.CrewChanged:Fire(crew)
end

-- ---------------------------------------------------------------------------
-- roster
-- ---------------------------------------------------------------------------

function CrewService:GetCrew(player: Player): Types.Crew?
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile or not profile.crewId then
		return nil
	end
	return loadCrew(profile.crewId)
end

function CrewService:AreCrewmates(a: Player, b: Player): boolean
	local crewA = CrewService:GetCrew(a)
	local crewB = CrewService:GetCrew(b)
	return crewA ~= nil and crewB ~= nil and crewA.id == crewB.id
end

function CrewService:Create(player: Player, name: string, tag: string): boolean
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile then
		return false
	end
	if profile.crewId then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn", title = "You are already in a crew", body = "Leave it first.",
		})
		return false
	end
	if profile.bank < CREATE_COST then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "Not enough money",
			body = `Founding a crew costs {Format.money(CREATE_COST)}.`,
		})
		return false
	end

	name = name:sub(1, 24):gsub("[^%w%s'%-]", "")
	tag = tag:upper():sub(1, 4):gsub("[^%w]", "")
	if #name < 3 or #tag < 2 then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn", title = "Bad crew name", body = "3-24 characters, tag 2-4.",
		})
		return false
	end

	local crew: Types.Crew = {
		id = `crew_{player.UserId}_{os.time()}`,
		name = name,
		tag = tag,
		leaderId = player.UserId,
		members = {
			{ userId = player.UserId, name = player.DisplayName, rank = "leader", joinedAt = os.time(), contributed = 0 },
		},
		bank = 0,
		xp = 0,
		level = 1,
		banner = { emblem = "cs_bn_wolves", primary = { 140, 40, 40 }, secondary = { 20, 20, 24 }, motto = nil },
		territories = {},
		createdAt = os.time(),
	}

	data:Update(player, function(saved)
		saved.bank -= CREATE_COST
		saved.crewId = crew.id
	end)
	cache[crew.id] = crew
	saveCrew(crew)
	data:Flush(player)
	data:Sync(player)
	syncCrew(crew)

	Net.fire(player, Remotes.ToClient.NOTIFY, {
		kind = "good", title = `{crew.name} founded`, body = `[{crew.tag}] \u{00B7} up to {MAX_MEMBERS} members.`,
	})
	log:info(`{player.Name} founded crew {crew.name} [{crew.tag}]`)
	return true
end

function CrewService:Invite(player: Player, targetName: string): boolean
	local crew = CrewService:GetCrew(player)
	if not crew then
		return false
	end
	local index = memberIndex(crew, player.UserId)
	local member = index and crew.members[index]
	if not member or (member.rank ~= "leader" and member.rank ~= "officer") then
		return false
	end
	if #crew.members >= MAX_MEMBERS then
		Net.fire(player, Remotes.ToClient.NOTIFY, { kind = "warn", title = "Crew is full", body = "" })
		return false
	end

	local target = Players:FindFirstChild(targetName) :: Player?
	if not target then
		for _, candidate in ipairs(Players:GetPlayers()) do
			if candidate.DisplayName:lower() == targetName:lower() then
				target = candidate
				break
			end
		end
	end
	if not target then
		Net.fire(player, Remotes.ToClient.NOTIFY, { kind = "warn", title = "Not on this server", body = targetName })
		return false
	end

	invites[target.UserId] = { crewId = crew.id, from = player.DisplayName, at = os.clock() }
	Net.fire(target, Remotes.ToClient.NOTIFY, {
		kind = "info",
		title = `{crew.name} wants you`,
		body = `{player.DisplayName} invited you. Open the crew menu to accept.`,
	})
	Net.fire(target, Remotes.ToClient.CREW_SYNC, { invite = { crewId = crew.id, name = crew.name, tag = crew.tag, from = player.DisplayName } })
	return true
end

function CrewService:Accept(player: Player): boolean
	local invite = invites[player.UserId]
	if not invite or os.clock() - invite.at > 120 then
		invites[player.UserId] = nil
		return false
	end
	local crew = loadCrew(invite.crewId)
	if not crew or #crew.members >= MAX_MEMBERS then
		return false
	end

	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile or profile.crewId then
		return false
	end

	table.insert(crew.members, {
		userId = player.UserId,
		name = player.DisplayName,
		rank = "member",
		joinedAt = os.time(),
		contributed = 0,
	})
	data:Update(player, function(saved)
		saved.crewId = crew.id
	end)
	saveCrew(crew)
	data:Flush(player)
	syncCrew(crew)
	invites[player.UserId] = nil

	for _, mate in ipairs(onlineMembers(crew)) do
		Net.fire(mate, Remotes.ToClient.NOTIFY, {
			kind = "good", title = `{player.DisplayName} joined {crew.name}`, body = "",
		})
	end
	return true
end

function CrewService:Leave(player: Player): boolean
	local crew = CrewService:GetCrew(player)
	if not crew then
		return false
	end
	local index = memberIndex(crew, player.UserId)
	if not index then
		return false
	end

	table.remove(crew.members, index)
	local data = Registry.get("DataService")
	data:Update(player, function(saved)
		saved.crewId = nil
	end)

	if crew.leaderId == player.UserId and #crew.members > 0 then
		crew.leaderId = crew.members[1].userId
		crew.members[1].rank = "leader"
	end

	if #crew.members == 0 then
		-- An empty crew releases its territory immediately.
		for districtId, holder in pairs(territory) do
			if holder.crewId == crew.id then
				territory[districtId] = nil
			end
		end
	end

	saveCrew(crew)
	data:Flush(player)
	syncCrew(crew)
	Net.fire(player, Remotes.ToClient.CREW_SYNC, { left = true })
	return true
end

function CrewService:Kick(player: Player, targetUserId: number): boolean
	local crew = CrewService:GetCrew(player)
	if not crew or crew.leaderId ~= player.UserId then
		return false
	end
	local index = memberIndex(crew, targetUserId)
	if not index or targetUserId == player.UserId then
		return false
	end

	table.remove(crew.members, index)
	saveCrew(crew)

	local target = Players:GetPlayerByUserId(targetUserId)
	if target then
		local data = Registry.get("DataService")
		data:Update(target, function(saved)
			saved.crewId = nil
		end)
		data:Flush(target)
		Net.fire(target, Remotes.ToClient.NOTIFY, {
			kind = "bad", title = `Removed from {crew.name}`, body = "",
		})
	end
	syncCrew(crew)
	return true
end

--- Members can bank money into the crew, which pays for territory upkeep and
--- crew-wide upgrades.
function CrewService:Deposit(player: Player, amount: number): boolean
	local crew = CrewService:GetCrew(player)
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not crew or not profile then
		return false
	end
	amount = math.floor(math.clamp(amount, 1, profile.bank))
	if amount <= 0 then
		return false
	end

	data:Update(player, function(saved)
		saved.bank -= amount
	end)
	crew.bank += amount
	crew.xp += amount // 1000

	local index = memberIndex(crew, player.UserId)
	if index then
		crew.members[index].contributed += amount
	end

	saveCrew(crew)
	data:Flush(player)
	data:Sync(player)
	syncCrew(crew)
	return true
end

-- ---------------------------------------------------------------------------
-- territory
-- ---------------------------------------------------------------------------

function CrewService:GetTerritoryHolder(districtId: string): string?
	local holder = territory[districtId]
	return holder and holder.crewId or nil
end

--- Starts or continues a claim on the district the player is standing in.
--- Holding it needs presence on the ground for CLAIM_TIME seconds; anyone
--- from a rival crew standing in the same district cancels it.
function CrewService:Claim(player: Player): boolean
	local crew = CrewService:GetCrew(player)
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	if not crew or not state or not state.districtId then
		return false
	end

	local districtId = state.districtId
	if districtId == "suburbs" then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn", title = "The Suburbs are neutral", body = "Nobody claims the market.",
		})
		return false
	end

	local existing = territory[districtId]
	if existing and existing.crewId == crew.id then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "info", title = "Already yours", body = "Hold it until dawn to get paid.",
		})
		return false
	end

	claims[districtId] = { crewId = crew.id, startedAt = os.clock() }
	Net.fireAll(Remotes.ToClient.ALERT, {
		kind = "territory",
		title = "TERRITORY CONTESTED",
		body = `[{crew.tag}] {crew.name} is claiming {Config.Districts.ById[districtId].name}.`,
		duration = 8,
	})
	log:info(`{crew.name} claiming {districtId}`)
	return true
end

-- ---------------------------------------------------------------------------

function CrewService:Step()
	local now = os.clock()
	local playerService = Registry.get("PlayerService")

	for districtId, claim in pairs(claims) do
		local crew = loadCrew(claim.crewId)
		if not crew then
			claims[districtId] = nil
			continue
		end

		-- Somebody from the claiming crew must still be in the district.
		local present = false
		local contested = false
		for player, state in pairs(playerService:AllStates()) do
			if state.districtId ~= districtId then
				continue
			end
			local playerCrew = CrewService:GetCrew(player)
			if playerCrew and playerCrew.id == crew.id then
				present = true
			elseif playerCrew then
				contested = true
			end
		end

		if not present or contested then
			claims[districtId] = nil
			continue
		end

		if now - claim.startedAt >= CLAIM_TIME then
			claims[districtId] = nil
			territory[districtId] = { crewId = crew.id, claimedAt = now }
			if not table.find(crew.territories, districtId) then
				table.insert(crew.territories, districtId)
			end
			saveCrew(crew)
			syncCrew(crew)

			Net.fireAll(Remotes.ToClient.ALERT, {
				kind = "territory",
				title = "TERRITORY TAKEN",
				body = `[{crew.tag}] {crew.name} controls {Config.Districts.ById[districtId].name}.`,
				duration = 10,
			})
			CrewService.TerritoryClaimed:Fire(crew, districtId)
		end
	end
end

function CrewService:Init()
	Net.on(Remotes.ToServer.CREW_ACTION, function(player: Player, action: any, a: any, b: any)
		if typeof(action) ~= "string" then
			return
		end
		if action == "create" and typeof(a) == "string" and typeof(b) == "string" then
			CrewService:Create(player, a, b)
		elseif action == "invite" and typeof(a) == "string" then
			CrewService:Invite(player, a)
		elseif action == "accept" then
			CrewService:Accept(player)
		elseif action == "leave" then
			CrewService:Leave(player)
		elseif action == "kick" and typeof(a) == "number" then
			CrewService:Kick(player, a)
		elseif action == "deposit" and typeof(a) == "number" then
			CrewService:Deposit(player, a)
		end
	end)

	Net.on(Remotes.ToServer.CREW_CLAIM, function(player: Player)
		CrewService:Claim(player)
	end)

	Net.handle(Remotes.Request.GET_CREW, function(player: Player)
		local crew = CrewService:GetCrew(player)
		if not crew then
			return { inCrew = false, createCost = CREATE_COST, invite = invites[player.UserId] }
		end
		return {
			inCrew = true,
			id = crew.id,
			name = crew.name,
			tag = crew.tag,
			leaderId = crew.leaderId,
			members = crew.members,
			bank = crew.bank,
			level = crew.level,
			territories = crew.territories,
			banner = crew.banner,
		}
	end)

	Net.setLimit(Remotes.ToServer.CREW_ACTION, 3, 6)
	Net.setLimit(Remotes.ToServer.CREW_CLAIM, 1, 2)

	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(CREW_STORE)
	end)
	store = ok and result or nil
	if not store then
		log:warn("crew DataStore unavailable; crews will not persist this session")
	end
end

function CrewService:Start()
	local cycle = Registry.get("CycleService")

	-- Territory pays out at dawn, split between the crew's members.
	cycle.PhaseChanged:Connect(function(phase: string)
		if phase ~= "dawn" then
			return
		end
		local data = Registry.get("DataService")
		local byCrew: { [string]: number } = {}
		for _, holder in pairs(territory) do
			byCrew[holder.crewId] = (byCrew[holder.crewId] or 0) + 1
		end

		for crewId, count in pairs(byCrew) do
			local crew = loadCrew(crewId)
			if not crew then
				continue
			end
			local members = onlineMembers(crew)
			if #members == 0 then
				crew.bank += TERRITORY_INCOME * count
				saveCrew(crew)
				continue
			end
			local perMember = math.floor(TERRITORY_INCOME * count / #members)
			for _, member in ipairs(members) do
				local playerService = Registry.get("PlayerService")
				local state = playerService:GetState(member)
				local bonus = state and (1 + (state.perkStats.territoryIncome or 0)) or 1
				local payout = math.floor(perMember * bonus)
				data:Update(member, function(profile)
					profile.bank += payout
				end)
				Net.fire(member, Remotes.ToClient.NOTIFY, {
					kind = "good",
					title = "Territory payout",
					body = `{Format.money(payout)} from {count} district(s).`,
				})
			end
			saveCrew(crew)
			syncCrew(crew)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		invites[player.UserId] = nil
	end)

	log:info("crews online")
end

return CrewService
