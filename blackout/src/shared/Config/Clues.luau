--!strict
--[[
	Clues — the global investigation.

	Clues are the only progression in BLACKOUT that is not personal. Finding
	one credits your account AND adds to a cross-server counter; when enough
	players worldwide have found enough clues, the next chapter unlocks for
	everyone, permanently, and the map changes with it.

	The fiction: the blackout was not an accident. Sublevel 3 was running
	something. It is still running.
]]

export type Clue = {
	id: string,
	chapter: number,
	title: string,
	--- What the player reads when they pick it up.
	body: string,
	districtId: string,
	--- Loot table the clue can appear in, or nil for fixed world placement.
	source: string?,
	--- Weight relative to other clues in the same chapter.
	weight: number,
	--- Personal reward for a first-time find.
	rewardCash: number,
	rewardXp: number,
}

export type Chapter = {
	number: number,
	title: string,
	summary: string,
	--- Global clue count needed to unlock the NEXT chapter.
	threshold: number,
	--- What unlocking this chapter changes about the world.
	unlocks: { string },
}

local chapters: { Chapter } = {
	{
		number = 1,
		title = "Grid Down",
		summary = "Nine minutes past two in the morning, every substation in the city "
			.. "reported a fault at the same instant. Utilities called it cascade "
			.. "failure. Cascades do not start everywhere at once.",
		threshold = 250,
		unlocks = { "Maintenance hatches in the Suburbs can be opened." },
	},
	{
		number = 2,
		title = "The Contractor",
		summary = "The substations were serviced in the same fortnight by the same "
			.. "contractor. The contractor invoiced Vance Corp. Vance Corp has no "
			.. "record of hiring them.",
		threshold = 600,
		unlocks = { "Vance Tower executive floors unlock.", "Corporate keycards begin spawning." },
	},
	{
		number = 3,
		title = "Sublevel 3",
		summary = "Building plans for the Vance campus show two basement levels. The "
			.. "lift panel has three buttons. Structural drawings show a stairwell "
			.. "descending forty metres below the lowest recorded floor.",
		threshold = 1200,
		unlocks = { "Undercity access shafts open.", "Facility loot tables appear." },
	},
	{
		number = 4,
		title = "Containment",
		summary = "The facility ran on isolated power. When the grid went down, so did "
			.. "the isolation. Every door on Sublevel 3 defaults to open on power "
			.. "loss. Somebody wrote that into the specification on purpose.",
		threshold = 2400,
		unlocks = { "The Sublevel 3 blast door can be breached.", "Husks appear underground." },
	},
	{
		number = 5,
		title = "Subject Zero",
		summary = "Personnel files list forty-one staff. Forty were evacuated. The "
			.. "forty-first is recorded as 'remains on site, indefinite'.",
		threshold = 4000,
		unlocks = { "The Stalker's origin room becomes reachable.", "Prototype weapons spawn." },
	},
	{
		number = 6,
		title = "It Is Still Recording",
		summary = "The Black Box is not a flight recorder. It is a containment log, and "
			.. "it has been writing continuously since the night the lights went out.",
		threshold = 8000,
		unlocks = { "The true ending: escape the city with the Black Box." },
	},
}

