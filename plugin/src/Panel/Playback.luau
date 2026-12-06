--!strict

local Style = require("./Style")
local Widgets = require("./Widgets")

local Playback = {}

function Playback.new(ui: Widgets.Context, player: Frame)
	-- The bar: the clip's length, a tick at each key, and the playhead. Press or drag on it
	-- to stop at a moment.
	local scrub = Instance.new("Frame")
	scrub.LayoutOrder = 2
	scrub.Size = UDim2.new(1, 0, 0, 14)
	scrub.Active = true
	scrub.BorderSizePixel = 0
	Style.rounded(scrub, UDim.new(0, 7))
	local scrubEdge = Style.edged(scrub)
	local played = Instance.new("Frame")
	played.Size = UDim2.fromScale(0, 1)
	played.BorderSizePixel = 0
	Style.rounded(played, UDim.new(0, 7))
	played.Parent = scrub
	local ticks = Instance.new("Frame")
	ticks.Size = UDim2.fromScale(1, 1)
	ticks.BackgroundTransparency = 1
	ticks.Parent = scrub
	local head = Instance.new("Frame")
	head.Size = UDim2.fromOffset(12, 12)
	head.AnchorPoint = Vector2.new(0.5, 0.5)
	head.Position = UDim2.fromScale(0, 0.5)
	head.BorderSizePixel = 0
	Style.rounded(head, UDim.new(0.5, 0))
	local headEdge = Style.edged(head)
	headEdge.Thickness = 2
	head.Parent = scrub
	local function paintTicks()
		for _, tick in ticks:GetChildren() do
			if tick:IsA("Frame") then
				tick.BackgroundColor3 = Style.color(Enum.StudioStyleGuideColor.DimmedText)
			end
		end
	end
	ui.painted(function()
		scrub.BackgroundColor3 = Style.color(Enum.StudioStyleGuideColor.InputFieldBackground)
		scrubEdge.Color = Style.color(Enum.StudioStyleGuideColor.InputFieldBorder)
		played.BackgroundColor3 = Style.color(Enum.StudioStyleGuideColor.DialogMainButton)
		played.BackgroundTransparency = 0.55
		head.BackgroundColor3 = Style.color(Enum.StudioStyleGuideColor.MainBackground)
		headEdge.Color = Style.color(Enum.StudioStyleGuideColor.DialogMainButton)
		paintTicks()
	end)
	scrub.Parent = player
	-- A drag detector follows a drag past the bar's ends and always sees it end; set not to
	-- move the bar, it only reports where the pointer is.
	local scrubbing = Instance.new("UIDragDetector")
	scrubbing.DragStyle = Enum.UIDragDetectorDragStyle.TranslatePlane
	scrubbing.ResponseStyle = Enum.UIDragDetectorResponseStyle.CustomOffset
	scrubbing.Parent = scrub
	local scrubHandler: ((share: number) -> ())? = nil
	-- The handle's middle runs from one handle's half-width inside each end to the other, so
	-- that it never hangs over the bar's ends.
	local HANDLE = 12
	local function scrubTo(position: Vector2)
		local width = scrub.AbsoluteSize.X - HANDLE
		if scrubHandler and width > 0 then
			(scrubHandler :: any)(math.clamp((position.X - scrub.AbsolutePosition.X - HANDLE / 2) / width, 0, 1))
		end
	end
	ui.track(scrubbing.DragStart:Connect(scrubTo))
	ui.track(scrubbing.DragContinue:Connect(scrubTo))

	-- The controls: play or pause, the time, and the speed, which a press steps through.
	local controls = ui.group(3, player)
	Style.row(controls, 6)
	local livePause = ui.button("Pause", 1, controls)
	ui.iconize(livePause, "pause", "Pause", 64)
	local liveLoop = ui.button("Loop", 2, controls)
	ui.iconize(liveLoop, "loop", "Loop", 56)
	local clockText = ui.text(3, controls, Style.SMALL_TEXT_SIZE)
	clockText.Size = UDim2.fromOffset(70, 0)
	Style.flexible(clockText)
	Style.unbounded(clockText)
	ui.painted(function()
		clockText.TextColor3 = Style.color(Enum.StudioStyleGuideColor.DimmedText)
	end)
	local shownPaused: boolean? = nil
	local liveSpeed = ui.button("1×", 4, controls)
	liveSpeed.Size = UDim2.fromOffset(48, Style.BUTTON_HEIGHT)

	return {
		livePause = livePause,
		liveLoop = liveLoop,
		liveSpeed = liveSpeed,
		setLiveLooping = function(on: boolean)
			ui.restyle(liveLoop, on)
		end,
		setLivePaused = function(paused: boolean)
			-- Told every frame; drawn again only when it changes.
			if paused == shownPaused then
				return
			end
			shownPaused = paused
			if paused then
				ui.iconize(livePause, "play", "Play", 64)
			else
				ui.iconize(livePause, "pause", "Pause", 64)
			end
		end,
		setLiveSpeed = function(speed: number)
			liveSpeed.Text = `{speed}×`
			ui.restyle(liveSpeed, speed ~= 1)
		end,
		setLiveClock = function(words: string, share: number)
			Style.say(clockText, words)
			local at = math.clamp(share, 0, 1)
			local inset = HANDLE / 2 - HANDLE * at
			head.Position = UDim2.new(at, inset, 0.5, 0)
			played.Size = UDim2.new(at, inset + HANDLE / 2, 1, 0)
		end,
		setLiveTimeline = function(duration: number, keyTimes: { number })
			ticks:ClearAllChildren()
			-- A tick for each key, unless there are so many (a key every frame, after a pin)
			-- that they would fill the bar and mark nothing.
			if duration <= 0 or #keyTimes > 60 then
				return
			end
			for _, time in keyTimes do
				local tick = Instance.new("Frame")
				tick.Size = UDim2.new(0, 2, 0, 4)
				tick.AnchorPoint = Vector2.new(0.5, 0.5)
				local at = math.clamp(time / duration, 0, 1)
				tick.Position = UDim2.new(at, HANDLE / 2 - HANDLE * at, 0.5, 0)
				tick.BorderSizePixel = 0
				Style.rounded(tick, UDim.new(0.5, 0))
				tick.Parent = ticks
			end
			paintTicks()
		end,
		onLiveScrub = function(handler: (share: number) -> ())
			scrubHandler = handler
		end,
	}
end

return Playback
