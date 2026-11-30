--!strict
-- Pinning remembered contacts again, and forgetting them (see ContactPlan).

local ContactPlan = require("./ContactPlan")
local Frames = require("./Frames")
local Limb = require("../../Rigs/Limb")
local Need = require("./Need")
local PinOp = require("./PinOp")
local Seam = require("./Seam")
local Store = require("./Store")

local count = Frames.count
local needRange = Need.needRange
local refuse = Need.refuse

type Changed = Frames.Changed
type Context = Frames.Context
type Contact = ContactPlan.Contact

local Ops = {}

local PARTS = { "LeftFoot", "RightFoot", "LeftHand", "RightHand" }

local function needParts(where: string, operation: any)
	if operation.parts == nil then
		return
	end
	if type(operation.parts) ~= "table" or #operation.parts == 0 then
		refuse(where, "parts must list at least one of LeftFoot, RightFoot, LeftHand, RightHand.")
	end
	for _, part in operation.parts do
		if not table.find(PARTS, part) then
			refuse(where, "parts must be LeftFoot, RightFoot, LeftHand or RightHand.")
		end
	end
end

local function needIds(where: string, operation: any)
	if operation.ids == nil then
		return
	end
	if type(operation.ids) ~= "table" or #operation.ids == 0 then
		refuse(where, "ids must list at least one contact id.")
	end
	for _, id in operation.ids do
		if type(id) ~= "number" or id ~= math.floor(id) then
			refuse(where, "each of ids must be a whole number, as read_animation lists them.")
		end
	end
end

-- The contacts an operation names: by id, part and time range, or all of them.
local function chosen(clip: Instance, plan: ContactPlan.Plan, operation: any): { Contact }
	local duration = Store.duration(clip)
	local looping = (clip :: any).Loop == true
	local list = {}
	for _, contact in plan.contacts do
		local ok = true
		if operation.ids and not table.find(operation.ids, contact.id) then
			ok = false
		end
		if operation.parts and not table.find(operation.parts, contact.part) then
			ok = false
		end
		if ok and operation.time_from ~= nil then
			ok = ContactPlan.reaches(contact, operation.time_from, operation.time_to, duration, looping)
		end
		if ok then
			table.insert(list, contact)
		end
	end
	return list
end

Ops.repin = {
	check = function(where: string, operation: any, _joints: { [string]: any })
		needParts(where, operation)
		needIds(where, operation)
		if operation.time_from ~= nil or operation.time_to ~= nil then
			needRange(where, operation, true)
		end
	end,

	apply = function(where: string, clip: Instance, operation: any, context: Context, changed: Changed)
		local plan = (context.plan or ContactPlan.load(clip)) :: ContactPlan.Plan
		-- The contacts named, with every contact a chain they are in carries on to or from:
		-- a chain is pinned again whole, or its links would be pinned from stale poses.
		local picked: { [Contact]: boolean } = {}
		for _, contact in chosen(clip, plan, operation) do
			picked[contact] = true
		end
		local grew = true
		while grew do
			grew = false
			for _, contact in plan.contacts do
				local before = ContactPlan.find(plan, contact.follows)
				if before and (picked[contact] or picked[before]) and not (picked[contact] and picked[before]) then
					picked[contact], picked[before] = true, true
					grew = true
				end
			end
		end
		local list: { Contact } = {}
		for _, contact in plan.contacts do
			if picked[contact] then
				table.insert(list, contact)
			end
		end
		-- What each must come after: the contact it carries on from, and a contact that moves
		-- the part it is held against while it holds.
		local function after(contact: Contact, other: Contact): boolean
			if other.id == contact.follows then
				return true
			end
			local anchor = contact.args.relative_to
			return anchor ~= nil
				and table.find(Limb.CHAINS[other.part] or {}, anchor) ~= nil
				and ContactPlan.overlap(contact, other)
		end
		-- In the order they were made, as far as that allows.
		table.sort(list, function(a: Contact, b: Contact)
			return a.id < b.id
		end)
		local ordered: { Contact } = {}
		local placed: { [Contact]: boolean } = {}
		while #ordered < #list do
			local next: Contact? = nil
			for _, contact in list do
				if not placed[contact] then
					local ready = true
					for _, other in list do
						if other ~= contact and not placed[other] and after(contact, other) then
							ready = false
						end
					end
					if ready then
						next = contact
						break
					end
				end
			end
			if not next then
				refuse(
					where,
					"these contacts are held against each other's limbs in a circle, so none can be pinned first.",
					"Pin one of them again yourself, against a part no other contact moves."
				)
			end
			table.insert(ordered, next :: Contact)
			placed[next :: Contact] = true
		end

		-- The limbs' own keys back where nothing else has changed them, the last pinned first,
		-- so that where two contacts share frames, the earlier one's keys from before win.
		for index = #ordered, 1, -1 do
			ContactPlan.restore(clip, ordered[index])
		end
		-- Then each pinned again in order, and what it left recorded straight away. A contact
		-- that can't be pinned refuses the whole edit, so the clip is never left half done.
		local results = changed.contacts or {}
		for _, contact in ordered do
			local here = `{where} contact {contact.id}`
			local pin = ContactPlan.pinOf(plan, contact)
			PinOp.pin.check(here, pin, context.joints)
			Seam.apply(here, clip, pin, context, changed, PinOp.pin.apply)
			ContactPlan.mark(clip, contact)
			table.insert(results, { id = contact.id, part = contact.part, status = "pinned" })
		end
		changed.contacts = results
		count(changed, "contacts_pinned", #ordered)
		if #ordered == 0 then
			changed.contacts_pinned = changed.contacts_pinned or 0
		end
	end,
}

Ops.forget_contacts = {
	check = function(where: string, operation: any, _joints: { [string]: any })
		needParts(where, operation)
		needIds(where, operation)
	end,

	apply = function(_where: string, clip: Instance, operation: any, context: Context, changed: Changed)
		local plan = (context.plan or ContactPlan.load(clip)) :: ContactPlan.Plan
		local gone = chosen(clip, plan, operation)
		for _, contact in gone do
			ContactPlan.forget(plan, contact)
		end
		count(changed, "contacts_forgotten", #gone)
	end,
}

return Ops
