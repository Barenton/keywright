--!strict
-- A single clock for every viewport. Playback only moves the copies in the window.
local Playback = require("../Panel/Playback")
local Style = require("../Panel/Style")
local Widgets = require("../Panel/Widgets")
local PlaybackRange = require("./PlaybackRange")
local LiveText = require("./LiveText")

local StudioPlayer = {}
StudioPlayer.HEIGHT = 2 * Style.MARGIN + 14 + 6 + Style.BUTTON_HEIGHT + 2

function StudioPlayer.mount(gui: DockWidgetPluginGui, duration: number, count: number, update: (number) -> ()): () -> ()
	local ui = Widgets.new()
	local group = ui.group(1)
	Style.list(group, 6)
	local controls = Playback.new(ui, group)
	ui.frame.Position = UDim2.new(0, 0, 1, -StudioPlayer.HEIGHT)
	ui.frame.Size = UDim2.new(1, 0, 0, StudioPlayer.HEIGHT)
	ui.mount(gui)

	local elapsed, speed = 0, 1
	local paused, looping = true, false
	local last = 0
	local function refresh()
		local share = elapsed / duration
		local index = PlaybackRange.index(share, count)
		if last ~= index then
			update(index)
			last = index
		end
		controls.setLivePaused(paused)
		controls.setLiveClock(LiveText.clock(elapsed, duration, speed, paused), share)
	end
	controls.livePause.Name = "PlayPause"
	controls.liveLoop.Name = "Loop"
	controls.liveSpeed.Name = "Speed"
	controls.setLiveLooping(looping)
	controls.setLiveSpeed(speed)
	ui.track(controls.livePause.MouseButton1Click:Connect(function()
		if elapsed >= duration then
			elapsed = 0
		end
		paused = not paused
		refresh()
	end))
	ui.track(controls.liveLoop.MouseButton1Click:Connect(function()
		looping = not looping
		controls.setLiveLooping(looping)
	end))
	ui.track(controls.liveSpeed.MouseButton1Click:Connect(function()
		speed = if speed == 1 then 0.5 elseif speed == 0.5 then 0.25 else 1
		controls.setLiveSpeed(speed)
		refresh()
	end))
	controls.onLiveScrub(function(share)
		paused = true
		elapsed = duration * share
		refresh()
	end)
	ui.track(game:GetService("RunService").Heartbeat:Connect(function(delta: number)
		if paused or not gui.Enabled then
			return
		end
		elapsed += delta * speed
		if elapsed >= duration then
			if looping then
				elapsed %= duration
			else
				elapsed = duration
				paused = true
			end
		end
		refresh()
	end))
	refresh()
	return ui.destroy
end

return StudioPlayer
