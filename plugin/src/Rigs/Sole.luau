--!strict
-- Shared by clip validation and Studio transition scans.
local Roblox = require("../Core/Roblox")

local Sole = {}
Sole.MOVING_FLOOR = 0.5 -- Slower movement is treated as a stationary floor.
export type Points = { { number } }

function Sole.points(placed: CFrame, size: Vector3): Points
	local points = {}
	for _, along in { -0.5, 0.5, 0 } do
		local point = placed:PointToWorldSpace(Roblox.Vector3.new(0, -size.Y / 2, along * size.Z))
		table.insert(points, { point.X, point.Z })
	end
	return points
end

function Sole.touching(height: number, limit: number): boolean
	-- Deeper penetration is reported separately as a dip.
	return height <= 0.4 * limit and height >= -limit
end

-- Follow the same point for the whole plant. The toe, heel or centre
-- that moves least can hold while the rest of the foot rolls around it.
-- Scale the floor step by the frame count, or by cumulative travel for a blend.
function Sole.drift(
	list: { any },
	first: number,
	last: number,
	floorX: number,
	floorZ: number,
	travel: { number }?
): (number, number)
	local drift, peak = math.huge, first
	for point = 1, 3 do
		local start = list[first].sole[point]
		local furthest, at = 0, first
		for frame = first + 1, last do
			local here = list[frame].sole[point]
			local carried = if travel then travel[frame] - travel[first] else frame - first
			local x = here[1] - start[1] - floorX * carried
			local z = here[2] - start[2] - floorZ * carried
			local distance = math.sqrt(x ^ 2 + z ^ 2)
			if distance > furthest then
				furthest, at = distance, frame
			end
		end
		if furthest < drift then
			drift, peak = furthest, at
		end
	end
	return drift, peak
end

return Sole
