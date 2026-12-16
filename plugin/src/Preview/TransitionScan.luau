--!strict
-- Try the same interruption on successive source frames. Count each start once,
-- even when both feet go through the floor for several frames.
local Errors = require("../Core/Errors")
local Store = require("../Editing/CurveEdit/Store")
local Validate = require("../Inspection/Validate")
local Entry = require("./TransitionEntry")
local Sampler = require("./Sampler")
local Slide = require("./TransitionSlide")
local Sole = require("../Rigs/Sole")

local TransitionScan = {}
local RATE = Store.FRAME_RATE
local MAX_BLENDS = 60
local MAX_MOMENTS = 1024
-- At the default rate the longest blend needs 62 poses. A phase match and
-- up to 15 whole frames must fit on one page, even across a loop seam.
local MAX_RADIUS = 7

local function rounded(n: number): number
	return math.round(n * 1000) / 1000
end

-- Shared with a single interrupt preview. The incoming clip must still be
-- playing at the last sample. A single pose is padded by the sampler.
function TransitionScan.checkCut(cut: any, duration: number, loops: boolean, last: number, prefix: string): number
	if type(cut.fade) ~= "number" or not (cut.fade >= 0 and cut.fade <= 2) then
		Errors.throw("INVALID_ARGUMENT", `{prefix}fade must be from 0 to 2 seconds.`)
	end
	for _, name in { "outgoing_speed", "incoming_speed" } do
		local speed = cut[name]
		if speed ~= nil and (type(speed) ~= "number" or not (speed > 0 and speed < math.huge)) then
			Errors.throw("INVALID_ARGUMENT", `{prefix}{name} must be a finite playback multiplier above 0.`)
		end
	end
	local from = if cut.from == nil then 0 else cut.from
	if type(from) ~= "number" or not (from >= 0 and from <= Store.MAX_TIME) then
		Errors.throw("INVALID_ARGUMENT", `{prefix}from must be from 0 to {Store.MAX_TIME} seconds.`)
	end
	if from > duration + Store.TIME_TOLERANCE then
		Errors.throw("INVALID_ARGUMENT", `{prefix}from is after the other clip ends, at {rounded(duration)} seconds.`)
	end
	local left = if duration > 0 then duration - from else Sampler.PAD_SECONDS
	local speed = cut.incoming_speed or 1
	if not loops and last * speed > left + Store.TIME_TOLERANCE then
		Errors.throw(
			"INVALID_ARGUMENT",
			`The other clip ends {rounded(left / speed)} seconds after the interruption. The last sample needs {rounded(
				last
			)} seconds.`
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

export type Heights = {
	LeftFoot: number,
	RightFoot: number,
	hips: { number }?,
	before: { number }?,
	outgoing: number?,
	soles: { [string]: Sole.Points }?,
}
type Sample = (at: number, from: number, offsets: { number }, fade: number) -> { Heights }

type Timing = { duration: number, loops: boolean }

-- A return to idle has one exact cut time, which may fall between frames.
-- At the last key Studio can keep blending even when Stop(0) was requested.
-- Allow another half second, then report whether the outgoing track let go.
local function handoff(
	params: any,
	source: Timing,
	incoming: Timing,
	floor: number,
	tolerance: number,
	sample: Sample,
	slide: Slide.Check?
): any
	if
		source.loops
		or source.duration <= 0
		or params.match_phase
		or params.frame_from ~= nil
		or params.frame_to ~= nil
	then
		Errors.throw(
			"INVALID_ARGUMENT",
			"handoff needs a non-looping clip with a duration. Omit the frame range and match_phase."
		)
	end
	local fade = params.fade
	local from = TransitionScan.checkCut(
		params,
		incoming.duration,
		incoming.loops,
		if type(fade) == "number" then fade + 1 / RATE else 0,
		""
	)
	-- Fade and sample offsets are elapsed seconds. Track positions are clip seconds.
	local advance = fade * (params.outgoing_speed or 1)
	if advance > source.duration + Store.TIME_TOLERANCE then
		Errors.throw("INVALID_ARGUMENT", "The fade is longer than the outgoing clip.")
	end
	local at = math.max(0, source.duration - advance)
	local steps = params.samples_per_frame or 1
	local sampleRate = RATE * steps
	local offsets = { 0 }
	for i = 1, math.ceil(fade * sampleRate - 1e-8) - 1 do
		table.insert(offsets, i / sampleRate)
	end
	if fade > 0 then
		table.insert(offsets, fade)
	end
	local endOfFade = #offsets
	local available = if incoming.duration > 0 then incoming.duration - from else Sampler.PAD_SECONDS
	for i = 1, sampleRate / 2 do
		local offset = fade + i / sampleRate
		if not incoming.loops and offset * (params.incoming_speed or 1) > available + Store.TIME_TOLERANCE then
			break
		end
		table.insert(offsets, offset)
	end
	local moments = sample(at, from, offsets, fade)
	if #moments ~= #offsets or (fade == 0 and not moments[1].before) then
		Errors.throw("PREVIEW_UNAVAILABLE", "The handoff returned an incomplete set of poses.")
	end
	local released = nil
	for i = endOfFade, #moments do
		local weight = moments[i].outgoing
		if weight == nil then
			return Errors.throw("PREVIEW_UNAVAILABLE", "The handoff is missing the outgoing track weight.")
		end
		if weight <= 0.001 then
			released = i
			break
		end
	end
	local last = released or #moments
	local stop = math.min(#moments, last + steps)
	if slide then
		local plant, supported = Slide.measure(slide, moments, offsets, stop, at, from, fade)
		if plant then
			Slide.record(slide, plant, supported)
		end
	end
	local function hips(moment: Heights): { number }
		if not moment.hips then
			return Errors.throw("PREVIEW_UNAVAILABLE", "The handoff is missing the hip position.")
		end
		return moment.hips
	end
	local origin = moments[1].before or hips(moments[1])
	local previous = origin
	local minimum, peak, index = math.huge, 0, 1
	local worst = nil
	for i = 1, stop do
		local moment = moments[i]
		local point = hips(moment)
		local step =
			math.sqrt((point[1] - previous[1]) ^ 2 + (point[2] - previous[2]) ^ 2 + (point[3] - previous[3]) ^ 2)
		if step > peak then
			peak, index = step, i
		end
		previous = point
		local clearance = rounded(math.min(moment.LeftFoot, moment.RightFoot) - floor)
		if clearance < minimum and clearance < 0 then
			worst = {
				at = at,
				from = from,
				offset = offsets[i],
				depth = -clearance,
				foot = if moment.LeftFoot <= moment.RightFoot then "LeftFoot" else "RightFoot",
			}
		end
		minimum = math.min(minimum, clearance)
	end
	local finish = hips(moments[last])
	local times = {}
	for i = math.max(1, index - 2), math.min(stop, index + 1) do
		table.insert(times, offsets[i])
	end
	return {
		frame_rate = RATE,
		samples_per_frame = params.samples_per_frame,
		fade = fade,
		from = from,
		starts_checked = 1,
		samples_per_start = stop,
		floor_height = floor,
		floor_studs = tolerance,
		starts_below_floor = if minimum < -tolerance then 1 else 0,
		worst = worst,
		slide = if slide then slide.result else nil,
		handoff = {
			at = at,
			times = times,
			released = released ~= nil,
			measured_until = offsets[last],
			minimum_clearance = minimum,
			hip_displacement_xz = rounded(math.sqrt((finish[1] - origin[1]) ^ 2 + (finish[3] - origin[3]) ^ 2)),
			max_hip_step = rounded(peak),
			step_offset = offsets[index],
		},
	}
end

local function ranges(frames: { number }): { { number } }
	local result: { { number } } = {}
	for _, frame in frames do
		local range = result[#result]
		if range and range[2] == frame - 1 then
			range[2] = frame
		else
			table.insert(result, { frame, frame })
		end
	end
	return result
end

function TransitionScan.run(params: any, source: Timing, incoming: Timing, floor: number, sample: Sample): any
	local steps = if params.samples_per_frame == nil then 1 else params.samples_per_frame
	if type(steps) ~= "number" or steps % 1 ~= 0 or steps < 1 or steps > 4 then
		Errors.throw("INVALID_ARGUMENT", "samples_per_frame must be a whole number from 1 to 4.")
	end
	if params.handoff ~= nil and type(params.handoff) ~= "boolean" then
		Errors.throw("INVALID_ARGUMENT", "handoff must be true or false.")
	end
	local compact = params.compact
	if compact ~= nil and type(compact) ~= "boolean" then
		Errors.throw("INVALID_ARGUMENT", "compact must be true or false.")
	end
	local match = params.match_phase
	if match ~= nil and type(match) ~= "boolean" then
		Errors.throw("INVALID_ARGUMENT", "match_phase must be true or false.")
	end
	local radius = params.entry_search_frames
	local fadeRadius = params.fade_search_frames
	if fadeRadius ~= nil then
		if type(fadeRadius) ~= "number" or fadeRadius % 1 ~= 0 or fadeRadius < 1 or fadeRadius > 5 then
			Errors.throw("INVALID_ARGUMENT", "fade_search_frames must be a whole number from 1 to 5.")
		end
		if params.handoff or not source.loops or source.duration <= 0 or incoming.duration <= 0 then
			Errors.throw(
				"INVALID_ARGUMENT",
				"Fade search needs a looping source and two positive durations. Omit handoff."
			)
		end
	end
	if radius ~= nil then
		if type(radius) ~= "number" or radius % 1 ~= 0 or radius < 1 or radius > MAX_RADIUS then
			Errors.throw("INVALID_ARGUMENT", `entry_search_frames must be a whole number from 1 to {MAX_RADIUS}.`)
		end
		if match == false or params.from ~= nil or params.handoff then
			Errors.throw("INVALID_ARGUMENT", "Entry search needs phase matching on two loops. Omit from and handoff.")
		end
		match = true
	end
	local searching = radius ~= nil or fadeRadius ~= nil
	if searching and params.movement_speed == nil then
		Errors.throw("INVALID_ARGUMENT", "Set movement_speed to search for timing. Use 0 for a stationary character.")
	end
	if match and params.from ~= nil then
		Errors.throw("INVALID_ARGUMENT", "Choose match_phase or a fixed start time with from.")
	end
	if match and (not source.loops or not incoming.loops or source.duration <= 0 or incoming.duration <= 0) then
		Errors.throw("INVALID_ARGUMENT", "Matching phase needs two looping clips with positive durations.")
	end
	local limits, reason = Validate.thresholds({ floor_studs = params.floor_studs, slide_studs = params.slide_studs })
	if not limits then
		return Errors.throw("INVALID_ARGUMENT", reason :: string)
	end
	local tolerance = limits.floor_studs
	local slide = Slide.new(params, floor, limits)
	if params.handoff then
		return handoff(params, source, incoming, floor, tolerance, sample, slide)
	end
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
	local fixed = TransitionScan.checkCut(params, incoming.duration, incoming.loops, after / RATE, "")
	if searching and after < 2 then
		Errors.throw(
			"INVALID_ARGUMENT",
			"Timing search needs a positive fade to measure three samples of foot contact."
		)
	end
	local windows = Entry.windows(fade, fadeRadius, steps)
	-- A one-shot stop has a fixed entry. The requested fade has already
	-- passed checkCut. Keep only alternatives with room for the last sample.
	if fadeRadius and not incoming.loops then
		local left = incoming.duration - fixed
		for i = #windows, 2, -1 do
			local offsets = windows[i].offsets
			if offsets[#offsets] * (params.incoming_speed or 1) > left + Store.TIME_TOLERANCE then
				table.remove(windows, i)
			end
		end
	end
	local baseline = windows[1]
	local blendsLeft, momentsLeft = MAX_BLENDS, MAX_MOMENTS
	local function measure(at: number, from: number, window: Entry.Window): Entry.Measurement
		local offsets = window.offsets
		blendsLeft -= 1
		momentsLeft -= #offsets
		local moments = sample(at, from, offsets, window.fade)
		if #moments ~= #offsets then
			Errors.throw("PREVIEW_UNAVAILABLE", "The interruption returned an incomplete set of poses.")
		end
		local minimum, lowest, offset = math.huge, "", 0
		for i, feet in moments do
			local foot = if feet.LeftFoot <= feet.RightFoot then "LeftFoot" else "RightFoot"
			local clearance = rounded(math.min(feet.LeftFoot, feet.RightFoot) - floor)
			if clearance < minimum then
				minimum, lowest, offset = clearance, foot, (i - 1) / steps
			end
		end
		local plant, supported = nil, nil
		if slide then
			plant, supported = Slide.measure(slide, moments, offsets, #moments, at, from, window.fade)
		end
		return {
			minimum = minimum,
			foot = lowest,
			offset_frame = offset,
			plant = plant,
			supported = supported,
		}
	end
	local below, minima = {}, {}
	local contacts, slipped, supports = {}, {}, {}
	local worst = nil
	local unresolved, recommendations = {}, {}
	for start = first, finish do
		local at = start / RATE
		local from = if match then at / source.duration * incoming.duration else fixed
		local alternatives = if searching
			then Entry.choices(windows, from, incoming.duration, radius, params.incoming_speed or 1)
			else nil
		-- Each alternative uses a fresh Studio blend. Never split one search
		-- across pages or count a partly checked start as unresolved.
		local blends, moments = 1, #baseline.offsets
		if alternatives then
			for _, choice in alternatives do
				blends += 1
				moments += #choice.window.offsets
			end
		end
		if blends > MAX_BLENDS or moments > MAX_MOMENTS then
			Errors.throw(
				"INVALID_ARGUMENT",
				"One start would exceed the scan limit. Reduce samples_per_frame or the search distances."
			)
		end
		if blends > blendsLeft or moments > momentsLeft then
			break
		end
		local result = measure(at, from, baseline)
		if slide and result.plant then
			Slide.record(slide, result.plant, result.supported)
			table.insert(contacts, start)
			if result.supported then
				table.insert(supports, start)
			end
			if result.plant.studs > limits.slide_studs then
				table.insert(slipped, start)
			end
		end
		table.insert(minima, result.minimum)
		if result.minimum < 0 and (not worst or -result.minimum > worst.depth) then
			worst = {
				frame = start,
				from = from,
				offset_frame = result.offset_frame,
				foot = result.foot,
				depth = -result.minimum,
			}
		end
		if result.minimum < -tolerance then
			table.insert(below, start)
		end
		if alternatives and not Entry.passes(result, limits) then
			local recommendation = Entry.find(start, from, result, alternatives, limits, measure)
			if recommendation then
				table.insert(recommendations, recommendation)
			else
				table.insert(unresolved, start)
			end
		end
	end
	local stop = first + #minima - 1
	if slide then
		if compact then
			slide.result.contact_ranges = ranges(contacts)
			slide.result.support_ranges = if params.support_foot then ranges(supports) else nil
			slide.result.ranges = ranges(slipped)
		else
			slide.result.contact_frames = contacts
			slide.result.support_frames = if params.support_foot then supports else nil
			slide.result.frames = slipped
		end
	end
	-- Keep the exact neighbours of the low point, even between frames.
	if compact and worst then
		worst.at = worst.frame / RATE
		local times = {}
		local index = math.round(worst.offset_frame * steps) + 1
		for i = math.max(1, index - 1), math.min(#baseline.offsets, index + 1) do
			table.insert(times, baseline.offsets[i])
		end
		worst.times = times
	end
	return {
		frame_rate = RATE,
		samples_per_frame = params.samples_per_frame,
		frame_from = first,
		frame_to = stop,
		next_frame = if stop < finish then stop + 1 else nil,
		fade = fade,
		match_phase = match == true,
		from = if match then nil else fixed,
		samples_per_start = #baseline.offsets,
		floor_height = floor,
		floor_studs = tolerance,
		starts_checked = #minima,
		starts_below_floor = #below,
		below_floor_ranges = if compact then ranges(below) else nil,
		below_floor_frames = if compact then nil else below,
		minimum_clearance = if compact then nil else minima,
		worst = worst,
		slide = if slide then slide.result else nil,
		entry_search = if searching
			then {
				radius_frames = radius or 0,
				fade_radius_frames = fadeRadius,
				starts_passing_at_phase = #minima - #recommendations - #unresolved,
				starts_with_alternative = #recommendations,
				starts_unresolved = #unresolved,
				unresolved_frames = if compact then nil else unresolved,
				unresolved_ranges = if compact then ranges(unresolved) else nil,
				recommendations = recommendations,
			}
			else nil,
	}
end

return TransitionScan
