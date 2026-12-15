--!strict
local Style = require("./Style")
local Widgets = require("./Widgets")

local ClipTabs = {}

function ClipTabs.new(ui: Widgets.Context)
	local row = ui.group(41)
	Style.widest(row, Style.PLAYER_WIDTH)
	row.Name = "ClipTabs"
	row.Visible = false
	row.AutomaticSize = Enum.AutomaticSize.None
	row.Size = UDim2.new(1, 0, 0, Style.BUTTON_HEIGHT + 8)
	local latest = ui.button("Latest", 0, row, true)
	latest.Size = UDim2.fromOffset(64, Style.BUTTON_HEIGHT)
	latest.TextSize = Style.SMALL_TEXT_SIZE

	-- Keep Latest in reach while scrolling through a long list of clips.
	local strip = Instance.new("ScrollingFrame")
	strip.BackgroundTransparency = 1
	strip.BorderSizePixel = 0
	strip.Position = UDim2.fromOffset(70, 0)
	strip.Size = UDim2.new(1, -70, 1, 0)
	strip.ScrollingDirection = Enum.ScrollingDirection.X
	strip.AutomaticCanvasSize = Enum.AutomaticSize.X
	strip.CanvasSize = UDim2.new()
	strip.ScrollBarThickness = 5
	strip.Parent = row
	local layout = Style.row(strip, 5)
	layout.Wraps = false
	layout.VerticalAlignment = Enum.VerticalAlignment.Top
	ui.painted(function()
		strip.ScrollBarImageColor3 = Style.color(Enum.StudioStyleGuideColor.ScrollBar)
	end)

	local selectClip: (string?) -> () = function() end
	latest.Activated:Connect(function()
		selectClip(nil)
	end)
	-- Reuse buttons (and their theme painters) as clips come and go.
	local buttons: { TextButton } = {}
	local ids: { string } = {}
	local function add(index: number): TextButton
		local button = ui.button("", index, strip)
		button.AutomaticSize = Enum.AutomaticSize.X
		button.Size = UDim2.fromOffset(56, Style.BUTTON_HEIGHT)
		button.TextSize = Style.SMALL_TEXT_SIZE
		button.TextWrapped = false
		button.TextTruncate = Enum.TextTruncate.AtEnd
		Style.widest(button, 164)
		button.Activated:Connect(function()
			selectClip(ids[index])
		end)
		buttons[index] = button
		return button
	end

	local previous: { { id: string, name: string, changedAt: number } } = {}
	local previousChoice: string? = nil
	local function update(choices: { { id: string, name: string, changedAt: number } }, chosen: string?)
		row.Visible = #choices > 1 or chosen ~= nil or (#choices == 1 and choices[1].changedAt == 0)
		-- The player polls four times a second. A revision alone changes no tab.
		local changed = chosen ~= previousChoice or #choices ~= #previous
		if not changed then
			for index, item in choices do
				if item.id ~= previous[index].id or item.name ~= previous[index].name then
					changed = true
					break
				end
			end
		end
		if not changed then
			return
		end
		previous, previousChoice = choices, chosen
		ui.restyle(latest, chosen == nil)
		local names: { [string]: number } = {}
		for _, item in choices do
			names[item.name] = (names[item.name] or 0) + 1
		end
		for index, item in choices do
			local button = buttons[index] or add(index)
			ids[index] = item.id
			local number = string.match(item.id, "%d+$") or item.id
			button.Text = if names[item.name] > 1 then `#{number} · {item.name}` else item.name
			button.Visible = true
			ui.restyle(button, item.id == chosen)
		end
		for index = #choices + 1, #buttons do
			buttons[index].Visible = false
		end
	end

	return {
		update = update,
		hide = function()
			row.Visible = false
		end,
		onSelect = function(handler: (string?) -> ())
			selectClip = handler
		end,
	}
end

return ClipTabs
