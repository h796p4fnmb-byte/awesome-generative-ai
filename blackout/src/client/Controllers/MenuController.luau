--!strict
--[[
	MenuController — everything that is not the moment-to-moment game.

	One tabbed window rather than six separate screens, because a player who
	is standing in a safe zone deciding what to do next wants to compare: what
	does the next hideout tier cost, versus that vest, versus banking it for
	the crew. Putting those next to each other is the point.

	    JOBS           accept and track missions
	    CREW           found, invite, deposit, claim territory
	    HIDEOUT        tier, features, upgrade
	    INVESTIGATION  the global clue board
	    PERKS          the six progression tracks
	    STORE          cosmetics (and nothing else, ever)
	    TRADE          appears when you are standing at a vendor
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Format = require(Blackout.Lib.Format)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)

local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.UI.Theme)
local Widget = require(script.Parent.Parent.UI.Widget)

local player = Players.LocalPlayer

local MenuController = {
	Name = "MenuController",
	Priority = 60,
}

local TABS = { "JOBS", "CREW", "HIDEOUT", "INVESTIGATION", "PERKS", "STORE" }

local gui: ScreenGui
local root: Frame
local body: ScrollingFrame
local tabButtons: { [string]: TextButton } = {}
local tradeButton: TextButton
local currentTab = "JOBS"
local open = false
local tradeCatalog: any = nil

-- ---------------------------------------------------------------------------
-- shared row helpers
-- ---------------------------------------------------------------------------

local function clearBody()
	for _, child in ipairs(body:GetChildren()) do
		if not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end
end

local function card(order: number, height: number): Frame
	local frame = Widget.frame({
		Size = UDim2.new(1, -8, 0, height),
		BackgroundColor3 = Theme.Color.SurfaceRaised,
		LayoutOrder = order,
		parent = body,
	})
	Widget.corner(Theme.Radius.Medium, frame)
	Widget.padding(12, frame)
	return frame
end

local function cardTitle(parent: Instance, text: string, color: Color3?)
	Widget.text({
		Text = text,
		Font = Theme.Font.Heading,
		TextSize = Theme.Text.Heading,
		TextColor3 = color or Theme.Color.Text,
		Size = UDim2.new(1, -120, 0, 20),
		TextTruncate = Enum.TextTruncate.AtEnd,
		parent = parent,
	})
end

local function cardBody(parent: Instance, text: string, y: number, height: number?)
	Widget.text({
		Text = text,
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.TextDim,
		TextWrapped = true,
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.new(1, -120, 0, height or 34),
		TextYAlignment = Enum.TextYAlignment.Top,
		parent = parent,
	})
end

local function cardButton(parent: Instance, text: string, color: Color3, onClick: () -> ()): TextButton
	local button = Widget.button({
		Text = text,
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.Void,
		BackgroundColor3 = color,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(104, 30),
		parent = parent,
	})
	Widget.corner(Theme.Radius.Small, button)
	button.Activated:Connect(onClick)
	return button
end

-- ---------------------------------------------------------------------------
-- tabs
-- ---------------------------------------------------------------------------

