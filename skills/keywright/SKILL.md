---
name: keywright
description: Use when making or revising a Roblox animation with the Keywright MCP tools (get_workspace, inspect_rig, open_animation, edit_animation, preview_animation, validate_animation, save_animation). Teaches an animator's workflow on Keywright's tools - planning key poses, blocking, reviewing poses and timing, body mechanics, contacts and loops, and knowing when an animation is done.
---

# Animating with Keywright

Keywright gives you exact control of every joint and good ways to measure the result. It
does not give you taste: a clip can pass every check and still look stiff, floaty or wrong.
Animate as a professional does: **plan the poses, block them, look, refine, look again.**
Never trust a clip you have not looked at.

## In short

- Read `inspect_rig`'s `turns` before posing: which way each joint moves on this rig.
- Plan first: the beats, a key pose for each with its frame, the timing, the contacts.
- Block the key poses and check their silhouettes in a `mannequin` strip before adding
  in-betweens. Switch to `slim` when one limb hides the bend in another.
- Look after every revision: a strip of the key moments and a motion plot. Judge the upper
  and lower body separately.
- Weight: the hips are lowest 2–3 frames after each landing (`measure` `LowerTorso` `up`),
  never at the moment of contact.
- No limb stops partway through a swing; hands and feet travel in arcs; parts arrive 2–4
  frames apart, not all at once.
- Planted feet stay put (`pin`), swinging feet clear the floor, and a loop ends in the pose
  it starts with (`copy_pose`).
- No seams: every pin or `place_on_floor` that starts or ends while the part moves gets a
  `blend_in` or `blend_out` of 3–5 frames, or it shows as jitter the checks don't catch.
- Feeling comes from timing and intent: shape the important curves with `set_tangent`,
  and keep the eyes on what the character cares about (`aim`).
- Curve keys go on exact frames: `0.0333333`, not `0.033`.
- Validation is necessary, not enough. Run `reduce_keys`, then save under a new name.
- If Studio refuses a change, ask the person to close the Animation Editor.

This file is the workflow. Open the references when you need them:
- [reference/rig.md](reference/rig.md): which way R15 joints turn, how to build common
  poses, and the traps (angle order, rest poses, the floor).
- [reference/moves.md](reference/moves.md): timing and method for walks, runs, idles,
  gestures, strikes and combos, jumps, flips, leaps, dives, stairs, toe stances, landings,
  hit reactions, falls and get-ups, and moods.
- [reference/review.md](reference/review.md): reading pose strips, motion summaries and
  validation findings, and what to change for each symptom.

## The workflow

### 1. Understand the request

- Find out the length, whether it loops, the mood ("tired", "snappy", "heavy"), and
  anything that must stay still or line up with gameplay (a hit at a given moment, a
  marker name). Ask when it matters and you can't infer it.
- `get_workspace` for the rig, then `inspect_rig`. **If it lists no Studio window, ask the
  person to turn on agent access in the Keywright panel, and wait for their answer.** Don't
  write the motion in code or send it through another Studio tool instead, unless they say
  they'd rather not use Keywright. **If any result carries
  `update_needed`, tell the person straight away**, with the fix it gives: until the
  plugin and the adapter match, tools may fail or ignore options you pass, such as a
  picture style. Read its `turns`: they say where each
  part's far end moves for a positive rotation about X, Y and Z on *this* rig.
- If the person has a clip to start from (a guard pose, an earlier version), open a copy
  of it: shared start poses make a set of moves blend together.
- **Ask whether there's an animation they like** of the same kind. Read its keys with
  `read_animation` and compare ranges with yours: how far each joint swings, how bent it
  stays, how far the body leans. It's the quickest way to see what makes theirs work.

### 2. Plan before the first edit

Write the plan out, in your reply or your notes, before editing:

1. **The beats:** the story of the move in a few words each. A heavy punch: load, drive,
   impact, recoil, settle.
2. **The key poses:** one per beat, each with its time (in frames at 30 a second) and
   what it must **read as** in silhouette. "Impact: arm fully extended in line with the
   shoulders, hips and chest turned through, weight on the front foot, rear heel lifted."
3. **The timing:** where the motion is fast (the drive) and slow (the settle). Fast moves
   take few frames; weight takes time to arrive and to leave.
4. **The contacts:** which feet and hands touch the floor, and when they plant and leave.
5. **The clip kind:** curve clips (`format: "curves"`) for nearly everything that flows;
   keyframe clips only for simple posed moves or when the person needs that form.

### 3. Block the key poses

- One `edit_animation` batch for the whole blocking pass where you can. A batch holds up
  to 256 operations; dense clips take several calls.
