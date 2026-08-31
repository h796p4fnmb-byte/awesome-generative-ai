--!strict
--[[
	AtmosphereController — what the city looks like, and what it does to you.

	This is where BLACKOUT earns its name. The phase change from dusk to night
	is a four-second lighting tween, not a cut: the sky drains, fog closes to
	the length of a street, and the world stops being a place you can see
	across.

	It also owns the Stalker's cues. Nothing here damages the player or reveals
	a position; every effect is designed to make you turn around.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)

local State = require(script.Parent.Parent.State)

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local AtmosphereController = {
	Name = "AtmosphereController",
	Priority = 35,
}

type PhaseLook = {
	clockTime: number,
	brightness: number,
	ambient: Color3,
	outdoorAmbient: Color3,
	fogColor: Color3,
	fogEnd: number,
	exposure: number,
	density: number, -- Atmosphere
	haze: number,
}

local LOOKS: { [string]: PhaseLook } = {
	day = {
		clockTime = 13, brightness = 2.4,
		ambient = Color3.fromRGB(58, 58, 62), outdoorAmbient = Color3.fromRGB(112, 114, 120),
		fogColor = Color3.fromRGB(150, 152, 158), fogEnd = 1600, exposure = 0,
		density = 0.32, haze = 1.4,
	},
	dusk = {
		clockTime = 17.6, brightness = 1.6,
		ambient = Color3.fromRGB(38, 32, 34), outdoorAmbient = Color3.fromRGB(84, 66, 62),
		fogColor = Color3.fromRGB(112, 78, 62), fogEnd = 900, exposure = 0.15,
		density = 0.42, haze = 2.4,
	},
	night = {
		clockTime = 0, brightness = 0.35,
		ambient = Color3.fromRGB(9, 10, 14), outdoorAmbient = Color3.fromRGB(18, 20, 30),
		fogColor = Color3.fromRGB(10, 11, 16), fogEnd = 170, exposure = 0.25,
		density = 0.5, haze = 3.2,
	},
	dawn = {
		clockTime = 6.2, brightness = 1.2,
		ambient = Color3.fromRGB(34, 34, 40), outdoorAmbient = Color3.fromRGB(76, 78, 92),
		fogColor = Color3.fromRGB(118, 118, 132), fogEnd = 800, exposure = 0.1,
		density = 0.4, haze = 2.0,
	},
	blackout = {
		clockTime = 0, brightness = 0.08,
		ambient = Color3.fromRGB(3, 3, 5), outdoorAmbient = Color3.fromRGB(7, 7, 11),
		fogColor = Color3.fromRGB(3, 3, 5), fogEnd = 95, exposure = 0.4,
		density = 0.62, haze = 4.2,
	},
}

local atmosphere: Atmosphere
local colorCorrection: ColorCorrectionEffect
local bloom: BloomEffect
local blur: BlurEffect
local flickerUntil = 0
local shakeAmount = 0
local nightVisionUntil = 0

-- ---------------------------------------------------------------------------

local function ensureEffects()
	atmosphere = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	atmosphere.Parent = Lighting

	colorCorrection = Lighting:FindFirstChild("BlackoutCC") :: ColorCorrectionEffect
		or Instance.new("ColorCorrectionEffect")
	colorCorrection.Name = "BlackoutCC"
	colorCorrection.Parent = Lighting

	bloom = Lighting:FindFirstChild("BlackoutBloom") :: BloomEffect or Instance.new("BloomEffect")
	bloom.Name = "BlackoutBloom"
	bloom.Intensity = 0.6
	bloom.Size = 20
	bloom.Threshold = 1.1
	bloom.Parent = Lighting

	blur = Lighting:FindFirstChild("BlackoutBlur") :: BlurEffect or Instance.new("BlurEffect")
	blur.Name = "BlackoutBlur"
	blur.Size = 0
	blur.Parent = Lighting
end

--- Applies a phase look. `duration` of 0 snaps (used on join).
local function applyLook(phase: string, duration: number)
	local look = LOOKS[phase] or LOOKS.day
	local info = TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)

	if duration <= 0 then
		Lighting.ClockTime = look.clockTime
		Lighting.Brightness = look.brightness
		Lighting.Ambient = look.ambient
		Lighting.OutdoorAmbient = look.outdoorAmbient
		Lighting.FogColor = look.fogColor
		Lighting.FogEnd = look.fogEnd
		Lighting.ExposureCompensation = look.exposure
		atmosphere.Density = look.density
		atmosphere.Haze = look.haze
		atmosphere.Color = look.fogColor
		return
	end

	TweenService:Create(Lighting, info, {
		ClockTime = look.clockTime,
		Brightness = look.brightness,
		Ambient = look.ambient,
		OutdoorAmbient = look.outdoorAmbient,
		FogColor = look.fogColor,
		FogEnd = look.fogEnd,
		ExposureCompensation = look.exposure,
	}):Play()

	TweenService:Create(atmosphere, info, {
		Density = look.density,
		Haze = look.haze,
		Color = look.fogColor,
	}):Play()

	-- The blackout gets a hard desaturation on top: colour drains out of the
	-- world for twenty minutes and comes back at dawn.
	TweenService:Create(colorCorrection, info, {
		Saturation = phase == "blackout" and -0.55 or (phase == "night" and -0.3 or 0),
		Contrast = phase == "blackout" and 0.22 or 0.05,
		TintColor = phase == "blackout" and Color3.fromRGB(210, 220, 255) or Color3.new(1, 1, 1),
	}):Play()
