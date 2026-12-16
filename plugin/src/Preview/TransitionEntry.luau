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
	supported: boolean?,
}

export type Window = {
	fade: number,
	offsets: { number },
}

-- Keep the requested fade exactly, including a cut between frames. Each
-- alternative runs through its own fade and one more sample at 30 fps.
function Entry.windows(fade: number, radius: number?, samplesPerFrame: number?): { Window }
	local windows: { Window } = {}
	local steps = samplesPerFrame or 1
	local function add(seconds: number)
		local offsets = {}
		local last = math.ceil(seconds * RATE - 1e-8) + 1
		for index = 0, last * steps do
			table.insert(offsets, index / (RATE * steps))
		end
		table.insert(windows, { fade = seconds, offsets = offsets })
	end
	add(fade)
	if radius then
		local center = fade * RATE
		local first = math.max(1, math.ceil(center - radius - 1e-8))
		local last = math.min(2 * RATE, math.floor(center + radius + 1e-8))
		for frame = first, last do
			if math.abs(frame - center) > 1e-8 then
				add(frame / RATE)
			end
		end
	end
	return windows
end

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
	return result.minimum >= -limits.floor_studs
		and result.supported ~= false
		and result.plant ~= nil
		and result.plant.studs <= limits.slide_studs
end

type Choice = {
	window: Window,
	frame: number?,
	from: number,
	cost: number,
	shift: number,
}

-- Compare changes in elapsed time. A two-frame step along a clip playing
-- at double speed costs as much as a one-frame change to the fade.
function Entry.choices(windows: { Window }, from: number, duration: number, radius: number?, speed: number): { Choice }
	local frames = if radius then Entry.frames(from, duration, radius) else {}
	local choices: { Choice } = {}
	for index, window in windows do
		-- The first window at the original entry is the baseline.
		for i = if index == 1 then 1 else 0, #frames do
			local frame = frames[i]
			local entry = if i == 0 then from else frame / RATE
			local distance = math.abs(entry - from)
			local shift = math.min(distance, duration - distance) / speed
			local cost = shift + math.abs(window.fade - windows[1].fade)
			-- Round only for sorting so Studio's key precision cannot break a tie.
			table.insert(choices, {
				window = window,
				frame = frame,
				from = entry,
				cost = math.round(cost * 1e6),
				shift = math.round(shift * 1e6),
			})
		end
	end
	if #windows > 1 then
		table.sort(choices, function(a, b)
			if a.cost ~= b.cost then
				return a.cost < b.cost
			elseif a.shift ~= b.shift then
				return a.shift < b.shift
			elseif a.window.fade ~= b.window.fade then
				return a.window.fade > b.window.fade
			end
			return a.from < b.from
		end)
	end
	return choices
end

-- Only alternatives that meet both limits and have a sustained plant are
-- useful. Stop at the closest such entry, even if a later one drifts less.
function Entry.find(
	start: number,
	from: number,
	matched: Measurement,
	choices: { Choice },
	limits: { [string]: number },
	measure: (number, number, Window) -> Measurement
): any
	local at = start / RATE
	for _, choice in choices do
		local candidate = measure(at, choice.from, choice.window)
		if Entry.passes(candidate, limits) then
			local plant = candidate.plant :: Slide.Plant
			return {
				frame = start,
				at = at,
				matched_from = from,
				matched_minimum_clearance = matched.minimum,
				matched_drift_studs = if matched.plant then matched.plant.studs else nil,
				matched_support = matched.supported,
				entry_frame = choice.frame,
				from = choice.from,
				fade = choice.window.fade,
				minimum_clearance = candidate.minimum,
				drift_studs = plant.studs,
				times = plant.times,
			}
		end
	end
	return nil
end

return Entry
