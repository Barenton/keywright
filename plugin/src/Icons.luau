--!strict
-- The panel's icons, as Roblox image assets. A plugin can only show images Roblox hosts, so
-- each icon is uploaded once and its asset ID put here. An icon without an ID is not shown:
-- its button keeps its words instead, so the panel works whatever is filled in.
--
-- Each is a white glyph on a transparent background, so that the panel tints it to the
-- theme's text colour. They are Lucide icons (https://lucide.dev, ISC licence): eye,
-- eye-off, box, app-window, play, pause, repeat and send-horizontal, 64 by 64 pixels.

local Icons = {}

Icons.IDS = {
	-- Show and hide the live view.
	show = "94981267629616",
	hide = "72903944374410",
	-- Play it beside the rig, or back in the panel.
	beside = "71123793408289",
	panel = "77958664407799",
	-- Playback.
	play = "123408218388584",
	pause = "99430399570351",
	loop = "104907894160984",
	-- Send a note to the agent.
	send = "72908406812523",
} :: { [string]: string }

-- The image for an icon, or nil while it has no asset ID.
function Icons.image(name: string): string?
	local id = Icons.IDS[name]
	if id and string.match(id, "^%d+$") then
		return "rbxassetid://" .. id
	end
	return nil
end

return Icons
