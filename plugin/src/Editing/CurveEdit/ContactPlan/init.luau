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

local FrameRanges = require("@self/FrameRanges")
local Groups = require("@self/Groups")
local KeyLayers = require("@self/KeyLayers")
local Records = require("@self/Records")
local Storage = require("@self/Storage")
local Timing = require("@self/Timing")

export type Interval = FrameRanges.Interval
export type Contact = Storage.Contact
export type LimbKeys = Storage.LimbKeys
export type Plan = Storage.Plan

return {
	load = Storage.load,
	save = Storage.save,
	has = Storage.has,
	summary = Storage.summary,
	ATTRIBUTE = Storage.ATTRIBUTE,
	VERSION = Storage.VERSION,

	window = FrameRanges.window,
	reaches = FrameRanges.reaches,

	region = Groups.region,
	ofPart = Groups.ofPart,
	find = Groups.find,
	overlap = Groups.overlap,
	heldTogether = Groups.heldTogether,
	grow = Groups.grow,
	replaced = Groups.replaced,

	heldAt = Records.heldAt,
	carriesOn = Records.carriesOn,
	remember = Records.remember,
	pinOf = Records.pinOf,
	forget = Records.forget,
	MAX_CONTACTS = Records.MAX_CONTACTS,

	sync = KeyLayers.sync,
	reset = KeyLayers.reset,
	mark = KeyLayers.mark,
	release = KeyLayers.release,
	prune = KeyLayers.prune,

	prepare = Timing.prepare,
	settle = Timing.settle,
}
