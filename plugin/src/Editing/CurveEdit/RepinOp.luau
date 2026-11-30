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
local function chosen(plan: ContactPlan.Plan, operation: any): { Contact }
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
			local from, to = contact.args.time_from, contact.args.time_to
			if to < from then
				-- Across a loop's end: named whenever the range reaches either piece.
				ok = operation.time_to >= from or operation.time_from <= to
			else
				ok = operation.time_to >= from - Store.TIME_TOLERANCE
					and operation.time_from <= to + Store.TIME_TOLERANCE
			end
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
		local byId: { [number]: Contact } = {}
		for _, contact in plan.contacts do
			byId[contact.id] = contact
		end
		-- The contacts named, with every contact a chain they are in carries on to or from:
		-- a chain is pinned again whole, or its links would be pinned from stale poses.
		local picked: { [Contact]: boolean } = {}
		for _, contact in chosen(plan, operation) do
			picked[contact] = true
		end
		local grew = true
		while grew do
			grew = false
			for _, contact in plan.contacts do
				local before = if contact.follows then byId[contact.follows] else nil
				if before and (picked[contact] or picked[before]) and not (picked[contact] and picked[before]) then
					picked[contact], picked[before] = true, true
					grew = true
				end
			end
		end
		-- In the order they were made, except that a hand or foot held against a part of
		-- another contact's limb goes after that contact, which moves it.
		local list: { Contact } = {}
		for _, contact in plan.contacts do
			if picked[contact] then
				table.insert(list, contact)
			end
		end
		table.sort(list, function(a: Contact, b: Contact)
			return a.id < b.id
		end)
		local function moves(mover: Contact, anchor: string?): boolean
			return anchor ~= nil and table.find(Limb.CHAINS[mover.part] or {}, anchor) ~= nil
		end
		local ordered: { Contact } = {}
		local placed: { [Contact]: boolean } = {}
		while #ordered < #list do
			local progressed = false
			for _, contact in list do
				if not placed[contact] then
					local ready = true
					for _, other in list do
						if other ~= contact and not placed[other] and moves(other, contact.args.relative_to) then
							ready = false
						end
					end
					if ready then
						table.insert(ordered, contact)
						placed[contact] = true
						progressed = true
					end
				end
			end
			if not progressed then
				refuse(
					where,
					"these contacts are held against each other's limbs in a circle, so none can be pinned first.",
					"Pin one of them again yourself, against a part no other contact moves."
				)
			end
		end

		-- The limbs' own keys back where nothing else has changed them, the last made first,
		-- so that where two contacts share frames, the earlier one's keys from before win.
		for index = #ordered, 1, -1 do
			ContactPlan.restore(clip, ordered[index])
		end
		local results = {}
		for _, contact in ordered do
			local here = `{where} contact {contact.id}`
			local pin: { [string]: any } = table.clone(contact.args)
			pin.type = "pin"
			pin.__hold = contact.hold
			local ok, problem = pcall(function()
				PinOp.pin.check(here, pin, context.joints)
				Seam.apply(here, clip, pin, context, changed, PinOp.pin.apply)
			end)
			if ok then
				table.insert(results, { id = contact.id, part = contact.part, status = "pinned" })
			else
				local message = if type(problem) == "table" and problem.message
					then problem.message
					else tostring(problem)
				table.insert(results, { id = contact.id, part = contact.part, status = "skipped", reason = message })
			end
		end
		count(changed, "contacts_pinned", #results)
		local list_ = changed.contacts or {}
		for _, entry in results do
			table.insert(list_, entry)
		end
		changed.contacts = list_
		if #ordered == 0 then
			changed.contacts_pinned = changed.contacts_pinned or 0
		end
		-- The batch takes fingerprints of what these left (see Curves.run).
		context.repinned = ordered
	end,
}

Ops.forget_contacts = {
	check = function(where: string, operation: any, _joints: { [string]: any })
		needParts(where, operation)
		needIds(where, operation)
	end,

	apply = function(_where: string, clip: Instance, operation: any, context: Context, changed: Changed)
		local plan = (context.plan or ContactPlan.load(clip)) :: ContactPlan.Plan
		local gone = chosen(plan, operation)
		for _, contact in gone do
			ContactPlan.forget(plan, contact)
		end
		count(changed, "contacts_forgotten", #gone)
	end,
}

return Ops
