# Changelog

What changed in each release of Keywright. The plugin and the adapter are released together under one version number. Before 1.0, a new minor version (0.2, 0.3, ...) may change how things work; a new patch version (0.2.1) only fixes things. New features always come in a new minor version, even when nothing else changes. A change that needs something done after upgrading is marked **Breaking**.

## [Unreleased]

- Use every body operation on R6 rigs: `aim`, `overlap`, `place_on_floor`, `clear_floor`, `pin`, `repin`, `forget_contacts`, `nudge` and `pose_beat`. An R6 arm or leg is held by its end and turned at the shoulder or hip, and `clear_floor` lifts it by turning it there. `pose_beat` with `support_foot` tilts the R6 torso so both legs stay where they stand.
- Measure classic R6 arms, legs and torso as square-cornered blocks, as Studio draws them. A tilted R6 limb went further into the floor than `BELOW_FLOOR` reported.
- `validate_animation` now checks the pose itself in curve clips: knees and elbows bent the wrong way or to the side (`BENT_BACKWARD`, `BENT_SIDEWAYS`), a hand in the head or a leg through the other leg (`THROUGH_BODY`), and a body held still with its weight beyond its feet (`OFF_BALANCE`).
- Set `samples_per_frame` in `scan_transition` to catch short slides and floor dips between frames, up to 120 samples per second.
- Start braking while a foot is still in the air. Use `support_by_frame` with `support_foot` in `scan_transition` to check that the foot lands in time and stays down.
- Check whether a chosen foot stays down through a blend with `support_foot` in `scan_transition`. You can also try different fade lengths from a loop into a one-shot, such as a running stop.
- Use `entry_search_frames` and `fade_search_frames` in `scan_transition` to find small changes to the incoming stride or fade length that keep a foot planted and both feet within the floor limit.
- Set the playback speed of each clip when you preview or scan a transition. Give `scan_transition` the character’s speed to check for sliding feet as it walks, accelerates or slows down.
- Give `nudge` an `offset_to` to change the offset evenly over a step. You can shorten a stride while keeping the roll from heel to toe.
- When you plant a hand on the floor, `pin` now looks for an elbow path that keeps the arm clear of the floor and spreads the shoulder turn across the blend.
- Use `continuity` in `validate_animation` to find sudden changes of direction or speed, possible joint flips and hitches where a loop repeats. You can also see how far a one-shot jumps when you replay it.
- Check how a one-shot returns to idle with `handoff` in `scan_transition`. See how far the hips move, how low the feet go and when the outgoing track lets go.
- Compare up to four moments in **Keywright Poses** with `studio_view`. The window shows the rig’s parts in Studio and can put a second clip underneath.
- Play or scrub a pair of clips or revisions side by side with `studio_playback`. Use `compare_times` to line up moves of different lengths.
- Set `compact` on a transition scan to group affected frames and get the times to replay the deepest dip.
- Animate R6 characters and key extra parts attached to standard body parts with a marked `Motor6D`.
- See which edits a rig supports with `inspect_rig`, including why a rig cannot be mirrored. Working copies now show their clip format.
- Converting a keyframe clip to curves keeps a joint at rest until its first pose and preserves the Animation Editor’s rig data.
- Use `set_keys` to key several frames of one joint in a single edit operation. Give whole frame numbers at 30 fps, with rotation, position or both at each frame.

## [0.18.0] - 2026-12-15

- Live View keeps feedback with the clip you were watching. Reading or editing a different clip leaves those notes waiting.
- Set `support_weight` on a `pose_beat` to shift the hips partway toward a foot. Both feet hold their pose while the hips move.
- Pick a tab in Live View to keep watching one animation while other clips change. Choose **Latest** to follow edits again.
- Check a blend with `scan_transition` to find the starting frames where either foot sinks through the floor. For two loops, `match_phase` starts the second clip at the same point in its cycle.
- Omit both times in `auto_tangents` to smooth the whole clip, including keys added in the same edit. Give both times to smooth a shorter range.
- Use `from_clip` with `pin` to plant a foot or hold a hand where it rests in another animation. The two clips can share a contact while the rest of the body moves independently.
- Set `match_velocity` on a `pin` to ease a hand or foot into a hold or back into the swing. It comes to rest at a fixed point or matches the speed and direction of a moving contact.
- The first blank curve clip includes an example that raises the right arm and tracks the hand. The edit and both previews are ready to run on that clip.

## [0.17.0] - 2026-12-06

**New**

- Block a reach at a named beat on an R15 curve clip with `pose_beat`. The hips can shift over a supporting foot, a hand can reach for a point, and the head can look toward another. The pose stays editable as ordinary keys. Revising a beat keeps its marker value.
- Set `style` to `mannequin` in `preview_animation` to see the silhouette of a rounded R15 figure in a single pose, a motion strip, or an onion-skin overlay. The default boxes show the bounds of each part.
- With agent access on, the Studio panel shows **Not connected** while it waits for your agent to use Keywright. Studio connects automatically when the broker starts.

## [0.16.0] - 2026-12-01

**New**