end

--- Underground has its own look regardless of the time of day.
local function districtOverride(districtId: string?)
	if districtId ~= "underground" then
		return
	end
	local info = TweenInfo.new(1.2)
	TweenService:Create(Lighting, info, {
		FogEnd = 75,
		FogColor = Color3.fromRGB(6, 7, 8),
		Brightness = 0.05,
	}):Play()
end

-- ---------------------------------------------------------------------------
-- stalker cues
-- ---------------------------------------------------------------------------

local function localFlashlight(): SpotLight?
	local character = player.Character
	local head = character and character:FindFirstChild("Head") :: BasePart?
	return head and head:FindFirstChild("Flashlight") :: SpotLight?
end

--- The flicker. Purely psychological: the light comes back every time.
local function flicker(duration: number)
	flickerUntil = os.clock() + duration
	task.spawn(function()
		local beam = localFlashlight()
		if not beam then
			return
		end
		local wasEnabled = beam.Enabled
		while os.clock() < flickerUntil do
			beam.Enabled = false
			task.wait(math.random(2, 7) / 100)
			beam.Enabled = wasEnabled
			task.wait(math.random(4, 16) / 100)
		end
		beam.Enabled = wasEnabled
	end)
end

local function onStalkerCue(payload: any)
	local kind = payload.kind

	if kind == "flicker" then
		flicker(1.4)
	elseif kind == "footsteps" or kind == "scrape" then
		shakeAmount = math.max(shakeAmount, 0.12)
	elseif kind == "breath" then
		TweenService:Create(colorCorrection, TweenInfo.new(0.8), { Contrast = 0.4 }):Play()
		task.delay(1.2, function()
			TweenService:Create(colorCorrection, TweenInfo.new(1.4), { Contrast = 0.22 }):Play()
		end)
	elseif kind == "commit" then
		-- It has decided. Everything narrows.
		TweenService:Create(Lighting, TweenInfo.new(0.6), { FogEnd = 55 }):Play()
		TweenService:Create(blur, TweenInfo.new(0.4), { Size = 6 }):Play()
		shakeAmount = 0.8
		task.delay(3, function()
			TweenService:Create(blur, TweenInfo.new(1.4), { Size = 0 }):Play()
			applyLook(State.phase.phase, 2)
		end)
	elseif kind == "attack" then
		shakeAmount = 1.6
		TweenService:Create(colorCorrection, TweenInfo.new(0.1), {
			TintColor = Color3.fromRGB(255, 160, 160),
		}):Play()
		task.delay(0.35, function()
			TweenService:Create(colorCorrection, TweenInfo.new(0.9), {
				TintColor = State.isBlackout() and Color3.fromRGB(210, 220, 255) or Color3.new(1, 1, 1),
			}):Play()
		end)
	end
end

-- ---------------------------------------------------------------------------

function AtmosphereController:NightVision(duration: number)
	nightVisionUntil = os.clock() + duration
	TweenService:Create(colorCorrection, TweenInfo.new(0.6), {
		Brightness = 0.28,
		TintColor = Color3.fromRGB(180, 255, 200),
		Saturation = -0.7,
	}):Play()
	task.delay(duration, function()
		if os.clock() >= nightVisionUntil then
			TweenService:Create(colorCorrection, TweenInfo.new(1.2), {
				Brightness = 0,
				TintColor = Color3.new(1, 1, 1),
				Saturation = State.isBlackout() and -0.55 or (State.isDark() and -0.3 or 0),
			}):Play()
		end
	end)
end

function AtmosphereController:Init()
	ensureEffects()
	applyLook("day", 0)
end

function AtmosphereController:Start()
	State.PhaseChanged:Connect(function()
		-- Dusk and the blackout get a long, deliberate transition; dawn snaps
		-- back faster, because relief should arrive quickly.
		local phase = State.phase.phase
		local duration = if phase == "night" or phase == "blackout"
			then 5
			elseif phase == "dusk" then 8
			else 2.5
		applyLook(phase, duration)
	end)

	State.BagChanged:Connect(function()
		districtOverride(State.bag.district)
	end)

	Net.on(Remotes.ToClient.STALKER_CUE, onStalkerCue)

	-- The grid going down in the district you are standing in is a visible
	-- event, not just a lighting value.
	State.PowerChanged:Connect(function(districtId: string?, powered: boolean)
		if powered then
			return
		end
		if districtId ~= nil and districtId ~= State.bag.district then
			return
		end
		shakeAmount = math.max(shakeAmount, 0.5)
		TweenService:Create(blur, TweenInfo.new(0.25), { Size = 10 }):Play()
		task.delay(0.5, function()
			TweenService:Create(blur, TweenInfo.new(1.2), { Size = 0 }):Play()
		end)
	end)
end

function AtmosphereController:Step(deltaTime: number)
	if shakeAmount > 0.001 then
		shakeAmount = math.max(0, shakeAmount - deltaTime * 1.6)
		local magnitude = shakeAmount * 0.35
		camera.CFrame = camera.CFrame
			* CFrame.Angles(
				(math.random() - 0.5) * magnitude * 0.02,
				(math.random() - 0.5) * magnitude * 0.02,
				(math.random() - 0.5) * magnitude * 0.01
			)
	end
end

return AtmosphereController
