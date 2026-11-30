--!strict
-- The contacts a working copy remembers: each pin, so that after the hips or a leg change
-- one `repin` holds every hand and foot where it was held, instead of the agent clearing
-- the limbs and sending every pin again.
--
-- A contact keeps the pin's arguments (in the clip's own times) and what it was resolved
-- to hold: the hand or foot's place and turn, or for a toe or heel pivot that point and the
-- foot's turn, and its floor speed worked out. A contact that carries on from the one
-- before it on the same limb, sharing its first frame with that one's last, as a toe roll
-- after a flat stance, is pinned again from where the one before has just put the limb, as
-- it was made; it keeps its own target too, for when the one before is forgotten.
--
-- Pinning again must not feed a pin its own earlier result as the limb's own motion, or
-- each repin would pull its blends further toward the hold. So a contact keeps the limb's
-- keys over the frames it writes, with the frame either side where the writer keeps the
-- motion outside as it was, as they were before it was first pinned; and each key it left
-- there. Before a repin, a key there that still holds exactly what the contact left is put
-- back to how it was before; any other key, as one the agent set for a new swing, stays,
-- and is the limb's own motion.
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
ContactPlan.VERSION = 2
ContactPlan.MAX_CONTACTS = 64

-- The pin arguments a contact keeps. Travel is kept apart, worked out (see remember);
-- fit_hips and keep are never remembered.
local KEPT = {
	"part",
	"time_from",
	"time_to",
	"at",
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
-- Two values of a key are the same one when this close, in radians.
local SAME = 1e-6

export type Interval = { number }
export type Contact = {
	id: number,
	part: string,
	args: { [string]: any },
	-- What it holds: tip as a CFrame's 12 components, point as 3, turn as 12; its floor
	-- speed, worked out.
	hold: { tip: { number }, point: { number }, turn: { number } },
	travel: { number }?,
	follows: number?,
	-- The frames it writes, as intervals of clip time; for each limb channel, the keys
	-- there before it was pinned, and each key it left there (time and value).
	window: { Interval },
	input: { [string]: { any } },
	written: { [string]: { any } },
}
export type Plan = { version: number, next: number, contacts: { Contact } }

local function empty(): Plan
	return { version = ContactPlan.VERSION, next = 1, contacts = {} }
end

-- Whether a stored contact has what a repin needs; one that doesn't is dropped.
local function sound(contact: any): boolean
	if type(contact) ~= "table" or type(contact.id) ~= "number" or type(contact.part) ~= "string" then
		return false
	end
	if not Limb.CHAINS[contact.part] or type(contact.args) ~= "table" then
		return false
	end
	if type(contact.args.time_from) ~= "number" or type(contact.args.time_to) ~= "number" then
		return false
	end
	local hold = contact.hold
	if type(hold) ~= "table" or type(hold.tip) ~= "table" or #hold.tip ~= 12 then
		return false
	end
	if type(hold.point) ~= "table" or #hold.point ~= 3 or type(hold.turn) ~= "table" or #hold.turn ~= 12 then
		return false
	end
	return type(contact.window) == "table" and type(contact.input) == "table" and type(contact.written) == "table"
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
	local kept = {}
	for _, contact in plan.contacts do
		if sound(contact) then
			table.insert(kept, contact)
		end
	end
	plan.contacts = kept
	if type(plan.next) ~= "number" then
		plan.next = 1
		for _, contact in kept do
			plan.next = math.max(plan.next, contact.id + 1)
		end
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

-- A stretch of time as intervals inside the clip: in a loop, one that runs past the end
-- comes round from the start.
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

-- The frames a pin writes, as the pin works them out, with the frame either side.
function ContactPlan.window(args: { [string]: any }, duration: number, looping: boolean): { Interval }
	local from, to = span(args, duration)
	local first = from - (args.blend_in or 0)
	local last = to + (args.blend_out or 0)
	local firstFrame = math.ceil(first * RATE - 1e-6)
	local lastFrame = math.floor(last * RATE + 1e-6)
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

-- The whole frames a pin holds, from its first to its last, as frame numbers (in a loop,
-- counted round from the start).
local function heldFrames(args: { [string]: any }, duration: number, looping: boolean): { [number]: boolean }
	local from, to = span(args, duration)
	local frames = {}
	local loopFrames = math.round(duration * RATE)
	for frame = math.ceil(from * RATE - 1e-6), math.floor(to * RATE + 1e-6) do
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

-- The limb's keys over a window as they are now.
function ContactPlan.capture(clip: Instance, part: string, window: { Interval }): { [string]: { any } }
	local input = {}
	for _, channel in channelsOf(part) do
		local packed = {}
		for _, key in keysIn(clip, channel.joint, channel.channel, window) do
			table.insert(packed, packKey(key))
		end
		input[channel.name] = packed
	end
	return input
end

-- Records each key a contact has just left over its window: taken straight after it is
-- pinned, so that nothing later in the batch is taken for its own.
function ContactPlan.mark(clip: Instance, contact: Contact)
	local written = {}
	for _, channel in channelsOf(contact.part) do
		local left = {}
		for _, key in keysIn(clip, channel.joint, channel.channel, contact.window) do
			table.insert(left, { key.time, key.value })
		end
		written[channel.name] = left
	end
	contact.written = written
end

-- Before pinning a contact again: each key over its window that still holds what it left
-- goes, and the keys from before it was pinned come back, except where another key now
-- stands (one the agent set, or another contact's); those stay, as the limb's own motion.
function ContactPlan.restore(clip: Instance, contact: Contact)
	for _, channel in channelsOf(contact.part) do
		local left: { any } = contact.written[channel.name] or {}
		local function ownKey(key: Key): boolean
			for _, entry in left do
				if math.abs(entry[1] - key.time) < TOLERANCE and math.abs(entry[2] - key.value) < SAME then
					return true
				end
			end
			return false
		end
		local before: { any } = contact.input[channel.name] or {}
		local curve = Store.channel(clip, channel.joint, channel.channel, #before > 0)
		if curve then
			local kept: { Key } = {}
			local standing: { Key } = {}
			for _, key in Store.keys(curve) do
				if not inside(key.time, contact.window) then
					table.insert(kept, key)
				elseif not ownKey(key) then
					table.insert(kept, key)
					table.insert(standing, key)
				end
			end
			for _, packed in before do
				local free = true
				for _, key in standing do
					if math.abs(key.time - packed.t) < TOLERANCE then
						free = false
					end
				end
				if free then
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

-- ---------------------------------------------------------------------------------------
-- Remembering pins

local function components(cframe: CFrame): { number }
	return { cframe:GetComponents() }
end

-- Whether two times are the same moment: in a loop, its end is its start.
local function same(a: number, b: number, duration: number, looping: boolean): boolean
	if math.abs(a - b) < TOLERANCE then
		return true
	end
	return looping and duration > 0 and math.abs(math.abs(a - b) - duration) < TOLERANCE
end

-- The contacts of a part a new pin replaces: those holding more than one of the same frames,
-- a contact and the one carrying on from it sharing just one.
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

-- Adds a pin as a contact. `hold` is what the pin resolved to hold and its floor speed,
-- `input` the limb's keys over its window before it wrote them.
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
		hold = {
			tip = components(hold.tip),
			point = { hold.point.X, hold.point.Y, hold.point.Z },
			turn = components(hold.turn),
		},
		travel = if hold.travel then { hold.travel.X, hold.travel.Y, hold.travel.Z } else nil,
		follows = follows,
		window = ContactPlan.window(kept, duration, looping),
		input = input,
		written = {},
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

-- ---------------------------------------------------------------------------------------
-- Keeping contacts in step with edits to the clip's timing and sides

-- The frames of a contact's window, as times.
local function windowTimes(contact: Contact): { number }
	local times = {}
	for _, interval in contact.window do
		for frame = math.ceil(interval[1] * RATE - 1e-6), math.floor(interval[2] * RATE + 1e-6) do
			table.insert(times, frame / RATE)
		end
	end
	return times
end

-- Whether a retimed range holds any frame of the contact's window, or all of them.
local function touches(contact: Contact, from: number, to: number): boolean
	for _, time in windowTimes(contact) do
		if time >= from - TOLERANCE and time <= to + TOLERANCE then
			return true
		end
	end
	return false
end

local function within(contact: Contact, from: number, to: number): boolean
	for _, time in windowTimes(contact) do
		if time < from - TOLERANCE or time > to + TOLERANCE then
			return false
		end
	end
	return true
end

-- Moves a contact as shift_time moves keys: onto the nearest whole frame, or for a whole
-- loop started elsewhere by exactly the offset, round the end.
local function shiftContact(contact: Contact, offset: number, duration: number, wrap: boolean)
	local function moved(time: number): number
		if wrap then
			return (time + offset) % duration
		end
		return math.round((time + offset) * RATE) / RATE
	end
	local whole = contact.args.time_to - contact.args.time_from >= duration - TOLERANCE
	if not (wrap and whole) then
		contact.args.time_from = moved(contact.args.time_from)
		contact.args.time_to = moved(contact.args.time_to)
	end
	if contact.args.at then
		local at = moved(contact.args.at)
		if at < 0 or at > duration + TOLERANCE then
			-- Out of the clip now: the target is moved to where it was at time_from instead,
			-- which for a moving floor is that far along it.
			if contact.travel then
				local shift = contact.args.time_from - at
				local t, p = contact.hold.tip, contact.hold.point
				for axis = 1, 3 do
					t[axis] += contact.travel[axis] * shift
					p[axis] += contact.travel[axis] * shift
				end
			end
			contact.args.at = nil
		else
			contact.args.at = at
		end
	end
	for _, packed in contact.input do
		for _, key in packed do
			key.t = moved(key.t)
		end
	end
	for _, left in contact.written do
		for _, entry in left do
			entry[1] = moved(entry[1])
		end
	end
	contact.window = ContactPlan.window(contact.args, duration, wrap)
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

-- After an operation that changes the clip's timing or sides: contacts it moved whole go
-- with it; contacts it changed in a way they can't follow are forgotten. Returns how many
-- were forgotten.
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
				shiftContact(contact, (operation.time_to - anchor) * (operation.factor - 1), duration, false)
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

-- Whether a contact holds any of a stretch of time (one across a loop's end included).
function ContactPlan.reaches(contact: Contact, from: number, to: number, duration: number, looping: boolean): boolean
	local a1, a2 = span(contact.args, duration)
	local b1, b2 = span({ time_from = from, time_to = to }, duration)
	for _, x in intervals(a1, a2, duration, looping) do
		for _, y in intervals(b1, b2, duration, looping) do
			if x[2] >= y[1] - TOLERANCE and y[2] >= x[1] - TOLERANCE then
				return true
			end
		end
	end
	return false
end

-- Whether two contacts' windows share any time.
function ContactPlan.overlap(a: Contact, b: Contact): boolean
	for _, x in a.window do
		for _, y in b.window do
			if x[2] >= y[1] - TOLERANCE and y[2] >= x[1] - TOLERANCE then
				return true
			end
		end
	end
	return false
end

return ContactPlan