- **An arm lifted out of the floor:** `clear_floor` takes an upper or lower arm, an upper leg or the head as well as a hand or foot, and lifts it by the least turn of its own joint (the shoulder, elbow, hip or neck), whichever way reaches and the same way from frame to frame, carrying the parts beyond it with it; the result gives `largest_lift_degrees`. The 0.14.0 baseline's fall left an upper arm in the floor with nothing to lift it.

**Fixed**

- **`overlap` no longer trails an arm into the floor:** the floor stops a trailing part, and the parts beyond it, no lower than the floor or than the clip itself puts them, as an arm swung down onto the ground stops there; the result counts `frames_stopped_by_floor`. In the 0.14.0 baseline's fall, overlap carried an arm into the floor and its blend-out snapped it back, which validation didn't report.
- **`overlap` no longer freezes the joints beyond the first in a chain in Studio:** Studio can measure a turn too small to have a direction as an angle about no axis at all, and on that the spring of a joint further out (an elbow, a wrist) stopped for good, so it stayed turned as it was in the room while the body moved on: an arm trailing far behind, with jumps where it came back. The offline suites didn't see it, as their engine always gives an axis.
- **`overlap` carries a joint left out of a chain with the one nearer the body:** with a shoulder and a wrist trailing and the elbow between them left out, the wrist trailed the elbow where the clip has it, not where the trailing shoulder takes it, so it played turned other than worked out.
- **A curve clip's marker longer than 64 bytes is refused clearly:** Studio keeps at most 64 bytes in a curve clip's marker (64 letters of plain text, fewer with accents), so `set_marker` with a longer value failed with an internal error; it is now refused up front, and opening a keyframe clip with such a marker as curves says which marker it is. A keyframe clip's markers have no such limit.

## [0.15.0] - 2026-11-30

**New**

- **A planted foot can pivot:** `pin` with `on_floor` takes `swivel: true`, so the foot stays flat and held at its point (with `pivot: "toe"`, the ball of the foot) while it turns about the vertical with the leg's own motion at each frame, instead of keeping one facing: the standing foot of a roundhouse kick, a spin or a turning step. The 0.14.0 baseline's kick built this from 33 single-frame pins.
- **Going back to an earlier revision:** `restore_revision` brings back `"previous"` or a revision such as `"r7"` of the working copy (the last 8 before each edit are kept): on its own, the whole clip as it was then, its contacts included; with `joints`, `channels` or a time range, only those keys, as the hips' own keys a `place_on_floor` wrote over. The 0.14.0 baseline's jump rebuilt a revision by hand, and its fall retyped hip keys.
- **Why a pin fell short:** each entry of `out_of_reach_by_operation` (from `pin`, `nudge` and `repin`) gives a `cause`: `too_far`, beyond the limb held straight, or `too_near`, nearer than it folds (`too_far_and_too_near` when its frames have both). The 0.14.0 baseline's fall pinned a hand flat on the floor out of reach with no hint which.
- **Which way a part faces:** `measure` takes `along: "facing"`, the turn about the vertical in degrees from the rig's forward or from another part, counting on past 180 through a spin; `track` gives each part's `facing` too. The 0.14.0 baseline's kick had no way to read how far the hips had turned over.
- **A pin gives its contact's id:** `new_contacts` lists each contact a batch's pins made (id, part and place in the batch), for `repin` and `forget_contacts` without reading the clip.

**Fixed**

- **The guide, from the 0.14.0 baseline runs:** a run's arms swing forward and back beside the body, the upper arm twisted in only about 20° (a larger twist swings the forearms across the chest, which reads as a power walk), the elbow folding a little more in front; a run's cycle is an even number of frames, so the mirror lands on whole frames; a run's feet stay apart under the hips instead of landing in line (on a blocky rig, feet in line overlap from the front and the run reads as a walk), with a longer stride, a pull-back before landing, and new starting numbers for a jog; starting numbers for a roundhouse; a fist's path is straightened by untwisting the upper arm, not by Z; a guard hand is pinned to the chest when the head is aimed while the chest turns far under it; lift-off is not a seam, and needs no blend; a walk's foot is keyed up through the swing; an idle's stance is centred; a fall's timing, the thighs named when sitting, a hand breaking a fall, and arms near the floor; arms that lag a landing that only drops are keyed, since `overlap` follows turns; the hands well above the head in a V. `pin`'s `at` may be outside its range, a `position` against a part is in that part's directions, and `copy_pose` without `joints` copies every joint, all said in their descriptions.
- **A toe roll carries on from a stance pinned again in a new place:** pinning a stance again replaced it, but the toe roll that carried on from it kept its old target, leaving a sideways jump where flat hands over to toe. Contacts that carried on from a replaced one are now pinned again after the new pin, carrying on from it; a result lists each contact once.

## [0.14.0] - 2026-11-30

**New**

- **Hitches are found:** `validate_animation` reports `STALL` where a hand, foot, the head or the hips nearly stops for a single frame in the middle of a move (its step under a fifth of the fast steps either side, which go the same way): as where `clear_floor` lifts a swing a long way, or a blend meets the limb's own motion going elsewhere. A part landing, lifting off or turning round is not one. The 0.13.0 baseline's walk had one that validation passed; over the 82 clips in the test place, it reports none.

