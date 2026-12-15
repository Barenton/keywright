--!strict

local FrameRanges = require("./FrameRanges")
local Groups = require("./Groups")
local Storage = require("./Storage")
local Store = require("../Store")

type Contact = Storage.Contact
type Plan = Storage.Plan

local Records = {}

local RATE = Store.FRAME_RATE

Records.MAX_CONTACTS = 64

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
	"match_velocity",
	"fresh",
	"swivel",
}
-- (`at` is kept for a contact that carries on from another; see remember.)

local function components(cframe: CFrame): { number }
	return { cframe:GetComponents() }
end

-- What a pin resolved to hold, as kept: moved along its floor speed from the time it was
-- worked out at to its first frame, by the times the pin itself used.
function Records.heldAt(hold: { [string]: any }): { tip: { number }, point: { number }, turn: { number } }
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
-- there, and has no explicit position or pose from another clip.
function Records.carriesOn(
	before: { [string]: any },
	next: { [string]: any },
	duration: number,
	looping: boolean
): boolean
	if before.part ~= next.part or next.position ~= nil or next.from_clip ~= nil then
		return false
	end
	local first = FrameRanges.ends(next, duration, looping)
	if
		next.at ~= nil
		and math.abs(next.at * RATE - math.ceil(next.time_from * RATE - FrameRanges.FRAME_SLACK)) >= 0.5
	then
		return false
	end
	local _, last = FrameRanges.ends(before, duration, looping)
	local loopFrames = math.round(duration * RATE)
	return last == first or (looping and loopFrames > 0 and (last - first) % loopFrames == 0)
end

-- Adds a pin as a contact. `hold` is what the pin resolved to hold and its floor speed.
function Records.remember(
	plan: Plan,
	args: { [string]: any },
	hold: { [string]: any },
	duration: number,
	looping: boolean
): Contact?
	if #plan.contacts >= Records.MAX_CONTACTS then
		return nil
	end
	local kept: { [string]: any } = {}
	for _, name in KEPT do
		kept[name] = args[name]
	end
	-- Carrying on from the contact before it on the same limb (see carriesOn).
	local follows: number? = nil
	for _, contact in plan.contacts do
		if Records.carriesOn(contact.args, args, duration, looping) then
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
		hold = Records.heldAt(hold),
		travel = if hold.travel then { hold.travel.X, hold.travel.Y, hold.travel.Z } else nil,
		follows = follows,
	}
	plan.next += 1
	table.insert(plan.contacts, contact)
	return contact
end

-- The pin a contact is pinned again as, with what it holds, for repin.
function Records.pinOf(plan: Plan, contact: Contact): { [string]: any }
	local pin: { [string]: any } = table.clone(contact.args)
	pin.type = "pin"
	-- One carrying on from another reads where that one now puts the limb; any other holds
	-- its own target.
	if not Groups.find(plan, contact.follows) then
		pin.__hold = contact.hold
	end
	pin.__travel = contact.travel
	return pin
end

function Records.forget(plan: Plan, contact: Contact)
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

return Records