local function renderJobs()
	local missions = State.missions or { active = {}, offers = {} }

	Widget.sectionHeader("Active", body, 1)
	if #missions.active == 0 then
		local empty = card(2, 44)
		cardBody(empty, "Nothing accepted. Take a job below \u{2014} the pay scales with how "
			.. "unpleasant the district is.", 0, 30)
	end

	for index, mission in ipairs(missions.active) do
		local frame = card(2 + index, 44 + #mission.objectives * 18)
		cardTitle(frame, mission.name, Theme.Color.Amber)
		local y = 22
		for _, objective in ipairs(mission.objectives) do
			local done = objective.current >= objective.target
			Widget.text({
				Text = `{done and "\u{2713}" or "\u{2022}"} {objective.text}  `
					.. `({math.min(objective.current, objective.target)}/{objective.target})`,
				TextSize = Theme.Text.Small,
				TextColor3 = done and Theme.Color.Safe or Theme.Color.TextDim,
				Position = UDim2.fromOffset(0, y),
				Size = UDim2.new(1, -120, 0, 16),
				parent = frame,
			})
			y += 18
		end
		cardButton(frame, "ABANDON", Theme.Color.Danger, function()
			Net.send(Remotes.ToServer.MISSION_ACTION, "abandon", mission.id)
		end)
	end

	Widget.sectionHeader("Available", body, 40)
	for index, offer in ipairs(missions.offers) do
		local frame = card(41 + index, 96)
		cardTitle(frame, offer.name)
		cardBody(frame, offer.brief, 22, 44)
		Widget.text({
			Text = `{Format.money(offer.rewardCash)}  \u{00B7}  {offer.rewardXp} XP  \u{00B7}  `
				.. `{offer.district or "anywhere"}`,
			TextSize = Theme.Text.Tiny,
			TextColor3 = Theme.Color.Amber,
			Position = UDim2.fromOffset(0, 68),
			Size = UDim2.new(1, -120, 0, 14),
			parent = frame,
		})
		cardButton(frame, "ACCEPT", Theme.Color.Safe, function()
			Net.send(Remotes.ToServer.MISSION_ACTION, "accept", offer.id)
		end)
	end
end

local function renderCrew()
	local crew = State.crew

	if not crew or crew.inCrew == false or crew.left then
		local frame = card(1, 150)
		cardTitle(frame, "You are not in a crew")
		cardBody(
			frame,
			"A crew is up to six players who share a bank, a banner and whatever "
				.. "territory they can hold. Territory pays out at dawn, and somebody "
				.. "will come to take it from you.",
			22,
			52
		)

		local nameBox = Widget.new("TextBox", {
			PlaceholderText = "Crew name",
			Text = "",
			Font = Theme.Font.Body,
			TextSize = Theme.Text.Body,
			TextColor3 = Theme.Color.Text,
			BackgroundColor3 = Theme.Color.Surface,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(0, 80),
			Size = UDim2.fromOffset(220, 28),
			parent = frame,
		})
		Widget.corner(Theme.Radius.Small, nameBox)

		local tagBox = Widget.new("TextBox", {
			PlaceholderText = "TAG",
			Text = "",
			Font = Theme.Font.Body,
			TextSize = Theme.Text.Body,
			TextColor3 = Theme.Color.Text,
			BackgroundColor3 = Theme.Color.Surface,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(228, 80),
			Size = UDim2.fromOffset(70, 28),
			parent = frame,
		})
		Widget.corner(Theme.Radius.Small, tagBox)

		cardButton(frame, `FOUND ({Format.money(50000)})`, Theme.Color.Amber, function()
			Net.send(Remotes.ToServer.CREW_ACTION, "create", nameBox.Text, tagBox.Text)
		end)

		if crew and crew.invite then
			local inviteCard = card(2, 70)
			cardTitle(inviteCard, `Invitation: {crew.invite.name}`, Theme.Color.Safe)
			cardBody(inviteCard, `{crew.invite.from} wants you in [{crew.invite.tag}].`, 22, 20)
			cardButton(inviteCard, "ACCEPT", Theme.Color.Safe, function()
				Net.send(Remotes.ToServer.CREW_ACTION, "accept")
			end)
		end
		return
	end

	local header = card(1, 92)
	cardTitle(header, `[{crew.tag}] {crew.name}`, Theme.Color.Amber)
	cardBody(
		header,
		`{#crew.members} member(s)  \u{00B7}  crew bank {Format.money(crew.bank or 0)}  \u{00B7}  `
			.. `{#(crew.territories or {})} district(s) held`,
		22,
		20
	)
	cardButton(header, "CLAIM HERE", Theme.Color.Danger, function()
		Net.send(Remotes.ToServer.CREW_CLAIM)
	end)

	local inviteBox = Widget.new("TextBox", {
		PlaceholderText = "Player to invite",
		Text = "",
		Font = Theme.Font.Body,
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.Text,
		BackgroundColor3 = Theme.Color.Surface,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 52),
		Size = UDim2.fromOffset(200, 26),
		parent = header,
	})
	Widget.corner(Theme.Radius.Small, inviteBox)
	local inviteButton = Widget.button({
		Text = "INVITE",
		TextSize = Theme.Text.Tiny,
		BackgroundColor3 = Theme.Color.SurfaceHover,
		Position = UDim2.fromOffset(208, 52),
		Size = UDim2.fromOffset(74, 26),
		parent = header,
	})
	Widget.corner(Theme.Radius.Small, inviteButton)
	inviteButton.Activated:Connect(function()
		Net.send(Remotes.ToServer.CREW_ACTION, "invite", inviteBox.Text)
	end)

	Widget.sectionHeader("Roster", body, 2)
	for index, member in ipairs(crew.members or {}) do
		local frame = card(2 + index, 44)
		cardTitle(frame, member.name, member.rank == "leader" and Theme.Color.Amber or Theme.Color.Text)
		cardBody(frame, `{member.rank}  \u{00B7}  contributed {Format.money(member.contributed or 0)}`, 20, 16)
		if crew.leaderId == player.UserId and member.userId ~= player.UserId then
			cardButton(frame, "KICK", Theme.Color.Danger, function()
				Net.send(Remotes.ToServer.CREW_ACTION, "kick", member.userId)
			end)
		end
	end

	local leave = card(90, 44)
	cardTitle(leave, "Leave crew")
	cardButton(leave, "LEAVE", Theme.Color.Danger, function()
		Net.send(Remotes.ToServer.CREW_ACTION, "leave")
	end)