**Fixed**

- **`reduce_keys` keeps planted feet planted:** on a limb holding a remembered contact, and the hips (and chest, for a hand) it hangs from, its default rotation tolerance is 0.02 degrees rather than 0.1, which let a planted foot creep. And the keys it reduces away under a pin are no longer taken for keys the agent deleted, which made the next `repin` drop the limb's own keys there.
- **A pin result no longer lists an empty `contacts`** beside a replacement that pinned nothing again.
- **The guide, from the 0.13.0 baseline runs:** starting numbers for a walk's hips and heel strike, and where a swing's forward extreme goes with a moving floor; `soft` bends a leg straight at rest, so a clip that starts or ends standing pins those frames without it (said in its description too); a toe-first landing counts from the heels coming down; a guard hand is pinned to the head over the whole strike; the palm is checked from the side; `overlap` is for fast moves.

## [0.13.0] - 2026-11-30

**New**

- **The pictures show each hand's palm:** a dark mark on the palm side of each hand, as the head has on its front, so a fist turned palm-down at impact, or an open hand's facing, can be checked in a pose strip. Before, the hand was a plain box and the guide's palm-down check couldn't be made.

**Fixed**

- **The guide, from the 0.12.0 baseline runs:** a guard on a bladed stance brings the rear fist to the chin by twisting the upper arm in (a starting point is given); a fist's path from a twisted guard can swing across the centre line, and how to keep it straight; `overlap` is eased out unless it runs to the clip's end, or its joints jump back where it ends (its description says so too); what a pin over a new range replaces, and how to redo a limb's contacts from scratch.

## [0.12.0] - 2026-11-30

**New**

- **A clip that returns to its stance must end in it, at rest:** for clips that don't loop and end close to the pose they began in, `validate_animation` reports `END_NEAR_START` when the end is a little off that pose (over 0.05 studs) and `END_MOVING` when a part is still moving at the very end (over 0.6 studs a second; a motion eased to a stop isn't). Over the 75 clips in the test place, they report two: one ending 0.09 studs off its stance, one that never settles. Either shows as a snap when the clip loops in the Animation Editor or hands over to the next.

**Fixed**

- **The guide, from the 0.11.0 baseline runs:** arms go overhead forward and up (X 150–165, Z 15–25 for a V), not sideways by Z alone, which on this rig leaves the arm facing forward and the elbow bending the wrong way; a fist turns over mostly from the shoulder (the upper arm about +60 Y, the forearm about +20), not by the forearm alone, which turns it against the upper arm; a strike ends in its stance at rest; two equal values in a row mid-swing stop the limb; a hand held at the face is pinned with `hold: "position"`; which way the hips tilt for weight on one leg; a landing's hips keep dropping 2–3 frames after contact, in the jump table as in the workflow.
- **A comparison says when it drew fewer views than asked:** `compare_with` with `render` draws from one view, as the other clip takes the second row; it now says so in `views_not_drawn` instead of leaving them out unsaid.
- **`save_animation` says how many saved clips there are** (`saved_clips_total`) when its list stops at 50, as `get_workspace` does.

## [0.11.0] - 2026-11-30

**New**

- **`repin`: pins are remembered.** Every pin is remembered as a contact of the working copy (`read_animation` lists them), and after a change to the hips or a leg, one `repin` pins them all again, each hand and foot held where it was held, the limbs solved to the new hips. Before, agents cleared the legs and sent every pin again, in batches of 50 to 120 operations, after every such change. Pinning again never drifts however often it runs: the limb's own keys from before each pin are put back first, wherever nothing has changed them since. A toe roll carrying on from a stance follows it; a pin overlapping a contact replaces it; `forget_contacts` drops contacts; retiming by whole frames moves them, other retiming forgets them. A `mirror` carries the copied side's contacts to the other side, mirrored and moved by its offset, so a walk's leg is pinned and fixed once and mirrored. A saved clip carries nothing of them. In the quality baseline's walk, an agent made the cycle in 25 calls and 5 min 43 s, against 32 calls and 9 min with 7 rebuilds of every pin before (one run each).

- **Comparing with an earlier revision:** `compare_with` (and `from_clip`, `interrupt.clip`) takes `"previous"`, the working copy before its last edit, or a revision such as `"r7"`; the last 8 before each edit are kept, outside the place. The guide's "compare with the previous version" couldn't be done before.

- **Seams are found:** `validate_animation` reports `POP` where a hand, foot, the head or the hips moves far further over one or two frames than in the frames either side (3 times as far, and 0.06 studs more): the jitter where a pin, a blend or `place_on_floor` begins or ends while the part moves, which both baseline walks had to find in the motion plot. A strike stopping dead, a snap two frames one way, or a foot lifting off is not one; over the 71 clips in the test place, it reports none.

