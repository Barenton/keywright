--!strict

local Style = {}

Style.MARGIN = 12
Style.GAP = 10
Style.TEXT_SIZE = 15
Style.SMALL_TEXT_SIZE = 13
-- Lines longer than this are hard to read, so text stops here on a wide panel.
Style.TEXT_WIDTH = 560
-- The live view's player is not held to a line's width: on a big panel it uses the room.
Style.PLAYER_WIDTH = 1400
Style.BUTTON_HEIGHT = 30

local function studioTheme(): StudioTheme
	return settings().Studio.Theme
end

function Style.color(name: Enum.StudioStyleGuideColor, modifier: Enum.StudioStyleGuideModifier?): Color3
	return studioTheme():GetColor(name, modifier or Enum.StudioStyleGuideModifier.Default)
end

-- Whether the theme is a dark one, from how light its background is.
function Style.dark(): boolean
	local background = Style.color(Enum.StudioStyleGuideColor.MainBackground)
	return 0.2126 * background.R + 0.7152 * background.G + 0.0722 * background.B < 0.5
end

function Style.pad(item: Instance, vertical: number, horizontal: number)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, vertical)
	padding.PaddingBottom = UDim.new(0, vertical)
	padding.PaddingLeft = UDim.new(0, horizontal)
	padding.PaddingRight = UDim.new(0, horizontal)
	padding.Parent = item
end

function Style.rounded(item: Instance, radius: UDim)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius
	corner.Parent = item
end

-- A part of a row that grows into the room the row has left, sharing it evenly with the
-- others, and shrinks when it is alone on a line narrower than it.
function Style.flexible(item: GuiObject)
	local flex = Instance.new("UIFlexItem")
	flex.FlexMode = Enum.UIFlexMode.Fill
	flex.Parent = item
end

-- A row whose parts wrap onto lines of their own when they do not fit side by side.
function Style.row(parent: Instance, gap: number): UIListLayout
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

function Style.edged(item: Instance): UIStroke
	local edge = Instance.new("UIStroke")
	edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	edge.Parent = item
	return edge
end

function Style.widest(item: GuiObject, width: number)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(width, math.huge)
	limit.Parent = item
end

-- Lets a line of text in a row grow into all the room the row has, past a line's width,
-- so that what follows it in the row sits at the row's right edge.
function Style.unbounded(item: GuiObject)
	for _, limit in item:GetChildren() do
		if limit:IsA("UISizeConstraint") then
			limit:Destroy()
		end
	end
end

function Style.list(parent: Instance, gap: number): UIListLayout
	local items = Instance.new("UIListLayout")
	items.SortOrder = Enum.SortOrder.LayoutOrder
	items.Padding = UDim.new(0, gap)
	items.Parent = parent
	return items
end

function Style.say(item: TextLabel, words: string)
	item.Text = words
	item.Visible = words ~= ""
end

return Style