- On a curve clip, `pose_beat` can block a reach in one pose. Give the beat a marker
  name and frame, pick the supporting foot, and give the hand and gaze targets in studs
  from the rig root (negative Z is forward). Use positions measured for your rig.
  For a right hand on a handle at frame 8, with the left foot planted from the start:

  ```json
  [
    {
      "type": "pose_beat",
      "name": "Reach",
      "frame": 8,
      "support_foot": "LeftFoot",
      "reach": { "hand": "RightHand", "position": [0.8, 0.6, -0.95] },
      "look_at": [0, 2, -8]
    },
    { "type": "pin", "part": "LeftFoot", "time_from": 0, "time_to": 0.2666667 }
  ]
  ```

  Read the miss distance in `out_of_reach_by_operation` if the hand falls short.
  To revise the same beat, use its unique marker name and leave out the frame.
- Pose **from the hips outward**: `LowerTorso` (the hips carry the weight and lead most
  moves), then `UpperTorso`, then the head, then the limbs, then the hands and feet.
- Key **only** the key poses. Don't add in-betweens yet: you'll want to move the keys.
- Curve clips: keys on whole frames (multiples of 1/30 s), written exactly: `0.0333333`,
  `0.6666667`, not `0.033` or `0.667`, which land between frames. A joint first keyed
  later than 0 starts from its rest pose at 0; key it at 0 too if it should start
  somewhere else.

### 4. Look at every key pose

`preview_animation` with `times` at every key pose (at most 8 in one call, so more key
poses take several calls) and `render: true`. Use `mannequin` for the silhouette and weight shift,
`slim` for elbow and knee bends, or `boxes` for the space occupied by each part. Choose
the view that shows the action (side for kicks, walks and jumps; front for waves and side steps; two
views side by side for anything that turns). For each frame, ask:

- Does it read as what the plan says, in silhouette alone?
- Is the **line of action** clear: one curve through the spine into the limbs?
- Is the **weight** believable: the hips over the supporting foot, or deliberately off
  balance and about to fall or step?
- Are the hands, feet and head where they should be, and not inside the body?
- **Judge the upper and lower body separately.** Look at only the legs and hips, then only
  the chest, head and arms. Good legs hide weak arms, and the other way round.

Fix the key poses until every one reads. **Detail never rescues a weak pose.**

### 5. Refine the motion

Now make it move well between the poses. Check each with the motion plot
(`preview_animation` with `samples` 24–48 and `render: true`):

- **Easing, not extra keys.** Let speed build into a strike and bleed off after it. Many
  keys at even spacing look mechanical; a few well-placed keys with good tangents look alive.
  Curve clips: `auto_tangents`, with `snap_at` on impacts that should arrive fast and stop
  dead.
- **Shape the curve where the feeling is.** `auto_tangents` eases everything evenly, which
  is polite and dull. Where speed carries the emotion, set it with `set_tangent` after
  `auto_tangents` (degrees or studs a second; `in` is the speed arriving, `out` leaving):
  - A **duck or slip:** the hips leave the guard with a steep `out` (dropping fast), arrive
    at the bottom with a small `in` (cushioned), hold 2 frames, leave with a steep `out`
    (springing up) and arrive with `in` 0 at a peak a little above the guard, then settle.
  - A **bounce on the balls of the feet:** at each bottom, `in` negative and `out` positive
    (about ±1.3 studs a second for a 0.1-stud bounce), so the bottom is hard and the top floats.
  - An **impact:** `snap_at` on `auto_tangents` does it.
  Then `measure` the part through the move: the numbers should show the shape you meant.
- **Character comes from intent, not from more motion.** Eyes on what the character
  cares about (`aim` the head at it, `weight` about 0.85, a `limit_degrees`), effort in
  the chest (a small crunch as a punch lands, like a sharp exhale), a rhythm that the
  whole body keeps, and small beats between actions: a nod, a shoulder roll, a breath.
- **Overlap and follow-through.** Parts arrive at different times: hips first, then chest,
  then shoulders, head, arms, hands. Offset them by **2–4 frames**: one frame (0.03 s)
  doesn't read as overlap. `overlap` makes arms, hands and the head trail a move and settle.
  It matters where what they hang from moves fast (a punch's turn, a landing, arms thrown);
  on a slow idle it does next to nothing (`largest_overlap_degrees` near 0) and rewrites
  the joints' keys as one a frame, so leave it out there.
- **Never stop everything at once.** A whole body easing to rest together reads as a
  freeze. In a hold, keep something drifting: breathing, a slow settle, the head adjusting.
- **Arcs.** Hands, feet and the head travel in curves. A path with no bow is a straight,
  robotic line. An onion skin (`onion: true`) of the move shows the arc and where each
  limb turns round.
- **No stops mid-swing.** A limb that comes to rest at a key in the middle of a swing, then
  whips on, pops. Put each swing's extreme where the limb really turns round (a runner's
  thigh, just after toe-off), and let the keys either side carry it through. A large
  `largest_speed_jump` in the motion summary points at it.