- **Which pin missed:** with several pins in one batch, the result lists each that fell short in `out_of_reach_by_operation`, with its place in the batch, its part, frames, largest miss and when; `frames_out_of_reach` says 0 when every frame was reached, instead of being left out. The same for `nudge`.
- **`overlap`'s `limit_degrees`** caps how far a joint may trail behind where the clip puts it, and the result gives `largest_overlap_degrees`. On a fast, wide swing, such as arms thrown up for a jump, an unlimited trail could bend an elbow the wrong way.
- **`inspect_rig` says which way a twist turns:** "twist, front turns left" instead of "twist", and for a foot whether a positive X lifts its toes. The rig guide's table says the same, and how to turn a fist palm-down for a punch.

**Fixed**

- **The guide, where agents went wrong:** walks pin their feet `on_floor` and key their own hips (`place_on_floor` works from the legs before they are pinned); hips are moved before feet are pinned; a snapped punch doesn't always bring a speed warning; the fist turns palm-down as it lands; a toe-off pin runs a frame past the toe leaving with a longer blend; and how `measure`'s heights relate to the hips' position keys. `set_key` says it keeps an existing key's tangents, a range across a loop's end says how much of the loop it must leave out, and `track`'s velocity says it is measured from the time listed before. From the walk rerun: swing angles for a walk; `clear_floor` goes after `repin`; a toe pin's `blend_out` needs the leg's own motion near the toe-off pose, or the foot whips; `clear_keys` takes its range's ends, so a range just inside them spares the keys blends left. `validate_animation`'s moving-floor speed says it is measured from the soles.
- **`overlap` stays stable and keeps loops closed:** a long chain with a short `lag` could swing on for ever after the motion stopped, because each frame took a fixed number of steps however stiff the spring was; it now takes as many as it needs. In a looping clip, it now runs the loop until the springs settle into the cycle, instead of three times, and the loop's end is its start, so a long, springy lag in a short loop no longer opens a jump at the seam.
- **A refused batch names the operation the way an agent counts its list, from 0.** It counted from 1, so an agent looking at "operations[3]" in its own list looked one operation too far: the fourth instead of the third.

## [0.10.1] - 2026-11-30

**Fixed**

- **An agent no longer reports that Studio isn't connected when it is.** When an adapter had to start the broker, for example after the computer restarted, it asked for Studio windows at once, before the plugin, which retries every few seconds, had found the new broker: `get_workspace` came back empty. It now waits up to 7 seconds on a broker that has only just started, answering as soon as a window connects, and an empty list says what it means and what to do.
- **The limitations page described an older release.** It said there was no npm package, no tool to delete a saved clip, no playback in Studio and untuned speed limits, and that a force-driven joint's drift hadn't been measured; it now matches this release. The testing page lists what has since been checked in Studio by hand.
- **The 0.10.0 notes overstated where the live view had been tried:** only on rigs with `AnimationConstraint` joints at the time. It has since been tried on a `Motor6D` rig too, where it plays a clip as the Animation Editor does.

## [0.10.0] - 2026-11-28

**New**

- **Live view:** watch the agent work. The Keywright panel's live view plays the clip an agent opened or changed most recently and reloads it moments after every change. It is laid out like a video player and fills the panel at any size: drag to turn the camera, scroll to zoom, or pick Side, Front or ¾; the camera follows a clip that travels, over a floor with a grid and a mark where the clip starts. A clip plays once and stops on its last frame, or loops with the repeat button; it plays at 1×, 0.5× or 0.25×, and the bar under it stops at any moment and marks the clip's keys. The box button plays it on a copy of the rig in the place instead. Nothing of it is saved with the place; a reload takes about 9 ms and a frame 0.02 ms, measured in Studio on a rig with `AnimationConstraint` joints (and since tried on a `Motor6D` rig).
- **Whether the agent is done:** a dot in the live view pulses amber while the agent is at work on the clip, stays amber for a draft it has left unsaved (saying so when it has changed since it was last saved), and turns green once the version showing has been saved. A rough first pass isn't taken for the result.
- **Each edit shows:** a line names the last edit, its operations and the parts it changed, and those parts light up on the rig for a moment.
- **Notes to the agent:** stop at a moment in the live view, write a note and send it. The agent gets it at the front of its next result (`notes_from_person`), with the clip, revision and moment, and is told to treat it as your feedback.
- **`pin`'s `fresh`** clears its limb's keys over its range first, so a stance pinned again doesn't keep what an earlier pin left there; like any pin, it changes nothing outside its range.
- **`preview_animation`'s `sample_from` and `sample_to`** sample part of a clip: 48 samples over 1.6 seconds is one a frame, enough to find a one-frame jump that samples spread over a long clip miss.
- **The guide teaches more of what makes an animation feel alive:** shaping the important curves by hand (a duck that drops fast, holds and springs back; a bounce with hard bottoms), where character comes from (eyes on a target, effort, rhythm, beats between actions), moods as timing and posture, and moves for fighting combos, flips, long leaps, stairs, dives, toe stances and the superhero landing. It covers the traps met making them: seams where a contact begins or ends without a blend, which show as jitter that the checks don't catch; pinning a foot again after its motion changed; pins in a looping clip; feet lifted between pins in a crouch; legs that follow the hips' lean; and turns past 360°.

