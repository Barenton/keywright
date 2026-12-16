// Every operation edit_animation publishes, of both kinds of clip; each says which clips it is for.
import { z } from "zod";
import { bodyOperations } from "./bodyOperations.js";
import { curveOperations, MAX_KEY_ENTRIES } from "./curveOperations.js";
import { keyframeOperations } from "./keyframeOperations.js";
import { sharedOperations } from "./sharedOperations.js";

export const operations = [...keyframeOperations, ...sharedOperations, ...curveOperations, ...bodyOperations] as const;

export const editBatch = z
	.array(z.discriminatedUnion("type", operations))
	.min(1)
	.max(256, "A batch holds up to 256 operations. Use set_keys to group several frames of one joint on a curve clip.")
	.superRefine((batch, context) => {
		let entries = 0;
		for (const [index, op] of batch.entries()) {
			if (op.type === "set_keys") entries += op.keys.length;
			else if (op.type === "set_key") entries++;
			if (entries > MAX_KEY_ENTRIES) {
				context.addIssue({ code: "custom", path: [index], message: `A batch holds at most ${MAX_KEY_ENTRIES} entries across set_key and set_keys.` });
				return;
			}
		}
	})
	.describe("The operations, applied in order. On curve clips, use set_keys to group frames by joint. A batch holds up to 2,000 entries across set_key and set_keys.");
