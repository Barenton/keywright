--!strict
-- The contacts a working copy remembers: each pin, so that after the hips or a leg change
-- one `repin` holds every hand and foot where it was held, instead of the agent clearing
-- the limbs and sending every pin again.
--
-- A contact keeps the pin's arguments (in the clip's own times) and what it was resolved
-- to hold: the hand or foot's place and turn, or for a toe or heel pivot that point and the
-- foot's turn, as at its first frame, and its floor speed worked out. A contact that
-- carries on from the one before it on the same limb, sharing its first frame with that
-- one's last, as a toe roll after a flat stance, is pinned again from where the one before
-- has just put the limb, as it was made; what that gives is kept as its own target, for
-- when the one before is forgotten.
--
-- Pinning again must not feed the pins their own earlier result as the limb's own motion,
-- or each repin would pull the blends further toward the holds. So for each limb, over the
-- frames its contacts write (with the frame either side, where the writer keeps the motion
-- outside as it was), two layers are kept: the limb's own keys, as they were before any pin
-- wrote there, and the keys the pins last left. Before pins are worked out again, the clip
-- is compared with what they left: a key that differs (in time, value or interpolation),
-- as one the agent set for a new swing, becomes the limb's own; a key they left that the
-- agent deleted takes the own key at that time with it. A group of contacts whose frames
-- overlap is then set back to the own keys and pinned again whole, in order, so no contact
-- ever works from another's stale result.
--
-- The contacts are kept as text in an attribute of the working copy, which a save strips,
-- so a saved clip carries nothing of them. `fit_hips` and `keep` change the hips and other
-- limbs, which pinning again could not undo, so such pins are not remembered.

local Body = require("./Body")
local Json = require("../../Core/Json")
local Limb = require("../../Rigs/Limb")
local Store = require("./Store")
local Write = require("./Write")

type Key = Store.Key

local ContactPlan = {}

ContactPlan.ATTRIBUTE = "KeywrightContacts"
ContactPlan.VERSION = 3
ContactPlan.MAX_CONTACTS = 64

-- The pin arguments a contact keeps. `at` is not kept: the target is kept as at the first
-- frame. Travel is kept apart, worked out; fit_hips and keep are never remembered.
local KEPT = {
	"part",
	"time_from",
	"time_to",
	"position",
	"pivot",
	"roll",
	"soft",
	"on_floor",
	"relative_to",
	"hold",
	"pole",
	"blend_in",
	"blend_out",
	"fresh",
	"swivel",
}
-- (`at` is kept for a contact that carries on from another; see remember.)

local RATE = Store.FRAME_RATE
local TOLERANCE = Store.TIME_TOLERANCE
-- As the pin counts whole frames.
local FRAME_SLACK = TOLERANCE * RATE
-- Two values of a key are the same one when this close, in radians.
local SAME = 1e-6

local INTERPOLATIONS = { Constant = 0, Linear = 1, Cubic = 2 }
local NAMED = { [0] = "Constant", [1] = "Linear", [2] = "Cubic" }

export type Interval = { number }
export type Contact = {
	id: number,
	part: string,
	args: { [string]: any },
	-- What it holds at its first frame: tip as a CFrame's 12 components, point as 3, turn
	-- as 12; its floor speed, worked out.
	hold: { tip: { number }, point: { number }, turn: { number } },
	travel: { number }?,
	follows: number?,
}
-- For each limb channel ("Joint rotation.x"): the limb's own keys, packed, and the keys
-- the pins last left, as { time, value, interpolation }.
export type LimbKeys = { own: { [string]: { any } }, left: { [string]: { any } } }
-- With the clip's length and whether it loops when the contacts were last worked with: a
-- contact across a loop's end means something else once either changes.
export type Plan = {
	version: number,
	next: number,
	contacts: { Contact },
	limbs: { [string]: LimbKeys },
	duration: number?,
	looping: boolean?,
}

local function empty(): Plan
	return { version = ContactPlan.VERSION, next = 1, contacts = {}, limbs = {} }
end

-- ---------------------------------------------------------------------------------------
-- Reading and writing

local function numbers(list: any, count: number): boolean
	if type(list) ~= "table" or #list ~= count then
		return false
	end
	for _, value in list do
		if type(value) ~= "number" or value ~= value then
			return false
		end
	end
	return true
end

