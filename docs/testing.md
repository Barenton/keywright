# Testing

What has been tested, and how. The measured numbers are in [Performance and accuracy](performance.md).

## Automated

Run on every push by CI (`npm test` and `npm run test:luau`):

- the handshake, pairing and rotation, and refusal of unauthenticated or forged messages;
- routing and timeouts, and a single broker when twenty adapters start at once;
- the MCP adapter end to end, against a stand-in plugin;
- the single-file release, run as someone who downloaded it would run it;
- every edit operation, the clip checks, saving and working copies, and pose pictures;
- the plugin's settings when several Studio windows write at once, or a write is lost;
- that previews never move or change the real rig;
- the live view's words: whether the agent is at work, the edit line and the clock;
- note delivery across clips with the same name, including failed and cancelled requests;
- an agent waiting for Studio on a broker that has only just started.

The Luau tests run outside Studio, under [Lune](https://lune-org.github.io/docs), so they need no Studio window.

## Measured in Studio

On Windows, with the adapter in WSL, on rigs with `Motor6D` joints and rigs with `AnimationConstraint` joints:

- 10,000 round trips with none lost;
- sampled poses within 0.01° of the stored values;
- the same results from both joint types;
- clips that come back unchanged after a save and reopen;
- a session's network traffic staying on `127.0.0.1`.

## Pose and rig checks in Studio

- Replayed a fall with the hand held on the floor for four frames. With and without a specified elbow direction, the shoulder turned more evenly, the hand kept its position and facing, and both arm segments stayed above the floor after key reduction. Two successive `repin` operations produced identical samples.
- Checked six loops whose first and last poses matched but whose velocity reversed at the join. Both the linear and angular changes showed up on keyframe and curve clips on R6, R15 and an R15 rig with an extra joint. Turning off looping removed the seam findings.
- Replayed 16 clips with the optional continuity scan. Their content hashes and ordinary validation results stayed the same. Checked ten one-shots against two idles with fades of zero, five and ten frames. At the final key, the outgoing track took nine frames to reach zero weight even with a zero fade.
- Compared the last and first poses of those 16 clips with the restart measurements. Two falls moved the hips horizontally by 1.29 and 2.95 studs. Revised copies returned to their starting poses after saving and reopening. Checked endings between frames on R6, R15 and an extra joint with both curve and keyframe clips.
- Compared up to four poses with another clip in the Poses window. Turning access off removed the rendered parts and closed the window.
- Saved and reopened curve clips on an R6 block rig and an R15 rig with an extra `Tail` motor. The sampled joint angles matched after reopening. The R6 check also covered mirroring, a refused pin and conversion of a keyframe clip with a delayed head turn.
- Compared full and compact transition scans for a walk and a run in both directions. Replaying the worst run-to-walk start with a three-frame fade reproduced the measured depth of 0.102 studs. Across fades of two, three, five and eight frames, seven of 204 starts exceeded 0.1 studs when the incoming clip started at zero. Matching stride phase kept all 204 within that limit on this pair.
- Played and edited both keyframe and curve clips in Studio’s Animation Editor on R6 and on R15 with a tail. Moved the middle pose from frame 12 to frame 15, then opened each **Automatic Save** in Keywright. The three sampled poses matched the originals at the corresponding times. The event marker stayed at frame 12. Each round trip stayed in one Studio session.
- Checked the operations reported for R6 and R15, including an asymmetric R6 rig. Unsupported batches failed before loading the referenced clip and left the revision and content unchanged.
- Played a one-second walk alongside a 0.7-second run. At the midpoint the two clocks read 0.500 and 0.350 seconds. Checked scrubbing, looping, half speed, stopping at the end and comparison with the previous revision. With the shorter clip first and no retiming, the run held at 0.700 seconds while the walk reached 1.000. Turning access off during playback emptied the window.

## Checked in Studio by hand

- pairing, from a terminal and through an AI app, and reconnecting after a plugin reload;
- two Studio windows on two places, each remembering its own access, also when both are switched on at the same moment;
- one undo reverting exactly one batch, and a failed batch leaving nothing behind;
- a save refused for a clip with structural errors;
- pose pictures that match the Animation Editor;
- saved clips that load and play in the Animation Editor;
- edits and saves with the Animation Editor open, and during Play and Run;
- the beta demonstration (a three-second wave with a hold, adjusted from the pose pictures, validated and saved) in Claude Code, Claude Desktop and Codex, with Claude Code and Codex running in WSL;
- WSL with mirrored networking: Studio reaches the broker in WSL with no extra step, and the broker can't be reached from the network;
- deleting a saved clip: approved, undone, asked again, and rejected in the panel;
- an undo that restores only a curve's keys giving the working copy a new revision, and an edit to the old revision refused;
- the live view on a rig with `Motor6D` joints, playing a keyframe clip as the Animation Editor does, and on a rig with `AnimationConstraint` joints, in the panel: reloading after each edit, turning and zooming the camera, following a clip that travels, the agent's status through working, draft and saved, the parts an edit changed lighting up, playing once or looping, the speeds and the bar, a note sent from the panel arriving with a tool result, and the layout from a narrow column to a large window. Its first version was also tried beside the rig, in the place.

## Not tested yet

- macOS;
- Studio screenshots, which are switched off;
- note delivery across several Live View tabs, the newer controls beside the rig, and its status after a save is undone;
- AI apps other than Claude Code, Claude Desktop and Codex.
