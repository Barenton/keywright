--!strict

local Body = require("../Body")
local FrameRanges = require("./FrameRanges")
local Groups = require("./Groups")
local Json = require("../../../Core/Json")
local KeyChannels = require("./KeyChannels")
local KeyLayers = require("./KeyLayers")
local Limb = require("../../../Rigs/Limb")
local Records = require("./Records")
local Storage = require("./Storage")
local Store = require("../Store")
local Write = require("../Write")

type Contact = Storage.Contact
type Plan = Storage.Plan
type Key = Store.Key

local Mirror = {}

-- A CFrame's 12 components, or a point, seen in the mirror across the rig's middle (as
-- Body.reflected sees a CFrame).
local function reflectedComponents(list: { number }): { number }
	local out = table.clone(list)
	for _, index in { 1, 5, 6, 7, 10 } do
		out[index] = -out[index]
	end
	return out
end

local function reflectedPoint(list: { number }): { number }
	return { -list[1], list[2], list[3] }
end

type Source = { part: string, contacts: { any }, own: { [string]: { Key } } }

-- For a mirror that copies one side onto the other (or flips both): the source side's
-- contacts, mirrored and moved by its offset, for the side it writes, with that limb's own
-- keys mirrored as the mirror mirrors the clip's. Worked out before the mirror runs;
-- returns a function that, run after it, puts them in place and returns how many were
-- carried; or nil, and why not when there were contacts to carry.
function Mirror.prepare(
	clip: Instance,
	plan: Plan,
	operation: any,
	duration: number,
	looping: boolean
): ((() -> number)?, string?)
	local mode = operation.mode
	local offset = operation.offset or 0
	local function named(part: string): boolean
		if not operation.joints then
			return true
		end
		local joints: { string } = Limb.CHAINS[part] or {}
		for _, joint in joints do
			if not (table.find(operation.joints, joint) or table.find(operation.joints, Body.counterpart(joint))) then
				return false
			end
		end
		return true
	end
	local sources: { Source } = {}
	for _, part in
		{ "LeftFoot", "RightFoot", "LeftHand", "RightHand", "Left Leg", "Right Leg", "Left Arm", "Right Arm" }
	do
		local left = string.sub(part, 1, 4) == "Left"
		local copied = mode == "flip" or (mode == "left_to_right" and left) or (mode == "right_to_left" and not left)
		local contacts = Groups.ofPart(plan, part)
		if copied and named(part) and #contacts > 0 then
			local region = Groups.region(contacts, duration, looping)
			if offset ~= 0 and (not FrameRanges.onFrame(offset) or not FrameRanges.onFrame(duration)) then
				return nil, "the offset or the loop's length isn't whole frames"
			end
			if offset ~= 0 and KeyChannels.partition(clip, part, region, -1, duration + 1).offFrame then
				return nil, "a contact's keys aren't on whole frames"
			end
			-- The limb's own motion as it is now: the clip's keys outside its contacts'
			-- frames, its own keys inside them.
			KeyLayers.sync(clip, plan, part, region)
			local limb = KeyLayers.forPart(plan, part)
			local own: { [string]: { Key } } = {}
			for _, channel in KeyChannels.ofPart(part) do
				local keys: { Key } = {}
				local curve = Store.channel(clip, channel.joint, channel.channel, false)
				if curve then
					for _, key in Store.keys(curve) do
						if not FrameRanges.inside(key.time, region) then
							table.insert(keys, key)
						end
					end
				end
				local stored: { any } = limb.own[channel.name] or {}
				for _, packed in stored do
					table.insert(keys, KeyChannels.unpackKey(packed))
				end
				table.sort(keys, function(a: Key, b: Key)
					return a.time < b.time
				end)
				-- Mirrored and moved as the mirror does the clip's keys.
				local sign = Body.MIRROR_SIGN[channel.channel]
				local mirrored: { Key } = {}
				for _, key in keys do
					table.insert(
						mirrored,
						{
							time = key.time,
							value = key.value * sign,
							interpolation = key.interpolation,
							left = if key.left then key.left * sign else nil,
							right = if key.right then key.right * sign else nil,
						} :: any
					)
				end
				if offset ~= 0 and #mirrored > 0 then
					mirrored = Write.wrapped(mirrored, offset, duration)
				end
				own[`{Body.counterpart(channel.joint)} {channel.channel}`] = mirrored
			end
			local copies = {}
			for _, contact in contacts do
				table.insert(copies, Json.decode(Json.encode(contact)))
			end
			table.insert(sources, { part = part, contacts = copies, own = own })
		end
	end
	if #sources == 0 then
		return nil, nil
	end
	local function moved(time: number): number
		return if offset ~= 0 then (time + offset) % duration else time
	end
	return function(): number
		local carried = 0
		local ids: { [number]: number } = {}
		for _, source in sources do
			local part = Body.counterpart(source.part)
			plan.limbs[part] = { own = {}, left = {} }
			for _, contact in source.contacts do
				if #plan.contacts >= Records.MAX_CONTACTS then
					break
				end
				local args = table.clone(contact.args)
				args.part = part
				args.time_from = moved(args.time_from)
				args.time_to = moved(args.time_to)
				if args.at ~= nil then
					args.at = moved(args.at)
				end
				if args.relative_to then
					args.relative_to = Body.counterpart(args.relative_to)
				end
				for _, name in { "position", "pole" } do
					if args[name] then
						args[name] = reflectedPoint(args[name])
					end
				end
				local copy: Contact = {
					id = plan.next,
					part = part,
					args = args,
					hold = {
						tip = reflectedComponents(contact.hold.tip),
						point = reflectedPoint(contact.hold.point),
						turn = reflectedComponents(contact.hold.turn),
					},
					travel = if contact.travel then reflectedPoint(contact.travel) else nil,
					follows = if contact.follows then ids[contact.follows] else nil,
				}
				ids[contact.id] = plan.next
				plan.next += 1
				table.insert(plan.contacts, copy)
				carried += 1
			end
			local limb = KeyLayers.forPart(plan, part)
			for name, keys in source.own do
				local packed = {}
				for _, key in keys do
					table.insert(packed, KeyChannels.packKey(key))
				end
				limb.own[name] = packed
			end
			-- What is there now, the mirror's copy of what the source's pins left, is what
			-- these contacts left.
			KeyLayers.mark(clip, plan, part, duration, looping)
		end
		return carried
	end,
		nil
end

return Mirror
