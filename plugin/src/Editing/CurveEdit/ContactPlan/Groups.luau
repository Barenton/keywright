--!strict

local FrameRanges = require("./FrameRanges")
local Storage = require("./Storage")
local Store = require("../Store")

type Contact = Storage.Contact
type Plan = Storage.Plan
type Interval = FrameRanges.Interval

local Groups = {}

local TOLERANCE = Store.TIME_TOLERANCE

-- The frames all of a limb's contacts write, or those of a list of contacts.
function Groups.region(contacts: { Contact }, duration: number, looping: boolean): { Interval }
	local list = {}
	for _, contact in contacts do
		for _, interval in FrameRanges.window(contact.args, duration, looping) do
			table.insert(list, interval)
		end
	end
	return list
end

function Groups.ofPart(plan: Plan, part: string): { Contact }
	local list = {}
	for _, contact in plan.contacts do
		if contact.part == part then
			table.insert(list, contact)
		end
	end
	return list
end

function Groups.find(plan: Plan, id: number?): Contact?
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
function Groups.overlap(a: Contact, b: Contact, duration: number, looping: boolean): boolean
	return FrameRanges.meet(
		FrameRanges.window(a.args, duration, looping),
		FrameRanges.window(b.args, duration, looping),
		-TOLERANCE
	)
end

-- Whether two contacts write any of the same whole frames, blends included.
function Groups.heldTogether(a: Contact, b: Contact, duration: number, looping: boolean): boolean
	local frames = FrameRanges.holdingFrames(b.args, duration, looping)
	for frame in FrameRanges.holdingFrames(a.args, duration, looping) do
		if frames[frame] then
			return true
		end
	end
	return false
end

-- The contacts given, with every contact of the same limb whose frames overlap theirs, and
-- those overlapping those: groups that are set back and pinned again only whole.
function Groups.grow(plan: Plan, seeds: { Contact }, duration: number, looping: boolean): { Contact }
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
							Groups.overlap(contact, other, duration, looping)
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
function Groups.replaced(plan: Plan, args: { [string]: any }, duration: number, looping: boolean): { Contact }
	local held = FrameRanges.heldFrames(args, duration, looping)
	local found = {}
	for _, contact in plan.contacts do
		if contact.part == args.part then
			local shared = 0
			for frame in FrameRanges.heldFrames(contact.args, duration, looping) do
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

-- The groups of a part's contacts that overlap each other.
function Groups.overlapping(plan: Plan, part: string, duration: number, looping: boolean): { { Contact } }
	local list = {}
	local seen: { [Contact]: boolean } = {}
	for _, contact in Groups.ofPart(plan, part) do
		if not seen[contact] then
			local group = Groups.grow(plan, { contact }, duration, looping)
			for _, member in group do
				seen[member] = true
			end
			table.insert(list, group)
		end
	end
	return list
end

return Groups
