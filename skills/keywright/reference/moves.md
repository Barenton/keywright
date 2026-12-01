# Building common moves

Times are in frames at 30 a second (Studio plays curve clips at 30). These are starting
points from moves that worked; adjust them to the mood asked for. Faster reads as lighter
and snappier, slower as heavier or tired.

## Strikes: punches and kicks

| Beat | Punch (frames) | Kick (frames) | Notes |
|---|---|---|---|
| Guard | 0 | 0 | Start from a shared guard pose so moves chain |
| Anticipation / load | 3–6 | 4–6 | Hips turn back, weight shifts, fist draws or knee lifts into the chamber |
| Drive | 2–4 | 2–4 | Fast. Hips lead, then chest, then the arm or leg |
| Impact | hold 1–3 | hold 1–3 | Fully extended, the line of action through the whole body |
| Recoil | 4–8 | 4–8 | Retract along a **different path** from the strike, not straight back |
| Settle to guard | 6–12 | 8–14 | Slow; overshoot a little and settle |

- The hips start the move and the fist or foot finishes it: offset hips, chest, upper arm,
  forearm and hand by 2–3 frames each.
- `snap_at` the impact key on the striking limb (curve clips), so it arrives fast and
  stops dead. A good snap usually stays under the 2,500° a second limit; if a speed
  warning does come at the impact, it's meant.
- **A roundhouse's standing foot pivots** as the hips turn over: up to 90–120° between the
  stance and the impact. Pin it with `on_floor`, `pivot: "toe"` and `swivel: true` over the
  whole kick: one pin, turning with the hips. Without `swivel`, a pin keeps the foot's
  facing from `at` and the hips twist the leg against it.
- **A roundhouse to start from** (right leg, from a stance with the hips at −30 Y): the
  chamber at about frame 9, the hips turned to +55 Y and tilted +15 Z, the thigh X 45 and
  Z 60 (out to the side), the knee −130; the impact at about frame 13, held 2 frames, the
  hips at +85 to +88 Y and +22 Z (leaning away), the chest −25 Y and +8 X against them, the
  thigh X 12 and Z 76, the knee −5; the chamber again by about frame 19 (thigh X 50, Z 55,
  knee −125), the foot down by frame 24 and settled by 33. Move the hips over the standing
  foot as it turns: about 0.3 studs toward it and 0.6 forward by the impact. Measure where
  the hips face with `measure` (`along: "facing"`).
- A kick's **chamber** (knee up, foot tucked) comes before the extension and again before
  the foot comes down. Without the second, the leg swings like a pendulum.
- **The fist turns over as it lands:** from the guard, where the palm faces in, it rotates
  palm-down through the drive, flat at impact. Turn it mostly from the shoulder: the right
  upper arm about +60 Y, the forearm about +20 more (the left −60 and −20), starting
  partway through the drive, so the elbow swings out and the arm turns over as one. A
  forearm twisted alone faces outward against the upper arm. A fist that lands palm-in
  reads as a push, not a punch. Check it in a front strip at the impact.
- **Back to the guard, at rest:** a strike that recovers to its stance ends in exactly the
  pose it began in (`copy_pose` from 0 to the last key, for every joint), arrived at a few
  frames before the end and held, or eased into with flat tangents. Ending a little off
  the start, or still moving, shows as a snap when it stops, when it loops in the
  Animation Editor, or when the next move takes over: `validate_animation` reports
  `END_NEAR_START` and `END_MOVING`.
- **Never two equal values in a row on a swing:** where a key mid-swing has the same value
  as the one before on a channel, `auto_tangents` takes it for a turning point and stops
  the limb there, and the strike reads as a push. Give every key on the way a value
  further along, and check the drive's speed with `measure` or a motion plot.
- **A hand held at the face** (a guard) is pinned with `relative_to` the head or chest and
  `hold: "position"`, so the hand keeps its own turn; with the default `hold: "full"` it
  keeps the turn it has at `at`, which can flip it as the arm moves.
- **The guard on a bladed stance** (hips turned 25–35° with the rear foot back): to bring
  the rear fist to the chin, twist the upper arm in, not across. A starting point for the
  right arm: upper arm X 60, Y +75, Z −15; forearm X 110 (the left: Y −75, Z +15). Once
  the arm is raised forward, a Z turn swings it about a tilted axis and barely moves the
  fist; the twist brings the bent forearm across to the face. Measure the fist from the
  head (`measure` `right` and `forward`) and adjust.