end

local function renderHideout()
	local profile = State.profile
	if not profile then
		return
	end

	local tier = Config.Hideout.get(profile.hideout.tier)
	local nextTier = Config.Hideout.Tiers[tier.tier + 1]

	local header = card(1, 104)
	cardTitle(header, `Tier {tier.tier}: {tier.name}`, Theme.Color.Amber)
	cardBody(header, tier.desc, 22, 20)
	Widget.text({
		Text = `{tier.stashSlots} stash slots  \u{00B7}  security {tier.securityRating}  \u{00B7}  `
			.. `{#tier.features} feature(s)  \u{00B7}  {Format.money(Config.Hideout.totalInvested(tier.tier))} invested`,
		TextSize = Theme.Text.Tiny,
		TextColor3 = Theme.Color.TextFaint,
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, -120, 0, 14),
		parent = header,
	})
	Widget.text({
		Text = table.concat(tier.features, "  \u{00B7}  "),
		TextSize = Theme.Text.Tiny,
		TextColor3 = Theme.Color.TextDim,
		TextWrapped = true,
		Position = UDim2.fromOffset(0, 62),
		Size = UDim2.new(1, -20, 0, 28),
		parent = header,
	})

	if nextTier then
		local upgrade = card(2, 96)
		cardTitle(upgrade, `Next: {nextTier.name}`, Theme.Color.Safe)
		cardBody(upgrade, nextTier.unlocks, 22, 34)
		Widget.text({
			Text = `{Format.money(nextTier.cost)}  \u{00B7}  you have {Format.money(profile.bank)}`,
			TextSize = Theme.Text.Small,
			TextColor3 = profile.bank >= nextTier.cost and Theme.Color.Safe or Theme.Color.Danger,
			Position = UDim2.fromOffset(0, 58),
			Size = UDim2.new(1, -120, 0, 16),
			parent = upgrade,
		})
		cardButton(upgrade, "UPGRADE", Theme.Color.Safe, function()
			Net.send(Remotes.ToServer.HIDEOUT_UPGRADE)
		end)
	else
		local done = card(2, 60)
		cardTitle(done, "The Compound", Theme.Color.Amber)
		cardBody(done, "Fully built. There is a tunnel out, and a door nobody has opened "
			.. "from the outside.", 22, 30)
	end

	Widget.sectionHeader("All tiers", body, 3)
	for index, entry in ipairs(Config.Hideout.Tiers) do
		local frame = card(3 + index, 44)
		local owned = entry.tier <= tier.tier
		cardTitle(
			frame,
			`{entry.tier}. {entry.name}`,
			owned and Theme.Color.Safe or Theme.Color.TextFaint
		)
		cardBody(frame, entry.unlocks, 20, 18)
	end
