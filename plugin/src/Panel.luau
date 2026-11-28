--!strict
-- The plugin's panel: what it shows and how it is laid out. What the panel does, and when,
-- is decided in Main; this only draws it.
--
-- The panel can be docked anywhere in Studio, so it may be a narrow column beside the
-- Explorer, a wide strip under the viewport, or a small floating window. Things that can
-- sit side by side do so while they fit, sharing out the width between them, and go one
-- above the other when they do not: Studio's flex layout decides, at every width, so no
-- width leaves a gap beside them. Text wraps rather than being cut off, the whole panel
-- scrolls when it is taller than its window, and on a wide panel everything stops at a
-- width that still reads as lines. Its colours are Studio's own, and follow Studio when
-- the theme is changed.

local Panel = {}

export type Tone = "off" | "busy" | "ready" | "problem"

export type View = {
	toggle: TextButton,
	-- Shows or hides the live view.
	live: TextButton,
	-- Whether the live view is on, and the line saying what it shows.
	setLive: (on: boolean, text: string) -> (),
	-- Where the live view plays in the panel, and its view buttons.
	liveViewport: ViewportFrame,
	liveSide: TextButton,
	liveFront: TextButton,
	liveThreeQuarter: TextButton,
	-- Switches between the panel and beside the rig.
	liveBeside: TextButton,
	-- Shows the live view's viewport and buttons, or hides them; and which place it plays in.
	setLiveShown: (shown: boolean, beside: boolean) -> (),
	-- Whether the agent is at work on the clip playing, has left a draft, or saved it.
	setLiveAgent: (state: string, words: string) -> (),
	-- The line about the last edit; fresh while it has only just happened.
	setLiveEdit: (words: string, fresh: boolean) -> (),
	-- Playback: pause or play, the speeds, where the playhead is, the clip's keys.
	livePause: TextButton,
	liveSpeeds: { [number]: TextButton },
	setLivePaused: (paused: boolean) -> (),
	setLiveSpeed: (speed: number) -> (),
	setLiveClock: (words: string, share: number) -> (),
	setLiveTimeline: (duration: number, keyTimes: { number }) -> (),
	-- Called with how far along the bar the person pressed or dragged, from 0 to 1.
	onLiveScrub: (handler: (share: number) -> ()) -> (),
	-- A note to the agent about the moment showing.
	liveNoteBox: TextBox,
	liveSend: TextButton,
	setLiveNoteOutcome: (words: string) -> (),
	approve: TextButton,
	reject: TextButton,
	setAccess: (on: boolean) -> (),
	setStatus: (text: string, tone: Tone) -> (),
	-- The pairing code to show, or nil to hide pairing.
	setPairing: (code: string?) -> (),
	setNote: (text: string) -> (),
	setProposal: (text: string?, kind: ("replace" | "delete")?) -> (),
	setOutcome: (text: string) -> (),
	addNotice: (text: string) -> (),
	setVersion: (text: string) -> (),
	destroy: () -> (),
}

local MARGIN = 12
local GAP = 10
local TEXT_SIZE = 15
local SMALL_TEXT_SIZE = 13
-- Lines longer than this are hard to read, so text stops here on a wide panel.
local TEXT_WIDTH = 560
local BUTTON_HEIGHT = 30
-- The narrowest each part of a row is before it grows into the room left: below the sum
-- of them, the row's parts go one above the other, each then as wide as the panel.
local STATUS_WIDTH = 200
local TOGGLE_WIDTH = 190
local CHOICE_WIDTH = 150
local SCROLL_BAR = 6

-- What the panel says about the connection in each of its states, and the colour of the
-- dot beside it.
function Panel.describe(state: string, detail: string?): (string, Tone)
	if state == "ready" then
		return "Connected to the broker.", "ready"
	elseif state == "connecting" then
		return "Connecting to the broker...", "busy"
	elseif state == "unpaired" then
		return if detail then "Waiting for the pairing code to be registered." else "Not paired with the broker.",
			"busy"
	elseif state == "foreign" then
		return "Another program is using the broker port. Nothing was sent to it.", "problem"
	elseif state == "denied" and detail == "plugin_older" then
		return 'This plugin is older than the Keywright adapter, and the two cannot work together. Update the plugin: run "npx -y keywright@latest update", or with the files from the latest release, "node keywright.mjs install-plugin" (in a source checkout, "npm run install:plugin").',
			"problem"
	elseif state == "denied" and detail == "adapter_older" then
		return "The Keywright adapter is older than this plugin, and the two cannot work together. Update the adapter: reconnect it in your AI app if it runs through npx, or download keywright.mjs from the latest release (in a source checkout, git pull, npm install and npm run build), then reconnect it.",
			"problem"
	elseif state == "denied" then
		return `The broker refused the connection ({detail or "unknown"}).`, "problem"
	elseif state == "stopped" then
		return "Agent access is off.", "off"
	end
	return "Broker not reachable. Retrying...", "problem"
