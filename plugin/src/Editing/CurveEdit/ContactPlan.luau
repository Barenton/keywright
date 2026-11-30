--!strict
-- The contacts a working copy remembers: each pin, so that after the hips or a leg change
-- one `repin` holds every hand and foot where it was held, instead of the agent clearing
-- the limbs and sending every pin again.
--
-- A contact keeps the pin's arguments (in the clip's own times, with a matched travel
-- worked out) and what it was resolved to hold: the hand or foot's place and turn, or for
-- a toe or heel pivot that point and the foot's turn. A contact that carries on from the
-- one before it on the same limb, sharing its first frame with that one's last, as a toe
-- roll after a flat stance, keeps no target: when pinned again it reads where the one
-- before has just put the limb, as it did when it was made.
--
-- Pinning again must not feed a pin its own earlier result as the limb's own motion, or
-- each repin would pull its blends further toward the hold. So a contact also keeps the
-- limb's keys over the frames it writes as they were before it was first pinned, and a
-- fingerprint of what it left there. Before a repin, wherever those frames still hold what
-- it left, the keys from before are put back; where something else has changed them since,
-- as the agent keying a new swing, what is there now is taken as the limb's own motion.
--
-- The contacts are kept as text in an attribute of the working copy, which a save strips,
-- so a saved clip carries nothing of them. `fit_hips` and `keep` change the hips and other
-- limbs, which pinning again could not undo, so such pins are not remembered.

local Codec = require("../../Core/Codec")
local Json = require("../../Core/Json")
local Limb = require("../../Rigs/Limb")
local Sha256 = require("../../Core/Sha256")
local Store = require("./Store")

type Key = Store.Key

local ContactPlan = {}

ContactPlan.ATTRIBUTE = "KeywrightContacts"
ContactPlan.VERSION = 1
ContactPlan.MAX_CONTACTS = 64

-- The pin arguments a contact keeps. fresh is left out (a repin starts from the limb's
-- own keys anyway); fit_hips and keep are never remembered.
local KEPT = {
	"part",
	"time_from",
	"time_to",
	"at",
	"position",
	"pivot",
	"roll",
	"travel",
	"soft",
	"on_floor",
	"relative_to",
	"hold",
	"pole",
	"blend_in",
	"blend_out",
}

export type Interval = { number }
export type Contact = {
	id: number,
	part: string,
	args: { [string]: any },
	-- What it holds: tip as a CFrame's 12 components, point as 3, turn as 12.
	hold: { tip: { number }, point: { number }, turn: { number } }?,
	follows: number?,
	-- The frames it writes, in three stretches (blending in, held, blending out), each a
	-- list of intervals of clip time; and for each stretch and limb channel, the keys
	-- there before it was pinned, and a fingerprint of what it left there.
	stretches: { { Interval } },
	input: { [string]: { any } },
	written: { [string]: string },
}
export type Plan = { version: number, next: number, contacts: { Contact } }

local function empty(): Plan
	return { version = ContactPlan.VERSION, next = 1, contacts = {} }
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
	return plan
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

local FRAME = 1 / Store.FRAME_RATE
local TOLERANCE = Store.TIME_TOLERANCE

-- A stretch of time on the clip, as intervals inside it: in a loop, one that runs past the
-- end comes round from the start.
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

-- The three stretches a pin writes, with the frame either side of them where the writer
-- puts the keys that keep the motion outside as it was.
function ContactPlan.stretches(args: { [string]: any }, duration: number, looping: boolean): { { Interval } }
	local from, to = args.time_from, args.time_to
	if to < from then
		-- Across a loop's end.
		to += duration
	end
	local first = from - (args.blend_in or 0)
	local last = to + (args.blend_out or 0)
	return {
		intervals(first - FRAME, from - FRAME / 2, duration, looping),
		intervals(from - FRAME / 2, to + FRAME / 2, duration, looping),
		intervals(to + FRAME / 2, last + FRAME, duration, looping),
	}
end

local function inside(time: number, list: { Interval }): boolean
	for _, interval in list do
		if time >= interval[1] - TOLERANCE and time <= interval[2] + TOLERANCE then
			return true
		end
	end
	return false
end

local CHANNELS = { "rotation.x", "rotation.y", "rotation.z" }

-- The limb channels a pin of a part writes, as "Joint rotation.x".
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

