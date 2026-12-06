--!strict

local FrameRanges = require("./FrameRanges")
local Limb = require("../../../Rigs/Limb")
local Store = require("../Store")

type Interval = FrameRanges.Interval
type Key = Store.Key

local KeyChannels = {}

local RATE = Store.FRAME_RATE
local TOLERANCE = Store.TIME_TOLERANCE

local INTERPOLATIONS = { Constant = 0, Linear = 1, Cubic = 2 }
local NAMED = { [0] = "Constant", [1] = "Linear", [2] = "Cubic" }

local CHANNELS = { "rotation.x", "rotation.y", "rotation.z" }

-- The limb channels a pin of a part writes.
function KeyChannels.ofPart(part: string): { { joint: string, channel: string, name: string } }
	local list = {}
	local joints: { string } = Limb.CHAINS[part] or {}
	for _, joint in joints do
		for _, channel in CHANNELS do
			table.insert(list, { joint = joint, channel = channel, name = `{joint} {channel}` })
		end
	end
	return list
end

function KeyChannels.interpolationCode(interpolation: string): number
	return INTERPOLATIONS[interpolation] or INTERPOLATIONS.Cubic
end

function KeyChannels.packKey(key: Key): { [string]: any }
	return {
		t = key.time,
		v = key.value,
		i = KeyChannels.interpolationCode(key.interpolation),
		l = key.left,
		r = key.right,
	}
end

function KeyChannels.unpackKey(packed: { [string]: any }): Key
	return {
		time = packed.t,
		value = packed.v,
		interpolation = NAMED[packed.i] or "Cubic",
		left = packed.l,
		right = packed.r,
	} :: any
end

function KeyChannels.keysIn(clip: Instance, joint: string, channel: string, list: { Interval }): { Key }
	local curve = Store.channel(clip, joint, channel, false)
	if not curve then
		return {}
	end
	local found = {}
	for _, key in Store.keys(curve) do
		if FrameRanges.inside(key.time, list) then
			table.insert(found, key)
		end
	end
	return found
end

-- What a retiming over [from, to] does to a group: the limb's keys over its frames that it
-- moves, those it leaves, those after it, and whether any whole frame of the group lies in
-- the range at all.
type Split = { inside: number, before: number, after: number, offFrame: boolean, frames: boolean }
function KeyChannels.partition(clip: Instance, part: string, region: { Interval }, from: number, to: number): Split
	local result: Split = { inside = 0, before = 0, after = 0, offFrame = false, frames = false }
	for _, channel in KeyChannels.ofPart(part) do
		for _, key in KeyChannels.keysIn(clip, channel.joint, channel.channel, region) do
			if key.time < from - TOLERANCE then
				result.before += 1
			elseif key.time > to + TOLERANCE then
				result.after += 1
			else
				result.inside += 1
			end
			if not FrameRanges.onFrame(key.time) then
				result.offFrame = true
			end
		end
	end
	for _, interval in region do
		for frame = math.ceil(interval[1] * RATE - FrameRanges.FRAME_SLACK), math.floor(interval[2] * RATE + FrameRanges.FRAME_SLACK) do
			local time = frame / RATE
			if time >= from - TOLERANCE and time <= to + TOLERANCE then
				result.frames = true
			end
		end
	end
	return result
end

return KeyChannels