end

local function studioTheme(): StudioTheme
	return settings().Studio.Theme
end

local function color(name: Enum.StudioStyleGuideColor, modifier: Enum.StudioStyleGuideModifier?): Color3
	return studioTheme():GetColor(name, modifier or Enum.StudioStyleGuideModifier.Default)
end

-- Whether the theme is a dark one, from how light its background is.
local function dark(): boolean
	local background = color(Enum.StudioStyleGuideColor.MainBackground)
	return 0.2126 * background.R + 0.7152 * background.G + 0.0722 * background.B < 0.5
end

local function pad(item: Instance, vertical: number, horizontal: number)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, vertical)
	padding.PaddingBottom = UDim.new(0, vertical)
	padding.PaddingLeft = UDim.new(0, horizontal)
	padding.PaddingRight = UDim.new(0, horizontal)
	padding.Parent = item
end

local function rounded(item: Instance, radius: UDim)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius
	corner.Parent = item
end

-- A part of a row that grows into the room the row has left, sharing it evenly with the
-- others, and shrinks when it is alone on a line narrower than it.
local function flexible(item: GuiObject)
	local flex = Instance.new("UIFlexItem")
	flex.FlexMode = Enum.UIFlexMode.Fill
	flex.Parent = item
end

-- A row whose parts wrap onto lines of their own when they do not fit side by side.
local function row(parent: Instance, gap: number): UIListLayout
	local items = Instance.new("UIListLayout")
	items.SortOrder = Enum.SortOrder.LayoutOrder
	items.FillDirection = Enum.FillDirection.Horizontal
	items.Wraps = true
	items.Padding = UDim.new(0, gap)
	items.VerticalAlignment = Enum.VerticalAlignment.Center
	items.ItemLineAlignment = Enum.ItemLineAlignment.Center
	items.Parent = parent
	return items
end

local function edged(item: Instance): UIStroke
	local edge = Instance.new("UIStroke")
	edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	edge.Parent = item
	return edge
end