-- Whether a stored contact has what a repin needs; one that doesn't is dropped.
local function soundContact(contact: any): boolean
	if type(contact) ~= "table" or type(contact.id) ~= "number" or type(contact.part) ~= "string" then
		return false
	end
	if not Limb.CHAINS[contact.part] or type(contact.args) ~= "table" or contact.args.part ~= contact.part then
		return false
	end
	if type(contact.args.time_from) ~= "number" or type(contact.args.time_to) ~= "number" then
		return false
	end
	local hold = contact.hold
	if
		type(hold) ~= "table"
		or not numbers(hold.tip, 12)
		or not numbers(hold.point, 3)
		or not numbers(hold.turn, 12)
	then
		return false
	end
	if contact.travel ~= nil and not numbers(contact.travel, 3) then
		return false
	end
	local args = contact.args
	for _, name in { "blend_in", "blend_out", "soft" } do
		if args[name] ~= nil and type(args[name]) ~= "number" then
			return false
		end
	end
	for _, name in { "pivot", "hold", "relative_to" } do
		if args[name] ~= nil and type(args[name]) ~= "string" then
			return false
		end
	end
	for _, name in { "on_floor", "fresh", "swivel" } do
		if args[name] ~= nil and type(args[name]) ~= "boolean" then
			return false
		end
	end
	if args.roll ~= nil and not numbers(args.roll, 2) then
		return false
	end
	for _, name in { "position", "pole" } do
		if args[name] ~= nil and not numbers(args[name], 3) then
			return false
		end
	end
	return contact.follows == nil or type(contact.follows) == "number"
end

local function soundLimb(limb: any): boolean
	if type(limb) ~= "table" or type(limb.own) ~= "table" or type(limb.left) ~= "table" then
		return false
	end
	for _, list in limb.own do
		if type(list) ~= "table" then
			return false
		end
		for _, packed in list do
			if type(packed) ~= "table" or type(packed.t) ~= "number" or type(packed.v) ~= "number" then
				return false
			end
			if type(packed.i) ~= "number" then
				return false
			end
			if (packed.l ~= nil and type(packed.l) ~= "number") or (packed.r ~= nil and type(packed.r) ~= "number") then
				return false
			end
		end
	end
	for _, list in limb.left do
		if type(list) ~= "table" then
			return false
		end
		for _, entry in list do
			if not numbers(entry, 3) then
				return false
			end
		end
	end
	return true
end

function ContactPlan.load(clip: Instance): Plan
	local text = clip:GetAttribute(ContactPlan.ATTRIBUTE)
	if type(text) ~= "string" or text == "" then
		return empty()
	end
	local ok, plan = pcall(Json.decode, text)
	if not ok or type(plan) ~= "table" or plan.version ~= ContactPlan.VERSION or type(plan.contacts) ~= "table" then
		-- Unreadable or of another version: forgotten rather than misread.
		return empty()
	end
	local contacts = {}
	local next = 1
	for _, contact in plan.contacts do
		if soundContact(contact) then
			table.insert(contacts, contact)
			next = math.max(next, contact.id + 1)
		end
	end
	local limbs = {}
	if type(plan.limbs) == "table" then
		for part, limb in plan.limbs do
			-- Keys that don't read are dropped: the limb's keys as they are then count as
			-- its own, which keeps repin working, if less exactly.
			if type(part) == "string" and Limb.CHAINS[part] and soundLimb(limb) then
				limbs[part] = limb
			end
		end
	end
	return {
		version = ContactPlan.VERSION,
		next = if type(plan.next) == "number" then math.max(plan.next, next) else next,
		contacts = contacts,
		limbs = limbs,
		duration = if type(plan.duration) == "number" then plan.duration else nil,
		looping = if type(plan.looping) == "boolean" then plan.looping else nil,
	}
end

function ContactPlan.save(clip: Instance, plan: Plan)
	if #plan.contacts == 0 then
		clip:SetAttribute(ContactPlan.ATTRIBUTE, nil)
	else
		clip:SetAttribute(ContactPlan.ATTRIBUTE, Json.encode(plan))
	end
end

function ContactPlan.has(clip: Instance): boolean
	return clip:GetAttribute(ContactPlan.ATTRIBUTE) ~= nil
end

-- A short list of the contacts, for read_animation: id, part, range, pivot, and the one it
-- carries on from.
function ContactPlan.summary(clip: Instance): { any }?
	local plan = ContactPlan.load(clip)
	if #plan.contacts == 0 then
		return nil
	end
	-- Times as a person would write them: a time worked out (moved round a loop) can carry
	-- a rounding error of a few billionths.
	local function shown(time: number): number
		return math.round(time * 1e6) / 1e6
	end
	local list = {}
	for _, contact in plan.contacts do
		table.insert(list, {
			id = contact.id,
			part = contact.part,
			time_from = shown(contact.args.time_from),
			time_to = shown(contact.args.time_to),
			pivot = contact.args.pivot,
			follows = contact.follows,
		})
	end
	return list