- **Keep the fist's path straight:** from a guard with a twisted upper arm to the extended
  impact, the angles' in-betweens can swing the fist across the centre line, a hook's
  path. Track it over the drive (`measure` the fist `right` of the head, every frame),
  and if it strays, key the arm halfway out on the straight line a frame or two before
  impact, with the upper arm's twist partly taken off (Y nearer 0 than the in-between
  gives). Don't straighten the path with Z: on an arm raised forward and twisted, a Z turn
  swings it about a tilted axis and lifts the fist instead.
- **Check the fist's turn:** from the side (`left` or `right`), the dark mark on each hand
  is its palm: palm-down at impact puts it under the fist. From the front the fist covers
  the face at impact, and from above a palm-down mark is hidden.
- The non-striking arm guards the face or pulls back to balance the strike. A guard hand
  turns away with the chest as the strike drives through: to keep it at the face, pin it
  `relative_to` the head with `hold: "position"` over the whole strike, from before the
  wind-up until after the settle, not only through the drive. Where the head is held
  toward the opponent (`aim`) while the chest turns more than about 30° under it, as a
  cross from a bladed stance does, the shoulder swings away from a point held to the head,
  and the pin falls short at one end of the move or the other (`cause: "too_far"`): pin
  it `relative_to` the `UpperTorso` instead, at the chin, so the shoulder turns with what
  the hand is held to.
