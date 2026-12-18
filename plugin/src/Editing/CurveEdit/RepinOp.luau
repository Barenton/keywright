--!strict
-- Pinning remembered contacts again, and forgetting them (see ContactPlan).

local ContactPlan = require("./ContactPlan")
local ContactReplay = require("./ContactReplay")
local Frames = require("./Frames")
local Need = require("./Need")
local Store = require("./Store")

local count = Frames.count
local needRange = Need.needRange
local refuse = Need.refuse

type Changed = Frames.Changed
type Context = Frames.Context
type Contact = ContactPlan.Contact

local Ops = {}

local R15_PARTS = { "LeftFoot", "RightFoot", "LeftHand", "RightHand" }
local R6_PARTS = { "Left Leg", "Right Leg", "Left Arm", "Right Arm" }

local function needParts(where: string, operation: any, joints: { [string]: any })
	if operation.parts == nil then
		return
	end
	local parts = if joints.Torso then R6_PARTS else R15_PARTS
	if type(operation.parts) ~= "table" or #operation.parts == 0 then
		refuse(where, `parts must list at least one of {table.concat(parts, ", ")}.`)
	end
	for _, part in operation.parts do
		if not table.find(parts, part) then
			refuse(where, `parts must be among {table.concat(parts, ", ")}.`)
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
	check = function(where: string, operation: any, joints: { [string]: any })
		needParts(where, operation, joints)
		needIds(where, operation)
		if operation.time_from ~= nil or operation.time_to ~= nil then
			needRange(where, operation, true)
		end
	end,

	apply = function(where: string, clip: Instance, operation: any, context: Context, changed: Changed)
		local plan = (context.plan or ContactPlan.load(clip)) :: ContactPlan.Plan
		local ordered = ContactReplay.run(where, clip, plan, chosen(clip, plan, operation), context, changed)
		count(changed, "contacts_pinned", #ordered)
		if #ordered == 0 then
			changed.contacts_pinned = changed.contacts_pinned or 0
		end
	end,
}

Ops.forget_contacts = {
	check = function(where: string, operation: any, joints: { [string]: any })
		needParts(where, operation, joints)
		needIds(where, operation)
	end,

	apply = function(_where: string, clip: Instance, operation: any, context: Context, changed: Changed)
		local plan = (context.plan or ContactPlan.load(clip)) :: ContactPlan.Plan
		local gone = chosen(clip, plan, operation)
		local parts: { [string]: boolean } = {}
		local duration, looping = Store.duration(clip), (clip :: any).Loop == true
		for _, contact in gone do
			parts[contact.part] = true
			ContactPlan.release(clip, plan, contact, duration, looping)
		end
		for _, contact in gone do
			ContactPlan.forget(plan, contact)
		end
		for part in parts do
			ContactPlan.prune(plan, part, duration, looping)
		end
		count(changed, "contacts_forgotten", #gone)
	end,
}

return Ops