end

-- ---------------------------------------------------------------------------------------
-- The frames a pin writes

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
function ContactPlan.window(args: { [string]: any }, duration: number, looping: boolean): { Interval }
	local from, to = span(args, duration)
	local first = from - (args.blend_in or 0)
	local last = to + (args.blend_out or 0)
	local firstFrame = math.ceil(first * RATE - FRAME_SLACK)
	local lastFrame = math.floor(last * RATE + FRAME_SLACK)
	return intervals((firstFrame - 1) / RATE, (lastFrame + 1) / RATE, duration, looping)
end

local function inside(time: number, list: { Interval }): boolean
	for _, interval in list do
		if time >= interval[1] - TOLERANCE and time <= interval[2] + TOLERANCE then
			return true
		end
	end
	return false
end

local function meet(a: { Interval }, b: { Interval }, by: number): boolean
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
local function heldFrames(args: { [string]: any }, duration: number, looping: boolean): { [number]: boolean }
	local from, to = span(args, duration)
	local frames = {}
	local loopFrames = math.round(duration * RATE)
	for frame = math.ceil(from * RATE - FRAME_SLACK), math.floor(to * RATE + FRAME_SLACK) do
		frames[if looping and loopFrames > 0 then frame % loopFrames else frame] = true
	end
	return frames
end

-- The whole frames a pin writes with its blends (not the guard frames either side): while
-- it does, its hand or foot follows the part it is held against.
local function holdingFrames(args: { [string]: any }, duration: number, looping: boolean): { [number]: boolean }
	local from, to = span(args, duration)
	local frames = {}
	local loopFrames = math.round(duration * RATE)
	-- A blend's outer end has no weight: the limb is all its own motion there.
	local blendIn, blendOut = args.blend_in or 0, args.blend_out or 0
	local first = if blendIn > 0
		then math.floor((from - blendIn) * RATE + FRAME_SLACK) + 1
		else math.ceil(from * RATE - FRAME_SLACK)
	local last = if blendOut > 0
		then math.ceil((to + blendOut) * RATE - FRAME_SLACK) - 1
		else math.floor(to * RATE + FRAME_SLACK)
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
local function ends(args: { [string]: any }, duration: number, looping: boolean): (number, number)
	local from, to = span(args, duration)
	local first = math.ceil(from * RATE - FRAME_SLACK)
	local last = math.floor(to * RATE + FRAME_SLACK)
	local loopFrames = math.round(duration * RATE)
	if looping and loopFrames > 0 then
		return first % loopFrames, last % loopFrames
	end
	return first, last
end

local CHANNELS = { "rotation.x", "rotation.y", "rotation.z" }

-- The limb channels a pin of a part writes.
local function channelsOf(part: string): { { joint: string, channel: string, name: string } }
	local list = {}
	local joints: { string } = Limb.CHAINS[part] or {}
	for _, joint in joints do
		for _, channel in CHANNELS do
			table.insert(list, { joint = joint, channel = channel, name = `{joint} {channel}` })
		end
	end
	return list
end

local function packKey(key: Key): { [string]: any }
	return { t = key.time, v = key.value, i = INTERPOLATIONS[key.interpolation] or 2, l = key.left, r = key.right }
end

local function unpackKey(packed: { [string]: any }): Key
	return {
		time = packed.t,
		value = packed.v,
		interpolation = NAMED[packed.i] or "Cubic",
		left = packed.l,
		right = packed.r,
	} :: any
end

-- ---------------------------------------------------------------------------------------
-- Contacts and the groups they form

-- The frames all of a limb's contacts write, or those of a list of contacts.
function ContactPlan.region(contacts: { Contact }, duration: number, looping: boolean): { Interval }
	local list = {}
	for _, contact in contacts do
		for _, interval in ContactPlan.window(contact.args, duration, looping) do
			table.insert(list, interval)
		end
	end
	return list
end

function ContactPlan.ofPart(plan: Plan, part: string): { Contact }
	local list = {}
	for _, contact in plan.contacts do
		if contact.part == part then
			table.insert(list, contact)
		end
	end
	return list
end

