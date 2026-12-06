--!strict

local Style = require("./Style")
local Widgets = require("./Widgets")

local Access = {}

export type Tone = "off" | "busy" | "ready" | "problem"

-- The narrowest each part of a row is before it grows into the room left: below the sum
-- of them, the row's parts go one above the other, each then as wide as the panel.
local STATUS_WIDTH = 200
local TOGGLE_WIDTH = 190
local CHOICE_WIDTH = 150

function Access.new(ui: Widgets.Context)
	local codeFont = Font.fromEnum(Enum.Font.RobotoMono)
	-- A proposal waiting to be decided, at the top: what is asked, and the two answers
	-- directly below it, in a box that stands out from the rest of the panel.
	local card = ui.group(10)
	card.Visible = false
	Style.widest(card, Style.TEXT_WIDTH)
	card.BackgroundTransparency = 0
	Style.pad(card, 10, 10)
	Style.rounded(card, UDim.new(0, 6))
	local cardEdge = Style.edged(card)
	ui.painted(function()
		card.BackgroundColor3 = Style.color(Enum.StudioStyleGuideColor.InputFieldBackground)
		cardEdge.Color = Style.color(Enum.StudioStyleGuideColor.DialogMainButton)
	end)
	Style.list(card, 8)
	local cardTitle = ui.text(1, card)
	cardTitle.FontFace = ui.strong
	Style.say(cardTitle, "An agent is asking to replace a clip")
	local cardText = ui.text(2, card)
	local choices = ui.group(3, card)
	Style.row(choices, 8)
	local approve = ui.button("Replace the clip", 1, choices, true)
	local reject = ui.button("Keep the clip as it is", 2, choices)
	for _, choice in { approve, reject } do
		choice.Size = UDim2.fromOffset(CHOICE_WIDTH, Style.BUTTON_HEIGHT)
		Style.flexible(choice)
	end
	local outcome = ui.text(20)

	-- The connection's state: a coloured dot and a line saying what it is, beside the
	-- switch for agent access on a wide panel, above it on a narrow one.
	local header = ui.group(30)
	-- As wide as the live view's player, so that their right edges line up; the status
	-- takes the room and the switch keeps its width at the right.
	Style.widest(header, Style.PLAYER_WIDTH)
	Style.row(header, Style.GAP)
	local statusRow = ui.group(1, header)
	statusRow.Size = UDim2.fromOffset(STATUS_WIDTH, 0)
	Style.flexible(statusRow)
	local dot = Instance.new("Frame")
	dot.Size = UDim2.fromOffset(8, 8)
	-- Its middle on the middle of the status's first line, a line being as tall as its text.
	dot.AnchorPoint = Vector2.new(0, 0.5)
	dot.Position = UDim2.fromOffset(0, math.ceil(Style.TEXT_SIZE / 2))
	dot.BorderSizePixel = 0
	Style.rounded(dot, UDim.new(0.5, 0))
	dot.Parent = statusRow
	local status = ui.text(1, statusRow)
	status.Position = UDim2.fromOffset(16, 0)
	status.Size = UDim2.new(1, -16, 0, 0)
	status.FontFace = ui.strong
	local tone: Tone = "off"
	local function paintDot()
		dot.BackgroundColor3 = if tone == "ready"
			then (if Style.dark() then Color3.fromRGB(88, 196, 120) else Color3.fromRGB(28, 132, 64))
			elseif tone == "busy" then Style.color(Enum.StudioStyleGuideColor.WarningText)
			elseif tone == "problem" then Style.color(Enum.StudioStyleGuideColor.ErrorText)
			else Style.color(Enum.StudioStyleGuideColor.DimmedText)
	end
	ui.painted(paintDot)
	local toggle = ui.button("Turn on agent access", 2, header, true)
	toggle.Size = UDim2.fromOffset(TOGGLE_WIDTH, Style.BUTTON_HEIGHT)

	-- Pairing: the code, and the command that registers it, each in a box it can be selected
	-- and copied from. Plugins cannot write to the clipboard, so a click selects the whole
	-- box for Ctrl+C.
	local pairing = ui.group(40)
	pairing.Visible = false
	Style.list(pairing, 6)
	local function copyable(order: number, size: number): TextBox
		local box = Instance.new("TextBox")
		box.Size = UDim2.fromScale(1, 0)
		box.AutomaticSize = Enum.AutomaticSize.Y
		box.FontFace = codeFont
		box.TextSize = size
		box.TextWrapped = true
		box.TextXAlignment = Enum.TextXAlignment.Left
		box.TextEditable = false
		box.ClearTextOnFocus = false
		box.LayoutOrder = order
		Style.pad(box, 6, 8)
		Style.rounded(box, UDim.new(0, 4))
		local edge = Style.edged(box)
		Style.widest(box, Style.TEXT_WIDTH)
		ui.painted(function()
			box.BackgroundColor3 = Style.color(Enum.StudioStyleGuideColor.InputFieldBackground)
			box.TextColor3 = Style.color(Enum.StudioStyleGuideColor.MainText)
			edge.Color = Style.color(Enum.StudioStyleGuideColor.InputFieldBorder)
		end)
		ui.track(box.Focused:Connect(function()
			box.SelectionStart = 1
			box.CursorPosition = #box.Text + 1
		end))
		box.Parent = pairing
		return box
	end
	local pairingText = ui.text(1, pairing)
	local code = copyable(2, 20)
	local orText = ui.text(3, pairing)
	Style.say(orText, "Or run this in a terminal:")
	local command = copyable(4, 14)
	local copyHint = ui.text(5, pairing, Style.SMALL_TEXT_SIZE)
	Style.say(
		copyHint,
		"Click a box to select it, then copy it with Ctrl+C (Cmd+C on a Mac). With the downloaded files, run node keywright.mjs pair with the same code, in their folder; in a source checkout, node dist/src/cli.js pair."
	)
	ui.painted(function()
		copyHint.TextColor3 = Style.color(Enum.StudioStyleGuideColor.DimmedText)
	end)

	return {
		toggle = toggle,
		approve = approve,
		reject = reject,
		setAccess = function(on: boolean)
			toggle.Text = if on then "Turn off agent access" else "Turn on agent access"
			-- Turning access on is what the panel is there for; turning it off is not urged.
			ui.restyle(toggle, not on)
		end,
		setStatus = function(words: string, next: Tone)
			tone = next
			Style.say(status, words)
			paintDot()
		end,
		setPairing = function(given: string?)
			pairing.Visible = given ~= nil
			Style.say(
				pairingText,
				if given
					then `Pair once, within 5 minutes of telling your AI app: "Pair Keywright with code {given}". A new code replaces this one after 15 minutes unused. The code is:`
					else ""
			)
			code.Text = given or ""
			command.Text = if given then `npx -y keywright@latest pair {given}` else ""
		end,
		setProposal = function(words: string?, kind: ("replace" | "delete")?)
			card.Visible = words ~= nil
			Style.say(cardText, words or "")
			local deleting = kind == "delete"
			Style.say(
				cardTitle,
				if deleting then "An agent is asking to delete a saved clip" else "An agent is asking to replace a clip"
			)
			approve.Text = if deleting then "Delete the clip" else "Replace the clip"
			reject.Text = if deleting then "Keep the clip" else "Keep the clip as it is"
		end,
		setOutcome = function(words: string)
			Style.say(outcome, words)
		end,
	}
end

return Access