- **Check:** the reach at impact with `measure` (the fist from the head, `forward`, the
  impact's time in `times`); and an onion skin of the drive with the fist tracked: the arm
  should turn round once, at the load, and the fist travel in a slight arc to the target.
- Keep the planted foot pinned; let the rear heel lift on a punch (`pin` with `pivot: "toe"`).
- A hook's forearm crosses in front of the body, which a front view foreshortens until it
  looks wrong: check hooks and uppercuts from `top`, where the elbow out and the forearm
  across read plainly.

## Fighting combos and shadow boxing

A combo is strikes joined by the body's rhythm, not strikes in a row. What made one feel
alive, as a 2.4 s loop:

- **A stance with a rhythm:** side-on (hips about −30 Y for an orthodox stance), knees
  bent, the rear heel up, bouncing on the balls of the feet about twice a second with
  hard bottoms (see Shape the curve, in the workflow).
- **Each punch:** a load of 1–2 frames, the impact 2 frames later with `snap_at`, a
  one-frame recoil slightly short of full reach, back to guard by 3–4 frames after.
  A forearm snapped straight over 2 frames can pass the floor checks' 2,500° a second;
  arrive a little slower (a smaller `in`) or give it a third frame.
- **Power from the ground:** the hips turn a frame before the fist lands and the chest
  with it; the cross over-rotates a little; the rear heel rises as the weight drives in.
- **Footwork:** the lead foot steps in on a jab and the rear foot drags up after it; step
  both back to reset before the loop closes. Raise the stepping feet with `nudge`.
- **A slip:** after a straight punch, drop under the counter (hips down about 0.5 stud,
  chest forward and to the side), hold, and spring up into a hook: slip and rip. Shape it
  with tangents, as in the workflow.
- **Eyes on the opponent:** `aim` the head at a point about 12 studs ahead at head height,
  `weight` 0.85, `limit_degrees` 70, then a light `overlap` on the head. The face then
  stays toward the opponent through every turn and the duck.
- **Life between punches:** the guard hands paw a little (`add_noise` on the upper arms,
  1–2°), the chest breathes (`add_noise`, 1°), a nod or shoulder roll before the loop starts again.

## Walk cycle (looping, made on the spot)

- **Length:** 30 frames (1 s) for a normal walk; 36–40 for slow or tired; 24 for brisk.
- **Key poses** for one leg, over half the cycle: contact (heel down, leg forward), down
  (weight lands, knee bends, hips lowest), passing (the swinging leg passes the standing
  one, hips highest), up (pushing off the toe).
- **Build:** key one side (one leg and the opposite arm) over the whole cycle; `copy_pose`
  the first frame to the last; then `mirror` `left_to_right` with `offset` half the cycle
  builds the other side. Pin that side's foot first and the mirror carries its contacts to
  the other foot too, so after any fix to the keyed side, mirror again and `repin`; fixes
  are typed once, not for each leg.
- **Hips:** they rise and fall twice per cycle (lowest just after each contact) and sway
  toward the standing leg. Key the hips' height yourself and `auto_tangents` them, as for
  a run: `place_on_floor` works from the legs as keyed, before the pins correct them, so a
  leg keyed a little off makes a one-frame dip in the hips.
- **Feet:** pin each foot over its stance with `on_floor: true` and `travel` (or
  `travel: "match"`), since on the spot the planted foot moves back steadily under the
  body; without `on_floor`, a pin holds a foot where the keys left it, sunk or lifted. Roll it: `pivot: "heel"` with a
  small `roll` as it lands, flat, then `pivot: "toe"` with `roll` up to 20–30 as it pushes
  off. Swing the foot ahead in the air and let it pull back as it lands, so it meets the
  floor moving with it. `clear_floor` (clearance 0.05–0.1) on the swing stops scuffs.
- **Swing:** the knee bends most, about 60–70°, just after toe-off, and the thigh swings
  forward to about 30–35° before the heel lands. A foot key turns the foot from the shin,
  so with the knee bent the foot hangs toes down unless it is keyed up: about +35 X at
  passing keeps it level, easing back to about 0 by the heel strike. A lower swing
  scuffs, late in the swing most of all, as the hips drop toward the next contact while
  the leg reaches forward.
- **Starting numbers** for a 1-second walk on this rig: the hips about 0.05 studs below
  rest at passing and 0.13 at their lowest (position y −0.05 and −0.13); at the heel
  strike, the front thigh about +40 X and its knee about −23 X (lower leg), which is what a
  heel pin solves there. Key the contact pose near that: a leg keyed straighter sits in the
  floor late in the swing, `clear_floor` lifts it a long way, and the foot stops for a
  frame mid-swing (`validate_animation` reports a `STALL`). A `clear_floor` lift over about
  0.05 studs means the swing wants keying higher.
- **A moving floor and the blend in:** with `travel`, a pin's held point moves with the
  floor through its `blend_in` too, so where the blend starts the point is ahead of where
  the heel lands. Key the swing's forward extreme at the frame the blend starts, the foot
  slowing into it, so the foot meets the floor already moving back with it.
- **Hip height** trades reach against clearance: too high and the planted leg can't reach
  (`pin` reports frames out of reach); too low and the swinging foot scuffs. Adjust the
  hips and add `repin` to the same batch: the feet stay where they were planted.
- **Upper body:** arms swing opposite the legs, with `overlap` on the forearms. The chest
  turns opposite the hips. `aim` with `hold` steadies the head.
- **Check:** a pose strip at contact, down, passing and up from the side; `validate` for
  `FOOT_SLIDE` and `FOOT_SCUFF`; a motion plot for even speed through the cycle; and `measure`
  `LowerTorso` `up` at every frame of one step: lowest 2–3 frames after contact, never holding.

## Run cycle

- 16–22 frames for the cycle (a jog about 20–22, a sprint 16), and an **even** number: the
  other side is the first mirrored half a cycle later, and an odd cycle puts that half
  between frames, so its keys and contacts can't be mirrored exactly. Faster and longer
  flight than a walk, with **no** frame where both feet touch: each foot's stance is
  short, and both are in the air between.
- A forward lean (hips and chest −X: 10–15° together for a jog, 25–30° for a sprint) with
  the head tipped back to stay level, and the chest twisting against the hips.
- **The arms drive the run.** Each upper arm swings well forward **and well back**, about
  ±60° (a sprint, +75° to −65°), peaking forward as the opposite foot is at mid-stance.
  The elbow stays bent all through, a little more as the arm comes forward (forearm about
  100 X) and a little less as it goes back (about 80), never straight; at one angle
  throughout, the arm swings as one stiff piece. For a jog, a starting point: the upper
  arm X 45 forward and −65 back, the forearm 100 and 80.
- **The swing is forward and back, beside the body, not across it.** Twist the upper arm
  in only a little at the forward peak (Y about 20, right + and left −, back to 0
  behind), so the hand comes up to chest height in line with the shoulder, not toward the
  middle, and at the back reaches the hip or behind it. A larger twist (35–45) swings
  the forearms across the chest at shoulder height: the pump of a power walk, which is
  what the upper body then reads as, however well the legs run. Arms that swing mostly
  forward, with little backswing, look like jogging on the spot at a crossing.
- **What makes the upper body read as a run:** the lean, the arms' range, a chest that
  twists against the hips (±10–15° Y) and dips with each landing a frame or two after the
  hips, and loose hands and forearms trailing the swing (`overlap` on the forearms and
  hands, `lag` about 0.06, `bounce` 0.2, `limit_degrees` 20). Check it in a side strip at
  both arm extremes, and from the front, where the hands should swing about in line with
  the shoulders, not across the chest (`measure` the hand `right` of the `UpperTorso`).
- **The feet stay apart, under the hips, not in line.** On a blocky rig the feet already
  touch at rest (their middles 0.475 studs either side), so feet that land in line overlap
  from the front, and the whole run reads as a power walk however the legs swing seen
  from the side. Plant each a little wider than at rest, about 0.6 studs out (`position` x
  −0.6 and +0.6), and don't turn the thighs inward. The hips' turn carries a foot behind
  the body toward the middle, so angle the swinging thigh slightly outward while its knee
  is folded (Z about −7 on the left leg, +7 on the right, easing to about −3 before
  contact). Check from the front: `measure` `LeftFoot` `right` of `RightFoot` stays about
  −1 stud through the cycle.
- **A long stride:** the foot lands well ahead of the hips (about 0.8 studs on this rig)
  and pushes off well behind them; a foot landing barely ahead, with a short push-off,
  reads as a walk. `measure` the foot `forward` of the `LowerTorso` over the cycle: a
  change of about 2.5 studs or more.
- **Starting numbers** for a jog on this rig (a 20-frame cycle: 7 frames on each foot, 3 in
  the air between): the hips 0.25 studs below rest at contact, 0.38 at their lowest 3
  frames after it, and 0.12 at their highest, in flight, 2 frames before the next contact;
  a lean of about −9 X on the hips and −6 on the chest, the head +10 to stay level; the
  hips turned with the leg in front (Y −6 at the left contact, +6 at the right) and the
  chest against them (±12). Pin the stance flat for 5 frames from a `position` 0.8 ahead
  (z −0.8) with `on_floor` and a `travel` of about 8.4 studs a second, then 2 frames on the
  toe (`roll` [0, 35]). Swing keys for the left leg, contact at frame 0: toe-off (frame 7),
  thigh −30 X, knee −25, foot −30; frame 10, thigh −12, knee −100, foot −25; passing
  (frame 13), thigh +28, knee −125, foot −10; reaching (frame 16), thigh +72, knee −75;
  frame 18, thigh +68, knee −35.
- **The hips' height over one step** (contact at frame 0, a 10-frame step): coming down
  at contact, still sinking for 2 frames (the absorb, lowest at frame 2), rising through
  push-off, highest in mid-flight, falling to the next contact. Key the hips' position
  and run `auto_tangents` on them; don't leave it to the legs.
- **The stance:** pin the foot flat from contact for about two-thirds of the stance, then
  `pivot: "toe"` with a `roll` of 25–35 for the push-off, both with the same `travel`.
  Pinning flat through toe-off leaves the leg out of reach as the hips rise. Run the toe
  pin a frame past the moment the toe leaves, with a `blend_out` of about 3 frames: a
  shorter blend pulls a foot still near the floor across it, which reads as a scuff.
- **The swing:** the thigh turns round just after toe-off and swings forward smoothly; it
  must not stop partway. The knee folds as the foot passes under the body, the foot well
  clear of the floor (a few tenths of a stud on a standard rig), then the leg reaches
  forward and pulls back so the foot lands moving with the floor. At the hips' height in
  flight the leg can't reach much further ahead than where the foot lands, so the
  pull-back is short. If the motion summary shows the foot stopping in the air just before
  it lands, set the last two frames before contact with a `pin`, `hold: "position"`, from
  a point a little ahead and above the landing (about 1.1 studs ahead and 0.3 up on this
  rig) with a `travel` that brings it to the landing point at contact, then `clear_floor`
  over those frames. The foot then comes down moving back, without a stop.
- Build the cycle as for a walk: one leg and the opposite arm keyed, then `mirror` with
  `offset` half the cycle.
- **Check:** `measure` `LowerTorso` `up` over a step (lowest 2–3 frames after contact);
  the feet's height at passing for clearance; the motion summary for a speed jump in the feet (a
  thigh stopping mid-swing); that the head doesn't simply ride the hips (`aim` with
  `hold`, about half weight, steadies it); a side strip at the arms' extremes, where the
  back hand should reach the hip or behind it; and a front strip, where the feet should
  stay apart.