- **Anticipation.** A small move the opposite way before a big one: a dip before a jump, a
  draw back before a punch, a lean before a run.
- **Asymmetry.** Mirror-image poses, both sides doing the same thing at once ("twinning"),
  look stiff. Vary the amounts, offset the timing.
- **Exaggeration.** On a blocky rig, poses read better pushed further than feels natural.

### 6. Contacts and the floor (curve clips)

Body first, then feet: `place_on_floor` sets the hips height; then `pin` holds each foot
while it's planted; `clear_floor` lifts a swinging foot that scuffs. Re-check the feet
after **any** change to the hips or legs.

**After changing the hips or a leg, `repin`.** Every pin is remembered as a contact
(`read_animation` lists them). Put `{ "type": "repin" }` at the end of the batch that
changed the hips or legs: it pins every contact again, holding each hand and foot where it
was held, with the limbs solved to the new hips, and it never drifts however often you
repin. Don't clear the legs and send every pin again. To move a contact, pin it again:
that replaces it, and every other contact of that limb it shares more than one frame with
(`read_animation` lists what is left). To redo a limb's contacts over new ranges from
scratch, `forget_contacts` with its part, then pin. `forget_contacts` drops ones you no
longer want. Pins with `fit_hips` or
`keep` aren't remembered. Put `clear_floor` after the `repin`, in the same batch: `repin`
takes its lifts in a contact's blend frames as the leg's own motion and eases them toward
the hold, so they come out smaller. If `pin` reports frames out of reach, the hips
are too far from the foot there: lower them, end the pin earlier, or roll the foot onto
its toe (`pivot: "toe"`) for the last frames of the stance. Details for walks, landings,
toe stances and kneeling are in [reference/moves.md](reference/moves.md).

- **Re-keying a swing.** Key the new swing pose between two stances and `repin`: where
  you've changed the leg's keys, `repin` takes them as the leg's own motion. A pin moving a
  foot to a new place replaces its old contact. If a stray key left between stances makes
  a foot jump in a single frame, `clear_keys` the leg's three joints
  (`channels: ["rotation"]`) over the swing, key one clean pose, `auto_tangents`, `repin`.
  `clear_keys` takes the keys at both ends of its range too: to spare the ones the blends
  left on the frames either side, give a range just inside them (0.71 to 0.85, not 0.7 to
  0.867).