**Fixed**

- **Pose strips of a clip that travels far** drew every pose small enough to fit the whole path; each column is now centred on its own pose, at one scale.

## [0.9.0] - 2026-11-28

**New**

- **`delete_saved_clip`:** an agent can ask to delete one of a rig's saved clips, such as test clips no longer wanted. Like replacing a clip, a person approves or rejects it in the Keywright panel; it is refused if the clip changes first, and one Studio undo puts it back.

**Fixed**

- **A working copy gets a new revision when an undo or redo changes it.** An undo that only restored a curve's keys left the revision as it was, so an agent was told nothing had changed; working copies are now checked against what their revisions hold after every undo and redo in Studio.
- **Curve clips are checked for jumps in place and for loops that end elsewhere:** `ABRUPT_MOVE` and `LOOP_POSITION_MISMATCH` were found only in keyframe clips; curve clips, which agents make most, now get both, as the errors page said they did.
- **The joint speed limit is measured, not guessed:** `speed_degrees_per_second` defaults to 2,500 instead of 2,000. The fastest good motion measured, a sprint's foot, turned at 2,054° a second and was warned about; a joint flipping between two frames turns at 5,400° or more, and still is.
- **A selected clip of another rig is refused** when opening a working copy, with the rig it belongs to: it would otherwise have been compared with, copied from and replaced as this rig's source.
- **A pairing code no longer stays usable for as long as it is shown.** One not used within 15 minutes is replaced by a new one.
- **`inspect_rig` explains joints with `IsKinematic` off:** it listed them; it now says that Studio moves such parts by physics and doesn't follow a clip as written, measured at 2.3 studs off at a hand.

## [0.8.0] - 2026-11-27

**New**

- **`setup` adds Keywright to your AI apps:** it finds Claude Desktop, Claude Code, Codex and Cursor and, with your yes, adds Keywright to each. In a terminal it asks; an agent passes `--add-to` after asking you. Only Keywright's entry is added or brought up to date, a copy of each file changed is kept beside it, and a file it can't read is left alone.
- **The guide through Keywright itself:** `get_guide` serves the Keywright skill, the animator's guide, by topic (`workflow`, `rig`, `moves`, `review`), in every AI app connected to Keywright, with nothing to download or install. A `section` gives one part alone, such as `moves`' "Run cycle", and every answer lists the topic's sections. The first `open_animation` of a session carries the guide's essentials, a ten-line checklist every agent sees, with where to read more; the connect instructions also point to the guide. The single-file release has it built in, and the npm package also carries the skill as files.
- **`install_plugin`:** installs or updates the Studio plugin from inside Keywright, so an AI app whose own commands can't reach Studio's folder can still update it when the person asks. It writes only to Studio's plugins folder, and refuses to put an older plugin over a newer one a Studio window is running. `update_needed` mentions it when the plugin is the older one. `KEYWRIGHT_PLUGIN_FOLDER`, set where Keywright is started, names the plugins folder for an unusual Studio install.
- **The skill for Claude Code:** when `setup` adds Keywright to Claude Code, it also installs the skill in Claude Code's skills folder.

**Fixed**

- **Windows:** for an AI app that says it can't start Keywright, `setup` now offers `cmd /c npx …`, which an app that starts programs without a shell can run; plain `npx`, which works in Claude Desktop, stays the default, and the full path to `npx.cmd`, which such apps can't run either, is no longer offered. The commands `setup` prints are no longer quoted where they needn't be, so they work in Command Prompt too. The README and Troubleshooting say what to do when PowerShell won't run `npx`, and that an AI app whose commands run in a separate virtual machine can't install Keywright.

## [0.7.0] - 2026-11-26

**New**

- **Previewing an interruption:** `preview_animation` takes `interrupt`, showing this clip interrupted by another as a game plays it: a block pressed partway through a jab. Roblox's animation engine plays both on a disposable copy of the rig, the other faded in as this one fades out, both advancing in real time; each frame reports both clips' times and the weights the engine gave them, and the result both priorities. Strips, onion skins, `track` and `measure` work through the blend.
- **Copy a pose from another clip:** `copy_pose` takes `from_clip`, naming another clip of the same rig as `compare_with` does. A revised guard in a ready clip can be carried into every attack's start and recovery, copying only the joints and channels named, so each attack keeps its feet, timing and markers. A keyframe clip can be the source; it is only read.
- **`nudge`:** move a hand or foot off its own path by an offset for a few frames, easing in and out, the limb solved to follow: lift a kicking foot at the chamber, carry a punch higher. Unlike `pin`, which holds a point and so drags a fast limb back toward it while easing out, the part keeps travelling along its own motion. The skill has the recipe for fixing what an onion skin or a measurement shows.
- **`update`:** `npx -y keywright@latest update` installs the newest plugin, checks that it is the newest release, and says what is left: reconnecting Keywright in the AI app. Run from a downloaded file that is older than the newest release, it says where to get that first. Update advice in the panel and in `update_needed` now gives this command.
- **Told when a newer release is out:** once a day, in the background, the adapter asks npm's registry for the latest version of Keywright. When it is newer, `get_workspace` carries `update_available` with the steps, and agents are told to mention it once. The request carries nothing about you or your work; `KEYWRIGHT_NO_UPDATE_CHECK=1` turns it off.

