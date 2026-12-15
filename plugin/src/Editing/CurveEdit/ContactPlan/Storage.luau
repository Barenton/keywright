--!strict

local Json = require("../../../Core/Json")
local Limb = require("../../../Rigs/Limb")

local Storage = {}

Storage.ATTRIBUTE = "KeywrightContacts"
Storage.VERSION = 3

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
	return { version = Storage.VERSION, next = 1, contacts = {}, limbs = {} }
end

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
	for _, name in { "on_floor", "fresh", "swivel", "match_velocity" } do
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

function Storage.load(clip: Instance): Plan
	local text = clip:GetAttribute(Storage.ATTRIBUTE)
	if type(text) ~= "string" or text == "" then
		return empty()
	end
	local ok, plan = pcall(Json.decode, text)
	if not ok or type(plan) ~= "table" or plan.version ~= Storage.VERSION or type(plan.contacts) ~= "table" then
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
		version = Storage.VERSION,
		next = if type(plan.next) == "number" then math.max(plan.next, next) else next,
		contacts = contacts,
		limbs = limbs,
		duration = if type(plan.duration) == "number" then plan.duration else nil,
		looping = if type(plan.looping) == "boolean" then plan.looping else nil,
	}
end

function Storage.save(clip: Instance, plan: Plan)
	if #plan.contacts == 0 then
		clip:SetAttribute(Storage.ATTRIBUTE, nil)
	else
		clip:SetAttribute(Storage.ATTRIBUTE, Json.encode(plan))
	end
end

function Storage.has(clip: Instance): boolean
	return clip:GetAttribute(Storage.ATTRIBUTE) ~= nil
end

-- A short list of the contacts, for read_animation: id, part, range, pivot, and the one it
-- carries on from.
function Storage.summary(clip: Instance): { any }?
	local plan = Storage.load(clip)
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

return Storage