## Idle

- 2–4 s loop. The body almost still but alive: breathing in the chest (small −X/+X on
  `UpperTorso`, 1–2°), a slow weight shift between the feet, the head adjusting.
- `add_noise` on the chest, head and arms (1–3°, `frequency` 0.3–0.8) gives life without
  a visible pattern; over a whole looping clip it ends where it began.
- **Hips first, then feet:** noise or offsets on the hips move the feet with them, so add
  them before pinning the feet, or pin again afterwards (`fresh: true`).
- **Centre the stance:** a pin holds each foot where it is at `at`, so pin the stance at a
  frame where the hips are over the middle of the feet, or give each foot's `position`
  (feet about ±0.5–0.6 studs either side, `track` `LeftFoot` and `RightFoot` to read
  them). Pinned at a frame where the hips are shifted to one side, the stance is planted
  off-centre, one foot wide and the other close in, and the weight shift sways about the
  wrong point.
- **A breath over the whole loop:** an `add_offset` whose range and blends reach round the
  loop's end must either be the whole loop exactly (0 to its end, no blends) or leave at
  least 0.1 seconds of it out.
- Nothing may freeze: check the motion plot for holds.
- Fighting idle: a bounce on the balls of the feet, the guard moving a little.

## Gestures: waves, points, nods

