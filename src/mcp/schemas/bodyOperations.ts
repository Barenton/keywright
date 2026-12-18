// Operations for curve clips that work through the rig's body: holding a hand or foot, aiming, overlap, and the floor.
import { z } from "zod";
import { vec3, time, joint, markerName, bodyPart, position, spanFrom, spanTo } from "./common.js";

const beatTarget = z.array(z.number().finite().min(-1000).max(1000)).length(3);

export const bodyOperations = [
	z.object({
		type: z.literal("pose_beat").describe("Curve clips only. Block a named pose as ordinary editable keys. Give at least one of support_foot, reach or look_at. The hips move first, then the hand reaches and the head turns. The result lists each name and frame in posed_beats. An unreachable target gives the part, frame time and largest_miss_studs in out_of_reach_by_operation. To keep the supporting foot planted through the approach, follow the beat with a pin over those frames in the same batch."),
		name: markerName.describe("Name of the animation marker for this beat. An existing marker at the frame keeps its value."),
		frame: z.number().int().min(0).max(9000).optional().describe("Frame to pose, counting from 0 at 30 frames a second. Adds the marker there if needed. Omit to use an existing marker of this name that occurs once on a whole frame."),
		support_foot: z.enum(["LeftFoot", "RightFoot", "Left Leg", "Right Leg"]).optional().describe("Move the hips toward this foot (on R6, the torso toward the end of this leg). Both feet keep their existing positions and turns at the beat, with the hips lowered where needed to keep the stance within reach. An R6 leg is rigid, so there the torso also tilts sideways and rises or sinks until both legs reach their ends where they were, each turned at the hip."),
		support_weight: z.number().finite().min(0).max(1).optional().describe("Fraction of the horizontal distance from the current hips to support_foot. Use 0.25 for a slight lean before a reach, 0.5 for halfway, or 1 (default) for full support. Zero keeps the hips in place horizontally."),
		reach: z.object({
			hand: z.enum(["LeftHand", "RightHand", "Left Arm", "Right Arm"]).describe("Hand to place: on R6, the arm, by its end."),
			position: beatTarget.describe("Target for the middle of the hand (on R6, the end of the arm) in studs from the rig root, along its axes."),
		}).optional().describe("Hand and target for the reach. The position is in studs from the rig root, with X to its right, Y up and negative Z forward."),
		look_at: beatTarget.optional().describe("Turn the head toward this point in the same rig-root coordinates as the hand target."),
	}).refine((op) => op.support_weight === undefined || op.support_foot !== undefined, "support_weight needs a support_foot."),
	z.object({
		type: z
			.literal("pin")
			.describe(
				"Curve clips only. Hold a foot or hand in place over a time range, or put it somewhere and hold it there, by turning the limb's three joints at every frame: a planted foot stays put while the hips move, a hand stays on a wall while the body leans. On R6, each arm or leg is one rigid part, held by its end (the hand, or the bottom of the leg) and turned at the shoulder or hip alone to point that end at the point: a point not at the limb's length from that joint is out of reach by the difference, and fit_hips lowers the torso for one too far. pivot, roll, swivel, soft, pole, keep and match_velocity are not for R6. The knee or elbow follows the animated bend unless pole is given. With a hand planted on the floor, the elbow can swing to clear the floor. The hips and everything else are left as they are. The limb's rotation keys in the range are replaced by one key a frame, with smooth tangents; outside the range the clip is unchanged. The result counts frames_pinned and frames_out_of_reach (0 when every frame was reached). If the hips went too far for the limb to reach, it also gives largest_miss_studs, and out_of_reach_from and out_of_reach_to: the first and last of those frames, in seconds, where the hips are to be brought nearer (in a range across a loop's end, the first can be after the last); with several pins in one batch, out_of_reach_by_operation lists each that fell short on its own: its place in the batch (counting from 0), the part, frames, largest_miss_studs, from and to, and cause: too_far where the point is beyond the limb held straight (bring the hips, or the shoulder, nearer to it), too_near where it is nearer than the limb folds (move them away), or too_far_and_too_near where the range has frames of both. Read that list rather than the batch's own from and to when a range crosses a loop's end: those span the first to the last time over every pin. For a landing, hold the pose the foot settles in (at the end of the range), not the one it touches down in, or it is held where it first touched, often still in the air. End the range, and any blend_out, where the foot leaves the floor: easing out while it is still down lets it slide.",
			),
		part: z.enum(["LeftFoot", "RightFoot", "LeftHand", "RightHand", "Left Leg", "Right Leg", "Left Arm", "Right Arm"]).describe("The end of the limb to hold: on R6, the arm or leg."),
		time_from: spanFrom,
		time_to: spanTo,
		from_clip: z.string().min(1).max(120).optional().describe(
			'Take the contact point and orientation from the same limb in another clip of this rig. Use a working copy id, "saved:" followed by a name, "source", "previous" or a revision such as "r7". For a support foot that pivots into an idle, use the idle with pivot "toe", on_floor and swivel. The pin remembers the sampled contact for repin. Omit position.',
		),
		at: time("Time of the pose to hold, in seconds. Defaults to time_from in this clip. With from_clip, at is in the other clip and defaults to 0. Travel then begins at time_from in this clip.").optional(),
		position: vec3
			.optional()
			.describe("Where the part's middle is to be instead (on R6, the end of the arm or leg), in studs from the root part: x toward the rig's right, y up, z toward its back. With relative_to, in studs from that part's middle along its own directions instead: x toward its right, y toward its top, z toward its back, so in front of the face is negative z from the Head, and below the chin negative y."),
		pivot: z
			.enum(["ankle", "toe", "heel"])
			.optional()
			.describe("Feet only. The point of the foot that stays put. ankle (default) holds the foot as hold says. toe or heel holds that point, the middle of the sole's front or back edge, and the foot turns about it by roll, keeping its facing across the floor whatever the hips and leg above it do. With position or on_floor, those place the point; on_floor also sets the foot flat before it rolls. Not with hold position."),
		roll: z
			.array(z.number().min(0).max(90))
			.length(2)
			.optional()
			.describe("With a toe or heel pivot: how far, in degrees, the foot's other end is lifted off the floor at time_from and at time_to, easing between: toe with [0, 40] peels up onto the toe as a step pushes off; heel with [25, 0] lands heel first and rolls down onto the sole. At time_from the foot is taken to be lifted by the first angle already, so rolls one after another join up: up with [0, 30], back down with [30, 0]. Default [0, 0]."),
		travel: z
			.union([vec3, z.literal("match")])
			.optional()
			.describe("Speed of the held point in studs per second, in the same space as position. The point passes through the target at `at`, or at time_from when using from_clip. For a walk or run in place, a positive z moves the planted foot back under the body. \"match\" takes the speed from the clip's own motion of the held point over the range, where it is at time_from and at time_to, before the pin (across the floor only with on_floor), and the result gives it as travel_x, travel_y and travel_z. The point moves on through blend_in and blend_out as well, so a foot eased in lands already moving with the floor, and one eased out leaves with it. A toe or heel pivot moves with it."),
		fit_hips: z
			.boolean()
			.optional()
			.describe("Where the held point is beyond the limb's reach (less soft), lower the hips (on R6, the torso) straight down by just enough for it to be reached, at that frame only: a crouch to pick something up, a lunge, a long stride. The result counts frames_hips_lowered with largest_hip_drop_studs. Not with relative_to."),
		keep: z
			.array(z.enum(["LeftFoot", "RightFoot", "LeftHand", "RightHand"]))
			.max(3)
			.optional()
			.describe("With fit_hips: the other hands or feet to keep exactly where they were while the hips move, as the other foot planted on the floor."),
		soft: z
			.number()
			.min(0)
			.max(0.5)
			.optional()
			.describe("Soften the limb's reach over this last share of it, from 0 to 0.5: near full stretch the point is reached for ever more slowly and never quite reached, so the knee or elbow never locks straight or snaps through its last degrees, as hips rising off a planted foot. 0.02 to 0.05 suits a planted foot; 0.1 keeps the knee well bent. The result gives largest_soft_studs, how far short of the point that left the part; such frames are not out of reach. It softens every frame of the range, a leg straight at rest included, which it bends a little and leaves short of the floor: in a clip that starts or ends standing at rest, leave soft out of the pins over those frames (pin them on their own), and ease the hips' first drop and last rise instead, since a near-straight knee turns fast for a small move of the hips. Default 0."),
		swivel: z
			.boolean()
			.optional()
			.describe(
				"Feet only, with on_floor. The foot stays flat where it is held, but turns about the vertical with the leg's own motion at each frame instead of keeping one facing: the standing foot pivoting under a roundhouse kick, a spin or a turning step. With pivot toe it turns on the ball of the foot, as a pivot does; the leg's own motion (the hips turning over it) sets how far. Default false.",
			),
		on_floor: z
			.boolean()
			.optional()
			.describe("Set the part flat on the rest floor, keeping its heading and replacing the height in position. With a full hand hold, the solver looks for a smooth elbow path that keeps the arm above the floor. Try omitting pole first. An explicit pole fixes the elbow direction during the hold. Omit relative_to."),
		relative_to: bodyPart
			.optional()
			.describe("Hold the part against another part instead of in place, re-placed at every frame as that part moves: a hand on the chest stays on the chest while the body bends, a hand on a knee stays on it as the knee rises. Without position, the part keeps where it was against that part at `at`. Not a part of the limb itself."),
		hold: z
			.enum(["full", "position"])
			.optional()
			.describe("full (default) holds the part's position and rotation, as a foot flat on the ground. position holds only where the ankle or wrist is, and the foot or hand keeps its own animated turn."),
		pole: vec3.optional().describe("A point the knee or elbow is to point toward, in the same space as position (so also against relative_to when given)."),
		fresh: z
			.boolean()
			.optional()
			.describe("First remove the limb's rotation keys over everything this pin writes, its blends included, so keys an earlier pin or blend left there are not taken for the limb's own motion: for pinning a stance again after the motion around it changed. The limb's motion across the range, and at `at` inside it, is then what runs between the keys either side. Keys set on purpose inside the range go too: key the limb outside it, or give position. Like any pin, it leaves the motion outside what it writes as it was, a cleared key's pull on the frames just outside included; to be rid of a stray key around the range too, clear_keys a wider range first. The result counts keys_cleared."),
		blend_in: z.number().finite().min(0).max(2).optional().describe("Seconds before time_from over which the limb eases into the hold. By default each frame blends the part's own position and turn with the hold. Default 0."),
		blend_out: z.number().finite().min(0).max(2).optional().describe("Seconds after time_to over which it eases back out. Default 0."),
		match_velocity: z.boolean().optional().describe("With blend_in or blend_out, fit a cubic path from the free motion to the contact. The point arrives and leaves at the speed and direction of travel, or at rest for a fixed hold. The free end takes its velocity from the adjacent frame outside the blend, or zero at a clip boundary. Check the path for overshoot and clearance."),
	})
		.refine((op) => op.from_clip === undefined || op.position === undefined, "Give from_clip or position to set the contact point.")
		.refine((op) => !op.match_velocity || !!op.blend_in || !!op.blend_out, "match_velocity needs a positive blend_in or blend_out."),
	z.object({
		type: z
			.literal("repin")
			.describe(
				"Curve clips only. Pin the contacts the working copy remembers again, after changing the hips or a leg: one operation instead of clearing the limbs and sending every pin again. Every pin is remembered as a contact (read_animation lists them, and a pin's result gives its new_contacts: id, part and place in the batch), up to 64, except one with fit_hips or keep, which also forgets a contact it pins over. Each is pinned again in the order it was made, holding the hand or foot where it was held before, the limb solved to wherever the hips now are; a contact that carries on from the one before it on the same limb (a toe roll after a flat stance, sharing a frame) starts from where that one now puts the limb. The limb's own keys over each contact's frames are put back first wherever nothing has changed them since it was pinned, so pinning again never pulls the blends further toward the hold; where they have changed, as after keying a new swing, what is there is taken as the limb's own motion (a change of tangents alone is not: pinning rewrites the tangents over a contact's frames). To move a contact, pin it again: a pin that holds more than one of the same frames as a contact on the same limb replaces it, and the contacts it shared frames with are pinned again (contacts_pinned_again). A hand held against a part another contact moves is pinned after that contact. The result lists each contact pinned, and out_of_reach_by_operation names a contact that fell short by its id; a contact that can no longer be pinned refuses the edit, saying which, so nothing is half done: forget it or pin it again yourself. Put it at the end of the batch that changed the hips or legs.",
			),
		parts: z.array(z.enum(["LeftFoot", "RightFoot", "LeftHand", "RightHand", "Left Leg", "Right Leg", "Left Arm", "Right Arm"])).min(1).optional().describe("Only the contacts of these parts. Default: every contact."),
		ids: z.array(z.number().int()).min(1).optional().describe("Only these contacts, by the ids read_animation lists. Default: every contact."),
		time_from: time("Only contacts reaching this stretch of time: its start, in seconds.").optional(),
		time_to: time("Its end, in seconds.").optional(),
	}),
	z.object({
		type: z
			.literal("forget_contacts")
			.describe(
				"Curve clips only. Forget remembered contacts, so that repin no longer pins them: a stance taken out of the motion, or a contact to start afresh. The keys they wrote stay as they are, as the limb's own motion. Contacts are also forgotten by restore_source; a mirror replaces those on the side it writes with the copied side's, mirrored. Retiming moves a contact only when it moves all of the contact's keys together by whole frames (a shift_time covering it, or a ripple after it); any other retiming of its frames forgets it, as does a wrapped shift at the loop's end, or changing a loop's length or looping for a contact across its end. The result counts contacts_forgotten.",
			),
		parts: z.array(z.enum(["LeftFoot", "RightFoot", "LeftHand", "RightHand", "Left Leg", "Right Leg", "Left Arm", "Right Arm"])).min(1).optional().describe("Only the contacts of these parts. Default: every contact."),
		ids: z.array(z.number().int()).min(1).optional().describe("Only these contacts, by id. Default: every contact."),
	}),
	z.object({
		type: z
			.literal("nudge")
			.describe(
				"Curve clips only. Move a foot or hand off its own path by an offset for a few frames, easing in and out, by turning the limb's three joints at every frame: lift a kicking foot at the chamber, carry a punch a little higher, clear a scuffing toe. Unlike pin, which holds the part at one point, the part keeps travelling along its own motion, moved by its share of the offset at each frame, so a fast limb is not dragged back toward a held point. On R6 the arm or leg is turned at the shoulder or hip alone, so its end moves only across the sphere it can reach: it goes to the nearest point there, and largest_along_limb_studs says how far that is from where the offset would put it, along the limb; that is not counted as out of reach. soft is not for R6. The hips and everything else are left as they are, and frames outside the range and its blends are unchanged. The limb's rotation keys in the range are replaced by one key a frame, with smooth tangents; run reduce_keys after. Use track or measure to read where the part is before choosing the offset, and an onion skin to compare its path before and after. The result counts frames_nudged and largest_nudge_studs, and frames_out_of_reach (0 when every frame was reached) with largest_miss_studs where the limb could not reach, listed per operation in out_of_reach_by_operation as for pin.",
			),
		part: z.enum(["LeftFoot", "RightFoot", "LeftHand", "RightHand", "Left Leg", "Right Leg", "Left Arm", "Right Arm"]).describe("The end of the limb to move: on R6, the arm or leg."),
		time_from: spanFrom,
		time_to: spanTo,
		offset: vec3.describe("Displacement at time_from in studs. Positive x moves right, y up and z back in the rig's own space. The offset stays constant through time_to unless you give offset_to."),
		offset_to: vec3.optional().describe("Displacement at time_to in the same space. The offset changes linearly between the two times, so you can shorten a stride while keeping the foot's roll. The blends ease into the first offset and out of the last. Use distinct times and keep both offsets equal if the range covers an entire loop."),
		blend_in: z.number().finite().min(0).max(2).optional().describe("Seconds before time_from over which the offset eases in from nothing; the frame where it starts is unchanged. Default 0."),
		blend_out: z.number().finite().min(0).max(2).optional().describe("Seconds after time_to over which it eases out; the frame where it ends is unchanged. Default 0."),
		hold: z
			.enum(["full", "position"])
			.optional()
			.describe("full (default) moves the part without turning it, as a point dragged along its trail. position moves only the ankle or wrist, and the foot or hand turns with the limb."),
		soft: z
			.number()
			.min(0)
			.max(0.5)
			.optional()
			.describe("Soften the limb's reach over this last share of it, as pin's soft does. Default 0."),
	}),
	z.object({
		type: z
			.literal("aim")
			.describe(
				"Curve clips only. Turn one joint so the front of its part faces a point over a time range, by the smallest turn from how it is animated: a head that watches an opponent through a whole combo, a chest that squares up to a target. With hold instead, the part keeps the facing it has at `at` while the body moves under it, as a head stays level through a run. To turn the chest part of the way and the head the rest, aim the chest first with a weight, then the head. Written at every frame and then reduced to as few keys as keep it; the joint's motion outside the range and its blends is unchanged.",
			),
		joint,
		time_from: spanFrom,
		time_to: spanTo,
		target: vec3.optional().describe("The point to face, in studs from the root part: x toward the rig's right, y up, z toward its back."),
		hold: z.boolean().optional().describe("Keep the facing the part has at `at` instead of facing a point."),
		at: time("With hold: the time whose facing is kept. Default time_from.").optional(),
		weight: z.number().min(0).max(1).optional().describe("How much of the turn to make, from 0 to 1. Default 1."),
		limit_degrees: z.number().positive().max(180).optional().describe("The most the joint is turned from its own motion, in degrees: a head that does not turn past its shoulder."),
		blend_in: z.number().finite().min(0).max(2).optional().describe("Seconds before time_from over which it eases in. Default 0."),
		blend_out: z.number().finite().min(0).max(2).optional().describe("Seconds after time_to over which it eases out. Default 0."),
	}),
	z.object({
		type: z
			.literal("overlap")
			.describe(
				"Curve clips only. Follow-through and overlapping action: the joints named trail the motion they are given, through a damped spring, so a fast move pulls them along late and, with bounce, they swing on past where it stops before settling. An arm that trails a punch's turn, a head that lags a landing, hands that flap after a stop. Joints are taken from the body outward, each trailing a parent that already trails, and the lag is shared along them so the end of the chain trails by about `lag`. Over the whole of a looping clip, the motion comes back round to where it began. The floor stops a part trailing into it, as an arm swung down onto the ground stops there: no part trails lower than the floor, or than the clip itself puts it (frames_stopped_by_floor counts the frames). Give it a blend_out unless it runs to the end of the clip: it trails only up to time_to, so a joint still trailing there jumps back to its own motion in a frame (validate_animation reports a POP). Written at every frame and then reduced to as few keys as keep it. The result gives largest_overlap_degrees, the most any joint trails behind where the clip puts it on its parent: look at the pose there if it is large.",
			),
		joints: z.array(z.string()).min(1).max(32).describe("The joints that trail, for example LeftUpperArm, LeftLowerArm and LeftHand, or Head."),
		time_from: spanFrom,
		time_to: spanTo,
		lag: z.number().min(0.02).max(0.5).optional().describe("About how many seconds the end of the chain trails behind. Default 0.1."),
		bounce: z.number().min(0).max(0.9).optional().describe("How far it swings past where the motion stops: 0 trails without swinging past, 0.9 is very springy. Default 0.3."),
		weight: z.number().min(0).max(1).optional().describe("How much of the trailing to use, from 0 to 1. Default 1."),
		limit_degrees: z
			.number()
			.positive()
			.max(180)
			.optional()
			.describe("The most each joint may trail behind where the clip puts it on its parent, in degrees: how far an elbow, a wrist or a knee is turned from its own keyed angle. On a fast, wide swing (arms thrown up, a whip of a kick) the trail can otherwise grow far enough to bend an elbow or knee the wrong way: 20 to 40 keeps it natural. Each joint in a chain is held to it on its own, so the end of a long chain can trail further from where the clip puts it. Default: no limit."),
		blend_in: z.number().finite().min(0).max(2).optional().describe("Seconds before time_from over which it eases in. Default 0."),
		blend_out: z.number().finite().min(0).max(2).optional().describe("Seconds after time_to over which it eases out. Default 0."),
	}),
	z.object({
		type: z
			.literal("place_on_floor")
			.describe(
				"Curve clips only. Move the hips (on R6, the torso) up or down at every frame of a range so that the body's lowest part rests on the floor, the rig's lowest point at rest, as validate_animation measures it. The whole body moves with the hips, feet and hands included, so place the body first and pin the feet after. The hips' position keys in the range are replaced by one key a frame, with smooth tangents; outside the range the clip is unchanged. The result counts frames_moved, with largest_raise_studs and largest_drop_studs.",
			),
		time_from: spanFrom,
		time_to: spanTo,
		mode: z
			.enum(["lift", "touch"])
			.optional()
			.describe("lift (default) only raises a body that has gone into the floor, so a jump stays in the air. touch also brings a floating body down onto it: for lying, sitting, kneeling or a landing."),
		parts: z
			.array(bodyPart)
			.min(1)
			.max(15)
			.optional()
			.describe("The parts that rest on the floor. Default: every part but the lower legs (on R6, every part). Parts are measured as boxes of their size with rounded corners (a classic R6 arm, leg or torso, a plain block, with square ones), so for a body lying down, name the torso: the head's box is deeper than the torso and would hold the back off the floor."),
		blend_in: z.number().finite().min(0).max(2).optional().describe("Seconds before time_from over which the move eases in. Default 0."),
		blend_out: z.number().finite().min(0).max(2).optional().describe("Seconds after time_to over which it eases out. Default 0."),
	}),
	z.object({
		type: z
			.literal("clear_floor")
			.describe(
				"Curve clips only. Keep a part off the floor over a time range, at every frame where its lowest point is nearer the floor than clearance; frames where it is clear already are left as they are. A hand or foot is lifted by its limb straight up by the shortfall, turned as it was and where it was across the floor: a swinging foot that scuffs on its way to the next step, a hand that brushes the ground in a crawl or cartwheel. An upper or lower arm, an upper leg or the head, and on R6 an arm or leg, is turned up at its own joint (the shoulder, elbow, hip or neck) by the least turn that lifts it, carrying the parts beyond it with it: an upper arm that sinks into the floor as a fall lands on it, which validate_animation reports as BELOW_FLOOR. Lift the upper arm before the lower arm and the hand, and pin a hand held on the floor again afterwards (repin), since the turn moves it. The floor is validate_animation's. Written at every frame and then reduced to as few keys as keep it. The result counts frames_lifted with largest_lift_studs, and for a part turned at its joint largest_lift_degrees; frames_out_of_reach counts frames where no turn of the joint lifted it far enough (lifted as far as it goes).",
			),
		part: z
			.enum(["LeftFoot", "RightFoot", "LeftHand", "RightHand", "LeftUpperArm", "LeftLowerArm", "RightUpperArm", "RightLowerArm", "LeftUpperLeg", "RightUpperLeg", "Head", "Left Arm", "Right Arm", "Left Leg", "Right Leg"])
			.describe("The part to keep off the floor: a foot or hand, lifted by its limb, or an upper or lower arm, an upper leg or the head, turned at its own joint. On R6: an arm or leg, turned at the shoulder or hip, or the head."),
		time_from: spanFrom,
		time_to: spanTo,
		clearance: z.number().min(0).max(2).optional().describe("The least height of the part's lowest point above the floor, in studs. Default 0.05."),
		blend_in: z.number().finite().min(0).max(2).optional().describe("Seconds before time_from over which it eases in. Default 0."),
		blend_out: z.number().finite().min(0).max(2).optional().describe("Seconds after time_to over which it eases out. Default 0."),
	}),
] as const;
