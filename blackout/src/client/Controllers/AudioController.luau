--!strict
--[[
	AudioController — cues and ambience.

	BLACKOUT is a listening game. A distant gunshot tells you a district is
	busy; the siren tells you to decide; footsteps behind you tell you to run.
	So sound is routed through one controller that knows the difference between
	something you should localise and something you should just feel.

	Asset ids are left at 0 deliberately. Drop your own uploaded ids into
	SOUNDS below; anything still 0 is skipped silently rather than erroring, so
	the game is fully playable before a single audio asset exists.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)

local State = require(script.Parent.Parent.State)

local player = Players.LocalPlayer

local AudioController = {
	Name = "AudioController",
	Priority = 40,
}

type SoundSpec = { id: number, volume: number, pitch: number?, spatial: boolean? }

--- Replace `id` with your uploaded audio asset ids.
local SOUNDS: { [string]: SoundSpec } = {
	siren = { id = 0, volume = 0.9 },
	blackout = { id = 0, volume = 1.0 },
	gunshot_distant = { id = 0, volume = 0.5, spatial = true },
	near_miss = { id = 0, volume = 0.6, spatial = true },
	reload = { id = 0, volume = 0.5 },
	dryfire = { id = 0, volume = 0.5 },
	stim = { id = 0, volume = 0.6 },
	stalker_scream = { id = 0, volume = 1.0 },
	footsteps = { id = 0, volume = 0.7, spatial = true },
	breath = { id = 0, volume = 0.8 },
	scrape = { id = 0, volume = 0.6, spatial = true },
	extract_start = { id = 0, volume = 0.7 },
	extract_done = { id = 0, volume = 0.8 },
	loot = { id = 0, volume = 0.4 },
}

--- Looping ambience per phase.
local AMBIENCE: { [string]: SoundSpec } = {
	day = { id = 0, volume = 0.25 },
	dusk = { id = 0, volume = 0.3 },
	night = { id = 0, volume = 0.4 },
	dawn = { id = 0, volume = 0.25 },
	blackout = { id = 0, volume = 0.5 },
}

local ambienceSound: Sound? = nil
local currentAmbience: string? = nil

-- ---------------------------------------------------------------------------

local function play(spec: SoundSpec, position: Vector3?)
	if spec.id == 0 then
		return -- no asset configured; the game plays fine without it
	end

	local sound = Instance.new("Sound")
	sound.SoundId = `rbxassetid://{spec.id}`
	sound.Volume = spec.volume
	sound.PlaybackSpeed = spec.pitch or 1

	if spec.spatial and position then
		-- Attach to a temporary anchored part so the sound is positional and
		-- the player can turn towards it.
		local emitter = Instance.new("Part")
		emitter.Anchored = true
		emitter.CanCollide = false
		emitter.CanQuery = false
		emitter.Transparency = 1
		emitter.Size = Vector3.one
		emitter.Position = position
		emitter.Parent = workspace
		sound.RollOffMaxDistance = 500
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.Parent = emitter
		sound:Play()
		task.delay(8, function()
			emitter:Destroy()
		end)
		return
	end

	sound.Parent = SoundService
	sound:Play()
	sound.Ended:Once(function()
		sound:Destroy()
	end)
	task.delay(12, function()
		if sound.Parent then
			sound:Destroy()
		end
	end)
end

local function setAmbience(phase: string)
	if currentAmbience == phase then
		return
	end
	currentAmbience = phase

	local spec = AMBIENCE[phase]
	if ambienceSound then
		local old = ambienceSound
		TweenService:Create(old, TweenInfo.new(2), { Volume = 0 }):Play()
		task.delay(2.2, function()
			old:Destroy()
		end)
		ambienceSound = nil
	end

	if not spec or spec.id == 0 then
		return
	end

	local sound = Instance.new("Sound")
	sound.SoundId = `rbxassetid://{spec.id}`
	sound.Looped = true
	sound.Volume = 0
	sound.Parent = SoundService
	sound:Play()
	TweenService:Create(sound, TweenInfo.new(2.5), { Volume = spec.volume }):Play()
	ambienceSound = sound
end

-- ---------------------------------------------------------------------------

function AudioController:Play(cue: string, position: Vector3?)
	local spec = SOUNDS[cue]
	if spec then
		play(spec, position)
	end
end

function AudioController:Init() end

function AudioController:Start()
	Net.on(Remotes.ToClient.SOUND_CUE, function(payload)
		local position: Vector3? = nil
		if typeof(payload.position) == "table" and #payload.position == 3 then
			position = Vector3.new(payload.position[1], payload.position[2], payload.position[3])
		end
		AudioController:Play(payload.cue, position)
	end)

	-- The Stalker's cues are audio first and everything else second.
	Net.on(Remotes.ToClient.STALKER_CUE, function(payload)
		local position: Vector3? = nil
		if typeof(payload.position) == "table" and #payload.position == 3 then
			position = Vector3.new(payload.position[1], payload.position[2], payload.position[3])
		end
		if payload.kind == "footsteps" or payload.kind == "scrape" or payload.kind == "breath" then
			AudioController:Play(payload.kind, position)
		elseif payload.kind == "commit" then
			AudioController:Play("stalker_scream")
		end
	end)

	State.PhaseChanged:Connect(function()
		setAmbience(State.phase.phase)
	end)
	setAmbience(State.phase.phase)
end

return AudioController
