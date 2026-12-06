--!strict

local FrameRanges = require("./FrameRanges")
local Groups = require("./Groups")
local KeyChannels = require("./KeyChannels")
local Storage = require("./Storage")
local Store = require("../Store")

type Contact = Storage.Contact
type Plan = Storage.Plan
type LimbKeys = Storage.LimbKeys
type Interval = FrameRanges.Interval
type Key = Store.Key

local KeyLayers = {}

local TOLERANCE = Store.TIME_TOLERANCE

-- Two values of a key are the same one when this close, in radians.
local SAME = 1e-6

function KeyLayers.forPart(plan: Plan, part: string): LimbKeys
	local limb = plan.limbs[part]
	if not limb then
		limb = { own = {}, left = {} }
		plan.limbs[part] = limb
	end
	return limb
end

local function at(list: { any }, time: number, field: any): number?
	for index, entry in list do
		if math.abs(entry[field] - time) < TOLERANCE then
			return index
		end
	end
	return nil
end

-- Compares the limb's keys over `region` with what the pins left: a key that differs is the
-- limb's own now; a key they left that is gone takes the own key at its time with it.
function KeyLayers.sync(clip: Instance, plan: Plan, part: string, region: { Interval })
	local limb = KeyLayers.forPart(plan, part)
	for _, channel in KeyChannels.ofPart(part) do
		local own: { any } = limb.own[channel.name] or {}
		local left: { any } = limb.left[channel.name] or {}
		local now = KeyChannels.keysIn(clip, channel.joint, channel.channel, region)
		for _, key in now do
			local index = at(left, key.time, 1)
			local entry = if index then left[index] else nil
			local theirs = entry ~= nil
				and math.abs(entry[2] - key.value) < SAME
				and entry[3] == KeyChannels.interpolationCode(key.interpolation)
			if not theirs then
				local mine = at(own, key.time, "t")
				if mine then
					own[mine] = KeyChannels.packKey(key)
				else
					table.insert(own, KeyChannels.packKey(key))
				end
				if index then
					table.remove(left, index)
				end
			end
		end
		for index = #left, 1, -1 do
			local entry = left[index]
			if FrameRanges.inside(entry[1], region) then
				local still = false
				for _, key in now do
					if math.abs(key.time - entry[1]) < TOLERANCE then
						still = true
					end
				end
				if not still then
					-- The agent deleted it: the limb's own motion there goes too.
					local mine = at(own, entry[1], "t")
					if mine then
						table.remove(own, mine)
					end
					table.remove(left, index)
				end
			end
		end
		table.sort(own, function(a: any, b: any)
			return a.t < b.t
		end)
		limb.own[channel.name] = own
		limb.left[channel.name] = left
	end
end

