import type { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { z } from "zod";
import { ALONG, MAX_MEASURES, trackFor } from "../../render/measure.js";
import { MAX_TILE, MAX_VIEWS, MIN_TILE, STYLES, VIEWS } from "../../render/render.js";
import { studioSession, clipId, time } from "../schemas/common.js";
import type { StudioConnection } from "../studio.js";

const playbackSpeeds = {
	outgoing_speed: z.number().finite().positive().optional().describe("Playback multiplier for the outgoing clip after the cut. Default 1. The fade and sample offsets stay in real seconds."),
	incoming_speed: z.number().finite().positive().optional().describe("Playback multiplier for the incoming clip. Default 1. Its starting position is still in clip seconds."),
};

export function registerPreviewTool(server: McpServer, call: StudioConnection["call"]): void {
	server.registerTool(
		"preview_animation",
		{
			description:
				"Choose time for one pose, times for 2 to 8 poses, or samples for 9 to 48 evenly spaced measurements. Screenshots and placement checks require a single time. The clip is evaluated on a disposable copy of the rig; the rig itself and the camera are never moved. To see the pose, pass render: true: the result then includes a schematic picture drawn from the sampled joint positions, with each part as a box, the rig's left side blue and its right side orange, and a dark mark on the front of the head. It shows the pose, not the rig's real appearance, and is not a Studio screenshot. Studio screenshots (capture: true) are off by default and return capture.status \"unavailable\" with the reason.",
			inputSchema: {
				studio_session: studioSession,
				clip_id: clipId,
				time: z.number().finite().min(0).max(300).optional().describe("A single time to sample, in seconds."),
				times: z
					.array(z.number().finite().min(0).max(300))
					.min(2)
					.max(8)
					.optional()
					.describe(
						"Several times to sample in one call, in place of time (with interrupt, seconds after the interruption). With render, the picture is a filmstrip: one column for each time in the order given, one row for each view (at most two), all framed alike so that what moves can be seen. The result lists the frames in the same order.",
					),
				samples: z
					.number()
					.int()
					.min(9)
					.max(48)
					.optional()
					.describe(
						"In place of time or times: follow parts over the whole clip (or from sample_from to sample_to), at this many moments evenly spread. The parts are those in track, or the hands, feet, head and hips. The result has motion: for each part, how far it travels (path) and ends from where it began (net); how low its lowest point comes (lowest, measured as validate_animation does) and when (lowest_time); its top speed and when; when it starts and stops moving; holds, the stretches in between where it stands still; the largest change of speed from one moment to the next and when; and bow, how far its path strays from a straight line. Parts that all start and stop together move as one block; a large speed jump is a corner in the motion; no bow is a straight line. With render, the picture shows each part's path over the rig, a dot at every sample, beside a chart of each part's speed across the clip.",
					),
				sample_from: z
					.number()
					.finite()
					.min(0)
					.max(300)
					.optional()
					.describe("With samples: where to start following, in seconds. Default 0. Over a short stretch the samples come close together: 48 over 1.6 seconds is one every frame, which finds a one-frame jump where a pin or place_on_floor begins or ends."),
				sample_to: z.number().finite().min(0).max(300).optional().describe("With samples: where to stop following, in seconds. Default the clip's end."),
				render: z.boolean().optional().describe("Include a schematic picture of the pose, drawn from the sampled joint positions."),
				studio_view: z.enum(VIEWS).optional().describe("Open Keywright Poses in Studio with the rig's driven parts at time or up to four times. With compare_with, both clips share a scale. The second appears below for stills and alongside for playback. The window stays in Studio. Use render for a separate schematic image in the result. Omit samples."),
				studio_playback: z.boolean().optional().describe("With studio_view and exactly two increasing times, play and scrub up to 10 seconds in Studio. With compare_with both clips share a playhead. Use compare_times to align different ranges. Omit interrupt. Only the endpoints are returned."),
				views: z
					.array(z.enum(VIEWS))
					.min(1)
					.max(MAX_VIEWS)
					.optional()
					.describe('Directions to draw the pose from, side by side. Default ["three_quarter"]. "left" and "right" are the rig\'s own sides.'),
				render_size: z.number().int().min(MIN_TILE).max(MAX_TILE).optional().describe(`Height of each square view, from ${MIN_TILE} to ${MAX_TILE} pixels. Default 384.`),
				style: z
					.enum(STYLES)
					.optional()
					.describe(
						'How the picture draws the rig. "boxes" (default) draws every part as a box of its size: best for contact with the floor and for parts passing through each other. "slim" draws the arms and legs thin along their length, keeping the hands, feet, torso and head as boxes: best for reading limb angles, elbow and knee bends, and arm swings, which bulky boxes hide. "mannequin" fits a rounded R15 figure to the same pose for reviewing silhouettes and weight shifts.',
					),
				onion: z
					.boolean()
					.optional()
					.describe(
						"With times and render: draw the moments over each other in one picture for each view (at most two), the last solid and earlier ones fainter the earlier they are, instead of a filmstrip. Each part in track has its whole arm or leg drawn stronger and its path drawn through the frames, a dot at each numbered in the order of the times. Shows how a limb travels between poses: where an elbow turns round, whether a fist or foot moves in an arc. Pass a few neighbouring times, 3 to 7, and one or two tracked parts; slim style reads best.",
					),
				capture: z.boolean().optional().describe("Ask for a Studio screenshot. Off unless approved in Studio; see the tool description."),
				max_edge: z.number().int().min(64).max(1536).optional().describe("Longest edge of the screenshot in pixels. Default 768."),
				joints: z.array(z.string()).max(32).optional().describe("Joints to sample. Default: none."),
				compare_with: z
					.string()
					.max(120)
					.optional()
					.describe(
						'With times: also sample another clip of the same rig at the same times. "source" is the clip this working copy was opened from, "saved:" followed by a name is one of the rig\'s saved clips, "previous" is this working copy as it was before its last edit, and a revision such as "r7" is it at that revision (the last 8 before each edit are kept), anything else is the id of another working copy. The result gains compared: for each time, the largest distance in studs and turn in degrees between where the two clips put the rig\'s parts, and the part furthest apart. With render, the picture has this clip along the top row and the other along the bottom.',
					),
				interrupt: z
					.object({
						clip: z
							.string()
							.min(1)
							.max(120)
							.describe('The clip that interrupts this one, named as compare_with names one: "source", "saved:" and a saved clip\'s name, or a working copy\'s id. Same rig.'),
						at: z.number().finite().min(0).max(300).describe("When in this clip the other starts, in seconds: a jab's frame 6 is 0.2."),
						fade: z.number().finite().min(0).max(2).describe("Seconds over which this clip fades out and the other fades in: 3 frames is 0.1."),
						from: z.number().finite().min(0).max(300).optional().describe("Where in the other clip it starts, in seconds. Default 0."),
						...playbackSpeeds,
					})
					.optional()
					.describe(
						"With times: show this clip being interrupted by another, as a game does when a player blocks partway through a jab. Both clips are played by Roblox's animation engine on a disposable copy of the rig: this one from at, the other started with a fade while this one is stopped with the same fade, each advancing at its own playback speed. The fade uses elapsed seconds. Roblox blends the tracks using their weights and priorities. times are then seconds after the interruption (0, 0.033, 0.067, 0.1, 0.133 covers a 3-frame fade and a frame after). Each frame gains this_time and other_time, each clip's own time, and weights, each track's weight as the engine reports it; the result's interrupt gives both priorities. track, measure, render, style and onion work as with times alone: watch a wrist that cuts through the face or a planted foot that shifts during the blend, which each clip on its own would not show. Not with compare_with.",
					),
				compare_times: z
					.array(z.number().finite().min(0).max(300))
					.min(2)
					.max(8)
					.optional()
					.describe(
						"Requires times and compare_with. Give the other clip's own times, one for each of times, in the same order, for when a move has been retimed. Each column then pairs this clip at a time in times with the other clip at its time here: an impact on frame 11 now with an impact on frame 8 before. To line clips up by a marker, read both clips' marker times with read_animation and pass them. The bottom row is labelled with these times, and each entry of compared gains other_time.",
					),
				track: z
					.array(z.string())
					.max(15)
					.optional()
					.describe(
						"Parts whose place in the rig to report as numbers, for example LeftFoot and RightFoot. Each gets position (x toward the rig's right, y up, z toward its back; forward is negative z), in studs from the root part; lowest, the height of its lowest point, measured as validate_animation does: a box of the part's size with its corners rounded; and facing, which way its front faces across the floor, in degrees from the rig's forward, positive toward its left (as a +Y turn of the hips). With times, each frame after the first also has velocity (studs per second along x, y, z, measured from the time listed before it, which may be many frames earlier: for a part's speed at a moment, list neighbouring frames or use samples) and speed, and the result has ranges: for each part, the least, greatest and difference of x, y, z and lowest over the frames. A foot that is planted keeps the same lowest; in a cycle made on the spot it moves steadily backward while planted.",
					),
				measure: z
					.array(
						z.object({
							part: z.string().min(1).max(64).describe("The part measured, for example RightHand."),
							relative_to: z.string().min(1).max(64).optional().describe("The part it is measured from, for example Head. Default: the root part."),
							along: z
								.enum(ALONG)
								.describe('"forward" (toward where the rig faces at rest), "up" or "right" (the rig\'s right), each in the rig\'s own directions; "distance", the straight-line distance; or "facing", how far the part is turned about the vertical from where the other part faces (or from the rig\'s forward), in degrees, positive toward the rig\'s left, counting on past 180 through a spin (taken in time order, the nearer way round from the moment before: sample a spin at least every half turn).'),
						}),
					)
					.min(1)
					.max(MAX_MEASURES)
					.optional()
					.describe(
						"Measure one part from another, or from the root part, along one of the rig's directions, at every time sampled (with time, times or samples). The parts are tracked for you. The result has measured: for each measurement, values (time and studs at each moment, or degrees for facing), least and greatest (each with its time), and change, the difference between them. Examples: how far a fist reaches past the head at impact ({part: \"RightHand\", relative_to: \"Head\", along: \"forward\"}, with the impact's time among times); how low the hips sink after a foot lands and when they are lowest ({part: \"LowerTorso\", along: \"up\"}); how far a planted foot drifts ({part: \"LeftFoot\", along: \"forward\"} over its stance); how far the hips have turned over at a kick's impact ({part: \"LowerTorso\", along: \"facing\"}), or a pivoting foot against them ({part: \"LeftFoot\", relative_to: \"LowerTorso\", along: \"facing\"}). To read a value at a marker, include the marker's time in times.",
					),
				check_placement: z
					.boolean()
					.optional()
					.describe(
						"A check on Studio itself, not needed for animating. Also compare where Studio put each part of the disposable copy with where the joint transforms say it should be. The result then includes placement: the number of parts compared, the largest difference in studs and in degrees, and the part it was on.",
					),
			},
			annotations: { readOnlyHint: true },
		},
		async ({ studio_session, ...params }, extra) => {
			// The plugin is asked to track the parts measured, as well as any named. The
			// result is shaped by what was asked: only the named parts get onion-skin paths.
			const sent = params.measure
				? { ...params, track: trackFor(params.measure, params.track), ...(params.samples && !params.track ? { include_defaults: true } : {}) }
				: params;
			return call("preview_animation", studio_session, sent, extra.signal, 60_000, params);
		},
	);
	server.registerTool(
		"scan_transition",
		{
			description:
				"Check where either foot sinks below the rest floor when another clip interrupts this one. Studio plays the blend at each 30 fps start before the end pose, sampling through the fade and one frame beyond it. minimum_clearance lists the lowest signed clearance in studs for each start from frame_from onward. below_floor_frames lists starts that exceed the tolerance. worst gives the deepest penetration, its foot, start frame and offset_frame after the cut. To inspect it, use preview_animation with interrupt.at set to worst.frame divided by 30 and interrupt.from set to worst.from. If next_frame is present, continue with that frame_from.",
			inputSchema: {
				studio_session: studioSession,
				clip_id: clipId,
				into: z.string().min(1).max(120).describe('Incoming clip on the same rig. Give a working copy id, "saved:" followed by a name, "source", "previous" or a revision such as "r7".'),
				fade: z.number().finite().min(0).max(2).describe("Fade duration in seconds. A three-frame fade takes 0.1 seconds."),
				from: time("Fixed start time in the incoming clip, in seconds. Default 0.").optional(),
				...playbackSpeeds,
				movement_speed: z.number().finite().nonnegative().optional().describe("Check foot sliding at this forward speed in studs per second. Use 0 for a stationary character. slide.contact_frames lists starts with at least three consecutive samples on the floor. slide.frames lists starts exceeding slide_studs. For steady forward loops, slide.outgoing and slide.incoming can suggest a playback multiplier. Replay slide.worst with its at, from and times, keeping the same fade and playback speeds."),
				movement_speed_to: z.number().finite().nonnegative().optional().describe("With movement_speed, change forward speed linearly to this many studs per second over the fade, then hold it. Omit for constant speed."),
				support_foot: z.enum(["LeftFoot", "RightFoot"]).optional().describe("With movement_speed, require this foot to stay down from the cut through the last sample, including the frame after the fade. Requires at least three contact samples. For an airborne start, set support_by_frame. See slide.starts_with_support and, for frame scans, slide.support_frames or compact support_ranges. Timing recommendations also check both feet for sliding and floor depth."),
				support_by_frame: z.number().int().nonnegative().optional().describe("Latest first contact for support_foot, in elapsed frames after the cut at 30 fps. Default 0. The foot must stay down from its first touch through the last sample. For example, use 3 to let a running stop begin up to three frames before landing."),
				samples_per_frame: z.number().int().min(1).max(4).optional().describe("Check between frames for brief slides or dips. Default 1. Use 4 for 120 samples per second. Start frames, landing deadlines and fade searches stay at 30 fps. worst.offset_frame can be fractional. Higher rates fit fewer starts on each page."),
				slide_studs: z.number().finite().positive().optional().describe("With movement_speed, allowed travel of a planted sole relative to the floor in studs. Default 0.1."),
				handoff: z.boolean().optional().describe("For a one-shot returning to idle, start one fade before the final key. Measure horizontal hip displacement, the largest hip step and foot clearance. Follow the outgoing weight for up to half a second past the key. If handoff.released is false, the measurement ends mid-blend. Replay with handoff.at and handoff.times. Omit match_phase and the frame range."),
				match_phase: z.boolean().optional().describe("For two loops, start the incoming clip at the same fraction of its cycle as the outgoing clip. Useful for walks and runs with the same foot leading. Omit from when matching phase."),
				entry_search_frames: z.number().int().min(1).max(7).optional().describe("For two loops, try nearby incoming frames within this distance of the matched phase, wrapping at the end. Use 2 to start. Requires movement_speed and a positive fade. Implies match_phase. Omit from and handoff. The scan still measures the matched phase. entry_search.recommendations gives the nearest alternative with sustained contact within both floor and slide limits for each failing start where one exists. Replay its at, from, fade and times with the same playback speeds. Follow next_frame for more starts."),
				fade_search_frames: z.number().int().min(1).max(5).optional().describe("From a loop, try whole-frame fades within this many frames of the requested fade at 30 fps. Requires movement_speed and a positive fade. For a one-shot destination, keep a fixed entry and skip fades too long for the remaining clip. Between loops, combine with entry_search_frames to vary the entry too. For failing starts, entry_search.recommendations minimizes the combined change in fade and entry time. Replay its at, from, fade and times. Reduce the search distances if one start exceeds 60 blends or 1,024 samples."),
				compact: z.boolean().optional().describe("Group starts into inclusive [first, last] pairs in below_floor_ranges and, for slide checks, slide.contact_ranges and slide.ranges. For preview_animation use worst.at and worst.from in interrupt and pass worst.times as times."),
				frame_from: z.number().int().min(0).optional().describe("First source frame to check, counting from 0."),
				frame_to: z.number().int().min(0).optional().describe("Last source frame to check, inclusive. Defaults to the last frame before the end pose."),
				floor_studs: z.number().finite().positive().optional().describe("Allowed depth below the floor, in studs. Default 0.1."),
			},
			annotations: { readOnlyHint: true },
		},
		async ({ studio_session, ...params }, extra) => call("scan_transition", studio_session, params, extra.signal, 60_000),
	);
}
