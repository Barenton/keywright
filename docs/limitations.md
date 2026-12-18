# Limitations

What Keywright doesn't do, or doesn't do yet, and what has not been tried.

## Where it runs

- **Studio on Windows only, so far.** macOS should work, but nobody has tried it yet.
- **WSL networking.** Running the AI app and adapter inside WSL works with both WSL's default (NAT) networking and mirrored networking. In mirrored mode, a connection to a port nobody listens on can hang instead of being refused; Keywright allows for this when it starts a broker.
- **AI apps.** Claude Code, Claude Desktop and Codex have each made and saved an animation through Keywright. Cursor and other MCP apps haven't been tried.
- **Installed with Node.js.** Keywright runs from npm (`npx -y keywright@latest`) or from the files on GitHub's releases page, and needs Node.js 22 or later. There is no app bundle or Creator Store plugin yet.

## Rigs

- **R6 and R15.** Use a character under Workspace with a Humanoid and the standard joint hierarchy. Each driven part needs a unique name. The body operations work on both. An R6 arm or leg is one rigid part, so `pin`, `nudge` and `pose_beat` turn it at the shoulder or hip and reach only points at the limb's length from that joint; `fit_hips` lowers the torso for a point too far, and `keep` is not available. `pose_beat`'s `support_foot` tilts the torso sideways so both legs keep their ends. Mirroring requires symmetric joint offsets on both rig types.
- **Extra joints.** You can [mark a Motor6D](guide.md#your-rig) that connects a standard body part to one extra part. Use a unique name of up to 64 characters beginning with a letter or underscore. Letters, digits, underscores, spaces and hyphens are allowed. Standard part names, `Position` and `Rotation` are reserved. Keywright handles up to 32 driven parts in total. Body operations and mirroring cover the standard joints. Extra joint chains and arbitrary skeletons are unsupported.
- **`Motor6D` and `AnimationConstraint` joints.** Both have been measured to behave the same. Joints driven through forces (`AnimationConstraint` with `IsKinematic` off) are reported with a warning by `inspect_rig`, since Studio then moves the parts by physics instead of following the clip: measured on 2026-11-28, a hand ended 2.3 studs and 104° away from where the clip put it.

## Clips

- **Keyframe clips and curve clips** (`KeyframeSequence` and `CurveAnimation`). A keyframe clip can be converted to curves, but a curve clip can't be turned back into keyframes.
- **Curve clips play at 30 frames a second.** Studio goes straight from frame to frame, so a key between frames is never shown at its own value. Keywright warns about such keys.
- **Content Keywright doesn't understand is kept, not edited.** Anything else a clip holds is left as it is, and `validate_animation` counts it as `OTHER_CONTENT`.
- **Clip limits.** A clip can run for 300 seconds and hold up to 2,000 keyframes or 2,000 keys per curve. A rest key added at frame zero counts toward the curve limit.
- **Edit limits.** A batch holds up to 256 operations and up to 2,000 entries across `set_key` and `set_keys`. A frame with both rotation and position counts as one entry.
- **Read limits.** A read or preview can name up to 32 joints. A read returns up to 64 KiB of text, with the rest available in further reads.
- **Saved clips stay in the place.** Saving puts the clip where the Animation Editor keeps that rig's clips, inside the place. Keywright doesn't upload animations to Roblox; publish them from the Animation Editor. Save the place itself to keep them.
- **Deleting a saved clip needs you.** An agent can ask to delete one of a rig's saved clips with `delete_saved_clip`, and you approve or reject it in the Keywright panel; nothing is deleted until you do, and one Studio undo puts it back.

## Seeing the animation

- **Studio previews.** The Poses window shows the driven parts in isolation. It can play up to ten seconds of one or two clips together, sampled at 30 fps. A playback request returns measurements at the two endpoints. Use a separate preview for measurements between them. Clothing, accessories, lighting and other details can differ from the scene. Keywright sends no Studio pixels to the app. Use `render: true` for a separate schematic, including when Studio cannot show the window. Scene screenshots remain disabled.
- **The live view plays one clip at a time.** Choose a working copy from the tabs or follow the latest edit. It shows the clip on a copy of the rig, in the panel or beside the rig; to watch a saved clip on the rig itself, use the Animation Editor. It has been tried on rigs with `Motor6D` joints and with `AnimationConstraint` joints.
- **Notes belong to a working copy.** Each copy keeps its last 20 pending notes until the next successful action on that copy. If two people or tools work on the same copy, the first one to act gets the notes. Closing Studio clears pending notes.
- **The panel's icons are Roblox images.** If one can't be loaded, its button shows its name instead. The panel doesn't list connected AI apps or show validation results.

## The checks

- **Hand support.** The elbow search applies to full hand holds on the rest floor. It samples possible bends at 30 fps, checks the arm against the floor and preserves the hand path. It can miss a narrow opening. It cannot resolve an unreachable hand target, move a shoulder out of the floor or override an explicit elbow direction during the hold.
- **Motion continuity.** The optional scan measures changes at 30 fps. It can miss motion between samples. The restart measurement compares the last and first poses as Studio plays them, without a fade. When a curve ends between frames, its final pose in playback can differ from the last keyed value. The velocity check across a seam needs a looping clip at least four frames long. Positions are relative to the rig root, so a game that moves the whole character during a blend can give a different result.
- **The pose.** Parts are measured as boxes, and a part counts as passing through another when its middle is inside the other's box. A classic head, drawn by a head mesh, is measured at the size it is drawn, 1.25 studs across for the default head, not as its 2-stud part; a head mesh of another shape that is much smaller than its part is reported a little before a hand reaches it, and a large hand can be well inside before its middle is. The checks were tuned on a block R15 rig. Knees and elbows are checked on R15 only. Balance is judged only while the body holds still, against whatever touches the flat floor, with each part weighed by the size of its box, not by its real mass. A pose held up by something else, as sitting on a seat, is reported as off balance.
- **End of a one-shot.** A handoff starts one fade before the last key and follows the outgoing weight for up to half a second past that key, or until the incoming clip ends. A game that switches tracks at a different time needs its own interruption preview.
- **Measurements, not taste.** `validate_animation` finds structural errors, and measures things like speed, loops and contact with the floor. It can't say whether a motion looks good.
- **The default speed limits are measured, not exact.** A joint turning faster than 2,500° a second, or a part moving faster than 40 studs a second, is reported. They were set from real clips (a sprint's foot at 2,054° a second, a backflip's hips at 13.4 studs a second), so ordinary motion stays under them; a fast, snapping strike can still go over and be right.
- **The floor is flat.** It is taken to be the rig's lowest point at rest. Parts are measured as boxes with rounded corners, so a part whose mesh is more rounded than that can be reported a little lower than it looks. A classic R6 arm, leg or torso, a plain block with no mesh, is measured with square corners, as Studio draws it. The lower legs are left out of the floor check.
- **Feet:** when a foot comes down, it takes on the floor's speed in one frame, not gradually. A foot skimming the floor just before it lands can count as touching it.

## Working copies and Studio

- **One request at a time per Studio window.** A Studio window answers requests in order. The plugin stops waiting for a request after 90 seconds and moves on to the next one.
- **Studio can refuse undo steps.** Keywright makes no change it couldn't undo, so when Studio won't start an undo step, the change is refused. It happens with the Animation Editor open: on 2026-11-26, while it played a clip (probably a looping one, which keeps it playing), every change was refused until it was closed. Undo was not greyed out. With the editor open and a clip loaded, or after it had played a short clip through, changes went through. Closing the editor while the agent works avoids it.
- **Playtests don't see edits.** During Play or Run, Studio runs a copy of the place. The agent's edits go to the place being edited, not to the running copy, and show once the playtest stops.
- **Revisions jump after an undo.** Undoing an edit gives the working copy a new revision, and the number can jump by more than one. Read the clip again before the next edit.
- **A working copy outlives its rig.** If the rig is deleted, its working copies stay in the place, but `get_workspace` no longer lists them; it counts them in `unassigned_working_copies`. They are listed again if the rig comes back, for example by an undo.
- **Access is remembered per place.** A place that has never been saved to Roblox can't be told apart from other such places, so access there is off every time it opens.
