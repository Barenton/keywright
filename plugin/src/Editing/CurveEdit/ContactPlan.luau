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

local Json = require("../../Core/Json")
local Limb = require("../../Rigs/Limb")
local Store = require("./Store")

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
}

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
export type Plan = { version: number, next: number, contacts: { Contact }, limbs: { [string]: LimbKeys } }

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
	local list = {}
	for _, contact in plan.contacts do
		table.insert(list, {
			id = contact.id,
			part = contact.part,
			time_from = contact.args.time_from,
			time_to = contact.args.time_to,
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

-- The time a pin holds the limb, with its blends: while it holds, its hand or foot follows
-- the part it is held against.
local function holding(args: { [string]: any }, duration: number, looping: boolean): { Interval }
	local from, to = span(args, duration)
	return intervals(from - (args.blend_in or 0), to + (args.blend_out or 0), duration, looping)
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

-- Whether a contact holding against `anchor` does so while `mover` holds its limb.
function ContactPlan.heldTogether(a: Contact, b: Contact, duration: number, looping: boolean): boolean
	return meet(holding(a.args, duration, looping), holding(b.args, duration, looping), TOLERANCE)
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

-- Whether two times are the same moment: in a loop, its end is its start.
local function same(a: number, b: number, duration: number, looping: boolean): boolean
	if math.abs(a - b) < TOLERANCE then
		return true
	end
	return looping and duration > 0 and math.abs(math.abs(a - b) - duration) < TOLERANCE
end

local function components(cframe: CFrame): { number }
	return { cframe:GetComponents() }
end

-- What a pin resolved to hold, as kept: moved along its floor speed to its first frame.
function ContactPlan.heldAt(
	hold: { tip: CFrame, point: Vector3, turn: CFrame, travel: Vector3? },
	args: { [string]: any },
	duration: number
): { tip: { number }, point: { number }, turn: { number } }
	local tip = components(hold.tip)
	local point = { hold.point.X, hold.point.Y, hold.point.Z }
	local at = args.at
	if hold.travel and at ~= nil then
		local from, to = args.time_from, args.time_to
		-- In a range across a loop's end, a reference time after the end is a lap on.
		if to < from and at < from - TOLERANCE then
			at += duration
		end
		local back = from - at
		local travel = { hold.travel.X, hold.travel.Y, hold.travel.Z }
		for axis = 1, 3 do
			tip[axis] += travel[axis] * back
			point[axis] += travel[axis] * back
		end
	end
	return { tip = tip, point = point, turn = components(hold.turn) }
end

-- Adds a pin as a contact. `hold` is what the pin resolved to hold and its floor speed.
function ContactPlan.remember(
	plan: Plan,
	args: { [string]: any },
	hold: { tip: CFrame, point: Vector3, turn: CFrame, travel: Vector3? },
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
	-- Carrying on from the contact before it on the same limb: it starts where that one
	-- ends (in a loop, its end being its start), takes its pose from there, and is not put
	-- elsewhere by position.
	local follows: number? = nil
	if args.position == nil and (args.at == nil or math.abs(args.at - args.time_from) < TOLERANCE) then
		for _, contact in plan.contacts do
			if contact.part == args.part and same(contact.args.time_to, args.time_from, duration, looping) then
				follows = contact.id
			end
		end
	end
	local contact: Contact = {
		id = plan.next,
		part = args.part,
		args = kept,
		hold = ContactPlan.heldAt(hold, args, duration),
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
function ContactPlan.reset(clip: Instance, plan: Plan, part: string, region: { Interval })
	local limb = limbOf(plan, part)
	for _, channel in channelsOf(part) do
		local own: { any } = limb.own[channel.name] or {}
		local curve = Store.channel(clip, channel.joint, channel.channel, #own > 0)
		if curve then
			local kept: { Key } = {}
			for _, key in Store.keys(curve) do
				if not inside(key.time, region) then
					table.insert(kept, key)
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
function ContactPlan.release(clip: Instance, plan: Plan, contact: Contact, duration: number, looping: boolean)
	local limb = plan.limbs[contact.part]
	if not limb then
		return
	end
	local region = ContactPlan.window(contact.args, duration, looping)
	for _, channel in channelsOf(contact.part) do
		local own: { any } = limb.own[channel.name] or {}
		local left: { any } = limb.left[channel.name] or {}
		for index = #own, 1, -1 do
			if inside(own[index].t, region) then
				table.remove(own, index)
			end
		end
		for index = #left, 1, -1 do
			if inside(left[index][1], region) then
				table.remove(left, index)
			end
		end
		for _, key in keysIn(clip, channel.joint, channel.channel, region) do
			table.insert(own, packKey(key))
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

-- Whether a retimed range moves any of a limb's keys over a region.
local function touched(clip: Instance, part: string, region: { Interval }, from: number, to: number): boolean
	for _, channel in channelsOf(part) do
		for _, key in keysIn(clip, channel.joint, channel.channel, region) do
			if key.time >= from - TOLERANCE and key.time <= to + TOLERANCE then
				return true
			end
		end
	end
	return false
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

-- Moves a group and the limb's keys of both layers over its frames: as shift_time moves
-- keys, onto the nearest whole frame, or round a loop by exactly the offset.
local function move(
	plan: Plan,
	group: { Contact },
	region: { Interval },
	offset: number,
	duration: number,
	wrap: boolean
)
	local function moved(time: number): number
		if wrap then
			return (time + offset) % duration
		end
		return math.round((time + offset) * RATE) / RATE
	end
	local limb = plan.limbs[group[1].part]
	if limb then
		for _, list in limb.own do
			for _, packed in list do
				if inside(packed.t, region) then
					packed.t = moved(packed.t)
				end
			end
		end
		for _, list in limb.left do
			for _, entry in list do
				if inside(entry[1], region) then
					entry[1] = moved(entry[1])
				end
			end
		end
	end
	local delta = if wrap then offset else math.round(offset * RATE) / RATE
	for _, contact in group do
		local from, to = contact.args.time_from + delta, contact.args.time_to + delta
		contact.args.time_from = if wrap then from % duration else from
		contact.args.time_to = if wrap then to % duration else to
	end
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

-- Before an operation that changes the clip's timing: which groups it moves whole and
-- which it changes in a way they can't follow. `operation` is checked; the clip is as it
-- was before it runs. Returns a function that, run after the operation, moves and forgets
-- them, and returns how many were forgotten.
function ContactPlan.prepare(
	clip: Instance,
	plan: Plan,
	operation: any,
	duration: number,
	looping: boolean
): () -> number
	local kind = operation.type
	local moves: { { group: { Contact }, region: { Interval }, offset: number, wrap: boolean } } = {}
	local forgotten: { Contact } = {}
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
	else
		local parts: { [string]: boolean } = {}
		for _, contact in plan.contacts do
			parts[contact.part] = true
		end
		for part in parts do
			for _, group in groups(plan, part, duration, looping) do
				local region = ContactPlan.region(group, duration, looping)
				if kind == "shift_time" and operation.wrap then
					-- Round the loop: a group at the loop's end, before or after, can't be
					-- followed across it, where the curves are cut and joined.
					local after = {}
					for _, contact in group do
						local args = table.clone(contact.args)
						args.time_from = (args.time_from + operation.offset) % duration
						args.time_to = (args.time_to + operation.offset) % duration
						for _, interval in ContactPlan.window(args, duration, looping) do
							table.insert(after, interval)
						end
					end
					if atSeam(region, duration) or atSeam(after, duration) then
						forgetAll(group)
					else
						table.insert(moves, { group = group, region = region, offset = operation.offset, wrap = true })
					end
				elseif kind == "shift_time" then
					if within(region, operation.time_from, operation.time_to) then
						table.insert(moves, { group = group, region = region, offset = operation.offset, wrap = false })
					elseif touched(clip, part, region, operation.time_from, operation.time_to) then
						forgetAll(group)
					end
				elseif kind == "scale_time" then
					local anchor = if operation.anchor ~= nil then operation.anchor else operation.time_from
					if touched(clip, part, region, operation.time_from, operation.time_to) then
						forgetAll(group)
					elseif operation.ripple and region[1] and region[1][1] > operation.time_to + TOLERANCE then
						local grown = (operation.time_to - anchor) * (operation.factor - 1)
						table.insert(moves, { group = group, region = region, offset = grown, wrap = false })
					end
				elseif kind == "reverse_time" then
					if touched(clip, part, region, operation.time_from, operation.time_to) then
						forgetAll(group)
					end
				end
			end
		end
	end
	return function(): number
		for _, entry in moves do
			move(plan, entry.group, entry.region, entry.offset, duration, entry.wrap)
		end
		local parts: { [string]: boolean } = {}
		for _, contact in forgotten do
			parts[contact.part] = true
			ContactPlan.release(clip, plan, contact, duration, looping)
		end
		for _, contact in forgotten do
			ContactPlan.forget(plan, contact)
		end
		for part in parts do
			ContactPlan.prune(plan, part, duration, looping)
		end
		return #forgotten
	end
end

-- Whether a contact holds any of a stretch of time (one across a loop's end included).
function ContactPlan.reaches(contact: Contact, from: number, to: number, duration: number, looping: boolean): boolean
	local a1, a2 = span(contact.args, duration)
	local b1, b2 = span({ time_from = from, time_to = to }, duration)
	return meet(intervals(a1, a2, duration, looping), intervals(b1, b2, duration, looping), -TOLERANCE)
end

return ContactPlan