end

local function renderInvestigation()
	local lore = State.lore
	if not lore then
		local frame = card(1, 44)
		cardTitle(frame, "Loading the board\u{2026}")
		-- Fetch, then re-render if the player is still looking at this tab.
		task.spawn(function()
			local fetched = Net.invoke(Remotes.Request.GET_LORE)
			if fetched then
				State.lore = fetched
				State.LoreChanged:Fire(fetched)
			end
		end)
		return
	end

	local header = card(1, 120)
	cardTitle(header, `Chapter {lore.chapter}: {lore.chapterTitle}`, Theme.Color.Cold)
	cardBody(header, lore.chapterSummary or "", 22, 56)

	local bar = Widget.bar(Theme.Color.Cold, {
		parent = header,
		Position = UDim2.fromOffset(0, 84),
		Size = UDim2.new(1, -20, 0, 12),
	})
	bar.set(lore.progress or 0, `{Format.comma(lore.globalCount or 0)} clues found worldwide`)

	Widget.sectionHeader("Recovered documents", body, 2)
	for index, entry in ipairs(lore.entries or {}) do
		local frame = card(2 + index, entry.found and 88 or 46)
		cardTitle(
			frame,
			`Ch.{entry.chapter}  {entry.title}`,
			entry.found and Theme.Color.Text or Theme.Color.TextFaint
		)
		if entry.found then
			cardBody(frame, entry.body, 22, 56)
		else
			cardBody(frame, entry.locked and "Sealed. Later chapter." or `Somewhere in {entry.district}.`, 20, 18)
		end
	end
end

local function renderPerks()
	local profile = State.profile
	if not profile then
		return
	end

	local level = Config.Progression.resolve(profile.xp or 0)
	local spent = profile.spentPerkPoints or 0
	local available = Config.Progression.perkPointsAt(level) - spent

	local header = card(1, 56)
	cardTitle(header, `Level {level}`, Theme.Color.Amber)
	cardBody(header, `{available} perk point(s) available. Perks never grant raw damage \u{2014} `
		.. "they change how you play, not how hard you hit.", 20, 30)

	local order = 2
	for _, track in ipairs({ "character", "equipment", "hideout", "reputation", "crew", "wealth" }) do
		Widget.sectionHeader(track, body, order)
		order += 1
		for _, perk in ipairs(Config.Progression.perksForTrack(track :: any)) do
			local rank = (profile.perkRanks or {})[perk.id] or 0
			local frame = card(order, 62)
			order += 1
			cardTitle(
				frame,
				`{perk.name}  {rank}/{perk.maxRank}`,
				rank > 0 and Theme.Color.Safe or Theme.Color.Text
			)
			cardBody(frame, perk.desc, 20, 30)
			Widget.text({
				Text = `Level {perk.requiresLevel}  \u{00B7}  {perk.costPerRank} point(s)`,
				TextSize = Theme.Text.Tiny,
				TextColor3 = level >= perk.requiresLevel and Theme.Color.TextFaint or Theme.Color.Danger,
				AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.new(1, 0, 1, 0),
				Size = UDim2.fromOffset(180, 14),
				TextXAlignment = Enum.TextXAlignment.Right,
				parent = frame,
			})

			local canBuy = rank < perk.maxRank
				and level >= perk.requiresLevel
				and available >= perk.costPerRank
			if canBuy then
				cardButton(frame, "SPEND", Theme.Color.Amber, function()
					Net.send(Remotes.ToServer.PERK_BUY, perk.id)
				end)
			elseif rank >= perk.maxRank then
				cardButton(frame, "MAXED", Theme.Color.SurfaceHover, function() end)
			end
		end
	end
end