- **Wave:** raise the arm (0.4–0.5 s), a brief hold at the top, 2–3 swings of the forearm
  of about 50° each (0.3 s per swing), the hand trailing each swing by a few degrees, then
  lower. Lean the body slightly away and tilt the head toward the hand. Watch that the hand
  clears the head at the inward swing.
- **Point:** turn the head toward the target first, then the chest, then the arm. `aim`
  can keep the head on the target.
- Gestures read from the front; check them in a front strip.

## Jumps and landings

| Beat | Frames | Notes |
|---|---|---|
| Anticipation crouch | 6–10 | Hips down, knees bent, arms swing back |
| Push-off | 3–4 | Legs straighten as the hips rise; arms swing up |
| Rise and fall | depends on height | Ease out of the push-off and into the landing |
| Landing | 1–2 | Feet touch first |
| Absorb | 4–8 | Hips keep dropping for 2–3 frames after the feet are flat (on a toe-first landing, count from the heels coming down, not the toes touching), then hold and begin to rise; knees bend, arms come down a frame or two after the hips, head one after that |
| Recover | 8–12 | Rise back to standing |

- The hips must rise **with** the legs straightening, or the feet push into the floor just
  before take-off. Add hip keys there if a strip or `track` shows it.
- **Standing at the start or the end:** `soft` on a pin bends a leg straight at rest and
  leaves the foot a little off the floor, so the clip no longer starts or ends at rest. Pin
  the stance at the rest frames without `soft`, and ease the hips' first drop and last rise
  instead: a near-straight knee turns fast for a small move of the hips.
- **Check the absorb** with `measure` `LowerTorso` `up`: lowest several frames after
  touchdown, not at it.
- **Arms that lag a landing:** `overlap` follows turns, so on a landing where the body only
  drops, without turning, it does nothing. Key the lag instead: the arms a frame or two
  behind the hips going down (`add_offset` on the upper arms, a few degrees up as the hips
  drop, easing out over the absorb).
- Pin a landing at the **settled** pose (`at` set to the end of the range), not at
  touchdown, or the foot is held where it first touched. End the pin, and any `blend_out`,
  where the foot leaves the floor, or it slides.

## Flips and somersaults

- **Airtime sets the height.** Under one gravity, height grows with the square of the
  airtime: about 0.5 s in the air is a rise of about 1.3 studs; 1 s is about 4.4 studs,
  nearly the rig's height. A double backflip needs about 1 s.
