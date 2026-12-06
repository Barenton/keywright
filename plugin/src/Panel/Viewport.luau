--!strict

local Style = require("./Style")
local Widgets = require("./Widgets")

local Viewport = {}

function Viewport.new(ui: Widgets.Context, player: Frame)
	local liveViewport = Instance.new("ViewportFrame")
	liveViewport.LayoutOrder = 1
	liveViewport.Size = UDim2.new(1, 0, 0, 240)
	-- Takes the input over it, the wheel included, instead of passing it to the panel.
	liveViewport.Active = true
	liveViewport.BorderSizePixel = 0
	liveViewport.Ambient = Color3.fromRGB(170, 170, 170)
	liveViewport.LightColor = Color3.fromRGB(255, 255, 255)
	liveViewport.LightDirection = Vector3.new(-1, -2, -1)
	liveViewport.ClipsDescendants = true
	Style.rounded(liveViewport, UDim.new(0, 6))
	local viewportEdge = Style.edged(liveViewport)
	ui.painted(function()
		liveViewport.BackgroundColor3 = Style.color(Enum.StudioStyleGuideColor.InputFieldBackground)
		viewportEdge.Color = Style.color(Enum.StudioStyleGuideColor.Border)
	end)
	liveViewport.Parent = player
	-- As tall as the panel has room for once everything else is in it, so that a big panel
	-- is filled without scrolling; no taller than three quarters of its width, and never so
	-- short that the rig can't be made out.
	--
	-- Worked out once a frame, after the sizes it reads have settled, and changed only by
	-- 8 pixels or more: the panel's scroll bar coming or going changes the width by a few
	-- pixels, and the height following it each time would bring the bar back and forth
	-- without end.
	local sizingDue = false
	local function sizeNow()
		sizingDue = false
		if not liveViewport.Visible or not liveViewport.Parent then
			return
		end
		local width = liveViewport.AbsoluteSize.X
		local others = ui.layout.AbsoluteContentSize.Y - liveViewport.AbsoluteSize.Y
		local room = ui.frame.AbsoluteSize.Y - 2 * Style.MARGIN - others - 4
		local height = math.round(math.clamp(math.min(width * 0.75, room), 170, 1000))
		if math.abs(liveViewport.Size.Y.Offset - height) >= 8 then
			liveViewport.Size = UDim2.new(1, 0, 0, height)
		end
	end
	local function sizeViewport()
		if not sizingDue then
			sizingDue = true
			task.defer(sizeNow)
		end
	end
	ui.track(liveViewport:GetPropertyChangedSignal("AbsoluteSize"):Connect(sizeViewport))
	ui.track(ui.frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(sizeViewport))
	ui.track(ui.layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(sizeViewport))
	-- The wheel zooms the live view, so the panel doesn't scroll while the pointer is on it.
	ui.track(liveViewport.MouseEnter:Connect(function()
		ui.frame.ScrollingEnabled = false
	end))
	ui.track(liveViewport.MouseLeave:Connect(function()
		ui.frame.ScrollingEnabled = true
	end))
	-- Over the view, in its corners: how to turn it, and the camera's set views. Dark and
	-- translucent, so they read over the rig and the floor in either theme.
	local OVERLAY = Color3.fromRGB(20, 20, 24)
	local hint = Instance.new("TextLabel")
	hint.AnchorPoint = Vector2.new(0, 1)
	hint.Position = UDim2.new(0, 8, 1, -8)
	hint.Size = UDim2.fromOffset(0, 22)
	hint.AutomaticSize = Enum.AutomaticSize.X
	hint.BackgroundColor3 = OVERLAY
	hint.BackgroundTransparency = 0.45
	hint.TextColor3 = Color3.fromRGB(235, 235, 240)
	hint.FontFace = ui.body
	hint.TextSize = 12
	hint.Text = "Drag to turn · Scroll to zoom"
	Style.pad(hint, 3, 8)
	Style.rounded(hint, UDim.new(0, 11))
	hint.Parent = liveViewport
	local cameras = Instance.new("Frame")
	cameras.AnchorPoint = Vector2.new(1, 1)
	cameras.Position = UDim2.new(1, -8, 1, -8)
	cameras.Size = UDim2.fromOffset(0, 22)
	cameras.AutomaticSize = Enum.AutomaticSize.X
	cameras.BackgroundColor3 = OVERLAY
	cameras.BackgroundTransparency = 0.45
	Style.rounded(cameras, UDim.new(0, 11))
	local cameraList = Instance.new("UIListLayout")
	cameraList.FillDirection = Enum.FillDirection.Horizontal
	cameraList.SortOrder = Enum.SortOrder.LayoutOrder
	cameraList.Parent = cameras
	cameras.Parent = liveViewport
	local cameraButtons: { [string]: TextButton } = {}
	local function camera(name: string, words: string, order: number): TextButton
		local item = Instance.new("TextButton")
		item.LayoutOrder = order
		item.Size = UDim2.fromOffset(0, 22)
		item.AutomaticSize = Enum.AutomaticSize.X
		item.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		item.BackgroundTransparency = 1
		item.AutoButtonColor = false
		item.TextColor3 = Color3.fromRGB(235, 235, 240)
		item.FontFace = ui.body
		item.TextSize = 12
		item.Text = words
		Style.pad(item, 0, 9)
		Style.rounded(item, UDim.new(0, 11))
		item.MouseEnter:Connect(function()
			if item.BackgroundTransparency > 0.7 then
				item.BackgroundTransparency = 0.85
			end
		end)
		item.MouseLeave:Connect(function()
			if item.BackgroundTransparency > 0.7 then
				item.BackgroundTransparency = 1
			end
		end)
		item.Parent = cameras
		cameraButtons[name] = item
		return item
	end
	local liveSide = camera("side", "Side", 1)
	local liveFront = camera("front", "Front", 2)
	local liveThreeQuarter = camera("three_quarter", "¾", 3)
	local function chooseCamera(name: string?)
		for key, item in cameraButtons do
			local chosen = key == name
			item.BackgroundTransparency = if chosen then 0.72 else 1
			item.FontFace = if chosen then ui.strong else ui.body
		end
	end
	-- Turning the view by hand leaves the set views.
	ui.track(liveViewport.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			chooseCamera(nil)
		end
	end))
	-- The hint gives way on a narrow view, where it would run into the camera choices.
	local function placeOverlays()
		hint.Visible = liveViewport.AbsoluteSize.X >= cameras.AbsoluteSize.X + 210
	end
	ui.track(liveViewport:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeOverlays))

	return {
		frame = liveViewport,
		side = liveSide,
		front = liveFront,
		threeQuarter = liveThreeQuarter,
		setCamera = chooseCamera,
		setShown = function(shown: boolean, beside: boolean)
			liveViewport.Visible = shown and not beside
			if not liveViewport.Visible then
				-- Hidden under the pointer, it never hears the pointer leave.
				ui.frame.ScrollingEnabled = true
			end
			if shown then
				task.defer(sizeViewport)
				task.defer(placeOverlays)
			end
		end,
	}
end

return Viewport
