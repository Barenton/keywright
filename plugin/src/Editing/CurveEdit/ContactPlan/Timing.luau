--!strict

local Body = require("../Body")
local FrameRanges = require("./FrameRanges")
local Groups = require("./Groups")
local KeyChannels = require("./KeyChannels")
local KeyLayers = require("./KeyLayers")
local Limb = require("../../../Rigs/Limb")
local Mirror = require("./Mirror")
local Records = require("./Records")
local Storage = require("./Storage")
local Store = require("../Store")

type Contact = Storage.Contact
type Plan = Storage.Plan
type Interval = FrameRanges.Interval

local Timing = {}

local TOLERANCE = Store.TIME_TOLERANCE

-- A group to move, with the entries of both layers over its frames picked out before
-- anything moves, so no entry is moved twice.
type Move = { group: { Contact }, entries: { any }, offset: number, wrap: boolean }
local function pick(plan: Plan, group: { Contact }, region: { Interval }, offset: number, wrap: boolean): Move
	local entries = {}
	local limb = plan.limbs[group[1].part]
	if limb then
		for _, list in limb.own do
			for _, packed in list do
				if FrameRanges.inside(packed.t, region) then
					table.insert(entries, { packed, "t" })
				end
			end
		end
		for _, list in limb.left do
			for _, entry in list do
				if FrameRanges.inside(entry[1], region) then
					table.insert(entries, { entry, 1 })
				end
			end
		end
	end
	return { group = group, entries = entries, offset = offset, wrap = wrap }
end

local function apply(move: Move, duration: number)
	local function moved(time: number): number
		local result = time + move.offset
		return if move.wrap then result % duration else result
	end
	for _, item in move.entries do
		local entry, field = item[1], item[2]
		entry[field] = moved(entry[field])
	end
	for _, contact in move.group do
		contact.args.time_from = moved(contact.args.time_from)
		contact.args.time_to = moved(contact.args.time_to)
		if contact.args.at ~= nil then
			contact.args.at = moved(contact.args.at)
		end
	end
end