**Fixed**

- **`pin` and `nudge` near full stretch:** with `soft`, a limb near full stretch no longer jumps on the first frame of a blend; the softening now eases in with it.
- **A point too near to reach is reported:** a hand or foot asked to come closer than its limb can fold is now counted in `frames_out_of_reach`, not reported as softened.
- **No clip made longer by an edit:** the key `pin`, `nudge` and other per-frame operations add after their range to keep the motion beyond it no longer lands past the clip's end.
- **Ranges across a loop's end need a loop that closes:** where a channel ends on another value than it starts (0 to 360 degrees, the same pose in other numbers), joining its end to its start could move a limb by studs, so such a range is now refused, with the hint to close the loop first.
- **A curve read at a key just after a step:** operations that read a curve (`copy_pose`, `pin`, `aim` and others) took the value before a key, at that key's own time, when the stretch before it was Constant. They now take the key's own value, as Studio plays it.

## [0.6.0] - 2026-11-26

**New**

- **Measurements:** `preview_animation` takes `measure`: one part from another, or from the root, along the rig's forward, up or right, or as a distance, at every time sampled. It returns each value with the least and greatest and when they happen, so a punch's reach past the head, how low the hips sink after a landing and when, or a planted foot's drift is one call. The parts measured are tracked automatically.
- **Onion skin:** `preview_animation` with `times`, `render` and `onion: true` draws the moments over each other, the last solid and earlier ones fainter. Each tracked part's arm or leg is drawn stronger, with its path through the frames and a numbered dot at each, which shows where a limb turns round and whether it moves in an arc.
- **Labelled strips:** each column of a pose strip, and of a comparison, now shows its time.
- **Comparing retimed moves:** `preview_animation` takes `compare_times` with `compare_with`: the other clip's own time for each of `times`, so a before-and-after strip pairs impact with impact even when the move now lands on a different frame. The compared clip's row is labelled with its times, and each comparison reports `other_time`.
- **Out-of-date plugin or adapter, flagged everywhere:** while a Studio window's plugin and the adapter are different versions, every result for that window, errors included, starts with `update_needed`, not just `get_workspace`. It says which side is older, that newer options are ignored until they match, and how to update. Agents are told to pass it on to the person straight away.
- **Pictures say how they were drawn:** every picture's `render` reports its `style`, so an agent can tell the style it asked for was used. An adapter too old to know `style` leaves it out.

**Fixed**

Most of these were found by independent reviews of this release and earlier ones.

- **Setup runs the published package, not a project's own.** Apps are now told to start Keywright with `npx -y keywright@latest`: with a bare `npx -y keywright`, a project with its own `keywright` program (a package of that name, or one in `node_modules/.bin`) ran that instead whenever the app started in it. If your app was set up with `npx -y keywright`, run `npx -y keywright@latest setup` again, or add `@latest` to its entry yourself.
- **A place's access stays off when its setting can't be read.** Before, an unreadable setting of its own let the older shared list turn access back on in a place that had been turned off.
- **Requests still waiting when the connection drops are dropped with it.** Before, a request queued behind a running one could still run after the connection was lost, with nowhere to send the answer: the agent, told the call had failed, could send it again and the change be made twice.
- **Rotating the secret stops every broker using it,** on any port: each broker now stops as soon as its secret file changes. Before, a second broker started with another `KEYWRIGHT_PORT` could keep accepting the old secret.
- **Setup's entry for Windows apps using Keywright in WSL works with node from nvm:** it puts node's folder on the `PATH`, which `wsl.exe --exec` doesn't set up.
- **Loops just off a whole frame:** in a loop whose end was typed a little off a frame (0.667 for 20/30 of a second), `pin`, `aim` and other ranges across the end put the keys that came round it just off a frame, which gave `KEY_OFF_FRAME` warnings. The loop is now cut and joined at its whole number of frames.
- **Replacing a clip notices attributes changed in it since,** as it notices other changes: attributes now count in the source's fingerprint and are watched. Fingerprints written by earlier versions are still checked the way they were made.
- **A working copy moved to another rig's shelf** is no longer edited with the first rig's joints for the rest of the session; it is found again on its new shelf after a reload.
- **State files are created afresh,** so a link left at a temporary file's path, in a folder copied in, is never written through.
- **After pairing, a later refusal needs one off-and-on, not two.**
- **Slim pictures keep a limb's longest side,** on a custom rig whose arms or legs run along another direction.
- **Releases:** a release whose npm step failed can be rerun: the GitHub release already made gets this run's files. A prerelease goes to npm with the `next` tag, which npm requires.
- **Security page:** what the pairing command line exposes on a shared computer, why wrong pairing proofs count from any connection, and two limits: changing the port, and `KEYWRIGHT_HOME` on Windows.