local function renderStore()
	local profile = State.profile
	local owned = profile and profile.cosmeticsOwned or {}

	local header = card(1, 56)
	cardTitle(header, "Cosmetics only", Theme.Color.Amber)
	cardBody(header, "Nothing sold here changes damage, loot, carry weight or extraction "
		.. "speed. That is enforced in code, not just policy.", 20, 30)

	local order = 2
	for _, slot in ipairs({ "outfit", "weaponSkin", "vehicleSkin", "extractionFx", "emote", "banner", "decor" }) do
		local entries = Config.Products.cosmeticsForSlot(slot)
		if #entries == 0 then
			continue
		end
		Widget.sectionHeader(slot, body, order)
		order += 1
		for _, cosmetic in ipairs(entries) do
			local frame = card(order, 62)
			order += 1
			local isOwned = owned[cosmetic.id] == true
			cardTitle(frame, cosmetic.name, isOwned and Theme.Color.Safe or Theme.rarityColor(cosmetic.rarity))
			cardBody(frame, cosmetic.desc, 20, 30)

			if isOwned then
				cardButton(frame, "EQUIP", Theme.Color.Safe, function()
					Net.send(Remotes.ToServer.COSMETIC_EQUIP, cosmetic.id)
				end)
			elseif cosmetic.cash then
				cardButton(frame, Format.money(cosmetic.cash), Theme.Color.Amber, function()
					Net.send(Remotes.ToServer.COSMETIC_PURCHASE, cosmetic.id)
				end)
			elseif cosmetic.robux then
				cardButton(frame, `R$ {cosmetic.robux}`, Theme.Color.Cold, function()
					Net.send(Remotes.ToServer.COSMETIC_PURCHASE, cosmetic.id)
				end)
			else
				cardButton(frame, "EARNED", Theme.Color.SurfaceHover, function() end)
			end
		end
	end
end

local function renderTrade()
	local catalog = tradeCatalog
	if not catalog then
		local frame = card(1, 44)
		cardTitle(frame, "No vendor in reach")
		return
	end

	local header = card(1, 60)
	cardTitle(header, catalog.vendorName, Theme.Color.Amber)
	cardBody(header, `They consider you {catalog.standing}. They pay `
		.. `{math.floor(catalog.sellRatio * 100)}% of value, and only during the day.`, 20, 30)

	Widget.sectionHeader("For sale", body, 2)
	for index, entry in ipairs(catalog.entries) do
		local frame = card(2 + index, 62)
		cardTitle(
			frame,
			entry.name,
			entry.locked and Theme.Color.TextFaint or Theme.rarityColor(entry.rarity)
		)
		cardBody(frame, entry.locked and `Requires standing: {entry.requires}` or entry.desc, 20, 30)
		if not entry.locked then
			cardButton(frame, Format.money(entry.price), Theme.Color.Amber, function()
				Net.send(Remotes.ToServer.SHOP_BUY, catalog.factionId, entry.id, 1)
			end)
		end
	end

	Widget.sectionHeader("Sell from your bag", body, 60)
	for index, stack in ipairs(State.bag.slots) do
		local item = Config.Items.get(stack.id)
		if not item then
			continue
		end
		local frame = card(60 + index, 46)
		cardTitle(frame, `{item.name} \u{00D7}{stack.count}`, Theme.rarityColor(item.rarity))
		cardBody(frame, `Worth {Format.money(item.value * stack.count)} on the street`, 20, 16)
		cardButton(
			frame,
			Format.money(math.floor(item.value * stack.count * catalog.sellRatio)),
			Theme.Color.Safe,
			function()
				Net.send(Remotes.ToServer.SHOP_SELL, catalog.factionId, index)
			end
		)
	end
end

-- ---------------------------------------------------------------------------

local RENDERERS: { [string]: () -> () } = {
	JOBS = renderJobs,
	CREW = renderCrew,
	HIDEOUT = renderHideout,
	INVESTIGATION = renderInvestigation,
	PERKS = renderPerks,
	STORE = renderStore,
	TRADE = renderTrade,
}

local function selectTab(tab: string)
	currentTab = tab
	for name, button in pairs(tabButtons) do
		button.BackgroundColor3 = name == tab and Theme.Color.Amber or Theme.Color.Surface
		button.TextColor3 = name == tab and Theme.Color.Void or Theme.Color.TextDim
	end
	clearBody()
	local renderer = RENDERERS[tab]
	if renderer then
		local ok, err = pcall(renderer)
		if not ok then
			warn(`[MenuController] failed to render {tab}: {err}`)
		end
	end
