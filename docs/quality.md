# Quality baseline

A small, fixed set of animation requests, made the same way for each release, so that a change to Keywright's tools or guide can be judged by what agents produce with it rather than by impression.

## The requests

Each is given, word for word, to a fresh agent: one that knows nothing but Keywright's own tools and guide, as a person's agent would. All are for a standard R15 rig.

1. **Walk.** "Make a 1-second looping walk cycle, made on the spot, relaxed and natural."
2. **Idle.** "Make a 3-second looping idle: standing at ease, breathing, with a small shift of weight."
3. **Cheer.** "Make a 2-second cheer: a happy jump of both arms into the air, then back to standing."
4. **Cross.** "Make a 1.2-second heavy right cross from a fighting stance, with the recovery back to the stance."
5. **Jump.** "Make a 1.5-second jump on the spot: a crouch, the jump, and a landing that absorbs the weight."
6. **Run.** "Make a 0.7-second looping run cycle, made on the spot, light and athletic."
7. **Kick.** "Make a 1.2-second right roundhouse kick from a fighting stance, with the recovery back to the stance."
8. **Fall.** "Make a 3-second fall: knocked backward off the feet onto the floor, then getting back up to standing."

Requests 6 to 8 were added for 0.14.0, once the first five read as asked; compare them from that release on.

The agent is told the Studio session and rig to use, to save the result under a given name, and to leave everything else in the place alone. It is not told how to animate: that is what is being measured.

## What is recorded

For each request:

- **Effort:** tool calls (by tool), revisions of the working copy, and elapsed time.
- **Checks:** `validate_animation`'s findings on the saved version, and any contact problems (`pin` frames out of reach).
- **The result:** the saved clip, and a pose strip of its key moments.
- **A person's judgement:** each clip played in Studio and scored from 1 to 5 for how well it reads as what was asked, without knowing which release made it.

Results are kept with the person running the comparison, not in this repository: the scores are one person's judgement.

Validation passing is not a score: it finds structural errors and measures, and a clip that passes can still look wrong.

## Comparing

Compare a release with the one before first, by the same requests, rig and scoring. A comparison with another tool uses the same requests, rig, lengths and scoring, and keeps first-pass results apart from results after revisions the person asked for.