- **No seams.** Wherever a pin, `place_on_floor` or `overlap` begins or ends while the part
  is still moving, give it a `blend_in` or `blend_out` of 3–5 frames (`overlap`'s joints are
  still trailing where it ends, unless it runs to the clip's end). A blend eases between the
  hold and the limb's own motion over its frames, so that motion must be near the hold
  there: if a leg's swing is keyed to start before a toe pin's `blend_out` ends, the leg's
  own motion is already far forward and the foot whips through in a frame or two (the
  held toe moves back with the floor, then the foot snaps ahead). Key the leg near the
  toe-off pose over the blend's frames, easing into the swing, then `repin`. A foot pinned at its landing
  spot with no blend jumps there from wherever its swing has it; hips handed to
  `place_on_floor` with no blend drop to its height in one frame. A person sees these as
  jitter; validation reports most as `POP`. To find them, preview with `samples` and
  `sample_from` / `sample_to` around each contact that starts or ends: 48 samples over
  1.6 seconds is one a frame. A `largest_speed_jump` at the contact, or a part whose step
  from one frame to the next suddenly changes by a tenth of a stud or more, is a seam,
  unless it's an impact you meant. **Lift-off is not a seam:** a foot that pushes off and
  leaves the floor (a jump's take-off, a run's toe-off) goes from still to fast in a frame
  or two because it should. Where the leg's own keys already carry the foot up from where
  the pin held it, the pin ends at take-off with no `blend_out`: one would hold the foot
  back toward the floor while the leg straightens and snap the knee. Check it by where the
  foot is, not by its speed: at the pin's last frame and the one after, it should be in
  the same place, going up.
- **Things that aren't in the place.** A `pin` with `position` puts a foot or hand exactly
  where a stair, ledge or box would be, though none is there: a foot on a stair 0.8 studs
  up and 1 deep is at `y` −2.85 + 0.8 on a standard rig (the foot's middle is 2.85 below
  the root at rest). Tell the person the sizes you used, so the real objects can be built
  to match.
- **In a looping clip,** a pin that reaches the end also sets the start. Pin the last
  stance `at` the clip's start (time 0), so the foot comes back to where it began.
- **A foot lifted between pins** (a step in a crouched stance) can still be below the
  floor: the pins bend the planted knees more than keyed angles suggest. Lift it with
  `nudge` (`offset` `[0, 0.4–0.6, 0]` over the lifted frames) instead of guessing angles,
  and lift the first frame by half, or the knee snaps.

**Weight on landing.** For every landing (each step of a walk or run, a jump, a fall),
`measure` `{part: "LowerTorso", along: "up"}` through it: the hips must keep going down for 2–3 frames after the
foot touches, be lowest then, and not hold still while the foot is planted. Hips that are
lowest at the moment of contact, or still through the stance, make the body bounce off the
floor as if it weighed nothing.

### 7. Check, review, and know when it's done

Run `validate_animation`, then review the final version as a whole:

1. A **pose strip** of every key moment, from the views that matter.
2. A **motion plot** of the whole clip.
3. `compare_with: "previous"` (the clip before your last edit), so the revision changed
   what you meant and nothing else; `"r7"` names an earlier revision. If a revision made
   things worse, `restore_revision` brings back an earlier one, whole, or only some joints'
   keys over a range (the hips' own keys after a `place_on_floor`), rather than rebuilding it.

It's done when **all** of these hold:
- Every key moment reads in the strip as the plan says.
- The motion has no stops, pops or straight lines you didn't plan.
- Planted feet stay planted, nothing sinks into the floor, and swinging feet clear it.
- A loop closes: last pose equals first.
- A clip that returns to its starting pose ends in exactly that pose, at rest (`copy_pose` 0 to the end); `END_NEAR_START` and `END_MOVING` say when it doesn't.
- Every landing absorbs: the hips are lowest 2–3 frames after contact (checked with `measure`).
- No seams: every contact that starts or ends mid-motion is blended, checked frame by frame.
- No limb stops mid-swing: no large speed jump you didn't plan in the motion summary.
- `validate_animation` has no errors, and every warning is one you meant. A strike's
  speed can be meant; a sliding foot in a walk isn't.
- You have looked at a strip of the **final** revision, not an earlier one.
- You've run `reduce_keys` over the clip, so a person can still edit its curves.

### 8. Save and hand over

- `save_animation` under a new name. Never replace the person's clip unless they ask;
  then they approve it in Studio.
- Report the beats and key poses with their timing, what you weren't sure of, and what
  you'd try next. Ask the person to play it in the Animation Editor: pose pictures are
  schematics, so how it really looks is their call.
- On feedback, edit the working copy, then repeat steps 4–7 on the parts that changed.
- The person may be watching in Keywright's **live view**, which shows your clip as a
  draft, and you as still at work on it, until you save. So save only what you'd hand
  over, and a rough first pass won't be taken for the result. Notes they write there come
  with your next result as `notes_from_person`, each about a moment of a clip: read them,
  say so, and look at those moments.

## If Studio refuses a change

`STUDIO_NOT_IN_EDIT_MODE` means Studio wouldn't start an undo step, so Keywright made no
change. Ask the person to close the Animation Editor, especially if it's playing a clip,
then try again. If that isn't it, something else is in progress in Studio, such as a
dialog or a drag.

## Habits that separate good results from bad

- **Look after every change.** Revisions break things away from where you were working.
- **Change one thing at a time** when fixing, then look, so you know what fixed it.
- **Use numbers to settle what pictures can't:** `measure` for a reach, a height or a drift
  between parts, `track` for a part's position, `compare_with` for exactly how much changed.
  `measure` and `track` give a part's place from the root part, while the hips' position
  keys are offsets from rest: a hips height measured as h is a position key of h minus the
  height measured at rest (about −0.70 on a standard rig, so −0.40 measured is +0.30 keyed).
- **Reuse.** Start related moves from one shared pose; build cycles from half a cycle with
  `mirror`; close loops with `copy_pose`. When a shared pose changes (a guard lowered in
  the ready clip), carry it into every move with `copy_pose` and `from_clip`, naming only
  the joints that changed, so each move keeps its own feet, timing and markers.
- **Big edits:** an edit takes up to 256 operations and a preview up to 8 times. Block a long
  move in two or three edits; the person may be watching each one in Keywright's live view.
- **Keep keys editable.** After `pin`, `nudge`, `aim`, `overlap` or `add_noise` write a key every
  frame, run `reduce_keys` so a person can still work with the curves.