end

local function setOpen(value: boolean, tab: string?)
	open = value
	root.Visible = value
	if value then
		selectTab(tab or currentTab)
	end
end

function MenuController:Toggle(tab: string?)
	setOpen(not open, tab)
end

function MenuController:Open(tab: string)
	setOpen(true, tab)
end

-- ---------------------------------------------------------------------------

function MenuController:Init()
	gui = Widget.screen("BlackoutMenu", player:WaitForChild("PlayerGui"), 10)

	root = Widget.frame({
		Name = "Menu",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(760, 600),
		BackgroundColor3 = Theme.Color.Void,
		BackgroundTransparency = 0.05,
		Visible = false,
		parent = gui,
	})
	Widget.corner(Theme.Radius.Large, root)
	Widget.stroke(Theme.Color.Divider, 1, root)
	Widget.padding(16, root)

	local tabBar = Widget.group({
		Size = UDim2.new(1, 0, 0, 30),
		parent = root,
	})
	Widget.list({
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 4),
		parent = tabBar,
	})

	for order, tab in ipairs(TABS) do
		local button = Widget.button({
			Text = tab,
			TextSize = Theme.Text.Tiny,
			Size = UDim2.fromOffset(108, 28),
			BackgroundColor3 = Theme.Color.Surface,
			TextColor3 = Theme.Color.TextDim,
			LayoutOrder = order,
			parent = tabBar,
		})
		Widget.corner(Theme.Radius.Small, button)
		button.Activated:Connect(function()
			selectTab(tab)
		end)
		tabButtons[tab] = button
	end

	tradeButton = Widget.button({
		Text = "TRADE",
		TextSize = Theme.Text.Tiny,
		Size = UDim2.fromOffset(108, 28),
		BackgroundColor3 = Theme.Color.Surface,
		TextColor3 = Theme.Color.TextDim,
		LayoutOrder = 99,
		Visible = false,
		parent = tabBar,
	})
	Widget.corner(Theme.Radius.Small, tradeButton)
	tradeButton.Activated:Connect(function()
		selectTab("TRADE")
	end)
	tabButtons.TRADE = tradeButton

	local close = Widget.button({
		Text = "\u{2715}",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(28, 28),
		BackgroundColor3 = Theme.Color.Surface,
		parent = root,
	})
	Widget.corner(Theme.Radius.Small, close)
	close.Activated:Connect(function()
		setOpen(false)
	end)

	body = Widget.scroll({
		Position = UDim2.fromOffset(0, 42),
		Size = UDim2.new(1, 0, 1, -42),
		parent = root,
	})
	Widget.list({ Padding = UDim.new(0, 6), parent = body })

	ContextActionService:BindAction("BlackoutJobs", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			MenuController:Toggle("JOBS")
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.J)

	ContextActionService:BindAction("BlackoutCrew", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			MenuController:Toggle("CREW")
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.C)
end

function MenuController:Start()
	Net.on(Remotes.ToClient.SHOP_CATALOG, function(catalog)
		tradeCatalog = catalog
		tradeButton.Visible = true
		MenuController:Open("TRADE")
	end)

	State.MissionsChanged:Connect(function()
		if open and currentTab == "JOBS" then
			selectTab("JOBS")
		end
	end)
	State.CrewChanged:Connect(function()
		if open and currentTab == "CREW" then
			selectTab("CREW")
		end
	end)
	State.LoreChanged:Connect(function()
		if open and currentTab == "INVESTIGATION" then
			selectTab("INVESTIGATION")
		end
	end)
	State.ProfileChanged:Connect(function()
		if open and (currentTab == "HIDEOUT" or currentTab == "PERKS" or currentTab == "STORE") then
			selectTab(currentTab)
		end
	end)

	-- Leaving the safe zone closes the vendor tab: you cannot shop from a roof
	-- in Downtown.
	State.BagChanged:Connect(function()
		if tradeCatalog and not State.bag.safe then
			tradeCatalog = nil
			tradeButton.Visible = false
			if currentTab == "TRADE" then
				selectTab("JOBS")
			end
		end
	end)
end

return MenuController
