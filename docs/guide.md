# Guide

How to get good animations out of Keywright, and what the agent can do. To install it, see the [README](../README.md#quick-start).

## Your rig

Use an **R6** or **R15** character under Workspace with a `Humanoid` and the standard joints for its rig type. A dummy from **Rig Builder** on Studio’s **Avatar** tab works well. Keywright names each joint after the part it moves. On R6 the names are `Torso`, `Head`, `Left Arm`, `Right Arm`, `Left Leg` and `Right Leg`. Use the joint axes reported by `inspect_rig` when posing the limbs.

To animate an extra part, connect it to a standard body part with a `Motor6D`. For a tail on R15, set `Part0` to `LowerTorso` and `Part1` to a part named `Tail`. Add a boolean attribute called `KeywrightJoint` to the motor and set it to true. The joint list should now include `Tail`. Use that name to key the tail in a curve or keyframe clip. See [rig limits](limitations.md#rigs).

Check `inspect_rig` before choosing an edit. Its `capabilities` list the operations for curve and keyframe clips separately. For example, on R6 you can key a leg directly. Pinning a foot requires R15. If a mirror would be inaccurate, `mirror_reason` identifies the mismatch. On a rig with extra parts, `additional_joints` lists their names and `body_only` lists the operations limited to standard joints.

## Making an animation

Ask your AI app for what you want, for example:

> Using Keywright, make a 1-second looping walk cycle for the rig in my place and save it as "Walk".

The agent will usually:

1. look at the place and your rig;
2. open a **working copy**, a draft clip that isn't saved anywhere yet;
3. build the motion in batches of edits;
4. look at pictures of poses, and check the clip for problems such as feet sliding or sinking into the floor;
5. save it as a new clip.

To see the result, select the rig, open the **Animation Editor**, and load the saved clip. Close the Animation Editor while the agent works: while it plays a clip, Studio can refuse the agent's changes. One Studio undo (**Ctrl+Z**) reverts any single batch of edits or a save.

### Tips

- **Be specific:** the length, whether it loops, the mood ("a tired walk", "a quick, snappy wave"), and anything that must stay still.
- **Ask for changes in plain words,** such as "the arms swing too much" or "make the landing heavier". The agent edits its working copy and saves the result under a new name.
- **Replacing a clip needs you.** Saving never overwrites a clip. When the agent asks to replace one, the panel shows **Replace the clip** and **Keep the clip as it is**, and nothing changes until you choose.

## Watching the agent work

In the Keywright panel, the **Live view**'s eye button shows the clip the agent opened or changed most recently, and reloads it moments after every change. When several clips are open, pick a tab to stay on that clip while the others change. Choose **Latest** to follow edits again. Each tab keeps its own unsent note.

- **Whether it's done:** a dot above the view pulses amber while the agent is at work on the clip, stays amber for a draft it has left without saving, and turns green once the version showing has been saved. A clip isn't the final version until it's saved, so a rough first pass isn't mistaken for the result.
- **What each edit changed:** the line under the dot names the last edit, how long ago it was, its operations and the parts it changed, and those parts light up orange for a moment on the rig.
- **Looking closely:** a clip plays once and stops on its last frame; play it again, or turn on the repeat button to loop it, as for a walk or a run. The speed button steps through 1×, 0.5× and 0.25×, and pressing or dragging on the bar under the view stops at a moment; the bar marks the clip's keys when there aren't too many.
- **The camera:** drag on the view to turn it, scroll to zoom, or pick Side, Front or Three-quarter. It follows a clip that travels, over a floor with a grid and a mark where the clip starts. The box button plays it on a copy of the rig in the place instead. The view fills the room the panel has, from a narrow column to a large window.
- **Notes to the agent:** stop at a moment, write what you see ("the arm is too stiff here") and press the send button. The note travels with the next successful action on that working copy. It keeps the time and revision you saw. If work has stopped, ask for the notes on that clip. The workspace lists a pending count, and reading the clip collects its notes.

Nothing of the live view is saved with the place.

### Comparing poses in Studio

Use `studio_view` in `preview_animation` to open **Keywright Poses**. Pick a direction such as `front`, `right` or `three_quarter` and give one time or up to four times in seconds. For example, `times: [0, 0.2, 0.4]` with `compare_with: "previous"` puts the last revision underneath the current one. The two rows share a camera angle and scale. Close the window to remove its copies of the parts.

To see the motion between two poses, set `studio_playback: true` and give a start and end time up to ten seconds apart. The window opens paused. Press **Play** or drag the bar to move both clips together. **Loop** repeats the range. Press the speed button to step through half speed, quarter speed and normal speed.

For example, compare a one-second walk with a shorter run using `times: [0, 1]`, `compare_with: "saved:Run"` and `compare_times: [0, 0.7]`. Halfway through, the walk is at 0.5 seconds and the run is at 0.35. Leave out `compare_times` to use the same clock for both clips. Whichever clip finishes first holds its final pose. The window shows a snapshot of each clip. Preview again after editing to see the changes.

## What the agent sees

The agent can't watch the animation play. It samples the clip at exact times and gets back where every joint and part is, and it can ask for a **pose picture**: the rig drawn from those positions, each part as a box, the left side blue, the right side orange, and a mark on the front of the head. A picture can be a filmstrip of several moments, or compare the clip with another one. It shows the pose, not your rig's real look, and it isn't a Studio screenshot.

## Two kinds of clip

Roblox stores animations in one of two forms, and Keywright edits both:

- **Keyframe clips** (`KeyframeSequence`): full poses at chosen moments, with fixed easing shapes between them. This is the Animation Editor's usual form.
- **Curve clips** (`CurveAnimation`): each joint has its own smooth curves, as in the Animation Editor's Curve Editor. Speed carries through a key instead of stopping at it, so curves suit motion that should flow, like walks and idles. Studio plays them at 30 frames a second, so keys belong on whole frames.

A keyframe clip can be converted to curves, but not the other way round.

## Edits

`edit_animation` takes a batch of operations, applied in order. If any one can't be done, nothing changes. Besides setting poses and keys, there are operations that work with the body as a whole:

| For | Operations |
|---|---|
| Poses and keys | `set_pose`, `offset_pose`, `remove_pose`, `set_easing`, `add_keyframe`, `move_keyframe`, `duplicate_keyframe`, `remove_keyframe`, `set_key`, `set_keys`, `remove_key`, `set_tangent`, `auto_tangents`, `clear_keys`, `copy_pose` |
| Timing | `shift_time` (which can also move a loop's starting point), `scale_time`, `reverse_time`, `reduce_keys` |
| Feet and hands | `pin` (keep a foot or hand planted, with heel and toe roll), `place_on_floor`, `clear_floor` |
| Body motion | `pose_beat` (shift weight, reach and look at a named frame), `mirror` (copy one side onto the other, optionally half a cycle later), `aim` (turn the head or another joint toward a point), `overlap` (let a limb trail behind and settle), `add_offset`, `add_noise`, `smooth_motion` |
| Clip settings | `set_properties` (name, looping, priority), `set_marker`, `remove_marker`, `restore_source`, `restore_revision` (bring back an earlier revision, whole or only some joints' keys) |

In a looping clip, an edit whose time range touches the end also changes the start, so the loop stays seamless. Each operation, with every argument, is in the [tool reference](tools.md#operations).

### Keying several frames

On a curve clip, use `set_keys` once per joint to block a motion. For example, this turns the head over 12 frames, holds for six, then returns to rest.

```json
{
  "type": "set_keys",
  "joint": "Head",
  "keys": [
    { "frame": 0, "rotation": [0, 0, 0] },
    { "frame": 12, "rotation": [0, 25, 0], "interpolation": "Constant" },
    { "frame": 18, "rotation": [0, 25, 0] },
    { "frame": 30, "rotation": [0, 0, 0] }
  ]
}
```

List frames in increasing order, counting from zero at 30 fps. To move and turn the hips at the same frame, put `position` and `rotation` in the same entry. Existing keys between those frames stay in place. For a single change at a time in seconds, use `set_key`.

### Weight and timing

For a reach, start with the weight slightly back. At the next `pose_beat`, choose the front foot as `support_foot` and set `support_weight` to `0.5`. The hips move halfway from their current position toward that foot. Leave out `support_weight` for a full shift. The feet keep their positions at the beat. Use `pin` across the surrounding frames for a longer plant.

Let the hand finish a few frames after the hips. Check the approach and recovery from the side. During a quick reach, try a small follow-through in the chest as the arm slows. Give the hips time to settle before returning the hand to rest.

### Bracing on a hand

For a hand that takes the weight as a character gets up, use `pin` with `on_floor` set to `true` and the default full hold. Start without a `pole`. Keywright can swing the elbow around the line from shoulder to wrist while keeping the palm in place. It checks the upper arm and forearm against the floor and looks for a smooth path into and out of the brace.

If the elbow needs to point a particular way, give a `pole`. That direction takes priority during the hold. Allow time in `blend_in` and `blend_out` to reach it and release it. Preview the arm from the side and check `validate_animation` with `continuity` after reducing keys. If the arm still dips, try moving the hand closer to the body or changing the shoulder pose.

## Checks

`validate_animation` reports two kinds of finding. **Errors** mean the clip can't be saved, such as a pose for a joint the rig doesn't have. **Warnings** are measurements to look at, and never stop a save: a loop that doesn't close, a joint turning faster than a limit, a foot sliding or sinking into the floor, an elbow bent the wrong way, a hand passing through the head, a still pose with its weight beyond its feet. They are measurements, not taste: a fast punch can be meant. Every code is explained in [Errors and findings](errors.md).

### Motion continuity

A loop can end in exactly the right pose and still hitch on the next step. In Edit mode, set `continuity` to `true` on [`validate_animation`](tools.md#validate_animation) to sample either kind of clip in Studio at 30 fps. For loops, `continuity.seam` gives the largest changes in linear and angular velocity across the join. An abrupt change stands out when the neighbouring frames move more evenly.

When the end pose matches the start, the scan also looks across the join for reversals, speed changes and joint flips. If a hand reverses on frame zero, its replay starts just before the end of the clip. Pass the finding’s `times` to `preview_animation` in the order shown to see the hand swing into and out of the turn.

If a clip jumps when you press repeat, check `continuity.restart`. It compares the last pose with the first even for a one-shot. Use `restart.times` with `preview_animation` to see those poses side by side. The result gives the horizontal distance between the two hip positions in `hip_displacement_xz`, the part that moves furthest in `position` (studs) and the joint that turns most in `rotation` (degrees).

For a fall that should finish where it started, plan the hip travel before pinning the hands and feet. Bring the feet back to their starting points and facings as they plant for the rise. Check the impact separately. A `snap_at` on the hips stops horizontal motion as well as the drop. Try ordinary `auto_tangents` first if the body should slide into the landing.

Each entry in `continuity.findings` gives the part, frame and `times` to replay with `preview_animation`. Watch the hand before and after a swing changes direction, for example. A sharp reversal can look right at the point of impact. These [observations](errors.md#motion-continuity) leave the error and warning counts unchanged.

### Transitions

To check the return from a fall to idle, set `handoff` to `true` on [`scan_transition`](tools.md#scan_transition). Give the fall as `clip_id`, the idle as `into` and the fade in seconds. At normal speed a five-frame fade starts five frames before the fall ends. At twice the speed it starts ten frames before the end. Leave out the frame range and `match_phase`.

Set `outgoing_speed` and `incoming_speed` on the scan and use the same values in `preview_animation` under `interrupt`. Both are positive playback multipliers and default to 1. The starting positions `at` and `from` are in each clip’s own seconds. The fade and the times you sample after the cut are in elapsed seconds.

Look at `handoff.hip_displacement_xz` for horizontal travel and `max_hip_step` for the largest single step in any direction, both in studs. A longer fade can reduce the size of each step while still pulling the character back just as far. To replay the largest step, use `handoff.at` as `interrupt.at`, keep the incoming clip, fade and `from` unchanged, and pass `handoff.times` as `times`.

Studio can keep blending past the last key even with a zero fade. `measured_until` gives the offset in seconds from the cut to the first sample at or after the requested fade with at most 0.001 outgoing weight. If `released` is false, the track still had weight at the last sample and the displacement covers only the observed interval. The scan checks foot clearance and hip steps for one more frame when available.

#### Idle and jump

For a one-shot jump on the spot, check both directions with `movement_speed: 0`. Scan from the idle into the start of the jump, following `next_frame` through the whole idle loop. You can try `fade_search_frames` on the way into the jump. Then swap the clips and set `handoff: true` to check the jump’s return to idle. Leave out both searches on the return. Phase matching and entry searches need two loops.

If the game can interrupt the landing, scan the jump into idle again without `handoff`. Set `frame_from` to the frame before touchdown and `frame_to` to the last frame the game can interrupt. Check `slide.starts_with_contact` before judging the slide count. A cut in midair can have zero slides because neither foot stayed down long enough to measure. Preview the landing to check that the hips keep dropping as the knees bend.

If the feet slide even though each clip holds them still, compare the idle stance with the jump’s first and last poses. On a copy, try matching the foot positions. Check the toe angles and the gap between the heels, especially if the same idle also leads into a walk or run.

### Interruptions

Two clips can pass their own checks and still put a foot through the floor as they blend. Use [`scan_transition`](tools.md#scan_transition) with the outgoing working copy as `clip_id`, the incoming clip as `into` and the fade in seconds. A three-frame fade at 30 fps takes 0.1 seconds. The scan tries each starting frame before the end pose and samples both feet through the fade and one frame beyond it. For longer clips, continue with `frame_from` set to `next_frame` until that field disappears.

For a shorter report use `compact: true`. Each pair in `below_floor_ranges` covers the first through the last affected start frame, inclusive. If `worst` is present, use its `at` and `from` in `interrupt`, keep the same incoming clip and fade, and pass `worst.times` as `times` to inspect the dip and its neighbouring frames.

For a fast landing, try `samples_per_frame: 4`. The scan checks the blend at 120 Hz, so it can catch a foot that touches down and slides between frames. Values from 1 to 4 change the spacing of the samples. Start frames, fade lengths and landing deadlines still use 30 fps. A higher rate can give a fractional `worst.offset_frame` and fewer starts per page. Compare hip steps at the same rate because each step spans two adjacent samples.

In the full report, `below_floor_frames` lists starts where either foot goes more than 0.1 studs below the rig’s rest floor. To see the deepest dip in `preview_animation`, set `interrupt.at` to `worst.frame / 30`, `interrupt.from` to `worst.from` and include `worst.offset_frame / 30` in `times`. Keep the same incoming clip and fade.

For a walk and run that lead with the same foot, try `match_phase` in place of `from`. Halfway through the walk, the run starts halfway through its own stride. This changes the preview only. The game has to start the run at the corresponding time to get the same blend. Before raising the hips to fix a dip, check the run on its own. Lifting the whole body can pull a planted foot off the floor.

### Sliding feet

Give `scan_transition` the character’s forward speed in studs per second. Use `movement_speed: 0` for a stationary character. This example plays the walk at 1.25× and the run at 1× while the character accelerates from 3.33 to 8.7 studs per second over a 0.2 second fade.

```json
{
  "clip_id": "clip_1",
  "into": "saved:Run",
  "fade": 0.2,
  "match_phase": true,
  "outgoing_speed": 1.25,
  "incoming_speed": 1,
  "movement_speed": 3.33,
  "movement_speed_to": 8.7
}
```

The scan assumes straight travel along the rig’s forward axis on a flat floor. Speed changes linearly through the fade and holds steady afterwards. Omit `movement_speed_to` for constant speed. The scan measures how far the toe, heel and centre of the sole move relative to the floor and uses the point that moves least over the whole plant. This lets the heel rise while the toe stays planted.

Compare `slide.starts_with_slide` with `slide.starts_with_contact`. A foot needs at least three consecutive samples near the floor to count. A start with no such contact tells you nothing about sliding. In a frame scan, `slide.contact_frames` lists measurable starts and `slide.frames` lists those exceeding `slide_studs` (0.1 by default). With `compact`, use `slide.contact_ranges` and `slide.ranges`. Replay `slide.worst` with its `at`, `from` and `times`, keeping the same fade and playback speeds.

For a steady forward loop, `slide.outgoing` or `slide.incoming` can give the speed in studs per second at 1× and a `recommended_speed` for the movement you specified. Each estimate uses the clip on its own. Try the suggested multipliers in another scan. Even when each stride matches the ground, the two poses can put the supporting foot in different places.

#### Stopping on a planted foot

When a run blends straight into idle, the front foot can slip as the back foot comes down. Try a one-shot stop that holds the front foot in place and brings the back foot into the idle stance. This example slows the outgoing run to half speed at the cut and brings the character to rest over six frames.

```json
{
  "clip_id": "clip_1",
  "into": "saved:Stop left",
  "fade": 0.2,
  "outgoing_speed": 0.5,
  "movement_speed": 8.7,
  "movement_speed_to": 0,
  "support_foot": "LeftFoot",
  "fade_search_frames": 1
}
```

With `support_foot` set to `LeftFoot` or `RightFoot`, `slide.starts_with_support` counts starts where that foot stays near the floor from the cut through the last sample, including the frame after the fade. This takes at least three samples. Check `slide.support_frames` or `slide.support_ranges` in compact mode. A foot can stay down and still slide. Exclude starts flagged for sliding or dipping on either foot. Timing recommendations apply all three checks.

Repeat with the other foot and its stop clip. If the game waits for the next passing start, measure how long that wait can be. Check the end of each stop with `handoff: true` into idle at `movement_speed: 0`.

#### Braking as soon as the player lets go

Keep the stride frame where the player asked to stop. Begin slowing forward travel there. Choose a stop based on which foot is carrying the weight and where it is relative to the hips.

- If the supporting foot is ahead, hold it while the other foot comes alongside.
- If it has passed behind the hips, keep it back while the free foot lands under the body. Let the rear foot lift and take a short step into idle.
- If both feet are airborne, allow time for the leading foot to land. For a left foot expected to land within three frames, set `support_foot: "LeftFoot"` and `support_by_frame: 3`.

The deadline counts elapsed frames at 30 fps from the cut, independent of playback speed. Frame zero is the cut itself and is the default. A foot that touches down early must stay down from that first touch. The scan still needs three consecutive samples of contact and checks both feet for sliding and dips throughout the blend.

Try a longer fade when the next footfall is farther away. If the rear foot comes down too soon, lower `incoming_speed` during the fade. Preview the rest of the step through the return to idle. Measure the distance to rest as well as the drift of each foot. A stop can start immediately and still carry the character too far.

### Finding an entry frame and fade length

If the game can choose where to start the incoming loop, try `entry_search_frames: 2` on a scan with two loops, a positive fade and `movement_speed`. The search matches the stride phase first. Leave out `from` and `handoff`.

```json
{
  "clip_id": "clip_1",
  "into": "saved:Run",
  "fade": 0.166666667,
  "movement_speed": 2.666,
  "movement_speed_to": 8.7,
  "entry_search_frames": 2,
  "fade_search_frames": 1
}
```

The floor and slide reports still describe the requested timing. If a foot stays near the floor for at least three samples and neither foot exceeds the floor or slide limit, the scan keeps that timing. Otherwise it tries nearby whole incoming frames within the requested distance (1–7 frames at 30 fps), wrapping across the loop boundary.

The example also tries four- and six-frame fades around the requested five frames. Set `fade_search_frames` to a distance of 1–5 frames. Alternative fades last 1–60 whole frames. With `movement_speed_to`, the change in ground speed lasts as long as each fade. Both searches need a looping source, a positive fade and `movement_speed`.

To keep a fixed incoming time, use `fade_search_frames` with `from` and omit `entry_search_frames` and `match_phase`. The incoming clip can then be a one-shot. Leave room at its playback speed for the requested fade and one more frame. The scan skips longer alternatives that would run past the end.

The scan adds the change in fade length to the time it takes the incoming clip to cover the shift in entry position at its playback speed. It tries the smallest total change first. Ties favour a smaller entry shift, then a longer fade, then the lower incoming frame number.

Each item in `entry_search.recommendations` identifies the outgoing `frame`. When the entry changes, `entry_frame` gives the new incoming frame. For example, on a 30-frame walk blending into a 21-frame run, walk frame 20 matches run frame 14. If the scan suggests frame 12, start the run at 0.4 seconds. To replay a suggestion, use its `at`, `from` and `fade` in `interrupt` and its `times` in `preview_animation`. Keep the playback speeds. Compare `drift_studs` with `matched_drift_studs`, which is absent if there was no sustained contact at the requested timing.

The counts in `entry_search` separate starts that passed at the original timing, starts with an alternative and starts still unresolved. Check `unresolved_frames` or, in compact mode, `unresolved_ranges`. Each page allows 60 Studio blends and 1,024 samples. Continue with `frame_from` set to `next_frame` until the scan returns no next frame. If one start alone exceeds either limit, reduce a search distance. Watch the arms and hips as well as the feet before adopting a wider change.

If the game always starts the incoming loop at frame zero, try several fixed values of `from` in the scan. Look for a point in the stride where the supporting foot is close to the hips. To make that pose the start of a curve clip, use `shift_time` over the whole loop with `wrap: true` and the negative of the chosen time as `offset`. Scan both directions again with `from: 0` at the fade lengths the game uses.

If the feet still reach too far apart during a blend, try shortening the step with [`nudge`](tools.md#nudge). This example moves the front foot back 0.14 studs as the heel lands, then moves it forward 0.19 studs relative to its original path as the toe leaves the floor. The foot keeps its roll. The change takes 0.5 seconds, so the foot travels back 0.66 studs per second more slowly. Check that its speed while planted still matches the character’s movement.

```json
{
  "type": "nudge",
  "part": "LeftFoot",
  "time_from": 0,
  "time_to": 0.5,
  "offset": [0, 0, 0.14],
  "offset_to": [0, 0, -0.19],
  "blend_in": 0.2,
  "blend_out": 0.2
}
```

If a planted foot moves during the blend, check where the two poses put it. In a curve clip, `pin` can take its target from the other clip. For a kick that returns to a saved idle, this keeps the support toe over the same point as the idle while the leg turns.

```json
{
  "type": "pin",
  "part": "LeftFoot",
  "time_from": 0,
  "time_to": 1.2,
  "from_clip": "saved:Idle",
  "at": 0,
  "pivot": "toe",
  "on_floor": true,
  "swivel": true
}
```

Set the range to the time the foot is planted in the kick. `at` picks a pose in the idle and defaults to zero. The pin remembers that contact, so `repin` still works after the other clip changes or closes. To use a revised idle, apply the pin again. Scan the blend after editing. The foot can still move between matching poses as the joints turn.

If the kicking foot scuffs the floor as it lands, try `"blend_in": 0.2` and `"match_velocity": true` on its pin. At 30 fps, that gives the foot six frames to slow from the swing to a stop. For a moving floor, the foot settles into the speed and direction of `travel`. Use `blend_out` for the lift back into the swing. Preview the arc and shorten the blend if the foot overshoots.

## Updating

```sh
npx -y keywright@latest update
```

It installs the newest plugin and tells you what's left: reconnect Keywright in your AI app, for example with `/mcp` in Claude Code, so that it starts the new adapter. The old broker is replaced the next time it's needed. With the downloaded files instead, download `keywright.mjs` and `Keywright.rbxm` from the [latest release](https://github.com/Barenton/keywright/releases/latest) over the old ones, and run `node keywright.mjs update` in their folder.

You don't have to watch for releases: once a day Keywright checks whether a newer one is out, and your AI app mentions it. To turn that check off, set `KEYWRIGHT_NO_UPDATE_CHECK=1` in the app's settings for Keywright; [Security](security.md) says what it sends.

The plugin and the adapter share one version number. The panel shows the plugin's at the bottom, and `npx -y keywright@latest version` prints the adapter's. If they differ, the agent is told to ask you to update the older one.
