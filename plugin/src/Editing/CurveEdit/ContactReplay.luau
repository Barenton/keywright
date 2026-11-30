--!strict
-- Pinning remembered contacts again (see ContactPlan): for repin, and for the contacts a
-- replacing pin shares frames with.

local ContactPlan = require("./ContactPlan")
local Frames = require("./Frames")
local Limb = require("../../Rigs/Limb")
local Need = require("./Need")
local PinOp = require("./PinOp")
local Seam = require("./Seam")
local Store = require("./Store")

local refuse = Need.refuse

type Changed = Frames.Changed
type Context = Frames.Context
type Contact = ContactPlan.Contact
type Plan = ContactPlan.Plan

local ContactReplay = {}

-- The order to pin contacts in: as they were made, except that each goes after the
-- contact it carries on from, after an earlier contact of the same limb it shares frames
-- with, and after a contact that moves the part it is held against while both hold.
function ContactReplay.order(where: string, list: { Contact }, duration: number, looping: boolean): { Contact }
	local function after(contact: Contact, other: Contact): boolean
		if other.id == contact.follows then
			return true
		end
		if contact.id == other.follows then
			-- Never after the contact that carries on from it, whatever their ids.
			return false
		end
		if other.part == contact.part then
			return other.id < contact.id and ContactPlan.overlap(contact, other, duration, looping)
		end
		local anchor = contact.args.relative_to
		local chain: { string } = Limb.CHAINS[other.part] or {}
		return anchor ~= nil
			and table.find(chain, anchor) ~= nil
			and ContactPlan.heldTogether(contact, other, duration, looping)
	end
	local sorted = table.clone(list)
	table.sort(sorted, function(a: Contact, b: Contact)
		return a.id < b.id
	end)
	local ordered: { Contact } = {}
	local placed: { [Contact]: boolean } = {}
	while #ordered < #sorted do
		local next: Contact? = nil
		for _, contact in sorted do
			if not placed[contact] then
				local ready = true
				for _, other in sorted do
					if other ~= contact and not placed[other] and after(contact, other) then
						ready = false
						break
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
				"these contacts are held against each other's limbs at the same time, in a circle, so none can be pinned first.",
				"Pin one of them again yourself, against a part no other contact moves, or forget_contacts one."
			)
		end
		table.insert(ordered, next :: Contact)
		placed[next :: Contact] = true
	end
	return ordered
end

-- Pins contacts again, each group of a limb's contacts that overlap whole: the limb's keys
-- over the group set back to its own, then each pinned in order. `region` adds frames of a
-- limb to set back (a replaced contact's). A contact that can't be pinned refuses the
-- whole edit, so the clip is never left half done. Returns the contacts, in the order
-- pinned.
function ContactReplay.run(
	where: string,
	clip: Instance,
	plan: Plan,
	chosen: { Contact },
	context: Context,
	changed: Changed,
	extra: { part: string, region: { ContactPlan.Interval } }?
): { Contact }
	local duration = Store.duration(clip)
	local looping = (clip :: any).Loop == true
	local list = ContactPlan.grow(plan, chosen, duration, looping)
	local ordered = ContactReplay.order(where, list, duration, looping)

	-- Each limb's keys compared with what its pins left, over all its contacts' frames,
	-- before any is set back or pinned.
	local parts: { [string]: { Contact } } = {}
	for _, contact in list do
		parts[contact.part] = parts[contact.part] or {}
		table.insert(parts[contact.part], contact)
	end
	if extra then
		parts[extra.part] = parts[extra.part] or {}
	end
	for part, members in parts do
		local region = ContactPlan.region(ContactPlan.ofPart(plan, part), duration, looping)
		local reset = ContactPlan.region(members, duration, looping)
		if extra and extra.part == part then
			for _, interval in extra.region do
				table.insert(region, interval)
				table.insert(reset, interval)
			end
		end
		-- Whether one of these contacts writes the clip's last frame.
		local writesEnd = false
		for _, contact in members do
			for _, interval in ContactPlan.window(contact.args, duration, looping) do
				if interval[2] >= duration - Store.TIME_TOLERANCE then
					writesEnd = true
				end
			end
		end
		ContactPlan.sync(clip, plan, part, region)
		ContactPlan.reset(clip, plan, part, reset, writesEnd)
	end

	local results = changed.contacts or {}
	for _, contact in ordered do
		local here = `{where} contact {contact.id}`
		local pin = ContactPlan.pinOf(plan, contact)
		local followed = pin.__hold == nil
		PinOp.pin.check(here, pin, context.joints)
		context.holds = {}
		Seam.apply(here, clip, pin, context, changed, PinOp.pin.apply)
		local hold = (context.holds :: any).last
		context.holds = nil
		-- One carrying on from another keeps where that now put it, for if it is forgotten.
		if followed and hold then
			contact.hold = ContactPlan.heldAt(hold)
		end
		-- One entry a contact, however often an edit pins it again.
		for index = #results, 1, -1 do
			if results[index].id == contact.id then
				table.remove(results, index)
			end
		end
		table.insert(results, { id = contact.id, part = contact.part, status = "pinned" })
	end
	-- Listed only when something was pinned again: an empty list beside a replacement read
	-- as if contacts had gone missing.
	if #results > 0 then
		changed.contacts = results
	end
	for part in parts do
		ContactPlan.mark(clip, plan, part, duration, looping)
	end
	return ordered
end

return ContactReplay