## [0.5.0] - 2026-11-26

- **Slim pose pictures:** `preview_animation` takes `style: "slim"`, which draws the arms and legs thin along their length, so limb angles, elbow and knee bends and arm swings read; on a blocky rig, boxes hide them. The default boxes are unchanged.
- **The Animation Editor can block changes after all:** while it played a clip, Studio refused every Keywright change until it was closed. The docs and the plugin's message now say to close it.
- **Keywright skill:** judge the upper and lower body separately, and compare with an animation the person likes by reading its keys. Runs swing the arms well back with the elbows held bent, and land the feet nearly in line.
- **Keywright skill:** each problem found in an agent's run cycle is now a check, not just advice: the hips must keep sinking 2–3 frames after every landing, no limb may stop partway through a swing, a stance rolls onto the toe for the push-off, frame times are written exactly, and `reduce_keys` runs before saving.
- **Guidance for agents:** every AI app is now sent instructions when it connects: plan the key poses, look at a pose strip after every revision as well as the motion plot, and don't take a clip that validates as finished. The tool reference shows them.
- **Keywright skill:** `skills/keywright/` teaches an agent an animator's workflow on Keywright's tools: planning and blocking key poses, reviewing every revision, body mechanics, contacts and loops, and when an animation is done. Its references cover which way R15 joints turn, timing and method for common moves, and what to change for each kind of problem. Claude Code users can copy the folder into `~/.claude/skills/`.

## [0.4.0] - 2026-11-26

- **On npm:** Keywright is published as the `keywright` package, so `npx -y keywright setup` installs it with nothing to download by hand. Run through npx, `setup` tells AI apps to start it with `npx -y keywright`, and the advice messages and the panel's pairing command give that form too. The README leads with it; the downloads from GitHub releases still work.
- **Fixed, pairing:** a refusal of the stored credential, which comes before the broker has proved itself, no longer erases it. That session pairs again, and the stored credential is replaced only when the new pairing succeeds, so a program posing as the broker can't wipe Studio's pairing.
- **Releases:** the release workflow can publish the npm package itself, through npm's trusted publishing, once it is switched on.
- **Public beta:** the README calls Keywright a public beta, from 0.3.0.

## [0.3.0] - 2026-11-26

**New**

- **Setup by an agent:** `node keywright.mjs setup` installs the plugin, prints how to add Keywright to Claude Code, Codex, Claude Desktop and other apps with the file's path filled in, and says what is left for the person. The README has a prompt to paste to an AI app that sets Keywright up this way. Inside WSL it also gives the `wsl.exe` entry, naming this distribution, that apps on Windows need.
- **Clearer refusal of an R6 rig:** it is told only that its rig type is not supported, not also each of the fifteen R15 joints it lacks.

**Fixed**

- **Access per place:** each place's agent access is now kept in a setting of its own. Before, every Studio window rewrote one shared list, so a window writing for one place could bring back access another window had just turned off. Access turned on before this version is still honoured.
- **Turning access off:** when Studio fails to save that access is off, the panel now says so, since access could otherwise come back on the next time the place opens. A setting that can't be read is no longer taken as saved.
- **Reconnecting:** a request that arrived on a new connection while one from the old connection was still finishing could wait forever. It now runs as soon as the old one is done.
- **Pairing:** two handshakes begun with one code could both get a credential, and a handshake left from a replaced code could finish or count against the new one. A registered code now pairs exactly one Studio window.
- **Rotate:** a broker still running on a port other than the one configured is now stopped too, so it can't go on accepting the old secret.
- **Broker start:** when a broker Keywright starts finds its port taken, the adapter reports the conflict, instead of waiting and then saying the broker didn't start.
- **Working copies:** a working copy a person moved out of Keywright's folder, for example among the Animation Editor's saved clips, is no longer listed or edited as a working copy.
- **Replacing a clip:** a renamed keyframe in the source now counts as a change, as game scripts see keyframe names. Working copies opened before this version treat their source as changed.
- **Setup's commands:** the Claude Code command adds Keywright for every project (`--scope user`), not just the folder it was run in. Paths in terminal commands are quoted for the shell, so characters such as `$` survive, and Windows paths keep single backslashes in PowerShell. The full path to Node is printed for apps that can't find `node`.
- **Versions:** pre-release versions are ordered as semantic versioning says (beta.2 before beta.10) when deciding whether to replace a running broker.
- **Building:** the bundler works when run from any folder.

**Hardening**

- `keywright.mjs` no longer looks for `ws`'s optional native modules, which Node would search for in folders above the release's.
- On macOS and Linux, Keywright's state folder and secret are closed to other users when found open, as after a restore, and state belonging to another user is refused.

**Documentation**

- A shorter README with a quick start, and new pages: a guide to making animations, troubleshooting, testing, and CONTRIBUTING.md for building from source and releasing.
- The docs say plainly that what the agent reads goes to your AI app, which may send it to its model provider, describe exactly what the adapter's image screening removes, and say when a pairing code's 5 minutes start.
- WSL with mirrored networking, and the beta demonstration in Claude Desktop and Codex, are recorded as tested, with new measurements taken with 0.2.0.