-- Before an operation that changes the clip's timing or sides: which groups it moves whole
-- and which it changes in a way they can't follow. A group follows only a move by whole
-- frames of all its keys together, which moves each key exactly; any other change to its
-- frames forgets it, its keys staying as the limb's own. `operation` is checked; the clip
-- is as it was before it runs. Returns a function that, run after the operation, moves
-- and forgets them, and returns how many were forgotten.
function Timing.prepare(
	clip: Instance,
	plan: Plan,
	operation: any,
	duration: number,
	looping: boolean
): () -> (number, number?, string?)
	local kind = operation.type
	local moves: { Move } = {}
	local forgotten: { Contact } = {}
	local carry: (() -> number)? = nil
	local notCarried: string? = nil
	local function forgetAll(group: { Contact })
		for _, contact in group do
			table.insert(forgotten, contact)
		end
	end
	if kind == "restore_source" then
		forgetAll(plan.contacts)
	elseif kind == "mirror" then
		-- The side a mirror writes over: its contacts would put back what it copied.
		local written = if operation.mode == "right_to_left"
			then "Left"
			elseif operation.mode == "left_to_right" then "Right"
			else nil
		for _, contact in plan.contacts do
			local named = true
			if operation.joints then
				named = false
				local joints: { string } = Limb.CHAINS[contact.part] or {}
				for _, joint in joints do
					if table.find(operation.joints, joint) or table.find(operation.joints, Body.counterpart(joint)) then
						named = true
					end
				end
			end
			if named and (written == nil or string.sub(contact.part, 1, #written) == written) then
				table.insert(forgotten, contact)
			end
		end
		-- The side it copies from carries its contacts across, mirrored.
		carry, notCarried = Mirror.prepare(clip, plan, operation, duration, looping)
	else
		local parts: { [string]: boolean } = {}
		for _, contact in plan.contacts do
			parts[contact.part] = true
		end
		for part in parts do
			for _, group in Groups.overlapping(plan, part, duration, looping) do
				local region = Groups.region(group, duration, looping)
				if kind == "shift_time" and operation.wrap then
					-- Round the loop, where the curves are cut and joined at its end: a group at
					-- the end, before or after, is forgotten, as is any when the move isn't by
					-- whole frames, which leaves the keys between frames.
					local whole = KeyChannels.partition(clip, part, region, -1, duration + 1)
					local after = {}
					for _, contact in group do
						local args = table.clone(contact.args)
						args.time_from = (args.time_from + operation.offset) % duration
						args.time_to = (args.time_to + operation.offset) % duration
						for _, interval in FrameRanges.window(args, duration, looping) do
							table.insert(after, interval)
						end
					end
					if
						not FrameRanges.onFrame(operation.offset)
						or not FrameRanges.onFrame(duration)
						or whole.offFrame
						or FrameRanges.atSeam(region, duration)
						or FrameRanges.atSeam(after, duration)
					then
						forgetAll(group)
					else
						table.insert(moves, pick(plan, group, region, operation.offset, true))
					end
				elseif kind == "shift_time" then
					local cut = KeyChannels.partition(clip, part, region, operation.time_from, operation.time_to)
					if cut.inside == 0 and not cut.frames then
						-- Nothing of it moves.
					elseif
						cut.before == 0
						and cut.after == 0
						and FrameRanges.within(region, operation.time_from, operation.time_to)
						and FrameRanges.onFrame(operation.offset)
						and not cut.offFrame
					then
						table.insert(moves, pick(plan, group, region, operation.offset, false))
					else
						forgetAll(group)
					end
				elseif kind == "scale_time" then
					local cut = KeyChannels.partition(clip, part, region, operation.time_from, operation.time_to)
					local reachesPast = false
					for _, interval in region do
						if interval[2] > operation.time_to + TOLERANCE then
							reachesPast = true
						end
					end
					if cut.inside > 0 or cut.frames then
						forgetAll(group)
					elseif operation.ripple and reachesPast then
						-- Everything after the range moves on by as much as its end does.
						local anchor = if operation.anchor ~= nil then operation.anchor else operation.time_from
						local grown = (operation.time_to - anchor) * (operation.factor - 1)
						if
							cut.before == 0
							and FrameRanges.within(region, operation.time_to, math.huge)
							and FrameRanges.onFrame(grown)
							and not cut.offFrame
						then
							table.insert(moves, pick(plan, group, region, grown, false))
						else
							forgetAll(group)
						end
					end
				elseif kind == "reverse_time" then
					local cut = KeyChannels.partition(clip, part, region, operation.time_from, operation.time_to)
					if cut.inside > 0 or cut.frames then
						forgetAll(group)
					end
				end
			end
		end
	end
	return function(): number
		local arrived: { Interval } = {}
		for _, move in moves do
			apply(move, duration)
			for _, interval in Groups.region(move.group, duration, looping) do
				table.insert(arrived, interval)
			end
		end
		local parts: { [string]: boolean } = {}
		for _, contact in forgotten do
			parts[contact.part] = true
			KeyLayers.release(clip, plan, contact, duration, looping, arrived)
		end
		for _, contact in forgotten do
			Records.forget(plan, contact)
		end
		for part in parts do
			KeyLayers.prune(plan, part, duration, looping)
		end
		local carried = if carry then carry() else nil
		return #forgotten, carried, notCarried
	end
end

-- Before contacts are worked with: if the clip's length or whether it loops has changed
-- since, contacts that ran across the loop's end or touched it are forgotten, as they
-- were made for a loop that is no longer there. Returns how many.
function Timing.settle(clip: Instance, plan: Plan, duration: number, looping: boolean): number
	local was, wasLooping = plan.duration, plan.looping
	plan.duration, plan.looping = duration, looping
	if was == nil or wasLooping == nil or not wasLooping then
		return 0
	end
	if looping and math.abs(was - duration) < TOLERANCE then
		return 0
	end
	local gone = {}
	for _, contact in plan.contacts do
		if
			contact.args.time_to < contact.args.time_from
			or FrameRanges.atSeam(FrameRanges.window(contact.args, was, true), was)
		then
			table.insert(gone, contact)
		end
	end
	local parts: { [string]: boolean } = {}
	for _, contact in gone do
		parts[contact.part] = true
		KeyLayers.release(clip, plan, contact, was, true)
	end
	for _, contact in gone do
		Records.forget(plan, contact)
	end
	for part in parts do
		KeyLayers.prune(plan, part, duration, looping)
	end
	return #gone
end

return Timing
