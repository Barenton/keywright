--!strict
-- Try the same interruption on successive source frames. Count each start once,
-- even when both feet go through the floor for several frames.
local Errors = require("../Core/Errors")
local Store = require("../Editing/CurveEdit/Store")
local Validate = require("../Inspection/Validate")
local Sampler = require("./Sampler")

local TransitionScan = {}
local RATE = Store.FRAME_RATE
local MAX_STARTS = 60
local MAX_MOMENTS = 1024

local function rounded(n: number): number
	return math.round(n * 1000) / 1000
end

-- Shared with a single interrupt preview. The incoming clip must still be
-- playing at the last sample. A single pose is padded by the sampler.
function TransitionScan.checkIncoming(cut: any, duration: number, loops: boolean, last: number, prefix: string): number
	if type(cut.fade) ~= "number" or not (cut.fade >= 0 and cut.fade <= 2) then
		Errors.throw("INVALID_ARGUMENT", `{prefix}fade must be from 0 to 2 seconds.`)
	end
	local from = if cut.from == nil then 0 else cut.from
	if type(from) ~= "number" or not (from >= 0 and from <= Store.MAX_TIME) then
		Errors.throw("INVALID_ARGUMENT", `{prefix}from must be from 0 to {Store.MAX_TIME} seconds.`)
	end
	if from > duration + Store.TIME_TOLERANCE then
		Errors.throw("INVALID_ARGUMENT", `{prefix}from is after the other clip ends, at {rounded(duration)} seconds.`)
	end
	local left = if duration > 0 then duration - from else Sampler.PAD_SECONDS
	if not loops and last > left + Store.TIME_TOLERANCE then
		Errors.throw(
			"INVALID_ARGUMENT",
			`The other clip ends {rounded(left)} seconds after the interruption. The last sample needs {rounded(last)} seconds.`
		)
	end
	return from
end

local function frame(value: any, default: number, field: string, last: number): number
	if value == nil then
		return default
	end
	if type(value) ~= "number" or value % 1 ~= 0 or value < 0 or value > last then
		Errors.throw("INVALID_ARGUMENT", `{field} must be a whole frame from 0 to {last}.`)
	end
	return value
end

type Heights = { LeftFoot: number, RightFoot: number }
type Sample = (at: number, from: number, offsets: { number }) -> { Heights }

type Timing = { duration: number, loops: boolean }

function TransitionScan.run(params: any, source: Timing, incoming: Timing, floor: number, sample: Sample): any
	local compact = params.compact
	if compact ~= nil and type(compact) ~= "boolean" then
		Errors.throw("INVALID_ARGUMENT", "compact must be true or false.")
	end
	local match = params.match_phase
	if match ~= nil and type(match) ~= "boolean" then
		Errors.throw("INVALID_ARGUMENT", "match_phase must be true or false.")
	end
	if match and params.from ~= nil then
		Errors.throw("INVALID_ARGUMENT", "Choose match_phase or a fixed start time with from.")
	end
	if match and (not source.loops or not incoming.loops or source.duration <= 0 or incoming.duration <= 0) then
		Errors.throw("INVALID_ARGUMENT", "Matching phase needs two looping clips with positive durations.")
	end
	local limits, reason = Validate.thresholds({ floor_studs = params.floor_studs })
	if not limits then
		Errors.throw("INVALID_ARGUMENT", reason :: string)
	end
	local tolerance = (limits :: { [string]: number }).floor_studs
	-- Omit the end pose, which repeats the start on a loop. Allow for the
	-- precision of Studio's key times at a frame boundary.
	local last = math.max(0, math.ceil((source.duration - Store.TIME_TOLERANCE) * RATE) - 1)
	local first = frame(params.frame_from, 0, "frame_from", last)
	local finish = frame(params.frame_to, last, "frame_to", last)
	if first > finish then
		Errors.throw("INVALID_ARGUMENT", "frame_from must be at or before frame_to.")
	end
	local fade = params.fade
	local after = if type(fade) == "number" then math.ceil(fade * RATE - 1e-8) + 1 else 0
	local fixed = TransitionScan.checkIncoming(params, incoming.duration, incoming.loops, after / RATE, "")
	local offsets = {}
	for i = 0, after do
		table.insert(offsets, i / RATE)
	end
	local count = math.min(MAX_STARTS, math.floor(MAX_MOMENTS / #offsets))
	local stop = math.min(finish, first + count - 1)
	local below, minima = {}, {}
	local ranges: { { number } } = {}
	local worst = nil
	for start = first, stop do
		local at = start / RATE
		-- Match the fraction of a stride, even when the cycles have different lengths.
		local from = if match then at / source.duration * incoming.duration else fixed
		local moments = sample(at, from, offsets)
		if #moments ~= #offsets then
			Errors.throw("PREVIEW_UNAVAILABLE", "The interruption returned an incomplete set of poses.")
		end
		local minimum = math.huge
		for i, feet in moments do
			local foot = if feet.LeftFoot <= feet.RightFoot then "LeftFoot" else "RightFoot"
			local clearance = rounded(math.min(feet.LeftFoot, feet.RightFoot) - floor)
			minimum = math.min(minimum, clearance)
			if clearance < 0 and (not worst or -clearance > worst.depth) then
				worst = { frame = start, from = from, offset_frame = i - 1, foot = foot, depth = -clearance }
			end
		end
		table.insert(minima, minimum)
		if minimum < -tolerance then
			table.insert(below, start)
			if compact then
				local range = ranges[#ranges]
				if range and range[2] == start - 1 then
					range[2] = start
				else
					table.insert(ranges, { start, start })
				end
			end
		end
	end
	-- Replay the lowest moment with its neighbours, clipped to the offsets
	-- actually sampled. Even a zero-length fade has two samples.
	if compact and worst then
		worst.at = worst.frame / RATE
		local times = {}
		for offset = math.max(0, worst.offset_frame - 1), math.min(after, worst.offset_frame + 1) do
			table.insert(times, offset / RATE)
		end
		worst.times = times
	end
	return {
		frame_rate = RATE,
		frame_from = first,
		frame_to = stop,
		next_frame = if stop < finish then stop + 1 else nil,
		fade = fade,
		match_phase = match == true,
		from = if match then nil else fixed,
		samples_per_start = #offsets,
		floor_height = floor,
		floor_studs = tolerance,
		starts_checked = #minima,
		starts_below_floor = #below,
		below_floor_ranges = if compact then ranges else nil,
		below_floor_frames = if compact then nil else below,
		minimum_clearance = if compact then nil else minima,
		worst = worst,
	}
end

return TransitionScan