-- Sets the limb's keys over `region` back to its own.
function KeyLayers.reset(clip: Instance, plan: Plan, part: string, region: { Interval }, keepEnd: boolean?)
	local limb = KeyLayers.forPart(plan, part)
	-- Setting the keys back must not shorten the clip, or pins reaching its end would be
	-- refused. If a contact pinned again next writes its last frame (`keepEnd`), its last
	-- keys stay, as that pin writes the frame again anyway; in a loop the keys at its start
	-- stay with them, the same moment, so the loop stays closed. Otherwise a key holding
	-- the limb's own value there keeps the length, changing nothing of its motion.
	local clipEnd = Store.duration(clip)
	local looping = (clip :: any).Loop == true
	local ending: { { curve: Instance, key: Key } } = {}
	local starting: { { curve: Instance, key: Key } } = {}
	for _, channel in KeyChannels.ofPart(part) do
		local own: { any } = limb.own[channel.name] or {}
		local curve = Store.channel(clip, channel.joint, channel.channel, #own > 0)
		if curve then
			local kept: { Key } = {}
			for _, key in Store.keys(curve) do
				if not FrameRanges.inside(key.time, region) then
					table.insert(kept, key)
				elseif key.time >= clipEnd - TOLERANCE then
					table.insert(ending, { curve = curve :: Instance, key = key })
				elseif key.time <= TOLERANCE then
					table.insert(starting, { curve = curve :: Instance, key = key })
				end
			end
			for _, packed in own do
				if FrameRanges.inside(packed.t, region) then
					table.insert(kept, KeyChannels.unpackKey(packed))
				end
			end
			table.sort(kept, function(a: Key, b: Key)
				return a.time < b.time
			end)
			Store.setKeys(curve :: Instance, kept)
		end
	end
	if #ending == 0 or Store.duration(clip) >= clipEnd - TOLERANCE then
		return
	end
	local function put(curve: Instance, key: Key)
		local keys = {}
		for _, other in Store.keys(curve) do
			if math.abs(other.time - key.time) >= TOLERANCE then
				table.insert(keys, other)
			end
		end
		table.insert(keys, key)
		table.sort(keys, function(a: Key, b: Key)
			return a.time < b.time
		end)
		Store.setKeys(curve, keys)
	end
	for _, item in ending do
		local key = item.key
		if not keepEnd then
			key = table.clone(key)
			local keys = Store.keys(item.curve)
			-- A channel with no keys of its own is at rest.
			key.value = if #keys > 0 then Store.evaluate(keys, key.time) else 0
			key.interpolation = "Cubic"
			key.left, key.right = 0, 0
		end
		put(item.curve, key)
	end
	if keepEnd and looping then
		for _, item in starting do
			put(item.curve, item.key)
		end
	end
end

-- Records the limb's keys over its contacts' frames as what the pins left, and lets go of
-- keys of both layers no contact's frames reach any more.
function KeyLayers.mark(clip: Instance, plan: Plan, part: string, duration: number, looping: boolean)
	local contacts = Groups.ofPart(plan, part)
	if #contacts == 0 then
		plan.limbs[part] = nil
		return
	end
	local region = Groups.region(contacts, duration, looping)
	local limb = KeyLayers.forPart(plan, part)
	for _, channel in KeyChannels.ofPart(part) do
		local left = {}
		for _, key in KeyChannels.keysIn(clip, channel.joint, channel.channel, region) do
			table.insert(left, { key.time, key.value, KeyChannels.interpolationCode(key.interpolation) })
		end
		limb.left[channel.name] = left
		local own = {}
		local was: { any } = limb.own[channel.name] or {}
		for _, packed in was do
			if FrameRanges.inside(packed.t, region) then
				table.insert(own, packed)
			end
		end
		limb.own[channel.name] = own
	end
end

-- Before a contact is forgotten: the keys it wrote stay as they are, so over its frames the
-- limb's keys as they are now become its own.
function KeyLayers.release(
	clip: Instance,
	plan: Plan,
	contact: Contact,
	duration: number,
	looping: boolean,
	skip: { Interval }?
)
	local limb = plan.limbs[contact.part]
	if not limb then
		return
	end
	local region = FrameRanges.window(contact.args, duration, looping)
	for _, channel in KeyChannels.ofPart(contact.part) do
		local own: { any } = limb.own[channel.name] or {}
		local left: { any } = limb.left[channel.name] or {}
		-- Frames a contact that moved now holds keep its records, untouched.
		local function mine(time: number): boolean
			return FrameRanges.inside(time, region) and not (skip and FrameRanges.inside(time, skip))
		end
		for index = #own, 1, -1 do
			if mine(own[index].t) then
				table.remove(own, index)
			end
		end
		for index = #left, 1, -1 do
			if mine(left[index][1]) then
				table.remove(left, index)
			end
		end
		for _, key in KeyChannels.keysIn(clip, channel.joint, channel.channel, region) do
			if not mine(key.time) then
				continue
			end
			table.insert(own, KeyChannels.packKey(key))
			-- Recorded as left too, so that if the agent deletes it, the next comparison sees
			-- that and lets it go.
			table.insert(left, { key.time, key.value, KeyChannels.interpolationCode(key.interpolation) })
		end
		table.sort(own, function(a: any, b: any)
			return a.t < b.t
		end)
		limb.own[channel.name] = own
		limb.left[channel.name] = left
	end
end

-- Lets go of keys no contact of the limb reaches any more, without reading the clip.
function KeyLayers.prune(plan: Plan, part: string, duration: number, looping: boolean)
	local contacts = Groups.ofPart(plan, part)
	local limb = plan.limbs[part]
	if not limb then
		return
	end
	if #contacts == 0 then
		plan.limbs[part] = nil
		return
	end
	local region = Groups.region(contacts, duration, looping)
	for name, list in limb.own do
		local kept = {}
		for _, packed in list do
			if FrameRanges.inside(packed.t, region) then
				table.insert(kept, packed)
			end
		end
		limb.own[name] = kept
	end
	for name, list in limb.left do
		local kept = {}
		for _, entry in list do
			if FrameRanges.inside(entry[1], region) then
				table.insert(kept, entry)
			end
		end
		limb.left[name] = kept
	end
end

return KeyLayers
