import assert from "node:assert/strict";
import { test } from "node:test";
import { measureAll, measureResult, momentsOf, trackFor } from "../../src/render/measure.js";

test("the parts measured are tracked as well as those named, keeping the default parts with samples", () => {
	const measures = [{ part: "RightHand", relative_to: "Head", along: "forward" as const }];
	assert.deepEqual(trackFor(measures, ["LeftFoot"], false), ["LeftFoot", "RightHand", "Head"]);
	assert.deepEqual(trackFor(measures, undefined, false), ["RightHand", "Head"]);
	const sampled = trackFor(measures, undefined, true);
	assert.ok(sampled.includes("LowerTorso") && sampled.includes("LeftHand"), "the plugin's default parts stay");
	assert.equal(sampled.filter((name) => name === "Head").length, 1, "no part twice");
	// Over a whole clip the plugin follows at most eight parts: the measured ones come first.
	const many = trackFor(
		[
			{ part: "UpperTorso", relative_to: "RightUpperArm", along: "up" },
			{ part: "LeftLowerArm", relative_to: "LeftLowerLeg", along: "up" },
		],
		undefined,
		true,
	);
	assert.equal(many.length, 8);
	assert.deepEqual(many.slice(0, 4), ["UpperTorso", "RightUpperArm", "LeftLowerArm", "LeftLowerLeg"]);
});

test("forward is the rig's negative Z, measured from another part or from the root", () => {
	const moments = [
		{ time: 0, positions: { RightHand: [1, 1, -0.5] as [number, number, number], Head: [0, 2, 0.25] as [number, number, number] } },
		{ time: 0.1, positions: { RightHand: [1, 1.5, -2] as [number, number, number], Head: [0, 2, 0] as [number, number, number] } },
	];
	const [reach, height, apart] = measureAll(
		[
			{ part: "RightHand", relative_to: "Head", along: "forward" },
			{ part: "RightHand", along: "up" },
			{ part: "RightHand", relative_to: "Head", along: "distance" },
		],
		moments,
	) as Array<Record<string, unknown>>;
	assert.deepEqual(reach?.values, [[0, 0.75], [0.1, 2]]);
	assert.deepEqual(reach?.greatest, { value: 2, time: 0.1 });
	assert.deepEqual(reach?.least, { value: 0.75, time: 0 });
	assert.equal(reach?.change, 1.25);
	assert.equal(height?.relative_to, "root");
	assert.deepEqual(height?.values, [[0, 1], [0.1, 1.5]]);
	assert.equal((apart?.values as number[][])[1]?.[1], Math.round(Math.hypot(1, 0.5, 2) * 1000) / 1000);
});

test("positions are read from sampled motion, from frames and from a single pose", () => {
	const fromMotion = momentsOf({ motion: { times: [0, 0.5], parts: { LowerTorso: [[0, -1, 0], [0, -1.2, 0]] } } });
	assert.deepEqual(fromMotion.map((moment) => moment.positions.LowerTorso?.[1]), [-1, -1.2]);
	const fromFrames = momentsOf({ frames: [{ time: 0.2, parts: { LeftFoot: { position: [0, -3, 1] } } }] });
	assert.deepEqual(fromFrames, [{ time: 0.2, positions: { LeftFoot: [0, -3, 1] }, facing: {} }]);
	const single = momentsOf({ time: 0.3, parts: { Head: { position: [0, 2, 0] } } });
	assert.equal(single[0]?.time, 0.3);
});

test("facing is the turn about the vertical from the root or another part, counting on through a spin", () => {
	const payload = {
		frames: [
			{ time: 0, parts: { LowerTorso: { position: [0, 0, 0], facing: -30 }, LeftFoot: { position: [0, -3, 0], facing: -10 } } },
			{ time: 0.1, parts: { LowerTorso: { position: [0, 0, 0], facing: 90 }, LeftFoot: { position: [0, -3, 0], facing: 60 } } },
			{ time: 0.2, parts: { LowerTorso: { position: [0, 0, 0], facing: 170 }, LeftFoot: { position: [0, -3, 0], facing: 100 } } },
			{ time: 0.3, parts: { LowerTorso: { position: [0, 0, 0], facing: -150 }, LeftFoot: { position: [0, -3, 0], facing: 120 } } },
		],
	};
	const result = measureResult(
		{
			measure: [
				{ part: "LowerTorso", along: "facing" },
				{ part: "LeftFoot", relative_to: "LowerTorso", along: "facing" },
			],
		},
		payload,
	) as { measured: Array<Record<string, unknown>> };
	assert.deepEqual(result.measured[0]?.values, [[0, -30], [0.1, 90], [0.2, 170], [0.3, 210]], "on past 180, not back to -150");
	assert.equal(result.measured[0]?.change, 240);
	assert.deepEqual(result.measured[1]?.values, [[0, 20], [0.1, -30], [0.2, -70], [0.3, -90]]);
	// From sampled motion too.
	const sampled = measureResult({ measure: [{ part: "LowerTorso", along: "facing" }] }, { motion: { times: [0, 1], parts: { LowerTorso: [[0, 0, 0], [0, 0, 0]] }, facing: { LowerTorso: [0, 45] } } }) as {
		measured: Array<Record<string, unknown>>;
	};
	assert.deepEqual(sampled.measured[0]?.values, [[0, 0], [1, 45]]);
	// Times asked for out of order are unwrapped in time order, and listed as asked.
	const shuffled = measureResult(
		{ measure: [{ part: "LowerTorso", along: "facing" }] },
		{ frames: [0, 2, 1].map((time) => ({ time, parts: { LowerTorso: { position: [0, 0, 0], facing: [0, 120, -120][time] } } })) },
	) as { measured: Array<Record<string, unknown>> };
	assert.deepEqual(shuffled.measured[0]?.values, [[0, 0], [2, 240], [1, 120]]);
	// A plugin that doesn't send facing.
	const old = measureResult({ measure: [{ part: "LeftFoot", along: "facing" }] }, { frames: [{ time: 0, parts: { LeftFoot: { position: [0, -3, 0] } } }] }) as {
		measured: Array<Record<string, unknown>>;
	};
	assert.equal(old.measured[0]?.status, "unavailable");
});

test("a preview's result gains measured only when measurements were asked for, and says when parts are missing", () => {
	const payload = { frames: [{ time: 0, parts: { LeftFoot: { position: [0, -3, 0] } } }] };
	assert.equal(measureResult({}, payload), payload);
	const result = measureResult({ measure: [{ part: "RightFoot", along: "up" }] }, payload) as { measured: Array<Record<string, unknown>> };
	assert.equal(result.measured[0]?.status, "unavailable");
});