## [0.2.0] - 2026-11-26

- **Install without building:** each release now carries `keywright.mjs`, the adapter in one file that Node runs as it is, beside `Keywright.rbxm`. Download both into one folder, run `node keywright.mjs install-plugin`, and point your AI app at `node /path/to/keywright.mjs`. The panel's pairing command and the update advice give this form first. `THIRD_PARTY_LICENSES.txt` lists the licences of the packages built into it.
- **Pair through your AI app:** tell it "Pair Keywright with code …" and its adapter registers the code with the new `pair_studio` tool, so pairing needs no terminal. The panel shows the code and the terminal command in boxes that a click selects for copying.
- **Versions** read `v0.2.0` in the panel and the CLI, as the releases are titled.
- **Fixed:** under WSL's mirrored networking, after the broker stopped (for example after `rotate`), a new one was never started and Studio kept trying to connect; the adapter reported `BROKER_PORT_CONFLICT`. A port that only hangs now counts as free.
- **Tested:** WSL with mirrored networking, and the beta demonstration in Claude Desktop and Codex. The testing and limitations pages say so.

## [0.1.2] - 2026-11-26

- **Documentation:** a tool reference written from the tools themselves, and pages on errors and findings, security, limitations, and measured performance, in `docs/`.
- **Tool descriptions:** every argument and operation field now says what it is for.
- **Fixed:** a working copy whose rig was deleted stayed listed until the plugin reloaded. It is now counted with the working copies whose rig is gone, and listed again if the rig comes back.
- **Fixed:** the advice to close the Animation Editor before the agent works. Checked in Studio on 2026-11-26: edits, previews and saves all work with the editor open, with a clip loaded in it and with it playing, and during Play and Run. When Studio does refuse an undo step, the message now says to finish what is in progress in Studio.

## [0.1.1] - 2026-11-26

- **Fixed:** clicking the agent access switch quickly could leave access remembered as on while the switch showed it off, so that access turned itself on the next time the place opened. The last click is now the one remembered.
- **Settings:** checked in Studio with two windows open on two places. Access turned on in one is kept when it is turned on in the other, also at the same moment, and a setting that Studio fails to save is reported on the panel.

## [0.1.0] - 2026-11-25

The first numbered release.

- **Studio plugin:** reads R15 rigs jointed with `Motor6D` or `AnimationConstraint`, and edits keyframe clips (`KeyframeSequence`) and curve clips (`CurveAnimation`) in working copies. Each batch of edits is atomic and is one Studio undo step. It saves clips where the Animation Editor keeps them, never overwriting one without a person approving it in the panel.
- **Edits:** poses and keys, tangents, timing, mirroring, and whole-body operations: planting feet and hands with heel and toe roll, keeping feet on and off the floor, aiming, overlap, offsets and noise. In a looping clip, an edit that reaches the end changes the start in the same way.
- **Checks:** structural errors that would stop a save, and warnings for loops that don't close, joints moving too fast, and feet that slide, scuff or go through the floor.
- **Previews:** a clip is played to an exact time on a hidden copy of the rig, with a simple picture of the pose.
- **Adapter and broker:** MCP tools for any MCP app, connected to Studio over an authenticated loopback link that is paired once.
- **Setup:** `npm run install:plugin` installs the plugin into Studio. The panel and `node dist/src/cli.js version` show the version, and the agent is told when the plugin and the adapter don't match.
- **Panel:** fits whatever size it is docked or floated at, follows Studio's theme, and shows the pairing command ready to copy.

[Unreleased]: https://github.com/Barenton/keywright/compare/v0.18.0...HEAD
[0.18.0]: https://github.com/Barenton/keywright/compare/v0.17.0...v0.18.0
[0.17.0]: https://github.com/Barenton/keywright/compare/v0.16.0...v0.17.0
[0.16.0]: https://github.com/Barenton/keywright/compare/v0.15.0...v0.16.0
[0.15.0]: https://github.com/Barenton/keywright/compare/v0.14.0...v0.15.0
[0.14.0]: https://github.com/Barenton/keywright/compare/v0.13.0...v0.14.0
[0.13.0]: https://github.com/Barenton/keywright/compare/v0.12.0...v0.13.0
[0.12.0]: https://github.com/Barenton/keywright/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/Barenton/keywright/compare/v0.10.1...v0.11.0
[0.10.1]: https://github.com/Barenton/keywright/compare/v0.10.0...v0.10.1
[0.10.0]: https://github.com/Barenton/keywright/compare/v0.9.0...v0.10.0
[0.9.0]: https://github.com/Barenton/keywright/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/Barenton/keywright/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/Barenton/keywright/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/Barenton/keywright/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/Barenton/keywright/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/Barenton/keywright/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/Barenton/keywright/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/Barenton/keywright/compare/v0.1.2...v0.2.0
[0.1.2]: https://github.com/Barenton/keywright/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/Barenton/keywright/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/Barenton/keywright/releases/tag/v0.1.0
