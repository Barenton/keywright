import type { CallToolResult } from "@modelcontextprotocol/sdk/types.js";
import { IMAGE_METHOD, screenResult, scrub } from "../render/image.js";
import { BridgeError } from "../broker/protocol.js";
import { measureResult } from "../render/measure.js";
import { renderResult } from "../render/render.js";

// A result is text, plus at most two images, both only for a preview. One is the picture
// of the pose that the relay draws itself from the sampled joint positions. The other is a
// Studio screenshot, which only a preview that asked for one can produce and only after
// the relay's own check (see image.ts).
export function ok(method: string, params: unknown, result: unknown, updateNeeded?: string): CallToolResult {
	const screened = screenResult(method, params, result);
	// Measurements come first: they use the raw sampled positions, which drawing boils down.
	const drawn = method === IMAGE_METHOD ? renderResult(params, measureResult(params, screened.payload)) : { payload: screened.payload };
	// Studio writes an empty set of joints as an empty list; clients are promised an object.
	const shaped = drawn.payload as { joints?: unknown } | null;
	if (method === IMAGE_METHOD && shaped !== null && typeof shaped === "object" && Array.isArray(shaped.joints) && shaped.joints.length === 0) {
		shaped.joints = {};
	}
	// The same for the counts of a validation that found nothing, whether it was asked for
	// on its own or with an edit.
	const payload = drawn.payload as { counts?: unknown; validation?: { counts?: unknown } } | null;
	const validation = method === "validate_animation" ? payload : method === "edit_animation" ? payload?.validation : undefined;
	if (validation !== null && typeof validation === "object" && Array.isArray(validation.counts) && validation.counts.length === 0) {
		validation.counts = {};
	}
	// The person's notes from the live view lead the result, after a version mismatch, so
	// that neither is missed.
	const isRecord = drawn.payload !== null && typeof drawn.payload === "object" && !Array.isArray(drawn.payload);
	const noted = isRecord && "notes_from_person" in (drawn.payload as Record<string, unknown>) ? (({ notes_from_person, ...rest }) => ({ notes_from_person, ...rest }))(drawn.payload as Record<string, unknown>) : drawn.payload;
	const text = updateNeeded !== undefined && isRecord ? { update_needed: updateNeeded, ...(noted as Record<string, unknown>) } : noted;
	const content: CallToolResult["content"] = [{ type: "text", text: JSON.stringify(text) }];
	for (const image of [drawn.image, screened.image]) {
		if (image !== undefined) content.push({ type: "image", data: image, mimeType: "image/png" });
	}
	return { content };
}

export function fail(error: unknown, updateNeeded?: string): CallToolResult {
	const wire =
		error instanceof BridgeError
			? error.toWire()
			: { code: "INTERNAL", message: error instanceof Error ? error.message : String(error) };
	// Errors are passed on as text, so they get the same screening as any other text. A
	// version mismatch goes with them: it is often why a call failed.
	const body = { ...(updateNeeded !== undefined ? { update_needed: updateNeeded } : {}), error: scrub(wire).value };
	return { isError: true, content: [{ type: "text", text: JSON.stringify(body) }] };
}
