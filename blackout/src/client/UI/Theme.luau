--!strict
--[[
	Theme — the look of BLACKOUT.

	The city is sodium light, wet concrete and emergency signage, so the whole
	interface is built from four families: near-black surfaces, a warm amber
	that reads as street lighting, a cold green for anything safe, and a single
	hot red reserved for the things that should make a player's stomach drop
	(the blackout siren, the Black Box, and death).

	Nothing else is allowed to be red. That is what keeps red meaningful.
]]

local Theme = {}

Theme.Color = {
	-- surfaces
	Void = Color3.fromRGB(8, 9, 11),
	Surface = Color3.fromRGB(16, 17, 20),
	SurfaceRaised = Color3.fromRGB(24, 26, 30),
	SurfaceHover = Color3.fromRGB(34, 37, 42),
	Divider = Color3.fromRGB(44, 47, 53),

	-- text
	Text = Color3.fromRGB(236, 234, 230),
	TextDim = Color3.fromRGB(158, 158, 164),
	TextFaint = Color3.fromRGB(104, 106, 112),

	-- signal colours
	Amber = Color3.fromRGB(240, 176, 72), -- street light, currency, interaction
	AmberDim = Color3.fromRGB(150, 108, 44),
	Safe = Color3.fromRGB(96, 214, 138), -- safe zone, extraction, success
	Warn = Color3.fromRGB(232, 168, 64),
	Danger = Color3.fromRGB(226, 62, 58), -- blackout, death, the Black Box
	Cold = Color3.fromRGB(96, 156, 226), -- information, night, water

	-- vitals
	Health = Color3.fromRGB(214, 74, 68),
	Stamina = Color3.fromRGB(226, 206, 110),
	Presence = Color3.fromRGB(238, 132, 60),
	Battery = Color3.fromRGB(120, 200, 236),
	Weight = Color3.fromRGB(150, 154, 162),
}

Theme.Rarity = {
	common = Color3.fromRGB(178, 178, 178),
	uncommon = Color3.fromRGB(104, 190, 118),
	rare = Color3.fromRGB(88, 152, 232),
	epic = Color3.fromRGB(168, 108, 232),
	legendary = Color3.fromRGB(240, 168, 64),
	mythic = Color3.fromRGB(232, 72, 72),
}

Theme.Phase = {
	day = Color3.fromRGB(226, 200, 140),
	dusk = Color3.fromRGB(238, 132, 60),
	night = Color3.fromRGB(96, 122, 180),
	dawn = Color3.fromRGB(196, 168, 132),
	blackout = Color3.fromRGB(226, 62, 58),
}

Theme.Font = {
	Display = Enum.Font.GothamBold,
	Heading = Enum.Font.GothamBold,
	Body = Enum.Font.Gotham,
	Mono = Enum.Font.Code,
}

Theme.Text = {
	Display = 34,
	Title = 22,
	Heading = 17,
	Body = 14,
	Small = 12,
	Tiny = 11,
}

Theme.Radius = {
	Small = UDim.new(0, 4),
	Medium = UDim.new(0, 7),
	Large = UDim.new(0, 12),
	Pill = UDim.new(1, 0),
}

Theme.Layout = {
	Gutter = 12,
	Pad = 10,
	HudMargin = 18,
	PanelWidth = 520,
}

Theme.Duration = {
	Fast = 0.12,
	Normal = 0.2,
	Slow = 0.45,
}

--- Colour for a cycle phase, used by the HUD banner and the map tint.
function Theme.phaseColor(phase: string): Color3
	return Theme.Phase[phase] or Theme.Color.Text
end

function Theme.rarityColor(rarity: string): Color3
	return Theme.Rarity[rarity] or Theme.Rarity.common
end

--- Colour for a notification kind, so every surface agrees what "warn" means.
function Theme.kindColor(kind: string): Color3
	if kind == "good" then
		return Theme.Color.Safe
	elseif kind == "warn" then
		return Theme.Color.Warn
	elseif kind == "bad" or kind == "blackout" or kind == "blackbox" then
		return Theme.Color.Danger
	elseif kind == "rare" then
		return Theme.Rarity.legendary
	elseif kind == "info" or kind == "lore" then
		return Theme.Color.Cold
	end
	return Theme.Color.Amber
end

return Theme