local INTERPOLATIONS = { Constant = 0, Linear = 1, Cubic = 2 }
local NAMED = { [0] = "Constant", [1] = "Linear", [2] = "Cubic" }

local function packKey(key: Key): { [string]: any }
	return {
		t = key.time,
		v = key.value,
		i = INTERPOLATIONS[key.interpolation] or 2,
		l = key.left,
		r = key.right,
	}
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

local function fingerprint(keys: { Key }): string
	local parts = {}
	for _, key in keys do
		table.insert(
			parts,
			string.format(
				"%.6f,%.7f,%s,%.5f,%.5f",
				key.time,
				key.value,
				key.interpolation,
				key.left or 0,
				key.right or 0
			)
		)
	end
	local digest = Codec.toHex(Sha256.digest(buffer.fromstring(table.concat(parts, ";"))))
	return string.sub(digest, 1, 16)
end

-- The limb's keys over a contact's stretches as they are now.
function ContactPlan.capture(clip: Instance, part: string, stretches: { { Interval } }): { [string]: { any } }
	local input = {}
	for index, stretch in stretches do
		for _, channel in channelsOf(part) do
			local packed = {}
			for _, key in keysIn(clip, channel.joint, channel.channel, stretch) do
				table.insert(packed, packKey(key))
			end
			input[`{index} {channel.name}`] = packed
		end
	end
	return input
end

-- Takes a fingerprint of what is over a contact's stretches now, as what it left there.
function ContactPlan.mark(clip: Instance, contact: Contact)
	local written = {}
	for index, stretch in contact.stretches do
		for _, channel in channelsOf(contact.part) do
			written[`{index} {channel.name}`] = fingerprint(keysIn(clip, channel.joint, channel.channel, stretch))
		end
	end
	contact.written = written
end

