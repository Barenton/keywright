# Reviewing an animation

You can't watch the animation play. You review it three ways, and each catches what the
others miss.

| Tool | Shows | Misses |
|---|---|---|
| Pose strip: `preview_animation` with `times` and `render: true` | Whether each pose reads, silhouettes, clipping, balance | Timing and spacing between the frames |
| Motion plot: `preview_animation` with `samples` and `render: true` | Paths, speed over time, holds, pops, straight lines | Whether any pose reads |
| Onion skin: `preview_animation` with `times`, `render: true` and `onion: true` | How a limb travels between poses: where it turns round, arcs, spacing | Each pose on its own |
| Numbers: `measure`, `track`, `compare_with`, `validate_animation` | Exact reach, heights, drift, differences, contacts | Everything about taste |

## Pose strips

- Use the times of your key poses, not evenly spaced times: the key poses are what must read.
- Choose views by the action: `right` or `left` (the rig's own sides) for anything moving
  forward and back; `front` for gestures and side-to-side; `top` for spins and turns;
  `three_quarter` for an overall look. Up to two views side by side.
- The rig's left side is blue and its right side orange, and the mark on the head is its
  front. Check you're animating the side you meant.
- Use **`style: "mannequin"`** to review the silhouette and weight shift. Its rounded shapes follow the sampled joints and approximate the avatar’s contours.
- **`style: "slim"`** draws the arms and legs thin along their length. On a blocky rig a
  bent arm is a lump and an arm in front of the body hides it; slim shows limb angles,
  elbow and knee bends, arm swings and stride length. Use it to judge poses and swings;
  use the default boxes for contact with the floor and parts passing through each other.
- The dark mark on the head is its front; the dark mark on each hand is its palm, so a
  fist's turn and an open hand's facing can be read.
- `compare_with` draws another clip along the bottom row at the same times, and reports
  the largest distance between the two at each. Compare each revision with the last
  (`compare_with: "previous"`, or a revision such as `"r7"`), and your work with the source
  clip.
- After retiming a move, compare matching beats, not matching times: `compare_times`
  gives the other clip's time for each column (its impact, its contact), read from its
  markers or keyframes.
- Each column is labelled with its time.

## Onion skins

`onion: true` with 3–7 neighbouring `times` draws them over each other in one picture: the
last solid, earlier ones fainter. Name the limb you're judging in `track` (a hand or foot):
its whole arm or leg is drawn stronger, with its path through the frames and a numbered
dot at each (1 is the first time). Use `style: "slim"`, and the view that shows the move.
Look for where the limb turns round (is it where the plan says?), whether the path bows
into an arc, and the spacing of the dots: bunched is slow, spread out is fast.

## Interruptions

Each clip can start and end in the same guard and still look wrong when a player chains
them: a block pressed while the jab is extended, a cross started halfway through the
idle. Check the hand-overs a game will play with `interrupt`:

- `preview_animation` on the first clip with `interrupt: {clip, at, fade}` and `times` in
  seconds after the interruption, covering the fade and a frame or two after it. A jab
  blocked at frame 6 with a 3-frame blend: `at` 0.2, `fade` 0.1, `times` 0 to 0.167.
- `render` with `style: "slim"` (or `onion: true`) to see the body through the blend;
  `track` the wrists and planted feet, and `measure` a hand against the head, to catch a
  wrist cutting through the face or a foot shifting.
- The weights and priorities come from Roblox's engine. A clip of a higher priority
  overrides one of a lower as it fades in; clips of the same priority blend by weight.
- Try the worst moments: the attack at full extension, the idle at its widest.

## Fixing what a trail shows

When an onion skin or a measurement shows a hand or foot in the wrong place for a few
frames (a kick's foot dipping at the chamber, a punch arriving low), move it there, not
the joints by hand:

1. `track` the part at the frames around it, to see where it is.
2. `nudge` it: `part`, the frame (`time_from` and `time_to`, or a range at full offset),
   the `offset` in studs (`[0, 0.15, 0]` lifts it), and `blend_in` and `blend_out` to the
   frames that must stay as they are. Lift a foot at frame 4 keeping frames 2 and 7:
   `time_from` and `time_to` 4/30, `blend_in` 2/30, `blend_out` 3/30.
3. Check: `measure` the part's height (or reach) at those frames against before, and an
   onion skin with the part tracked, beside one of the clip it was opened from.
4. `reduce_keys` from where the blend in starts to where the blend out ends: `nudge` keys
   every frame there, and a single frame alone has nothing to reduce.

Use `nudge` for a limb that's moving; use `pin` for one that should stay put, such as a
planted foot. A pin holds a point, so easing out of one on a fast limb drags it back
toward that point.

## Measurements

`measure` turns a check into a number at every time sampled, with the least and greatest
and when they happen:

| Check | Measure |
|---|---|
| A punch's reach at impact | `{part: "RightHand", relative_to: "Head", along: "forward"}`, with the impact's time in `times` |
| The absorb after a landing | `{part: "LowerTorso", along: "up"}` over the landing: `least` should come 2–3 frames after contact |
| A planted foot's drift | `{part: "LeftFoot", along: "forward"}` over its stance: `change` near zero (or steady in a cycle on the spot) |
| How far apart the feet land | `{part: "LeftFoot", relative_to: "RightFoot", along: "right"}` at each contact |
| Swing-foot clearance | `{part: "RightFoot", along: "up"}` at passing, against its height when planted |
| How far the hips turn over (a kick, a spin) | `{part: "LowerTorso", along: "facing"}`: degrees, positive toward the rig's left, counting on past 180 |
| A pivoting foot against the hips | `{part: "LeftFoot", relative_to: "LowerTorso", along: "facing"}`: how far the leg is twisted between them |

To read a value at a marker, put the marker's time in `times`.

## Motion summary

With `samples`, each tracked part (by default the hands, feet, head and hips) reports:

| Field | Means | Look for |
|---|---|---|
| `holds` | Stretches where the part stands still | Holds you didn't plan; many parts holding at once |
| `starts`, `stops` | When it first and last moves | Parts that all start and stop together move as one block |
| `peak_speed`, `peak_time` | Its fastest moment | Every part peaking at the same moment means no overlap |
| `largest_speed_jump` | The biggest change in speed between samples | A pop or a corner |
| `bow` | How far its path strays from a straight line | Zero for a hand or foot: a straight, mechanical path |
| `path`, `net` | How far it travels, and ends from its start | `net` not zero in a loop: it doesn't come back |
| `lowest`, `lowest_time` | The lowest its lowest point gets | Below the floor, or a foot never reaching it |

In the speed chart, a good move is a rounded hump: speed builds and bleeds off. Rectangles
(constant speed that starts and stops on keys) look mechanical. Speeds step every 1/30 s
in curve clips: that is Studio's frame rate, not a problem.

## Validation findings

`validate_animation` errors stop a save; fix them. Warnings are measurements:

| Finding | Usually means | Fix |
|---|---|---|
| `FOOT_SLIDE` | A planted foot creeps | `pin` it over its stance (with `travel` in a cycle made on the spot) |
| `FOOT_SCUFF` | A foot drags while moving fast near the floor: often a swing skimming just before landing | `clear_floor` on the swing, or swing the foot higher |
| `STALL` | A swinging hand or foot nearly stops for a frame mid-move | Key the swing so it clears the floor itself (`clear_floor` lifting it far bends the leg in a frame), or key the limb's own motion over a blend nearer the hold |
| `END_NEAR_START` | A clip that returns to its stance ends a little off it | `copy_pose` from 0 to the last key, every joint |
| `END_MOVING` | It returns to its stance still moving, and stops dead | Arrive at the final pose a few frames before the end and hold it, or ease in with flat tangents |
| `POP` | A part jumps in a frame or two: a seam where a pin, blend or `place_on_floor` begins or ends while it moves | Give it a `blend_in` / `blend_out` of 3–5 frames; if it has one, key the limb's own motion over the blend nearer the hold (a swing keyed to start before a toe pin's blend ends), then `repin` |
| `BELOW_FLOOR` | A part goes into the floor | `place_on_floor`, or raise the hips at that time, or bend the knees; an arm or the head alone, `clear_floor` on that part |
| `BENT_BACKWARD` | A knee or elbow bent the wrong way: often a sign flipped (`LowerArm` −X, `LowerLeg` +X), or a joint that flipped between keys | Key it bending the way it goes; check `inspect_rig`'s turns, and look at the frames in a pose strip |
| `BENT_SIDEWAYS` | A forearm or shin turned about Z, which a knee or elbow can't do | Put the sideways part of the move in the upper arm or thigh, and bend the lower part about X only |
| `THROUGH_BODY` | A hand or forearm in the head or chest (a guard or a wind-up folded too far in), or one leg through the other | Bring the hand out in front or to the side, or shorten the fold; for legs, widen the stance or swing the foot around, not through |
| `OFF_BALANCE` | A held pose with the weight beyond the feet: it reads as about to fall, or as weightless | Move the hips over the supporting foot, widen the stance, or keep the body moving if it is meant to be falling |
| `LOOP_ROTATION_MISMATCH`, `LOOP_POSITION_MISMATCH` | The last pose differs from the first | `copy_pose` the first frame to the last |
| `ABRUPT_ROTATION`, `ABRUPT_MOVE` | A joint moves very fast | Meant on a snap or strike; otherwise space the keys out or ease them |
| `KEY_OFF_FRAME` | Curve keys between frames | Move them onto multiples of 1/30 s |

## Symptoms and fixes

| It looks... | Likely cause | Try |
|---|---|---|
| Stiff, robotic | Even spacing, linear motion, everything moving together | Ease into and out of key poses; offset parts by 2–4 frames; add `overlap` |
| Frozen in places | Every part easing to rest at the same moment | Keep something moving through holds; offset the settles |
| Floaty | Too slow, or too even, especially falls and landings | Fewer frames on the fall, faster into contact, a stronger absorb |
| Weightless | No anticipation, no absorb, hips not over the support | Add a load before and a settle after; fix the balance in the key poses |
| Bouncy, landing on a hard floor | Hips lowest at the moment of contact and rising at once, or holding still through the stance | Keep the hips sinking 2–3 frames after contact; key their height and `auto_tangents` them |
| A pop at the end of a swing | A limb at rest at a key mid-swing, then whipping on (a zero tangent where it doesn't turn round) | Move the extreme to where the limb really turns round; let the next key sit on the way through |
| A leg out of reach near toe-off | The foot pinned flat while the hips rise away from it | End the flat pin earlier and roll onto the toe for the push-off |
| Popping | A key far from its neighbours, or a joint flipping through a big angle | Look at the motion plot's speed jump; add a breakdown key or reduce the angle |
| Swimming | Too much `overlap`, or noise on everything | Lower the lag or weight; keep noise on a few joints |
| Like a pendulum | Limbs swinging from one joint only | Bend the next joint too: elbows with shoulders, knees with hips |
| Unreadable | Weak silhouette, wrong view, or the pose undersold | Exaggerate the key pose; check another view; strengthen the line of action |
| Jittery where a step or landing begins or ends | A pin or `place_on_floor` starting or ending mid-motion with no blend, or a stray key left between stances | `blend_in` / `blend_out` 3–5 frames; `clear_keys` the swing and key it again; track every frame around the contact |
| Sliding feet | Planted feet not pinned, or pin ranges too long | `pin`; end pins where the foot lifts, and don't blend out while it's still down |