function Panel.new(widget: DockWidgetPluginGui): View
	local BODY = Font.fromEnum(Enum.Font.BuilderSans)
	local STRONG = Font.fromEnum(Enum.Font.BuilderSansBold)
	local CODE = Font.fromEnum(Enum.Font.RobotoMono)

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
		frame.BackgroundColor3 = color(Enum.StudioStyleGuideColor.MainBackground)
		frame.ScrollBarImageColor3 = color(Enum.StudioStyleGuideColor.ScrollBar)
	end)

	pad(frame, MARGIN, MARGIN)

	-- Items appear in the order given to them, not in the order of their names: a list
	-- sorted by name once put every button above every label, which left the buttons for
	-- a proposal on screen and the text explaining them out of sight.
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, GAP)
	layout.Parent = frame

	-- The canvas is as tall as what is in it with the margins, which the canvas's own
	-- automatic size does not count.
	local function fit()
		frame.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + 2 * MARGIN)
	end
	local fitting = layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)

	local function widest(item: GuiObject, width: number)
		local limit = Instance.new("UISizeConstraint")
		limit.MaxSize = Vector2.new(width, math.huge)
		limit.Parent = item
	end

	local function group(order: number, parent: Instance?): Frame
		local item = Instance.new("Frame")
		item.Size = UDim2.fromScale(1, 0)
		item.AutomaticSize = Enum.AutomaticSize.Y
		item.BackgroundTransparency = 1
		item.LayoutOrder = order
		item.Parent = parent or frame
		return item
	end

	local function list(parent: Instance, gap: number): UIListLayout
		local items = Instance.new("UIListLayout")
		items.SortOrder = Enum.SortOrder.LayoutOrder
		items.Padding = UDim.new(0, gap)
		items.Parent = parent
		return items
	end

	-- A line of text, as tall as its text needs. It is hidden while it has no text, so
	-- that it takes no room and leaves no gap in the list.
	local function text(order: number, parent: Instance?, size: number?): TextLabel
		local item = Instance.new("TextLabel")
		item.Size = UDim2.fromScale(1, 0)
		item.AutomaticSize = Enum.AutomaticSize.Y
		item.BackgroundTransparency = 1
		item.FontFace = BODY
		item.TextSize = size or TEXT_SIZE
		item.TextWrapped = true
		item.TextXAlignment = Enum.TextXAlignment.Left
		item.TextYAlignment = Enum.TextYAlignment.Top
		item.Text = ""
		item.Visible = false
		item.LayoutOrder = order
		painted(function()
			item.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
		end)
		widest(item, TEXT_WIDTH)
		item.Parent = parent or frame
		return item
	end

	local function say(item: TextLabel, words: string)
		item.Text = words
		item.Visible = words ~= ""
	end

	-- A button in Studio's colours, lighter under the pointer and darker while pressed.
	-- The main one of a choice is in the colour of a dialog's main button. The text wraps
	-- on a narrow panel, and the button grows to hold it.
	local mains: { [TextButton]: boolean } = {}
	local buttonPainters: { [TextButton]: () -> () } = {}
	local function button(words: string, order: number, parent: Instance?, main: boolean?): TextButton
		local item = Instance.new("TextButton")
		item.Size = UDim2.new(1, 0, 0, BUTTON_HEIGHT)
		item.AutomaticSize = Enum.AutomaticSize.Y
		item.AutoButtonColor = false
		item.FontFace = BODY
		item.TextSize = TEXT_SIZE
		item.TextWrapped = true
		item.Text = words
		item.LayoutOrder = order
		mains[item] = main == true
		pad(item, 5, 8)
		rounded(item, UDim.new(0, 4))
		local edge = edged(item)

		local modifier = Enum.StudioStyleGuideModifier.Default
		local function paint()
			local isMain = mains[item]
			local fill = if isMain
				then Enum.StudioStyleGuideColor.DialogMainButton
				else Enum.StudioStyleGuideColor.Button
			item.BackgroundColor3 = color(fill, modifier)
			item.TextColor3 = color(
				if isMain
					then Enum.StudioStyleGuideColor.DialogMainButtonText
					else Enum.StudioStyleGuideColor.ButtonText,
				modifier
			)
			edge.Color = color(if isMain then fill else Enum.StudioStyleGuideColor.ButtonBorder, modifier)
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

	-- A proposal waiting to be decided, at the top: what is asked, and the two answers
	-- directly below it, in a box that stands out from the rest of the panel.
	local card = group(10)
	card.Visible = false
	widest(card, TEXT_WIDTH)
	card.BackgroundTransparency = 0
	pad(card, 10, 10)
	rounded(card, UDim.new(0, 6))
	local cardEdge = edged(card)
	painted(function()
		card.BackgroundColor3 = color(Enum.StudioStyleGuideColor.InputFieldBackground)
		cardEdge.Color = color(Enum.StudioStyleGuideColor.DialogMainButton)
	end)
	list(card, 8)
	local cardTitle = text(1, card)
	cardTitle.FontFace = STRONG
	say(cardTitle, "An agent is asking to replace a clip")
	local cardText = text(2, card)
	local choices = group(3, card)
	row(choices, 8)
	local approve = button("Replace the clip", 1, choices, true)
	local reject = button("Keep the clip as it is", 2, choices)
	for _, choice in { approve, reject } do
		choice.Size = UDim2.fromOffset(CHOICE_WIDTH, BUTTON_HEIGHT)
		flexible(choice)
	end
	local outcome = text(20)

	-- The connection's state: a coloured dot and a line saying what it is, beside the
	-- switch for agent access on a wide panel, above it on a narrow one.
	local header = group(30)
	-- Held to the width of the text, so that the switch stays near the words beside it.
	widest(header, TEXT_WIDTH)
	row(header, GAP)
	local statusRow = group(1, header)
	statusRow.Size = UDim2.fromOffset(STATUS_WIDTH, 0)
	flexible(statusRow)
	local dot = Instance.new("Frame")
	dot.Size = UDim2.fromOffset(8, 8)
	-- Its middle on the middle of the status's first line, a line being as tall as its text.
	dot.AnchorPoint = Vector2.new(0, 0.5)
	dot.Position = UDim2.fromOffset(0, math.ceil(TEXT_SIZE / 2))
	dot.BorderSizePixel = 0
	rounded(dot, UDim.new(0.5, 0))
	dot.Parent = statusRow
	local status = text(1, statusRow)
	status.Position = UDim2.fromOffset(16, 0)
	status.Size = UDim2.new(1, -16, 0, 0)
	status.FontFace = STRONG
	local tone: Tone = "off"
	local function paintDot()
		dot.BackgroundColor3 = if tone == "ready"
			then (if dark() then Color3.fromRGB(88, 196, 120) else Color3.fromRGB(28, 132, 64))
			elseif tone == "busy" then color(Enum.StudioStyleGuideColor.WarningText)
			elseif tone == "problem" then color(Enum.StudioStyleGuideColor.ErrorText)
			else color(Enum.StudioStyleGuideColor.DimmedText)
	end
	painted(paintDot)
	local toggle = button("Turn on agent access", 2, header, true)
	toggle.Size = UDim2.fromOffset(TOGGLE_WIDTH, BUTTON_HEIGHT)
	flexible(toggle)

	-- Pairing: the code, and the command that registers it, each in a box it can be selected
	-- and copied from. Plugins cannot write to the clipboard, so a click selects the whole
	-- box for Ctrl+C.
	local pairing = group(40)
	pairing.Visible = false
	list(pairing, 6)
	local selections: { RBXScriptConnection } = {}
	local function copyable(order: number, size: number): TextBox
		local box = Instance.new("TextBox")
		box.Size = UDim2.fromScale(1, 0)
		box.AutomaticSize = Enum.AutomaticSize.Y
		box.FontFace = CODE
		box.TextSize = size
		box.TextWrapped = true
		box.TextXAlignment = Enum.TextXAlignment.Left
		box.TextEditable = false
		box.ClearTextOnFocus = false
		box.LayoutOrder = order
		pad(box, 6, 8)
		rounded(box, UDim.new(0, 4))
		local edge = edged(box)
		widest(box, TEXT_WIDTH)
		painted(function()
			box.BackgroundColor3 = color(Enum.StudioStyleGuideColor.InputFieldBackground)
			box.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
			edge.Color = color(Enum.StudioStyleGuideColor.InputFieldBorder)
		end)
		table.insert(
			selections,
			box.Focused:Connect(function()
				box.SelectionStart = 1
				box.CursorPosition = #box.Text + 1
			end)
		)
		box.Parent = pairing
		return box
	end
	local pairingText = text(1, pairing)
	local code = copyable(2, 20)
	local orText = text(3, pairing)
	say(orText, "Or run this in a terminal:")
	local command = copyable(4, 14)
	local copyHint = text(5, pairing, SMALL_TEXT_SIZE)
	say(
		copyHint,
		"Click a box to select it, then copy it with Ctrl+C (Cmd+C on a Mac). With the downloaded files, run node keywright.mjs pair with the same code, in their folder; in a source checkout, node dist/src/cli.js pair."
	)
	painted(function()
		copyHint.TextColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
	end)

	-- The live view: a switch, and a line saying what it shows.
	local liveRow = group(40)
	widest(liveRow, TEXT_WIDTH)
	row(liveRow, GAP)
	local liveButton = button("Show the live view", 1, liveRow)
	liveButton.Size = UDim2.fromOffset(TOGGLE_WIDTH, BUTTON_HEIGHT)
	local liveText = text(2, liveRow, SMALL_TEXT_SIZE)
	liveText.Size = UDim2.fromOffset(STATUS_WIDTH, 0)
	flexible(liveText)
	say(liveText, "Watch the clip an agent is working on, as it changes.")
	painted(function()
		liveText.TextColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
	end)
	-- Whether the agent is still at work on what plays: a dot and a line. A draft is not the
	-- final version, so a first rough pass is not taken for the result.
	local agentRow = group(41)
	agentRow.Visible = false
	widest(agentRow, TEXT_WIDTH)
	local agentDot = Instance.new("Frame")
	agentDot.Size = UDim2.fromOffset(10, 10)
	agentDot.AnchorPoint = Vector2.new(0, 0.5)
	agentDot.Position = UDim2.fromOffset(0, math.ceil(TEXT_SIZE / 2))
	agentDot.BorderSizePixel = 0
	rounded(agentDot, UDim.new(0.5, 0))
	agentDot.Parent = agentRow
	local agentText = text(1, agentRow)
	agentText.Position = UDim2.fromOffset(18, 0)
	agentText.Size = UDim2.new(1, -18, 0, 0)
	agentText.FontFace = STRONG
	local agentState = "idle"
	local function paintAgent()
		agentDot.BackgroundColor3 = if agentState == "saved"
			then (if dark() then Color3.fromRGB(88, 196, 120) else Color3.fromRGB(28, 132, 64))
			elseif agentState == "working" or agentState == "draft" then color(
				Enum.StudioStyleGuideColor.WarningText
			)
			else color(Enum.StudioStyleGuideColor.DimmedText)
	end
	painted(paintAgent)
	-- While the agent works, the dot pulses.
	local pulsing = game:GetService("RunService").Heartbeat:Connect(function()
		agentDot.BackgroundTransparency = if agentState == "working"
			then 0.55 - 0.45 * math.cos(os.clock() * math.pi * 2.4)
			else 0
	end)
	-- What the last edit did.
	local editText = text(42, nil, SMALL_TEXT_SIZE)
	local editFresh = false
	painted(function()
		editText.TextColor3 =
			color(if editFresh then Enum.StudioStyleGuideColor.MainText else Enum.StudioStyleGuideColor.DimmedText)
	end)
	-- The live view itself, in the panel: drag to turn it, scroll to zoom.
	local liveViewport = Instance.new("ViewportFrame")
	liveViewport.LayoutOrder = 43
	liveViewport.Size = UDim2.new(1, 0, 0, 300)
	liveViewport.Visible = false
	-- Takes the input over it, the wheel included, instead of passing it to the panel.
	liveViewport.Active = true
	liveViewport.BorderSizePixel = 0
	liveViewport.Ambient = Color3.fromRGB(170, 170, 170)
	liveViewport.LightColor = Color3.fromRGB(255, 255, 255)
	liveViewport.LightDirection = Vector3.new(-1, -2, -1)
	rounded(liveViewport, UDim.new(0, 6))
	widest(liveViewport, TEXT_WIDTH)
	painted(function()
		liveViewport.BackgroundColor3 = color(Enum.StudioStyleGuideColor.InputFieldBackground)
	end)
	liveViewport.Parent = frame
	-- The wheel zooms the live view, so the panel doesn't scroll while the pointer is on it.
	table.insert(
		selections,
		liveViewport.MouseEnter:Connect(function()
			frame.ScrollingEnabled = false
		end)
	)
	table.insert(
		selections,
		liveViewport.MouseLeave:Connect(function()
			frame.ScrollingEnabled = true
		end)
	)
	-- Playback: pause or play, how fast, and the time.
	local playback = group(44)
	playback.Visible = false
	widest(playback, TEXT_WIDTH)
	row(playback, 6)
	local livePause = button("Pause", 1, playback)
	livePause.Size = UDim2.fromOffset(80, BUTTON_HEIGHT)
	local liveSpeeds: { [number]: TextButton } = {}
	for index, speed in { 0.25, 0.5, 1 } do
		local item = button(`{speed}×`, 1 + index, playback)
		item.Size = UDim2.fromOffset(60, BUTTON_HEIGHT)
		liveSpeeds[speed] = item
	end
	local clockText = text(9, playback, SMALL_TEXT_SIZE)
	clockText.Size = UDim2.fromOffset(150, 0)
	flexible(clockText)
	-- The bar: the clip's length, a tick at each key, and the playhead. Press or drag on it
	-- to stop at a moment.
	local scrub = Instance.new("Frame")
	scrub.LayoutOrder = 45
	scrub.Size = UDim2.new(1, 0, 0, 22)
	scrub.Visible = false
	scrub.Active = true
	scrub.BorderSizePixel = 0
	rounded(scrub, UDim.new(0, 4))
	widest(scrub, TEXT_WIDTH)
	local scrubEdge = edged(scrub)
	local ticks = Instance.new("Frame")
	ticks.Size = UDim2.fromScale(1, 1)
	ticks.BackgroundTransparency = 1
	ticks.Parent = scrub
	local head = Instance.new("Frame")
	head.Size = UDim2.new(0, 3, 1, 0)
	head.AnchorPoint = Vector2.new(0.5, 0)
	head.BorderSizePixel = 0
	head.Parent = scrub
	painted(function()
		scrub.BackgroundColor3 = color(Enum.StudioStyleGuideColor.InputFieldBackground)
		scrubEdge.Color = color(Enum.StudioStyleGuideColor.InputFieldBorder)
		head.BackgroundColor3 = color(Enum.StudioStyleGuideColor.DialogMainButton)
		for _, tick in ticks:GetChildren() do
			if tick:IsA("Frame") then
				tick.BackgroundColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
			end
		end
	end)
	scrub.Parent = frame
	-- A drag detector follows a drag past the bar's ends and always sees it end; set not to
	-- move the bar, it only reports where the pointer is.
	local scrubbing = Instance.new("UIDragDetector")
	scrubbing.DragStyle = Enum.UIDragDetectorDragStyle.TranslatePlane
	scrubbing.ResponseStyle = Enum.UIDragDetectorResponseStyle.CustomOffset
	scrubbing.Parent = scrub
	local scrubHandler: ((share: number) -> ())? = nil
	local function scrubTo(position: Vector2)
		local width = scrub.AbsoluteSize.X
		if scrubHandler and width > 0 then
			(scrubHandler :: any)(math.clamp((position.X - scrub.AbsolutePosition.X) / width, 0, 1))
		end
	end
	table.insert(selections, scrubbing.DragStart:Connect(scrubTo))
	table.insert(selections, scrubbing.DragContinue:Connect(scrubTo))
	-- A note to the agent about the moment showing.
	local noteRow = group(46)
	noteRow.Visible = false
	widest(noteRow, TEXT_WIDTH)
	row(noteRow, 6)
	local noteBox = Instance.new("TextBox")
	noteBox.LayoutOrder = 1
	noteBox.Size = UDim2.fromOffset(STATUS_WIDTH, BUTTON_HEIGHT)
	noteBox.AutomaticSize = Enum.AutomaticSize.Y
	noteBox.FontFace = BODY
	noteBox.TextSize = SMALL_TEXT_SIZE
	noteBox.TextWrapped = true
	noteBox.TextXAlignment = Enum.TextXAlignment.Left
	noteBox.ClearTextOnFocus = false
	noteBox.Text = ""
	noteBox.PlaceholderText = "A note for the agent about this moment"
	pad(noteBox, 6, 8)
	rounded(noteBox, UDim.new(0, 4))
	flexible(noteBox)
	local noteEdge = edged(noteBox)
	painted(function()
		noteBox.BackgroundColor3 = color(Enum.StudioStyleGuideColor.InputFieldBackground)
		noteBox.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
		noteBox.PlaceholderColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
		noteEdge.Color = color(Enum.StudioStyleGuideColor.InputFieldBorder)
	end)
	noteBox.Parent = noteRow
	local liveSend = button("Send to the agent", 2, noteRow)
	liveSend.Size = UDim2.fromOffset(150, BUTTON_HEIGHT)
	local noteOutcome = text(3, noteRow, SMALL_TEXT_SIZE)
	painted(function()
		noteOutcome.TextColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
	end)

	local liveViews = group(48)
	liveViews.Visible = false
	widest(liveViews, TEXT_WIDTH)
	row(liveViews, 6)
	local function small(words: string, order: number): TextButton
		local item = button(words, order, liveViews)
		item.Size = UDim2.fromOffset(110, BUTTON_HEIGHT)
		return item
	end
	local liveSide = small("Side", 1)
	local liveFront = small("Front", 2)
	local liveThreeQuarter = small("Three-quarter", 3)
	local liveBeside = small("Beside the rig", 4)
	liveBeside.Size = UDim2.fromOffset(140, BUTTON_HEIGHT)

	-- Anything else to know about pairing, or about remembering access for this place.
	local note = text(50)
	-- Lines that stay, such as that this is a test build.
	local notices = 60
	-- At the bottom, which release this is: the first thing to know when the plugin and
	-- the adapter may not match.
	local version = text(1000, nil, SMALL_TEXT_SIZE)
	painted(function()
		version.TextColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
	end)

	local repainting = settings().Studio.ThemeChanged:Connect(function()
		for _, paint in painters do
			paint()
		end
	end)

	frame.Parent = widget
	fit()

	local view: View
	view = {
		toggle = toggle,
		live = liveButton,
		liveViewport = liveViewport,
		liveSide = liveSide,
		liveFront = liveFront,
		liveThreeQuarter = liveThreeQuarter,
		liveBeside = liveBeside,
		setLiveShown = function(shown: boolean, beside: boolean)
			agentRow.Visible = shown
			editText.Visible = shown and editText.Text ~= ""
			playback.Visible = shown
			scrub.Visible = shown
			noteRow.Visible = shown
			liveViewport.Visible = shown and not beside
			if not liveViewport.Visible then
				-- Hidden under the pointer, it never hears the pointer leave.
				frame.ScrollingEnabled = true
			end
			liveViews.Visible = shown
			for _, item in { liveSide, liveFront, liveThreeQuarter } do
				item.Visible = not beside
			end
			liveBeside.Text = if beside then "Show in the panel" else "Beside the rig"
		end,
		setLiveAgent = function(state: string, words: string)
			agentState = state
			say(agentText, words)
			paintAgent()
		end,
		setLiveEdit = function(words: string, fresh: boolean)
			editFresh = fresh
			say(editText, words)
			editText.FontFace = if fresh then STRONG else BODY
			editText.TextColor3 =
				color(if fresh then Enum.StudioStyleGuideColor.MainText else Enum.StudioStyleGuideColor.DimmedText)
		end,
		livePause = livePause,
		liveSpeeds = liveSpeeds,
		setLivePaused = function(paused: boolean)
			livePause.Text = if paused then "Play" else "Pause"
		end,
		setLiveSpeed = function(speed: number)
			for value, item in liveSpeeds do
				restyle(item, value == speed)
			end
		end,
		setLiveClock = function(words: string, share: number)
			say(clockText, words)
			head.Position = UDim2.fromScale(math.clamp(share, 0, 1), 0)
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
				tick.Size = UDim2.new(0, 1, 0.45, 0)
				tick.Position = UDim2.fromScale(math.clamp(time / duration, 0, 1), 0.55)
				tick.BorderSizePixel = 0
				tick.BackgroundColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
				tick.Parent = ticks
			end
		end,
		onLiveScrub = function(handler: (share: number) -> ())
			scrubHandler = handler
		end,
		liveNoteBox = noteBox,
		liveSend = liveSend,
		setLiveNoteOutcome = function(words: string)
			say(noteOutcome, words)
		end,
		setLive = function(on: boolean, words: string)
			liveButton.Text = if on then "Hide the live view" else "Show the live view"
			say(liveText, words)
		end,
		approve = approve,
		reject = reject,
		setAccess = function(on: boolean)
			toggle.Text = if on then "Turn off agent access" else "Turn on agent access"
			-- Turning access on is what the panel is there for; turning it off is not urged.
			restyle(toggle, not on)
		end,
		setStatus = function(words: string, next: Tone)
			tone = next
			say(status, words)
			paintDot()
		end,
		setPairing = function(given: string?)
			pairing.Visible = given ~= nil
			say(
				pairingText,
				if given
					then `Pair once, within 5 minutes of telling your AI app: "Pair Keywright with code {given}". A new code replaces this one after 15 minutes unused. The code is:`
					else ""
			)
			code.Text = given or ""
			command.Text = if given then `npx -y keywright@latest pair {given}` else ""
		end,
		setNote = function(words: string)
			say(note, words)
		end,
		setProposal = function(words: string?, kind: ("replace" | "delete")?)
			card.Visible = words ~= nil
			say(cardText, words or "")
			local deleting = kind == "delete"
			say(
				cardTitle,
				if deleting then "An agent is asking to delete a saved clip" else "An agent is asking to replace a clip"
			)
			approve.Text = if deleting then "Delete the clip" else "Replace the clip"
			reject.Text = if deleting then "Keep the clip" else "Keep the clip as it is"
		end,
		setOutcome = function(words: string)
			say(outcome, words)
		end,
		addNotice = function(words: string)
			notices += 1
			say(text(notices), words)
		end,
		setVersion = function(words: string)
			say(version, words)
		end,
		destroy = function()
			fitting:Disconnect()
			repainting:Disconnect()
			pulsing:Disconnect()
			for _, selecting in selections do
				selecting:Disconnect()
			end
			frame:Destroy()
		end,
	}
	return view
end

return Panel
