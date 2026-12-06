--!strict

local Icons = require("../Icons")
local Style = require("./Style")

local Widgets = {}
local SCROLL_BAR = 6

function Widgets.new()
	local BODY = Font.fromEnum(Enum.Font.BuilderSans)
	local STRONG = Font.fromEnum(Enum.Font.BuilderSansBold)

	local connections: { RBXScriptConnection } = {}
	local function track(connection: RBXScriptConnection)
		table.insert(connections, connection)
	end

	-- Everything whose colour comes from the theme, painted again when the theme changes.
	local painters: { () -> () } = {}
	local function painted(paint: () -> ())
		table.insert(painters, paint)
		paint()
	end

	local frame = Instance.new("ScrollingFrame")
	frame.Name = "Keywright"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BorderSizePixel = 0
	frame.ScrollingDirection = Enum.ScrollingDirection.Y
	frame.ScrollBarThickness = SCROLL_BAR
	-- The scroll bar takes its own room, beside what it scrolls, instead of covering it.
	frame.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
	frame.CanvasSize = UDim2.new()
	painted(function()
		frame.BackgroundColor3 = Style.color(Enum.StudioStyleGuideColor.MainBackground)
		frame.ScrollBarImageColor3 = Style.color(Enum.StudioStyleGuideColor.ScrollBar)
	end)

	Style.pad(frame, Style.MARGIN, Style.MARGIN)

	-- Items appear in the order given to them, not in the order of their names: a list
	-- sorted by name once put every button above every label, which left the buttons for
	-- a proposal on screen and the text explaining them out of sight.
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, Style.GAP)
	layout.Parent = frame

	-- The canvas is as tall as what is in it with the margins, which the canvas's own
	-- automatic size does not count.
	local function fit()
		frame.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + 2 * Style.MARGIN)
	end
	track(layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit))

	local function group(order: number, parent: Instance?): Frame
		local item = Instance.new("Frame")
		item.Size = UDim2.fromScale(1, 0)
		item.AutomaticSize = Enum.AutomaticSize.Y
		item.BackgroundTransparency = 1
		item.LayoutOrder = order
		item.Parent = parent or frame
		return item
	end

	-- A line of text, as tall as its text needs. It is hidden while it has no text, so
	-- that it takes no room and leaves no gap in the list.
	local function text(order: number, parent: Instance?, size: number?): TextLabel
		local item = Instance.new("TextLabel")
		item.Size = UDim2.fromScale(1, 0)
		item.AutomaticSize = Enum.AutomaticSize.Y
		item.BackgroundTransparency = 1
		item.FontFace = BODY
		item.TextSize = size or Style.TEXT_SIZE
		item.TextWrapped = true
		item.TextXAlignment = Enum.TextXAlignment.Left
		item.TextYAlignment = Enum.TextYAlignment.Top
		item.Text = ""
		item.Visible = false
		item.LayoutOrder = order
		painted(function()
			item.TextColor3 = Style.color(Enum.StudioStyleGuideColor.MainText)
		end)
		Style.widest(item, Style.TEXT_WIDTH)
		item.Parent = parent or frame
		return item
	end

	-- A button in Studio's colours, lighter under the pointer and darker while pressed.
	-- The main one of a choice is in the colour of a dialog's main button. The text wraps
	-- on a narrow panel, and the button grows to hold it.
	local mains: { [TextButton]: boolean } = {}
	local buttonPainters: { [TextButton]: () -> () } = {}
	local function button(words: string, order: number, parent: Instance?, main: boolean?): TextButton
		local item = Instance.new("TextButton")
		item.Size = UDim2.new(1, 0, 0, Style.BUTTON_HEIGHT)
		item.AutomaticSize = Enum.AutomaticSize.Y
		item.AutoButtonColor = false
		item.FontFace = BODY
		item.TextSize = Style.TEXT_SIZE
		item.TextWrapped = true
		item.Text = words
		item.LayoutOrder = order
		mains[item] = main == true
		Style.pad(item, 5, 8)
		Style.rounded(item, UDim.new(0, 4))
		local edge = Style.edged(item)

		local modifier = Enum.StudioStyleGuideModifier.Default
		local function paint()
			local isMain = mains[item]
			local fill = if isMain
				then Enum.StudioStyleGuideColor.DialogMainButton
				else Enum.StudioStyleGuideColor.Button
			item.BackgroundColor3 = Style.color(fill, modifier)
			item.TextColor3 = Style.color(
				if isMain
					then Enum.StudioStyleGuideColor.DialogMainButtonText
					else Enum.StudioStyleGuideColor.ButtonText,
				modifier
			)
			edge.Color = Style.color(if isMain then fill else Enum.StudioStyleGuideColor.ButtonBorder, modifier)
			local icon = item:FindFirstChild("Icon")
			if icon and icon:IsA("ImageLabel") then
				icon.ImageColor3 = item.TextColor3
			end
		end
		local function become(next: Enum.StudioStyleGuideModifier)
			modifier = next
			paint()
		end
		item.MouseEnter:Connect(function()
			become(Enum.StudioStyleGuideModifier.Hover)
		end)
		item.MouseLeave:Connect(function()
			become(Enum.StudioStyleGuideModifier.Default)
		end)
		item.MouseButton1Down:Connect(function()
			become(Enum.StudioStyleGuideModifier.Pressed)
		end)
		item.MouseButton1Up:Connect(function()
			become(Enum.StudioStyleGuideModifier.Hover)
		end)
		buttonPainters[item] = paint
		painted(paint)
		item.Parent = parent or frame
		return item
	end

	local function restyle(item: TextButton, main: boolean)
		mains[item] = main
		buttonPainters[item]()
	end

	-- Shows an icon on a button, as a square button, or its words while the icon has no
	-- image; `wide` is the button's width with words.
	local function iconize(item: TextButton, name: string, words: string, wide: number)
		local image = Icons.image(name)
		local icon = item:FindFirstChild("Icon") :: ImageLabel?
		if image then
			if not icon then
				local made = Instance.new("ImageLabel")
				made.Name = "Icon"
				made.Size = UDim2.fromOffset(18, 18)
				made.AnchorPoint = Vector2.new(0.5, 0.5)
				made.Position = UDim2.fromScale(0.5, 0.5)
				made.BackgroundTransparency = 1
				made.ScaleType = Enum.ScaleType.Fit
				made.Parent = item
				icon = made
			end
			(icon :: ImageLabel).Image = image;
			(icon :: ImageLabel).ImageColor3 = item.TextColor3
			item.Text = ""
			item.Size = UDim2.fromOffset(Style.BUTTON_HEIGHT + 6, Style.BUTTON_HEIGHT)
		else
			if icon then
				icon:Destroy()
			end
			item.Text = words
			item.Size = UDim2.fromOffset(wide, Style.BUTTON_HEIGHT)
		end
	end

	return {
		frame = frame,
		layout = layout,
		body = BODY,
		strong = STRONG,
		painted = painted,
		track = track,
		group = group,
		text = text,
		button = button,
		restyle = restyle,
		iconize = iconize,
		mount = function(widget: DockWidgetPluginGui)
			track(settings().Studio.ThemeChanged:Connect(function()
				for _, paint in painters do
					paint()
				end
			end))
			frame.Parent = widget
			fit()
		end,
		destroy = function()
			for _, connection in connections do
				connection:Disconnect()
			end
			frame:Destroy()
		end,
	}
end

export type Context = typeof(Widgets.new())

return Widgets
