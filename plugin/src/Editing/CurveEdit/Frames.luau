--!strict
-- A curve clip at whole frames, as the operations that work frame by frame read it: the
-- channels read once, the pose at a time, ranges and their blends; and what an operation
-- is given and reports.

local Need = require("./Need")
local Roblox = require("../../Core/Roblox")
local Rig = require("../../Rigs/Rig")
local Store = require("./Store")

local milliseconds = Need.milliseconds
local refuse = Need.refuse

type Key = Store.Key

local Frames = {}

-- Pin targets sampled before an edit, by clip name and time in that clip.
export type PinPoses = { [string]: { [number]: { [string]: CFrame } } }

-- `clips`: other curve clips of the same rig an operation may read from, by the name the
-- operation gives them (copy_pose's from_clip).
export type Context = {
	joints: { [string]: any },
	source: Instance?,
	clips: { [string]: Instance }?,
	pinPoses: PinPoses?,
	-- While a pin runs to be remembered: where it puts what it resolved to hold (see
	-- ContactPlan). And the contacts the batch is working with.
	holds: { last: any }?,
	plan: any?,
}

-- What an edit reports: counts, largest values and times, by name; and, under
-- out_of_reach_by_operation, a list of the operations that fell short (see missed).
export type Changed = { [string]: any }

local function count(changed: Changed, what: string, by: number?)
	changed[what] = (changed[what] or 0) + (by or 1)
end

-- Reports frames where a limb fell short of where an operation put it: added to the
-- batch's totals, and listed for that operation on its own, by its place in the batch
-- (counting from 0, as `where` names it) and the part, so that an agent can tell which of
-- several pins missed. Times are in seconds. `far` and `near` count the frames the point
-- was beyond the limb straight, and nearer than it folds.
local function missed(
	changed: Changed,
	where: string,
	part: string,
	frames: number,
	worst: number,
	from: number,
	to: number,
	far: number?,
	near: number?
)
	local function ms(value: number): number
		return math.round(value * 1000) / 1000
	end
	count(changed, "frames_out_of_reach", frames)
	changed.largest_miss_studs = math.max(changed.largest_miss_studs or 0, math.round(worst * 1000) / 1000)
	changed.out_of_reach_from = math.min(changed.out_of_reach_from or math.huge, ms(from))
	changed.out_of_reach_to = math.max(changed.out_of_reach_to or -math.huge, ms(to))
	local list = changed.out_of_reach_by_operation or {}
	table.insert(list, {
		operation = tonumber(string.match(where, "%d+")),
		-- A contact pinned again by repin is named too.
		contact = tonumber(string.match(where, "contact (%d+)")),
		part = part,
		frames = frames,
		largest_miss_studs = math.round(worst * 1000) / 1000,
		from = ms(from),
		to = ms(to),
		-- Why: the limb can't stretch that far, or can't fold that close.
		cause = if (far or 0) > 0 and (near or 0) > 0
			then "too_far_and_too_near"
			elseif (near or 0) > 0 then "too_near"
			elseif (far or 0) > 0 then "too_far"
			else nil,
	})
	changed.out_of_reach_by_operation = list
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < Store.TIME_TOLERANCE
end

-- The keys of every channel of a clip, read once, by joint and then by channel.
export type Channels = { [string]: { [string]: { Key } } }

local function readChannels(clip: Instance): Channels
	local channels: Channels = {}
	for _, track in Store.tracks(clip) do
		channels[track.joint] = channels[track.joint] or {}
		channels[track.joint][track.channel] = Store.keys(track.curve)
	end
	return channels
end

-- The transform of every joint of the rig at a time, as the channels give it.
local function transformsAt(channels: Channels, time: number, order: { string }?): { [string]: CFrame }
	local transforms: { [string]: CFrame } = {}
	for _, joint in order or Rig.R15_ORDER do
		local values = {}
		local own = channels[joint]
		for index, channel in Store.CHANNELS do
			local keys = own and own[channel]
			values[index] = if keys then Store.evaluate(keys, time) else 0
		end
		transforms[joint] = Roblox.CFrame.new(values[1], values[2], values[3])
			* Roblox.CFrame.fromEulerAnglesXYZ(values[4], values[5], values[6])
	end
	return transforms
end

-- How far from a whole frame, in frames, a time may be and still count as that frame: a
-- millisecond, as for keys. A time written as 1.1333 is frame 34 (1.13333...).
local FRAME_SLACK = Store.TIME_TOLERANCE * Store.FRAME_RATE

-- A turn as an axis and an angle, the short way round: from 0 to pi. Studio's ToAxisAngle
-- gives it so; Lune's, which the offline suites run on, can give the long way round, the
-- angle past pi about the reversed axis, which is the same turn but not the same amount.
-- For a turn too small to measure, a product of turns that should cancel, Studio can give
-- no axis at all, (0, 0, 0), with an angle of a few ten-thousandths: that is no turn, and
-- is given as none about X, as the unit of that axis would be NaN.
local function axisAngle(turn: CFrame): (Vector3, number)
	local axis, angle = turn:ToAxisAngle()
	if not (axis.Magnitude > 0.5) or angle ~= angle then
		return Roblox.Vector3.new(1, 0, 0), 0
	end
	angle %= 2 * math.pi
	if angle > math.pi then
		return -axis, 2 * math.pi - angle
	end
	return axis, angle
end

-- Rounds a smooth step from 0 to 1 as `t` goes from 0 to 1.
local function smoothstep(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- The whole frames an operation with a range and blends covers, and how much of it applies
-- at a time: 1 inside the range, easing from 0 over the blends.
export type Span = { first: number, last: number, weight: (time: number) -> number }

local function spanOf(where: string, clip: Instance, operation: any): Span
	local duration = Store.duration(clip)
	if operation.time_to > duration + Store.TIME_TOLERANCE then
		refuse(
			where,
			`the clip ends at {milliseconds(duration)} seconds, before time_to.`,
			"Key the clip out to its full length first."
		)
	end
	local from, to = operation.time_from, operation.time_to
	local first = math.max(0, from - (operation.blend_in or 0))
	local last = math.min(duration, to + (operation.blend_out or 0))
	local rate = Store.FRAME_RATE
	local firstFrame = math.ceil(first * rate - FRAME_SLACK)
	local lastFrame = math.floor(last * rate + FRAME_SLACK)
	if lastFrame < firstFrame then
		refuse(where, "the range holds no whole frame; Studio shows a curve clip only at whole frames.")
	end
	return {
		first = firstFrame,
		last = lastFrame,
		weight = function(time: number): number
			if time < from - Store.TIME_TOLERANCE then
				return smoothstep((time - first) / math.max(from - first, 1e-6))
			elseif time > to + Store.TIME_TOLERANCE then
				return smoothstep((last - time) / math.max(last - to, 1e-6))
			end
			return 1
		end,
	}
end

Frames.axisAngle = axisAngle
Frames.count = count

-- Whether a restore_revision brings back the whole clip, contacts included, rather than
-- some joints' keys.
function Frames.restoresWhole(operation: any): boolean
	return operation.joints == nil and operation.channels == nil and operation.time_from == nil
end
Frames.missed = missed
Frames.near = near
Frames.readChannels = readChannels
Frames.transformsAt = transformsAt
Frames.FRAME_SLACK = FRAME_SLACK
Frames.smoothstep = smoothstep
Frames.spanOf = spanOf

return Frames