function ContactPlan.find(plan: Plan, id: number?): Contact?
	if id == nil then
		return nil
	end
	for _, contact in plan.contacts do
		if contact.id == id then
			return contact
		end
	end
	return nil
end

-- Whether two contacts' frames, guards included, share any time.
function ContactPlan.overlap(a: Contact, b: Contact, duration: number, looping: boolean): boolean
	return meet(
		ContactPlan.window(a.args, duration, looping),
		ContactPlan.window(b.args, duration, looping),
		-TOLERANCE
	)
end

-- Whether two contacts write any of the same whole frames, blends included.
function ContactPlan.heldTogether(a: Contact, b: Contact, duration: number, looping: boolean): boolean
	local frames = holdingFrames(b.args, duration, looping)
	for frame in holdingFrames(a.args, duration, looping) do
		if frames[frame] then
			return true
		end
	end
	return false
end

-- The contacts given, with every contact of the same limb whose frames overlap theirs, and
-- those overlapping those: groups that are set back and pinned again only whole.
function ContactPlan.grow(plan: Plan, seeds: { Contact }, duration: number, looping: boolean): { Contact }
	local picked: { [Contact]: boolean } = {}
	for _, contact in seeds do
		picked[contact] = true
	end
	local grew = true
	while grew do
		grew = false
		for _, contact in plan.contacts do
			if not picked[contact] then
				for other in picked do
					if
						other.part == contact.part
						and (
							ContactPlan.overlap(contact, other, duration, looping)
							or other.follows == contact.id
							or contact.follows == other.id
						)
					then
						picked[contact] = true
						grew = true
						break
					end
				end
			end
		end
	end
	local list = {}
	for _, contact in plan.contacts do
		if picked[contact] then
			table.insert(list, contact)
		end
	end
	return list
end

-- The contacts of a part a new pin replaces: those holding more than one of the same
-- frames, a contact and the one carrying on from it sharing just one.
function ContactPlan.replaced(plan: Plan, args: { [string]: any }, duration: number, looping: boolean): { Contact }
	local held = heldFrames(args, duration, looping)
	local found = {}
	for _, contact in plan.contacts do
		if contact.part == args.part then
			local shared = 0
			for frame in heldFrames(contact.args, duration, looping) do
				if held[frame] then
					shared += 1
				end
			end
			if shared > 1 then
				table.insert(found, contact)
			end
		end
	end
	return found
end

local function components(cframe: CFrame): { number }
	return { cframe:GetComponents() }
end

-- What a pin resolved to hold, as kept: moved along its floor speed from the time it was
-- worked out at to its first frame, by the times the pin itself used.
function ContactPlan.heldAt(hold: { [string]: any }): { tip: { number }, point: { number }, turn: { number } }
	local tip = components(hold.tip)
	local point = { hold.point.X, hold.point.Y, hold.point.Z }
	if hold.travel and hold.from and hold.at then
		local back = hold.from - hold.at
		local travel = { hold.travel.X, hold.travel.Y, hold.travel.Z }
		for axis = 1, 3 do
			tip[axis] += travel[axis] * back
			point[axis] += travel[axis] * back
		end
	end
	return { tip = tip, point = point, turn = components(hold.turn) }
end

-- Whether a pin (`next`) carries on from another (`before`) on the same limb: its first
-- frame is that one's last (in a loop, the end being the start), it takes its pose from
-- there, and is not put elsewhere by position.
function ContactPlan.carriesOn(
	before: { [string]: any },
	next: { [string]: any },
	duration: number,
	looping: boolean
): boolean
	if before.part ~= next.part or next.position ~= nil then
		return false
	end
	local first = ends(next, duration, looping)
	if next.at ~= nil and math.abs(next.at * RATE - math.ceil(next.time_from * RATE - FRAME_SLACK)) >= 0.5 then
		return false
	end
	local _, last = ends(before, duration, looping)
	local loopFrames = math.round(duration * RATE)
	return last == first or (looping and loopFrames > 0 and (last - first) % loopFrames == 0)
end

