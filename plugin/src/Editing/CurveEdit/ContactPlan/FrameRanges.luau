--!strict

local Storage = require("./Storage")
local Store = require("../Store")

type Contact = Storage.Contact

local FrameRanges = {}

local RATE = Store.FRAME_RATE
local TOLERANCE = Store.TIME_TOLERANCE

-- Pin rounds its time range to whole frames with this tolerance.
FrameRanges.FRAME_SLACK = Store.TIME_TOLERANCE * Store.FRAME_RATE

export type Interval = { number }

-- A stretch of time as intervals inside the clip: in a loop, one that runs past either
-- end comes round from the other.
local function intervals(from: number, to: number, duration: number, looping: boolean): { Interval }
	if to < from then
		return {}
	end
	if not looping or duration <= 0 then
		local a, b = math.max(from, 0), math.min(to, duration)
		return if b >= a then { { a, b } } else {}
	end
	if to - from >= duration - TOLERANCE then
		return { { 0, duration } }
	end
	local a = from % duration
	local b = a + (to - from)
	if b <= duration + TOLERANCE then
		return { { a, math.min(b, duration) } }
	end
	return { { a, duration }, { 0, b - duration } }
end

-- A pin's range in its own time line: one across a loop's end runs on past it.
local function span(args: { [string]: any }, duration: number): (number, number)
	local from, to = args.time_from, args.time_to
	if to < from then
		to += duration
	end
	return from, to
end

-- The frames a pin writes, counted as the pin counts them, with the frame either side.
function FrameRanges.window(args: { [string]: any }, duration: number, looping: boolean): { Interval }
	local from, to = span(args, duration)
	local first = from - (args.blend_in or 0)
	local last = to + (args.blend_out or 0)
	local firstFrame = math.ceil(first * RATE - FrameRanges.FRAME_SLACK)
	local lastFrame = math.floor(last * RATE + FrameRanges.FRAME_SLACK)
	return intervals((firstFrame - 1) / RATE, (lastFrame + 1) / RATE, duration, looping)
end

function FrameRanges.inside(time: number, list: { Interval }): boolean
	for _, interval in list do
		if time >= interval[1] - TOLERANCE and time <= interval[2] + TOLERANCE then
			return true
		end
	end
	return false
end

function FrameRanges.meet(a: { Interval }, b: { Interval }, by: number): boolean
	for _, x in a do
		for _, y in b do
			if math.min(x[2], y[2]) - math.max(x[1], y[1]) > by then
				return true
			end
		end
	end
	return false
end

-- The whole frames a pin holds, from its first to its last, as frame numbers (in a loop,
-- counted round from the start).
function FrameRanges.heldFrames(args: { [string]: any }, duration: number, looping: boolean): { [number]: boolean }
	local from, to = span(args, duration)
	local frames = {}
	local loopFrames = math.round(duration * RATE)
	for frame = math.ceil(from * RATE - FrameRanges.FRAME_SLACK), math.floor(to * RATE + FrameRanges.FRAME_SLACK) do
		frames[if looping and loopFrames > 0 then frame % loopFrames else frame] = true
	end
	return frames
end

-- The whole frames a pin writes with its blends (not the guard frames either side): while
-- it does, its hand or foot follows the part it is held against.
function FrameRanges.holdingFrames(args: { [string]: any }, duration: number, looping: boolean): { [number]: boolean }
	local from, to = span(args, duration)
	local frames = {}
	local loopFrames = math.round(duration * RATE)
	-- A blend's outer end has no weight: the limb is all its own motion there.
	local blendIn, blendOut = args.blend_in or 0, args.blend_out or 0
	local first = if blendIn > 0
		then math.floor((from - blendIn) * RATE + FrameRanges.FRAME_SLACK) + 1
		else math.ceil(from * RATE - FrameRanges.FRAME_SLACK)
	local last = if blendOut > 0
		then math.ceil((to + blendOut) * RATE - FrameRanges.FRAME_SLACK) - 1
		else math.floor(to * RATE + FrameRanges.FRAME_SLACK)
	for frame = first, last do
		if looping and loopFrames > 0 then
			frames[frame % loopFrames] = true
		elseif frame >= 0 and frame <= loopFrames then
			frames[frame] = true
		end
	end
	return frames
end

-- A pin's first and last whole frames held (in a loop, counted round from the start).
function FrameRanges.ends(args: { [string]: any }, duration: number, looping: boolean): (number, number)
	local from, to = span(args, duration)
	local first = math.ceil(from * RATE - FrameRanges.FRAME_SLACK)
	local last = math.floor(to * RATE + FrameRanges.FRAME_SLACK)
	local loopFrames = math.round(duration * RATE)
	if looping and loopFrames > 0 then
		return first % loopFrames, last % loopFrames
	end
	return first, last
end

function FrameRanges.within(region: { Interval }, from: number, to: number): boolean
	for _, interval in region do
		if interval[1] < from - TOLERANCE or interval[2] > to + TOLERANCE then
			return false
		end
	end
	return true
end

function FrameRanges.atSeam(region: { Interval }, duration: number): boolean
	for _, interval in region do
		if interval[1] <= TOLERANCE or interval[2] >= duration - TOLERANCE then
			return true
		end
	end
	return false
end

function FrameRanges.onFrame(time: number): boolean
	return math.abs(time * RATE - math.round(time * RATE)) < FrameRanges.FRAME_SLACK
end

-- Whether a contact holds any of a stretch of time (one across a loop's end included).
function FrameRanges.reaches(contact: Contact, from: number, to: number, duration: number, looping: boolean): boolean
	local a1, a2 = span(contact.args, duration)
	local b1, b2 = span({ time_from = from, time_to = to }, duration)
	return FrameRanges.meet(intervals(a1, a2, duration, looping), intervals(b1, b2, duration, looping), -TOLERANCE)
end

return FrameRanges
