import type { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { z } from "zod";
import { BridgeError } from "../../broker/protocol.js";
import { guideEssentials } from "../../guide.js";
import { fail, ok } from "../results.js";
import { studioSession, clipId } from "../schemas/common.js";
import { editBatch } from "../schemas/operations.js";
import type { StudioConnection } from "../studio.js";

// How much text one read may return, in bytes of JSON.
export const DEFAULT_READ_BYTES = 16 * 1024;
export const MAX_READ_BYTES = 64 * 1024;

const expectedRevision = z.string().describe("Use the revision returned by open_animation, then the latest revision from edit_animation or read_animation.");

/**
 * Cuts a read of a clip down to a number of bytes. Poses are dropped from the end first,
 * and a cursor says where the next read should carry on. If the summary alone is too
 * long, its lists of markers, keyframe times and contacts are shortened and marked as such.
 */
export function boundRead(result: Record<string, unknown>, offset: number, budget: number): Record<string, unknown> {
	const bounded: Record<string, unknown> = { ...result };
	delete bounded.next_offset;
	const size = () => Buffer.byteLength(JSON.stringify(bounded));
	// A keyframe clip's read lists poses; a curve clip's lists keys.
	const field = Array.isArray(result.keys) ? "keys" : "poses";
	const poses = Array.isArray(result[field]) ? (result[field] as unknown[]) : undefined;
	const counted = result[`${field}_total`];
	const total = typeof counted === "number" ? counted : (poses?.length ?? 0);
	const withPoses = (count: number) => {
		if (!poses) return;
		bounded[field] = poses.slice(0, count);
		if (offset + count < total) bounded.next_cursor = `${String(result.revision)}:${offset + count}`;
		else delete bounded.next_cursor;
	};
	withPoses(poses?.length ?? 0);
	if (poses && size() > budget) {
		// The largest number of poses that fits, and at least one so that a read always moves on.
		let low = 1;
		let high = poses.length;
		while (low < high) {
			const middle = Math.ceil((low + high) / 2);
			withPoses(middle);
			if (size() <= budget) low = middle;
			else high = middle - 1;
		}
		withPoses(low);
	}
	for (const list of ["markers", "keyframe_times", "contacts"]) {
		while (size() > budget && Array.isArray(bounded[list]) && (bounded[list] as unknown[]).length > 0) {
			const entries = bounded[list] as unknown[];
			bounded[list] = entries.slice(0, Math.floor(entries.length / 2));
			bounded[`${list}_truncated`] = true;
		}
	}
	return bounded;
}

export function registerClipTools(server: McpServer, { broker, call, updateNeeded }: StudioConnection): void {
	// Whether this adapter has pointed the agent to the guide yet.
	let guidePointed = false;
	let curveExampleShown = false;

	server.registerTool(
		"open_animation",
		{
			description:
				'Create a working copy to edit: blank, or copied from an existing clip. The source clip is never changed. A clip is either keyframes (KeyframeSequence: poses at keyframes, each stretch between two eased by one of a few fixed shapes) or curves (CurveAnimation: each joint channel its own curve through a few keys, with tangents, as in the Curve Editor). Curves are the better choice for motion that should flow: speed carries through a key instead of stopping or turning a corner at it, and a person can keep editing the result in the Animation Editor\'s Curve Editor. Studio plays a curve clip at 30 frames a second, going straight from frame to frame, so put keys on whole frames: multiples of 1/30 s (0.0333, 0.0667, 0.1, ...). Opening a keyframe clip with format "curves" converts it: the keys pass through every pose, with smooth tangents, so the motion between poses can differ. The first blank curve clip includes example.edit_animation with the clip ID and revision filled in. Pass it to edit_animation as is or replace just the operations.',
			inputSchema: {
				studio_session: studioSession,
				rig_id: z.string().describe("Which rig: a rig_id from get_workspace."),
				name: z.string().min(1).max(100).optional().describe('Name of the working copy, and the name it is saved under unless save_animation is given another. Default: the source\'s name, or "Untitled" for a blank clip.'),
				source: z
					.string()
					.max(110)
					.optional()
					.describe(
						'Omit for a blank clip. "selection" copies the clip selected in the Explorer. "saved:" followed by a name copies that saved clip of the rig, as listed by get_workspace.',
					),
				format: z
					.enum(["keyframes", "curves"])
					.optional()
					.describe('What the working copy is made of. Default: the source\'s format, or keyframes for a blank clip. A curve clip cannot be turned into keyframes.'),
			},
		},
		async ({ studio_session, ...params }, extra) => {
			const result = await call("open_animation", studio_session, params, extra.signal);
			const showExample = !curveExampleShown && params.format === "curves" && !params.source;
			if ((!guidePointed || showExample) && !result.isError && result.content[0]?.type === "text") {
				const payload = JSON.parse(result.content[0].text) as Record<string, unknown>;
				if (!guidePointed) {
					guidePointed = true;
					payload.guide = {
						essentials: guideEssentials(),
						more: 'That is the short version. get_guide has the full guide, which is how to make a clip that looks right, not only one that validates: topic "workflow" for the whole process; "moves" for timing and method, with a section for each kind of move (for example section "Run cycle" or "Strikes"); "rig" for which way joints turn; "review" for reading the pictures and fixing what they show. Read the workflow and the section for this move before editing, if you have not in this conversation.',
					};
				}
				if (showExample && typeof payload.clip_id === "string" && typeof payload.revision === "string") {
					curveExampleShown = true;
					const r6 = payload.rig_type === "R6";
					const arm = r6 ? "Right Arm" : "RightUpperArm";
					const clip = { studio_session, clip_id: payload.clip_id };
					payload.example = {
						edit_animation: {
							...clip,
							expected_revision: payload.revision,
							operations: [
								{ type: "set_properties", loop: false, priority: "Action" },
								{ type: "set_key", joint: arm, time: 0, rotation: [0, 0, 0] },
								{ type: "set_key", joint: arm, time: 0.4, rotation: r6 ? [0, 0, 60] : [60, 0, 10] },
								{ type: "auto_tangents" },
							],
						},
						previews: [
							{ ...clip, times: [0, 0.2, 0.4], views: ["right"], render: true },
							{ ...clip, samples: 13, track: [r6 ? arm : "RightHand"], views: ["right"], render: true },
						],
					};
				}
				result.content[0] = { type: "text", text: JSON.stringify(payload) };
			}
			return result;
		},
	);

	server.registerTool(
		"read_animation",
		{
			description:
				"Read a working copy. Returns a summary: format, duration, keyframe times, animated joints, markers, settings, revision, and a count of any content Keywright keeps but does not edit. For the joints listed, a keyframe clip returns poses and a curve clip returns keys: one per channel (rotation.x/y/z in degrees, position.x/y/z in studs) with interpolation and tangents in and out (per second). Only as many as fit are returned; when there are more, next_cursor says so, and passing it back as cursor returns the next part.",
			inputSchema: {
				studio_session: studioSession,
				clip_id: clipId,
				joints: z.array(z.string()).max(32).optional().describe("Joints whose poses to return. Default: none, only the summary."),
				time_from: z.number().finite().min(0).optional().describe("Only keyframes from this time, in seconds."),
				time_to: z.number().finite().min(0).optional().describe("Only keyframes up to this time, in seconds."),
				rotation_format: z.enum(["euler", "quaternion"]).optional().describe("How pose rotations are returned. Default: Euler angles in degrees, X, Y, Z order."),
				cursor: z.string().max(64).optional().describe("next_cursor from an earlier read of the same clip with the same joints and times. Returns the poses after it, without the summary."),
				max_bytes: z
					.number()
					.int()
					.min(1024)
					.max(MAX_READ_BYTES)
					.optional()
					.describe(`Most text to return, in bytes. Default ${DEFAULT_READ_BYTES}.`),
				hash: z
					.boolean()
					.optional()
					.describe("Include content_hash, a fingerprint of everything that affects how the clip plays. Two clips with the same fingerprint are the same apart from their names."),
			},
			annotations: { readOnlyHint: true },
		},
		async ({ studio_session, cursor, max_bytes, ...params }, extra) => {
			try {
				// A version notice goes in the same text, so it counts against the size asked for.
				const notice = await updateNeeded(studio_session);
				const noticeBytes = notice === undefined ? 0 : Buffer.byteLength(JSON.stringify({ update_needed: notice })) + 2;
				const budget = Math.max(512, (max_bytes ?? DEFAULT_READ_BYTES) - noticeBytes);
				const from = cursor === undefined ? undefined : /^(r\d+):(\d+)$/.exec(cursor);
				if (from === null) throw new BridgeError("INVALID_ARGUMENT", "cursor is not one that read_animation gave.", "Read again without a cursor.");
				const offset = from ? Number(from[2]) : 0;
				// No more poses are asked of Studio than could possibly fit.
				const request = { ...params, offset, limit: Math.max(1, Math.floor(budget / 80)), poses_only: from !== undefined };
				const result = (await (await broker()).request("read_animation", request, studio_session, undefined, extra.signal)) as Record<string, unknown>;
				if (from && result.revision !== from[1]) {
					throw new BridgeError("INVALID_ARGUMENT", "The clip has changed since this cursor was given.", "Read again without a cursor.");
				}
				return ok("read_animation", params, boundRead(result, offset, budget), notice);
			} catch (error) {
				return fail(error, await updateNeeded(studio_session));
			}
		},
	);

	server.registerTool(
		"edit_animation",
		{
			description:
				"Apply a batch of operations to a working copy atomically. Choose operations from inspect_rig's capabilities for the clip's format. A keyframe clip takes poses, easing, keyframes and smoothing; a curve clip takes keys, tangents, auto_tangents, add_offset, add_noise, aim, clear_floor, clear_keys, copy_pose, forget_contacts, mirror, nudge, overlap, pin, place_on_floor, pose_beat, reduce_keys, repin, restore_revision and reverse_time. Both take shift_time and scale_time (retiming), markers, the clip's settings and restore_source; each operation's description says which clips it is for. The operations apply in the order given, each to the clip as the ones before it leave it. The whole batch is tried first; if any operation cannot be done, nothing changes and the error names it by its place in the list, counting from 0: operations[2] is the third. Requires the current revision. One Studio undo reverts the whole batch. Only what an operation names is changed.",
			inputSchema: {
				studio_session: studioSession,
				clip_id: clipId,
				expected_revision: expectedRevision,
				operations: editBatch,
				validate: z
					.boolean()
					.optional()
					.describe("Also run validate_animation's checks, with its default limits, on the clip as the edit leaves it. The result then has validation: valid, the counts of each finding, and the first 10 findings. Saves a call after each edit."),
			},
		},
		async ({ studio_session, ...params }, extra) => call("edit_animation", studio_session, params, extra.signal),
	);

	server.registerTool(
		"validate_animation",
		{
			description:
				"Check a working copy. Errors mean the clip is not structurally sound and cannot be saved: a pose for a joint the rig lacks, two keyframes at one time, two poses for one joint in a keyframe, numbers that are not finite or out of range. Warnings are measurements to look at and never stop a save: a looping clip whose last keyframe does not match its first, a joint moving faster than a limit between two keyframes, a joint driven through forces, content that is kept but not understood. In a curve clip, contact with the floor is also measured at every frame, the floor being the rig's lowest point at rest: a part below it (BELOW_FLOOR; parts are measured as boxes of their size with the corners rounded, as an R15 part's mesh is, a classic R6 arm, leg or torso, a plain block, with square corners, and the lower legs, whose boxes reach down beside the ankle in a crouch, are left out), and, while a foot touches the floor (its lowest point no more than 0.4 of floor_studs above it), whether it moves across it, at whichever of its toe, heel and middle of the sole moves least, so a foot rolling over its toe or heel is not moving: fast at a frame (over 3 studs a second coming into it and going out of it) it scuffs (FOOT_SCUFF: a swinging foot that drags or a planted one that skates; each run of such frames is reported with its top speed), creeping for three frames or more it slides (FOOT_SLIDE). A hand, foot, the head or the hips that moves far further over one or two frames than in the frames either side pops (POP): a seam, as where a pin, a blend or place_on_floor begins or ends while the part moves; one that nearly stops for a single frame between fast steps the same way stalls (STALL): a hitch. A clip that doesn't loop and ends close to the pose it began in (every part within 0.25 studs) should end in it (END_NEAR_START, over 0.05 studs off) and at rest (END_MOVING, a part moving over 0.6 studs a second at the very end). A foot passing a little above the floor, as a swing does, touches nothing. In a looping clip made on the spot, where planted feet move back steadily, the floor is taken to move with them, at the most common step of the soles on it, and feet are judged against it: a planted foot is fine, and a swing that skims the floor just before landing is still a scuff. The pose itself is also checked at every frame of a curve clip: a knee or elbow bent the way it does not go, past its rest pose by over 15 degrees (BENT_BACKWARD), or bent to the side by over 35 (BENT_SIDEWAYS), on R15; a hand or forearm whose middle goes into the head or the torso, or a foot or shin into the other leg, by over 0.15 studs (THROUGH_BODY: passing through, not touching; raised upper arms beside the head, and knees drawn up to the chest, are left out); and a body held still, its middle and whatever is on the floor moving under 0.4 studs a second for 8 frames or more, with its weight (the middle of its parts' boxes, each weighed by its size) over 0.15 studs beyond the outline of what is on the floor (OFF_BALANCE). Each finding has a code, the joints and times, the measured value and the limit. At most 50 are listed, with counts of all of them. These are measurements, not a judgement of how the motion looks.",
			inputSchema: {
				studio_session: studioSession,
				clip_id: clipId,
				continuity: z.boolean().optional().describe("In Edit mode, sample playback at 30 fps for sharp reversals, isolated speed changes, possible joint flips and changes in velocity across a loop. continuity.restart compares the last pose with the first, even on a one-shot. It gives horizontal hip travel, the largest part displacement and the largest joint turn. Use restart.times or findings[].times with preview_animation. These observations leave errors and warnings unchanged."),
				thresholds: z
					.object({
						loop_rotation_degrees: z.number().positive().optional().describe("How far a looping clip's last keyframe may be from its first, per joint. Default 2."),
						loop_position_studs: z.number().positive().optional().describe("The same for position. Default 0.02."),
						speed_degrees_per_second: z.number().positive().optional().describe("How fast a joint may turn between two keyframes, in degrees a second. Default 2500: good fast motion (a sprint, a backflip) stays under it, a joint flipping between two frames goes far over."),
						speed_studs_per_second: z.number().positive().optional().describe("How fast a joint may move between two keyframes. Default 40."),
						floor_studs: z.number().positive().optional().describe("Curve clips: how far a part may go below the floor; a foot within 0.4 of this above it touches the floor. Default 0.1."),
						slide_studs: z.number().positive().optional().describe("Curve clips: how far a planted foot may slide. Default 0.1."),
					})
					.strict()
					.optional()
					.describe("Limits to use in place of the defaults."),
			},
			annotations: { readOnlyHint: true },
		},
		async ({ studio_session, ...params }, extra) => call("validate_animation", studio_session, params, extra.signal, params.continuity ? 60_000 : undefined),
	);

	server.registerTool(
		"save_animation",
		{
			description:
				"Save a copy of a working copy as a new clip for its rig, where Roblox's Animation Editor keeps that rig's clips, so that it can be loaded in the editor. The working copy stays open and unchanged. Nothing already saved is replaced: a name that is taken is refused. A clip with structural errors (see validate_animation) is refused; warnings never stop a save. One Studio undo removes the saved clip. With replace_source, nothing is saved: instead a person in Studio is asked whether the clip the working copy was opened from may be replaced by it, and the result says pending, approved or rejected. Call again with the same revision to see the outcome.",
			inputSchema: {
				studio_session: studioSession,
				clip_id: clipId,
				expected_revision: expectedRevision,
				name: z.string().min(1).max(100).optional().describe("Name for the saved clip. Default: the working copy's name."),
				replace_source: z
					.boolean()
					.optional()
					.describe(
						"Propose replacing the clip this working copy was opened from, in place of saving a new one. Only a person can approve it, in the Keywright panel. Refused with SOURCE_CHANGED if that clip has changed since the working copy was opened. A rejection stands for that revision.",
					),
			},
		},
		async ({ studio_session, ...params }, extra) => call("save_animation", studio_session, params, extra.signal),
	);

	server.registerTool(
		"discard_animation",
		{
			description:
				"Remove a working copy that is no longer needed. Saved clips are not affected. One Studio undo brings the working copy back.",
			inputSchema: {
				studio_session: studioSession,
				clip_id: clipId,
				expected_revision: expectedRevision,
			},
		},
		async ({ studio_session, ...params }, extra) => call("discard_animation", studio_session, params, extra.signal),
	);

	server.registerTool(
		"delete_saved_clip",
		{
			description:
				"Ask to delete one of a rig's saved clips, such as a test clip no longer wanted. Like replacing a clip, it only proposes: a person approves or rejects it in the Keywright panel in Studio, and nothing is deleted otherwise. Call again with the same name to see the outcome: deletion.status is pending, approved or rejected. It is refused if the clip changes before it is approved, and one Studio undo puts a deleted clip back. Ask the person before proposing it.",
			inputSchema: {
				studio_session: studioSession,
				rig_id: z.string().describe("Which rig: a rig_id from get_workspace."),
				name: z.string().min(1).max(100).describe("The saved clip's name, as get_workspace lists it."),
			},
			annotations: { readOnlyHint: false, destructiveHint: true },
		},
		async ({ studio_session, ...params }, extra) => call("delete_saved_clip", studio_session, params, extra.signal),
	);
}