- **Key the hips' path as a parabola,** a key every 2–3 frames: the height at fraction
  `s` of the flight is `4 × peak × s × (1 − s)` above the line from take-off to landing,
  and the travel is even across the floor.
- **The turn** (`LowerTorso` X, + backwards) is slow as the body opens at take-off, fast
  in the tuck (thighs to the chest, the arms hugging the shins), and slows again as the
  body opens to spot the landing. A double turns at about 1,000° a second in the tuck.
- Count past 360 (see the rig notes), and land with the absorb of any jump.

## Long leaps

- The last step before take-off is lower and longer, to load. The take-off foot rolls to
  the toe; the arms throw up.
- A split in the air: the lead leg level and straight, the rear leg extended behind,
  the feet pointed (foot about −55 X), the arms in arabesque (one forward, one to the side).
- Land on the lead foot and let the trailing leg come down and forward **high**, under
  the body, before it touches: brought straight forward low, it scuffs the floor.

## Toe stances: tiptoe, relevé, pointe

- **Don't guess the hips' height.** On a nearly straight leg, 0.08 studs too low bends the
  knee about 30°, and too high leaves the toes short of the floor. Key the legs straight
  with the feet pointed (about −60 X), run `place_on_floor` with `mode: "touch"` over the
  stance, and only then `pin` each foot with `pivot: "toe"` and a `roll` that matches (60).
- **Rising onto the toes from flat:** `pin` with `pivot: "toe"` and `roll` from 0 to 60
  over 3 frames, the hips rising with it.
- **Small steps on the toes** read better with a clear lift (knee bent 40–70°) than as a
  shuffle, which the floor checks call sliding.
- Arms in fifth overhead: raise them (`UpperArm` about 168 X) and twist them about their
  length (Y about ±40) with the elbows bent about 30°, so the hands nearly meet above the
  head. Without the twist they make a goalpost; with too much, they cross.

## Stairs and ladders

There are usually no stairs in the place: pin each foot by `position` where a stair would
be (see Things that aren't in the place, in the workflow), and tell the person the sizes.

- A step every 14 frames for an ordinary climb. Each foot goes up **two** stairs per swing,
  since the feet alternate stairs.
- **Order within a step:** the lead foot lands on the next stair with the knee well bent,
  the hips still at the lower stair's height; the trailing foot rolls onto its toe and
  leaves 2 frames later; only then do the hips rise over the lead foot, over about 7 frames.
  Raise the hips before the trailing foot leaves and its leg can't reach.
- **The swing:** one clean high-knee pose in the middle of it (thigh about 70 X, knee about
  −100, foot up 10), the foot easing onto its stair with `blend_in` 3 frames and off the
  last with `blend_out` 5.
- A lean of 5–10° into the stairs, the eyes on the stairs ahead (head −15 to −20 X), the
  hips swaying a little over each standing foot, the arms swinging gently.
- **Check:** the feet at every frame around each lift-off and landing for seams (see the
  workflow), and each pin's reach.

## Dives

From a board or ledge, as a swimmer dives:

- **Set:** feet together at the edge, a look down, a breath.
- **Load (about 15 frames):** the arms rise overhead, then swing down and back as the knees
  bend and the body leans out over the edge; the feet roll onto the toes (`pivot: "toe"`,
  `roll` [0, 45]).
- **Drive:** the legs straighten and the arms throw forward into a **streamline**: arms
  overhead, hands together, the head tucked between them, the body straight and the feet
  pointed. The body keeps tipping forward through the air (`LowerTorso` X negative).
- The hips follow the same ballistic arc as any leap (see Flips): a dive from a 3.2-stud
  board rising 1.5 studs above it lasts about 0.8 s to the floor.
- To land on the feet instead of the hands, tuck halfway down and turn the rest of the way
  (a forward turn to −360), opening the legs 2–3 frames before contact.

## Superhero landing (three-point landing)

- **Order of contact:** the front foot lands, the rear knee drops to the floor 3 frames
  later, and the fist strikes the floor 2 frames after the knee. Each gets its own beat.
- **Pose:** the front shin vertical with the thigh near level; the rear knee down, its shin
  back along the floor, toes tucked (`pin` `pivot: "toe"`, `roll` about 40); the free arm
  thrown back and out.
- **The body folds right over the front knee** (`LowerTorso` about −20 and `UpperTorso`
  about −50 from upright), or the fist can't reach the floor: the arm is shorter than it looks.
- **Contacts:** `place_on_floor` `touch` with `parts: ["RightLowerLeg"]` (the kneeling leg)
  puts the knee down; then pin the front foot, the tucked toe and the fist `on_floor`.
  Each pin moves the knee a little, so run that pair twice. Bring the hips in with
  `blend_in` 3, and the fist down from above with `blend_in` 2.
- **The look-up:** hold the fold for a beat with the head down, then snap the head up to
  look straight ahead (+60 X or so) while the body stays folded, so the fist stays planted.

## Hit reactions

- The part that's hit moves first, then the rest in a wave: for a hit to the face, the head
  snaps back, then the chest, then the hips. 1–2 frames of snap, 6–12 of recovery.
- Recover with an overshoot past the start, then settle. A stagger step sells a big hit.

## Falls and get-ups

- **Fall:** the knees give, the hips drop, the body rotates as a whole toward the floor; the
  arms reach to break it. Speed builds: it's slow at first and fast at the end.
- **Timing** for a fall from standing: the knees buckle over 4–6 frames, the body drops
  over 6–10, speeding up, the impact takes 1–2 with a small rebound over 3–4 (the head a
  frame after the body), and the body settles over 6–10 more. A sit-down fall is the same,
  the hips meeting the floor first.
- **On the floor:** `place_on_floor` with `mode: "touch"` and the parts that should rest
  (name the torso rather than the head for lying on the back: the head's box is deeper;
  name the thighs, `LeftUpperLeg` and `RightUpperLeg`, with the hips when sitting, or the
  body sits on its heels). It replaces the hips' position keys over its range with one a
  frame: to run it again after changing the pose, bring back the hips' own keys first
  (`restore_revision` with `joints: ["LowerTorso"]`, `channels: ["position"]` and its
  range), or it works from its own result.
- **A hand breaking the fall:** pinned flat with `on_floor`, the wrist sits about half the
  hand's height above the floor, so the arm must come down to it: bring the body low enough
  that the shoulder is within an arm's length (`cause: "too_far"` says it isn't), the arm
  reaching forward and down, and blend the hand in over 2–3 frames as it lands.
