--!strict
-- A cubic Hermite path for the point a pin holds, in the pin's reference frame.
local Roblox = require("../../Core/Roblox")
local Store = require("./Store")

local PinBlend = {}

export type Path = (number) -> Vector3

-- Run from the free end towards the hold. For a release, time runs backwards.
-- Estimate the incoming velocity from the frame outside the blend, so a key we
-- are replacing cannot pull the path back towards the old contact.
function PinBlend.path(
	freeAt: (number) -> Vector3,
	duration: number,
	edge: number,
	contact: number,
	target: Vector3,
	travel: Vector3
): Path?
	local span = contact - edge
	if math.abs(span) <= Store.TIME_TOLERANCE then
		return nil
	end
	local outside = math.clamp(edge - math.sign(span) / Store.FRAME_RATE, 0, duration)
	local start = freeAt(edge)
	local velocity = if math.abs(edge - outside) > Store.TIME_TOLERANCE
		then (start - freeAt(outside)) / (edge - outside)
		else Roblox.Vector3.new()
	return function(time: number): Vector3
		local u = math.clamp((time - edge) / span, 0, 1)
		local v = 1 - u
		return start:Lerp(target, u * u * (3 - 2 * u)) + (velocity * v - travel * u) * (span * u * v)
	end
end

return PinBlend
