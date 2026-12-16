--!strict
-- Search around the matched phase on the incoming clip's 30 fps grid.
local Store = require("../Editing/CurveEdit/Store")
local Slide = require("./TransitionSlide")

local Entry = {}
local RATE = Store.FRAME_RATE

export type Measurement = {
	minimum: number,
	foot: string,
	offset_frame: number,
	plant: Slide.Plant?,
}

-- A loop can end between frames. Wrap the distance in clip seconds, keeping
-- each candidate on the original grid and omitting the repeated end pose.
function Entry.frames(from: number, duration: number, radius: number): { number }
	local phase, length = from * RATE, duration * RATE
	local last = math.max(0, math.ceil((duration - Store.TIME_TOLERANCE) * RATE) - 1)
	local frames, distances = {}, {}
	-- Studio stores key times as floats. Ignore their rounding error at the
	-- radius boundary, on an exact grid match and when comparing equal distances.
	local epsilon = math.max(1, length) * 1e-7
	for turn = -1, 1 do
		local center = phase + turn * length
		local first = math.max(0, math.ceil(center - radius - epsilon))
		local finish = math.min(last, math.floor(center + radius + epsilon))
		for frame = first, finish do
			local difference = math.abs(frame - phase)
			local distance = math.min(difference, length - difference)
			if distance > epsilon and not distances[frame] then
				distances[frame] = distance
				table.insert(frames, frame)
			end
		end
	end
	table.sort(frames, function(a, b)
		if math.abs(distances[a] - distances[b]) <= epsilon then
			return a < b
		end
		return distances[a] < distances[b]
	end)
	return frames
end

function Entry.passes(result: Measurement, limits: { [string]: number }): boolean
	return result.minimum >= -limits.floor_studs and result.plant ~= nil and result.plant.studs <= limits.slide_studs
end

-- Only alternatives that meet both limits and have a sustained plant are
-- useful. Stop at the closest such entry, even if a later one drifts less.
function Entry.find(
	start: number,
	from: number,
	matched: Measurement,
	frames: { number },
	limits: { [string]: number },
	measure: (number, number) -> Measurement
): any
	local at = start / RATE
	for _, frame in frames do
		local candidate = measure(at, frame / RATE)
		if Entry.passes(candidate, limits) then
			local plant = candidate.plant :: Slide.Plant
			return {
				frame = start,
				at = at,
				matched_from = from,
				matched_minimum_clearance = matched.minimum,
				matched_drift_studs = if matched.plant then matched.plant.studs else nil,
				entry_frame = frame,
				from = frame / RATE,
				minimum_clearance = candidate.minimum,
				drift_studs = plant.studs,
				times = plant.times,
			}
		end
	end
	return nil
end

return Entry