- **Arms near the floor:** the floor stops an arm that `overlap` trails down onto it
  (`frames_stopped_by_floor` counts those frames); still give it a `limit_degrees` and a
  `blend_out`, and check `validate_animation` for `BELOW_FLOOR` on the upper and lower
  arm. An upper arm keyed into the floor is lifted with `clear_floor` on `LeftUpperArm` or
  `RightUpperArm` over those frames, with blends: it turns the arm up at the shoulder.
  Then the lower arm, if it still sinks, and repin a hand held on the floor.
- **Get-up:** roll to the side or sit up, plant a hand and a foot, push up; each stage
  needs its own contacts pinned. Weight moves over the planted foot before the body rises.

## Moods

The same move reads differently through timing and posture. Change these on top of a
finished clip, a few joints at a time, and compare with `compare_with`:

| Mood | Timing | Posture and detail |
|---|---|---|
| Tired | Slower recoveries, longer holds, late starts | Head and hands lower, chest sunk forward, heavier landings (deeper absorb), a breath you can see |
| Cocky | Relaxed, uneven rhythm; fast only where it counts | Chin up, hands low, chest open, extra head movement, a shoulder shimmy or a pause to show off |
| Angry | Fast, short holds, combinations run together | Shoulders up and forward, head down with the eyes on the target, wider stance, strikes thrown longer and harder |
| Afraid | Hesitant starts, quick retreats | Hunched, arms close and up, weight back, the head turned partly away |
| Joyful | Bouncy, springy overshoots | Chest up, arms wide and high, lighter landings, a bounce in every step |

## Turns and spins

- Lead with the head and eyes, then the chest, then the hips, then the feet.
- In a spin, the planted foot must stay put while the hips turn about it: pin it with
  `on_floor`, `pivot: "toe"` and `swivel: true`, so it stays flat on the ball of the foot
  and turns with the leg instead of keeping one facing; give the hips room (lowered, and
  moved over the foot) or the leg can't follow the ankle round. Check with a strip from
  above (`top`) or two views.
