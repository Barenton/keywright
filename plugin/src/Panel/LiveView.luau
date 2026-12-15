--!strict

local ClipTabs = require("./ClipTabs")
local Playback = require("./Playback")
local Style = require("./Style")
local Viewport = require("./Viewport")
local Widgets = require("./Widgets")

local LiveView = {}

function LiveView.new(ui: Widgets.Context)
	-- The live view, laid out like a video player: a header with its switches, a line on
	-- whether the agent is done, the view with its camera choices over it, the bar and the
	-- controls under it, and a note to the agent. Everything stays within the width of the
	-- text and wraps on a narrow panel; the view is as tall as the panel leaves room for.
	local liveHeader = ui.group(40)
	Style.widest(liveHeader, Style.PLAYER_WIDTH)
	Style.row(liveHeader, 6)
	local liveTitle = ui.text(1, liveHeader)
	liveTitle.Size = UDim2.fromOffset(70, 0)
	liveTitle.FontFace = ui.strong
	Style.flexible(liveTitle)
	Style.unbounded(liveTitle)
	Style.say(liveTitle, "Live view")
	local liveButton = ui.button("Show", 2, liveHeader, true)
	ui.iconize(liveButton, "show", "Show", 64)
	local liveBeside = ui.button("Beside the rig", 3, liveHeader)
	ui.iconize(liveBeside, "beside", "Beside the rig", 112)
	liveBeside.Visible = false
	local tabs = ClipTabs.new(ui)
	local liveText = ui.text(42, nil, Style.SMALL_TEXT_SIZE)
	ui.painted(function()
		liveText.TextColor3 = Style.color(Enum.StudioStyleGuideColor.DimmedText)
	end)
	Style.say(liveText, "Watch the clip an agent is working on, as it changes.")

	-- Whether the agent is done with what plays: a dot that pulses while it works, a short
	-- title, and a line saying what that means. A draft is not the final version, so a first
	-- rough pass is not taken for the result.
	local agentBlock = ui.group(43)
	agentBlock.Visible = false
	Style.widest(agentBlock, Style.TEXT_WIDTH)
	Style.list(agentBlock, 2)
	local agentRow = ui.group(1, agentBlock)
	local agentDot = Instance.new("Frame")
	agentDot.Size = UDim2.fromOffset(10, 10)
	agentDot.AnchorPoint = Vector2.new(0, 0.5)
	agentDot.Position = UDim2.fromOffset(0, math.ceil(Style.TEXT_SIZE / 2))
	agentDot.BorderSizePixel = 0
	Style.rounded(agentDot, UDim.new(0.5, 0))
	agentDot.Parent = agentRow
	local agentTitle = ui.text(1, agentRow)
	agentTitle.Position = UDim2.fromOffset(18, 0)
	agentTitle.Size = UDim2.new(1, -18, 0, 0)
	agentTitle.FontFace = ui.strong
	local agentDetail = ui.text(2, agentBlock, Style.SMALL_TEXT_SIZE)
	local editText = ui.text(3, agentBlock, Style.SMALL_TEXT_SIZE)
	local editFresh = false
	local agentState = "idle"
	local function paintAgent()
		agentDot.BackgroundColor3 = if agentState == "saved"
			then (if Style.dark() then Color3.fromRGB(88, 196, 120) else Color3.fromRGB(28, 132, 64))
			elseif agentState == "working" or agentState == "draft" then Style.color(
				Enum.StudioStyleGuideColor.WarningText
			)
			else Style.color(Enum.StudioStyleGuideColor.DimmedText)
		agentDetail.TextColor3 = Style.color(Enum.StudioStyleGuideColor.DimmedText)
		editText.TextColor3 = Style.color(
			if editFresh then Enum.StudioStyleGuideColor.MainText else Enum.StudioStyleGuideColor.DimmedText
		)
	end
	ui.painted(paintAgent)
	-- While the agent works, the dot pulses.
	ui.track(game:GetService("RunService").Heartbeat:Connect(function()
		agentDot.BackgroundTransparency = if agentState == "working"
			then 0.55 - 0.45 * math.cos(os.clock() * math.pi * 2.4)
			else 0
	end))

	-- The player: the view, the bar under it and the controls, held close together.
	local player = ui.group(44)
	player.Visible = false
	Style.widest(player, Style.PLAYER_WIDTH)
	Style.list(player, 6)
	local viewport = Viewport.new(ui, player)
	local playback = Playback.new(ui, player)

	-- A note to the agent about the moment showing.
	local noteBlock = ui.group(45)
	noteBlock.Visible = false
	Style.widest(noteBlock, Style.PLAYER_WIDTH)
	Style.list(noteBlock, 4)
	local noteRow = ui.group(1, noteBlock)
	-- The button is as tall as the box, which grows as a note runs onto more lines.
	Style.row(noteRow, 6).ItemLineAlignment = Enum.ItemLineAlignment.Stretch
	local noteBox = Instance.new("TextBox")
	noteBox.LayoutOrder = 1
	noteBox.Size = UDim2.fromOffset(160, Style.BUTTON_HEIGHT)
	noteBox.AutomaticSize = Enum.AutomaticSize.Y
	noteBox.FontFace = ui.body
	noteBox.TextSize = Style.SMALL_TEXT_SIZE
	noteBox.TextWrapped = true
	noteBox.TextXAlignment = Enum.TextXAlignment.Left
	noteBox.ClearTextOnFocus = false
	noteBox.Text = ""
	noteBox.PlaceholderText = "Note to the agent"
	Style.pad(noteBox, 7, 8)
	Style.rounded(noteBox, UDim.new(0, 4))
	Style.flexible(noteBox)
	local noteEdge = Style.edged(noteBox)
	ui.painted(function()
		noteBox.BackgroundColor3 = Style.color(Enum.StudioStyleGuideColor.InputFieldBackground)
		noteBox.TextColor3 = Style.color(Enum.StudioStyleGuideColor.MainText)
		noteBox.PlaceholderColor3 = Style.color(Enum.StudioStyleGuideColor.DimmedText)
		noteEdge.Color = Style.color(Enum.StudioStyleGuideColor.InputFieldBorder)
	end)
	noteBox.Parent = noteRow
	local liveSend = ui.button("Send", 2, noteRow)
	ui.iconize(liveSend, "send", "Send", 72)
	local noteOutcome = ui.text(2, noteBlock, Style.SMALL_TEXT_SIZE)
	ui.painted(function()
		noteOutcome.TextColor3 = Style.color(Enum.StudioStyleGuideColor.DimmedText)
	end)

	return {
		tabs = tabs,
		viewport = viewport,
		playback = playback,
		live = liveButton,
		liveBeside = liveBeside,
		setLiveShown = function(shown: boolean, beside: boolean)
			if not shown then
				tabs.hide()
			end
			agentBlock.Visible = shown
			player.Visible = shown
			noteBlock.Visible = shown
			liveBeside.Visible = shown
			viewport.setShown(shown, beside)
			if beside then
				ui.iconize(liveBeside, "panel", "In the panel", 112)
			else
				ui.iconize(liveBeside, "beside", "Beside the rig", 112)
			end
		end,
		setLiveAgent = function(state: string, title: string, detail: string)
			agentState = state
			Style.say(agentTitle, title)
			Style.say(agentDetail, detail)
			paintAgent()
		end,
		setLiveEdit = function(words: string, fresh: boolean)
			editFresh = fresh
			Style.say(editText, words)
			editText.FontFace = if fresh then ui.strong else ui.body
			paintAgent()
		end,
		liveNoteBox = noteBox,
		liveSend = liveSend,
		setLiveNoteOutcome = function(words: string)
			Style.say(noteOutcome, words)
		end,
		setLive = function(on: boolean, words: string)
			if on then
				ui.iconize(liveButton, "hide", "Hide", 64)
			else
				ui.iconize(liveButton, "show", "Show", 64)
			end
			ui.restyle(liveButton, not on)
			Style.say(liveText, words)
		end,
	}
end

return LiveView