-- Before pinning a contact again: wherever its stretches still hold what it left, the keys
-- from before it was pinned are put back; where they have changed since, what is there now
-- becomes the limb's own motion.
function ContactPlan.restore(clip: Instance, contact: Contact): number
	local restored = 0
	for index, stretch in contact.stretches do
		for _, channel in channelsOf(contact.part) do
			local name = `{index} {channel.name}`
			local now = keysIn(clip, channel.joint, channel.channel, stretch)
			if contact.written[name] ~= nil and fingerprint(now) == contact.written[name] then
				local before: { any } = contact.input[name] or {}
				local curve = Store.channel(clip, channel.joint, channel.channel, #before > 0)
				if curve then
					local kept = {}
					for _, key in Store.keys(curve) do
						if not inside(key.time, stretch) then
							table.insert(kept, key)
						end
					end
					for _, packed in before do
						table.insert(kept, unpackKey(packed))
					end
					table.sort(kept, function(a: Key, b: Key)
						return a.time < b.time
					end)
					Store.setKeys(curve :: Instance, kept)
					restored += 1
				end
			else
				local packed = {}
				for _, key in now do
					table.insert(packed, packKey(key))
				end
				contact.input[name] = packed
			end
		end
	end
	return restored
end

-- ---------------------------------------------------------------------------------------
-- Remembering pins

local function components(cframe: CFrame): { number }
	return { cframe:GetComponents() }
end

-- The contacts of a part a new pin over this range replaces: those it overlaps by more
-- than the one frame a contact and the one carrying on from it share.
function ContactPlan.replaced(plan: Plan, args: { [string]: any }, duration: number, looping: boolean): { Contact }
	local held = ContactPlan.stretches(args, duration, looping)[2]
	local found = {}
	for _, contact in plan.contacts do
		if contact.part == args.part then
			local other = contact.stretches[2]
			local shared = 0
			for _, a in held do
				for _, b in other do
					shared += math.max(0, math.min(a[2], b[2]) - math.max(a[1], b[1]))
				end
			end
			-- Each stretch reaches half a frame either side of its range, so two that share
			-- one frame overlap by one frame.
			if shared > FRAME * 1.5 then
				table.insert(found, contact)
			end
		end
	end
	return found
end

function ContactPlan.forget(plan: Plan, contact: Contact)
	local index = table.find(plan.contacts, contact)
	if index then
		table.remove(plan.contacts, index)
	end
end

-- Adds a pin as a contact. `hold` is what the pin resolved to hold, `travel` its floor
-- speed worked out, and `input` the limb's keys over its stretches before it wrote them.
function ContactPlan.remember(
	plan: Plan,
	args: { [string]: any },
	hold: { tip: CFrame, point: Vector3, turn: CFrame, travel: Vector3? },
	input: { [string]: { any } },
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
	if hold.travel then
		kept.travel = { hold.travel.X, hold.travel.Y, hold.travel.Z }
	end
	-- Carrying on from the contact before it on the same limb: it starts where that one
	-- ends, takes its pose from there and is not put elsewhere by position.
	local follows: number? = nil
	if args.position == nil and (args.at == nil or math.abs(args.at - args.time_from) < TOLERANCE) then
		for _, contact in plan.contacts do
			if contact.part == args.part and math.abs(contact.args.time_to - args.time_from) < TOLERANCE then
				follows = contact.id
			end
		end
	end
	local contact: Contact = {
		id = plan.next,
		part = args.part,
		args = kept,
		hold = if follows
			then nil
			else {
				tip = components(hold.tip),
				point = { hold.point.X, hold.point.Y, hold.point.Z },
				turn = components(hold.turn),
			},
		follows = follows,
		stretches = ContactPlan.stretches(kept, duration, looping),
		input = input,
		written = {},
	}
	plan.next += 1
	table.insert(plan.contacts, contact)
	return contact
end

-- ---------------------------------------------------------------------------------------
-- Keeping contacts in step with edits to the clip's timing and sides

local function shiftContact(contact: Contact, offset: number, duration: number, looping: boolean)
	local function moved(time: number): number
		local frame = math.round((time + offset) * Store.FRAME_RATE) / Store.FRAME_RATE
		if looping and duration > 0 then
			frame %= duration
		end
		return frame
	end
	contact.args.time_from = moved(contact.args.time_from)
	contact.args.time_to = moved(contact.args.time_to)
	if contact.args.at then
		contact.args.at = moved(contact.args.at)
	end
	for _, packed in contact.input do
		for _, key in packed do
			key.t = moved(key.t)
		end
	end
	contact.stretches = ContactPlan.stretches(contact.args, duration, looping)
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

local function touches(contact: Contact, from: number, to: number): boolean
	for _, stretch in contact.stretches do
		for _, interval in stretch do
			if interval[2] >= from - TOLERANCE and interval[1] <= to + TOLERANCE then
				return true
			end
		end
	end
	return false
end

local function within(contact: Contact, from: number, to: number): boolean
	for _, stretch in contact.stretches do
		for _, interval in stretch do
			if interval[1] < from - FRAME or interval[2] > to + FRAME then
				return false
			end
		end
	end
	return true
end

-- After an operation that changes the clip's timing or sides: contacts it moved go with
-- it, contacts it changed in a way they can't follow are forgotten. Returns how many were
-- forgotten.
function ContactPlan.follow(plan: Plan, operation: any, duration: number, looping: boolean): number
	local forgotten: { Contact } = {}
	local kind = operation.type
	for _, contact in plan.contacts do
		if kind == "restore_source" then
			table.insert(forgotten, contact)
		elseif kind == "shift_time" then
			if operation.wrap then
				shiftContact(contact, operation.offset, duration, true)
			elseif within(contact, operation.time_from, operation.time_to) then
				shiftContact(contact, operation.offset, duration, false)
			elseif touches(contact, operation.time_from, operation.time_to) then
				table.insert(forgotten, contact)
			end
		elseif kind == "scale_time" then
			local anchor = if operation.anchor ~= nil then operation.anchor else operation.time_from
			if touches(contact, operation.time_from, operation.time_to) then
				table.insert(forgotten, contact)
			elseif operation.ripple and contact.args.time_from > operation.time_to then
				local grown = (operation.time_to - anchor) * (operation.factor - 1)
				shiftContact(contact, grown, duration, false)
			end
		elseif kind == "reverse_time" then
			if touches(contact, operation.time_from, operation.time_to) then
				table.insert(forgotten, contact)
			end
		elseif kind == "mirror" then
			-- The side a mirror writes over: its contacts would put back what it copied.
			local written = if operation.mode == "right_to_left"
				then "Left"
				elseif operation.mode == "left_to_right" then "Right"
				else nil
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
	end
	for _, contact in forgotten do
		ContactPlan.forget(plan, contact)
	end
	return #forgotten
end

return ContactPlan