local clues: { Clue } = {
	-- chapter 1
	{ id = "cl_substation_log", chapter = 1, title = "Substation Fault Log",
		body = "02:09:14 — FAULT. 02:09:14 — FAULT. 02:09:14 — FAULT. Fourteen stations. "
			.. "Same second. The technician has written in the margin: 'this is not possible'.",
		districtId = "suburbs", source = "residential", weight = 30, rewardCash = 1200, rewardXp = 90 },
	{ id = "cl_emergency_memo", chapter = 1, title = "Emergency Services Memo",
		body = "All units advised: do not enter the Vance campus perimeter. Awaiting "
			.. "guidance. No guidance ever arrived.",
		districtId = "suburbs", source = "retail", weight = 24, rewardCash = 1500, rewardXp = 110 },
	{ id = "cl_radio_transcript", chapter = 1, title = "Radio Transcript",
		body = "'—repeat, the outage is not weather. Do not send crews to the substations. "
			.. "Something is already there.' Signal lost at 02:41.",
		districtId = "industrial", source = "industrial", weight = 20, rewardCash = 2000, rewardXp = 140 },

	-- chapter 2
	{ id = "cl_invoice", chapter = 2, title = "Contractor Invoice",
		body = "MERIDIAN SYSTEMS — substation calibration, 14 sites, one fortnight. Paid "
			.. "in full by Vance Corp. Meridian Systems was incorporated eleven days "
			.. "before the first invoice and dissolved the day after the last.",
		districtId = "downtown", source = "corporate", weight = 26, rewardCash = 3500, rewardXp = 220 },
	{ id = "cl_access_badge", chapter = 2, title = "Meridian Access Badge",
		body = "The photograph has been scratched out. The clearance line reads: "
			.. "SUBLEVEL 3 — ESCORTED ONLY.",
		districtId = "industrial", source = "industrial", weight = 18, rewardCash = 4200, rewardXp = 260 },
	{ id = "cl_board_minutes", chapter = 2, title = "Board Minutes, Redacted",
		body = "Item 7: continued funding of [REDACTED] contingent on containment "
			.. "milestones. Item 8: legal advises the word 'containment' not appear in "
			.. "any further minutes.",
		districtId = "downtown", source = "corporate", weight = 16, rewardCash = 5000, rewardXp = 300 },

	-- chapter 3
	{ id = "cl_lift_panel", chapter = 3, title = "Lift Panel Schematic",
		body = "Two basement levels on the plan. Three buttons on the panel. The third "
			.. "has no label and no floor to open onto.",
		districtId = "downtown", source = "corporate", weight = 22, rewardCash = 7000, rewardXp = 400 },
	{ id = "cl_survey", chapter = 3, title = "Geotechnical Survey",
		body = "Void detected 41m below grade, extending 300m north under the "
			.. "industrial district. Not attributable to natural formation.",
		districtId = "underground", source = "undercity", weight = 20, rewardCash = 8500, rewardXp = 470 },
	{ id = "cl_maintenance_tape", chapter = 3, title = "Maintenance Recording",
		body = "'I'm on three. Nobody told me three was staffed. There's somebody at "
			.. "the end of the corridor and they haven't moved since I got here.'",
		districtId = "underground", source = "undercity", weight = 14, rewardCash = 11000, rewardXp = 560 },

	-- chapter 4
	{ id = "cl_door_spec", chapter = 4, title = "Door Control Specification",
		body = "On loss of primary and secondary power, all Sublevel 3 apertures shall "
			.. "FAIL OPEN. Signed off by three engineers. Two later resigned. The third "
			.. "is listed as remaining on site.",
		districtId = "underground", source = "facility", weight = 24, rewardCash = 15000, rewardXp = 700 },
	{ id = "cl_containment_log", chapter = 4, title = "Containment Log 118",
		body = "Subject remains responsive to light and vibration. Recommend all "
			.. "observation be conducted in darkness and silence.",
		districtId = "underground", source = "facility", weight = 18, rewardCash = 18000, rewardXp = 820 },

	-- chapter 5
	{ id = "cl_personnel", chapter = 5, title = "Personnel Manifest",
		body = "41 staff. 40 evacuated 03:12. Entry 41: 'remains on site, indefinite'. "
			.. "No name. No role. A hire date eleven days before the outage.",
		districtId = "underground", source = "facility", weight = 20, rewardCash = 26000, rewardXp = 1100 },
	{ id = "cl_growth_chart", chapter = 5, title = "Observation Chart",
		body = "A single line, climbing. The vertical axis is unlabelled. The horizontal "
			.. "axis is days since the grid went down, and it has not stopped.",
		districtId = "underground", source = "facility", weight = 14, rewardCash = 32000, rewardXp = 1400 },

	-- chapter 6
	{ id = "cl_black_box_manual", chapter = 6, title = "Recorder Handling Notice",
		body = "Unit is not to be removed from the containment envelope. Unit does not "
			.. "require external power. Unit has not stopped recording since "
			.. "installation and no one has established what it is recording.",
		districtId = "underground", source = "facility", weight = 12, rewardCash = 60000, rewardXp = 2400 },
}

-- ---------------------------------------------------------------------------

local Clues = {}
Clues.Chapters = chapters
Clues.List = clues

Clues.ById = {} :: { [string]: Clue }
for _, clue in ipairs(clues) do
	Clues.ById[clue.id] = clue
end

Clues.ByChapter = {} :: { [number]: { Clue } }
for _, clue in ipairs(clues) do
	local bucket = Clues.ByChapter[clue.chapter]
	if not bucket then
		bucket = {}
		Clues.ByChapter[clue.chapter] = bucket
	end
	table.insert(bucket, clue)
end

function Clues.get(id: string): Clue?
	return Clues.ById[id]
end

function Clues.chapter(number: number): Chapter?
	return chapters[number]
end

--- Turns a raw global clue count into the currently unlocked chapter number.
function Clues.chapterForGlobalCount(count: number): number
	local unlocked = 1
	for _, chapter in ipairs(chapters) do
		if count >= chapter.threshold then
			unlocked = math.min(chapter.number + 1, #chapters)
		end
	end
	return unlocked
end

--- Progress into the current chapter, as a 0..1 fraction, for the HUD bar.
function Clues.chapterProgress(count: number): number
	local current = Clues.chapterForGlobalCount(count)
	local previous = current > 1 and chapters[current - 1].threshold or 0
	local target = chapters[current].threshold
	if target <= previous then
		return 1
	end
	return math.clamp((count - previous) / (target - previous), 0, 1)
end

--- Clues that can appear in `lootTableId` at the current global chapter.
function Clues.candidatesFor(lootTableId: string, unlockedChapter: number): { Clue }
	local out = {}
	for _, clue in ipairs(clues) do
		if clue.source == lootTableId and clue.chapter <= unlockedChapter then
			table.insert(out, clue)
		end
	end
	return out
end

return Clues