-- Adds a pin as a contact. `hold` is what the pin resolved to hold and its floor speed.
function ContactPlan.remember(
	plan: Plan,
	args: { [string]: any },
	hold: { [string]: any },
	duration: number,
	looping: boolean
): Contact?
	if #plan.contacts >= ContactPlan.MAX_CONTACTS then
		return nil
	end
	local kept: { [string]: any } = {}
	for _, name in KEPT do
		kept[name] = args[name]
	end
	-- Carrying on from the contact before it on the same limb (see carriesOn).
	local follows: number? = nil
	for _, contact in plan.contacts do
		if ContactPlan.carriesOn(contact.args, args, duration, looping) then
			follows = contact.id
		end
	end
	-- One carrying on from another is pinned again from where that one puts the limb at
	-- its reference time, so it keeps that time; any other keeps its target instead.
	if follows then
		kept.at = args.at
	end
	local contact: Contact = {
		id = plan.next,
		part = args.part,
		args = kept,
		hold = ContactPlan.heldAt(hold),
		travel = if hold.travel then { hold.travel.X, hold.travel.Y, hold.travel.Z } else nil,
		follows = follows,
	}
	plan.next += 1
	table.insert(plan.contacts, contact)
	return contact
end

-- The pin a contact is pinned again as, with what it holds, for repin.
function ContactPlan.pinOf(plan: Plan, contact: Contact): { [string]: any }
	local pin: { [string]: any } = table.clone(contact.args)
	pin.type = "pin"
	-- One carrying on from another reads where that one now puts the limb; any other holds
	-- its own target.
	if not ContactPlan.find(plan, contact.follows) then
		pin.__hold = contact.hold
	end
	pin.__travel = contact.travel
	return pin
end

function ContactPlan.forget(plan: Plan, contact: Contact)
	local index = table.find(plan.contacts, contact)
	if index then
		table.remove(plan.contacts, index)
	end
	-- One carrying on from it now stands on its own, on the target it keeps.
	for _, other in plan.contacts do
		if other.follows == contact.id then
			other.follows = nil
		end
	end
end

-- ---------------------------------------------------------------------------------------
-- The limb's own keys and what the pins left

local function limbOf(plan: Plan, part: string): LimbKeys
	local limb = plan.limbs[part]
	if not limb then
		limb = { own = {}, left = {} }
		plan.limbs[part] = limb
	end
	return limb
end

local function keysIn(clip: Instance, joint: string, channel: string, list: { Interval }): { Key }
	local curve = Store.channel(clip, joint, channel, false)
	if not curve then
		return {}
	end
	local found = {}
	for _, key in Store.keys(curve) do
		if inside(key.time, list) then
			table.insert(found, key)
		end
	end
	return found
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
function ContactPlan.sync(clip: Instance, plan: Plan, part: string, region: { Interval })
	local limb = limbOf(plan, part)
	for _, channel in channelsOf(part) do
		local own: { any } = limb.own[channel.name] or {}
		local left: { any } = limb.left[channel.name] or {}
		local now = keysIn(clip, channel.joint, channel.channel, region)
		for _, key in now do
			local index = at(left, key.time, 1)
			local entry = if index then left[index] else nil
			local theirs = entry ~= nil
				and math.abs(entry[2] - key.value) < SAME
				and entry[3] == (INTERPOLATIONS[key.interpolation] or 2)
			if not theirs then
				local mine = at(own, key.time, "t")
				if mine then
					own[mine] = packKey(key)
				else
					table.insert(own, packKey(key))
				end
				if index then
					table.remove(left, index)
				end
			end
		end
		for index = #left, 1, -1 do
			local entry = left[index]
			if inside(entry[1], region) then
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
function ContactPlan.reset(clip: Instance, plan: Plan, part: string, region: { Interval }, keepEnd: boolean?)
	local limb = limbOf(plan, part)
	-- Setting the keys back must not shorten the clip, or pins reaching its end would be
	-- refused. If a contact pinned again next writes its last frame (`keepEnd`), its last
	-- keys stay, as that pin writes the frame again anyway; in a loop the keys at its start
	-- stay with them, the same moment, so the loop stays closed. Otherwise a key holding
	-- the limb's own value there keeps the length, changing nothing of its motion.
	local clipEnd = Store.duration(clip)
	local looping = (clip :: any).Loop == true
	local ending: { { curve: Instance, key: Key } } = {}
	local starting: { { curve: Instance, key: Key } } = {}
	for _, channel in channelsOf(part) do
		local own: { any } = limb.own[channel.name] or {}
		local curve = Store.channel(clip, channel.joint, channel.channel, #own > 0)
		if curve then
			local kept: { Key } = {}
			for _, key in Store.keys(curve) do
				if not inside(key.time, region) then
					table.insert(kept, key)
				elseif key.time >= clipEnd - TOLERANCE then
					table.insert(ending, { curve = curve :: Instance, key = key })
				elseif key.time <= TOLERANCE then
					table.insert(starting, { curve = curve :: Instance, key = key })
				end
			end
			for _, packed in own do
				if inside(packed.t, region) then
					table.insert(kept, unpackKey(packed))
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
function ContactPlan.mark(clip: Instance, plan: Plan, part: string, duration: number, looping: boolean)
	local contacts = ContactPlan.ofPart(plan, part)
	if #contacts == 0 then
		plan.limbs[part] = nil
		return
	end
	local region = ContactPlan.region(contacts, duration, looping)
	local limb = limbOf(plan, part)
	for _, channel in channelsOf(part) do
		local left = {}
		for _, key in keysIn(clip, channel.joint, channel.channel, region) do
			table.insert(left, { key.time, key.value, INTERPOLATIONS[key.interpolation] or 2 })
		end
		limb.left[channel.name] = left
		local own = {}
		local was: { any } = limb.own[channel.name] or {}
		for _, packed in was do
			if inside(packed.t, region) then
				table.insert(own, packed)
			end
		end
		limb.own[channel.name] = own
	end
end

-- Before a contact is forgotten: the keys it wrote stay as they are, so over its frames the
-- limb's keys as they are now become its own.
function ContactPlan.release(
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
	local region = ContactPlan.window(contact.args, duration, looping)
	for _, channel in channelsOf(contact.part) do
		local own: { any } = limb.own[channel.name] or {}
		local left: { any } = limb.left[channel.name] or {}
		-- Frames a contact that moved now holds keep its records, untouched.
		local function mine(time: number): boolean
			return inside(time, region) and not (skip and inside(time, skip))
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
		for _, key in keysIn(clip, channel.joint, channel.channel, region) do
			if not mine(key.time) then
				continue
			end
			table.insert(own, packKey(key))
			-- Recorded as left too, so that if the agent deletes it, the next comparison sees
			-- that and lets it go.
			table.insert(left, { key.time, key.value, INTERPOLATIONS[key.interpolation] or 2 })
		end
		table.sort(own, function(a: any, b: any)
			return a.t < b.t
		end)
		limb.own[channel.name] = own
		limb.left[channel.name] = left
	end
end

-- Lets go of keys no contact of the limb reaches any more, without reading the clip.
function ContactPlan.prune(plan: Plan, part: string, duration: number, looping: boolean)
	local contacts = ContactPlan.ofPart(plan, part)
	local limb = plan.limbs[part]
	if not limb then
		return
	end
	if #contacts == 0 then
		plan.limbs[part] = nil
		return
	end
	local region = ContactPlan.region(contacts, duration, looping)
	for name, list in limb.own do
		local kept = {}
		for _, packed in list do
			if inside(packed.t, region) then
				table.insert(kept, packed)
			end
		end
		limb.own[name] = kept
	end
	for name, list in limb.left do
		local kept = {}
		for _, entry in list do
			if inside(entry[1], region) then
				table.insert(kept, entry)
			end
		end
		limb.left[name] = kept
	end
end

-- ---------------------------------------------------------------------------------------
-- Keeping contacts in step with edits to the clip's timing and sides

-- The groups of a part's contacts that overlap each other.
local function groups(plan: Plan, part: string, duration: number, looping: boolean): { { Contact } }
	local list = {}
	local seen: { [Contact]: boolean } = {}
	for _, contact in ContactPlan.ofPart(plan, part) do
		if not seen[contact] then
			local group = ContactPlan.grow(plan, { contact }, duration, looping)
			for _, member in group do
				seen[member] = true
			end
			table.insert(list, group)
		end
	end
	return list
end

local function within(region: { Interval }, from: number, to: number): boolean
	for _, interval in region do
		if interval[1] < from - TOLERANCE or interval[2] > to + TOLERANCE then
			return false
		end
	end
	return true
end

local function atSeam(region: { Interval }, duration: number): boolean
	for _, interval in region do
		if interval[1] <= TOLERANCE or interval[2] >= duration - TOLERANCE then
			return true
		end
	end
	return false
end

local function wholeFrames(offset: number): boolean
	return math.abs(offset * RATE - math.round(offset * RATE)) < FRAME_SLACK
end

local function onFrame(time: number): boolean
	return math.abs(time * RATE - math.round(time * RATE)) < FRAME_SLACK
end

-- The same joint on the rig's other side.
local function counterpart(joint: string): string
	if string.sub(joint, 1, 4) == "Left" then
		return "Right" .. string.sub(joint, 5)
	elseif string.sub(joint, 1, 5) == "Right" then
		return "Left" .. string.sub(joint, 6)
	end
	return joint
end

-- What a retiming over [from, to] does to a group: the limb's keys over its frames that it
-- moves, those it leaves, those after it, and whether any whole frame of the group lies in
-- the range at all.
type Split = { inside: number, before: number, after: number, offFrame: boolean, frames: boolean }
local function split(clip: Instance, part: string, region: { Interval }, from: number, to: number): Split
	local result: Split = { inside = 0, before = 0, after = 0, offFrame = false, frames = false }
	for _, channel in channelsOf(part) do
		for _, key in keysIn(clip, channel.joint, channel.channel, region) do
			if key.time < from - TOLERANCE then
				result.before += 1
			elseif key.time > to + TOLERANCE then
				result.after += 1
			else
				result.inside += 1
			end
			if not onFrame(key.time) then
				result.offFrame = true
			end
		end
	end
	for _, interval in region do
		for frame = math.ceil(interval[1] * RATE - FRAME_SLACK), math.floor(interval[2] * RATE + FRAME_SLACK) do
			local time = frame / RATE
			if time >= from - TOLERANCE and time <= to + TOLERANCE then
				result.frames = true
			end
		end
	end
	return result
end

-- A group to move, with the entries of both layers over its frames picked out before
-- anything moves, so no entry is moved twice.
type Move = { group: { Contact }, entries: { any }, offset: number, wrap: boolean }
local function pick(plan: Plan, group: { Contact }, region: { Interval }, offset: number, wrap: boolean): Move
	local entries = {}
	local limb = plan.limbs[group[1].part]
	if limb then
		for _, list in limb.own do
			for _, packed in list do
				if inside(packed.t, region) then
					table.insert(entries, { packed, "t" })
				end
			end
		end
		for _, list in limb.left do
			for _, entry in list do
				if inside(entry[1], region) then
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
local function prepareCarry(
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
			if not (table.find(operation.joints, joint) or table.find(operation.joints, counterpart(joint))) then
				return false
			end
		end
		return true
	end
	local sources: { Source } = {}
	for _, part in { "LeftFoot", "RightFoot", "LeftHand", "RightHand" } do
		local left = string.sub(part, 1, 4) == "Left"
		local copied = mode == "flip" or (mode == "left_to_right" and left) or (mode == "right_to_left" and not left)
		local contacts = ContactPlan.ofPart(plan, part)
		if copied and named(part) and #contacts > 0 then
			local region = ContactPlan.region(contacts, duration, looping)
			if offset ~= 0 and (not wholeFrames(offset) or not onFrame(duration)) then
				return nil, "the offset or the loop's length isn't whole frames"
			end
			if offset ~= 0 and split(clip, part, region, -1, duration + 1).offFrame then
				return nil, "a contact's keys aren't on whole frames"
			end
			-- The limb's own motion as it is now: the clip's keys outside its contacts'
			-- frames, its own keys inside them.
			ContactPlan.sync(clip, plan, part, region)
			local limb = limbOf(plan, part)
			local own: { [string]: { Key } } = {}
			for _, channel in channelsOf(part) do
				local keys: { Key } = {}
				local curve = Store.channel(clip, channel.joint, channel.channel, false)
				if curve then
					for _, key in Store.keys(curve) do
						if not inside(key.time, region) then
							table.insert(keys, key)
						end
					end
				end
				local stored: { any } = limb.own[channel.name] or {}
				for _, packed in stored do
					table.insert(keys, unpackKey(packed))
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
				own[`{counterpart(channel.joint)} {channel.channel}`] = mirrored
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
			local part = counterpart(source.part)
			plan.limbs[part] = { own = {}, left = {} }
			for _, contact in source.contacts do
				if #plan.contacts >= ContactPlan.MAX_CONTACTS then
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
					args.relative_to = counterpart(args.relative_to)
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
			local limb = limbOf(plan, part)
			for name, keys in source.own do
				local packed = {}
				for _, key in keys do
					table.insert(packed, packKey(key))
				end
				limb.own[name] = packed
			end
			-- What is there now, the mirror's copy of what the source's pins left, is what
			-- these contacts left.
			ContactPlan.mark(clip, plan, part, duration, looping)
		end
		return carried
	end,
		nil
end

-- Before an operation that changes the clip's timing or sides: which groups it moves whole
-- and which it changes in a way they can't follow. A group follows only a move by whole
-- frames of all its keys together, which moves each key exactly; any other change to its
-- frames forgets it, its keys staying as the limb's own. `operation` is checked; the clip
-- is as it was before it runs. Returns a function that, run after the operation, moves
-- and forgets them, and returns how many were forgotten.
function ContactPlan.prepare(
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
					if table.find(operation.joints, joint) or table.find(operation.joints, counterpart(joint)) then
						named = true
					end
				end
			end
			if named and (written == nil or string.sub(contact.part, 1, #written) == written) then
				table.insert(forgotten, contact)
			end
		end
		-- The side it copies from carries its contacts across, mirrored.
		carry, notCarried = prepareCarry(clip, plan, operation, duration, looping)
	else
		local parts: { [string]: boolean } = {}
		for _, contact in plan.contacts do
			parts[contact.part] = true
		end
		for part in parts do
			for _, group in groups(plan, part, duration, looping) do
				local region = ContactPlan.region(group, duration, looping)
				if kind == "shift_time" and operation.wrap then
					-- Round the loop, where the curves are cut and joined at its end: a group at
					-- the end, before or after, is forgotten, as is any when the move isn't by
					-- whole frames, which leaves the keys between frames.
					local whole = split(clip, part, region, -1, duration + 1)
					local after = {}
					for _, contact in group do
						local args = table.clone(contact.args)
						args.time_from = (args.time_from + operation.offset) % duration
						args.time_to = (args.time_to + operation.offset) % duration
						for _, interval in ContactPlan.window(args, duration, looping) do
							table.insert(after, interval)
						end
					end
					if
						not wholeFrames(operation.offset)
						or not onFrame(duration)
						or whole.offFrame
						or atSeam(region, duration)
						or atSeam(after, duration)
					then
						forgetAll(group)
					else
						table.insert(moves, pick(plan, group, region, operation.offset, true))
					end
				elseif kind == "shift_time" then
					local cut = split(clip, part, region, operation.time_from, operation.time_to)
					if cut.inside == 0 and not cut.frames then
						-- Nothing of it moves.
					elseif
						cut.before == 0
						and cut.after == 0
						and within(region, operation.time_from, operation.time_to)
						and wholeFrames(operation.offset)
						and not cut.offFrame
					then
						table.insert(moves, pick(plan, group, region, operation.offset, false))
					else
						forgetAll(group)
					end
				elseif kind == "scale_time" then
					local cut = split(clip, part, region, operation.time_from, operation.time_to)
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
							and within(region, operation.time_to, math.huge)
							and wholeFrames(grown)
							and not cut.offFrame
						then
							table.insert(moves, pick(plan, group, region, grown, false))
						else
							forgetAll(group)
						end
					end
				elseif kind == "reverse_time" then
					local cut = split(clip, part, region, operation.time_from, operation.time_to)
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
			for _, interval in ContactPlan.region(move.group, duration, looping) do
				table.insert(arrived, interval)
			end
		end
		local parts: { [string]: boolean } = {}
		for _, contact in forgotten do
			parts[contact.part] = true
			ContactPlan.release(clip, plan, contact, duration, looping, arrived)
		end
		for _, contact in forgotten do
			ContactPlan.forget(plan, contact)
		end
		for part in parts do
			ContactPlan.prune(plan, part, duration, looping)
		end
		local carried = if carry then carry() else nil
		return #forgotten, carried, notCarried
	end
end

-- Before contacts are worked with: if the clip's length or whether it loops has changed
-- since, contacts that ran across the loop's end or touched it are forgotten, as they
-- were made for a loop that is no longer there. Returns how many.
function ContactPlan.settle(clip: Instance, plan: Plan, duration: number, looping: boolean): number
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
			contact.args.time_to < contact.args.time_from or atSeam(ContactPlan.window(contact.args, was, true), was)
		then
			table.insert(gone, contact)
		end
	end
	local parts: { [string]: boolean } = {}
	for _, contact in gone do
		parts[contact.part] = true
		ContactPlan.release(clip, plan, contact, was, true)
	end
	for _, contact in gone do
		ContactPlan.forget(plan, contact)
	end
	for part in parts do
		ContactPlan.prune(plan, part, duration, looping)
	end
	return #gone
end

-- Whether a contact holds any of a stretch of time (one across a loop's end included).
function ContactPlan.reaches(contact: Contact, from: number, to: number, duration: number, looping: boolean): boolean
	local a1, a2 = span(contact.args, duration)
	local b1, b2 = span({ time_from = from, time_to = to }, duration)
	return meet(intervals(a1, a2, duration, looping), intervals(b1, b2, duration, looping), -TOLERANCE)
end

return ContactPlan
