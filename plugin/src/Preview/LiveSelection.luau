--!strict
-- A choice belongs to the viewer, independent of playback and of which copy changed last.
local LiveSelection = {}

export type Choice = { id: string, name: string, changedAt: number }

function LiveSelection.new()
	local chosen: string? = nil
	local showing: string? = nil
	local drafts: { [string]: string } = {}

	local function selectClip(id: string?)
		chosen = id
	end

	-- A discarded copy releases the selection. Keep a manual choice even if it is
	-- temporarily the only clip, so the next arrival cannot take its place.
	local function resolve(choices: { Choice }): (string?, string?)
		local available: { [string]: boolean } = {}
		local latest: Choice? = nil
		for _, choice in choices do
			available[choice.id] = true
			if choice.changedAt > 0 and (not latest or choice.changedAt > latest.changedAt) then
				latest = choice
			end
		end
		for id in drafts do
			if not available[id] then
				drafts[id] = nil
			end
		end
		if chosen and not available[chosen] then
			chosen = nil
		end
		return chosen or (if latest then latest.id else nil), chosen
	end

	-- Swap the text only when playback actually switches. Reloading a revision
	-- must leave the cursor and the note alone.
	local function show(id: string?, text: string): string?
		if showing == id then
			return nil
		end
		if showing and text ~= "" then
			drafts[showing] = text
		end
		showing = id
		local nextText = if id then drafts[id] else nil
		if id then
			drafts[id] = nil
		end
		return nextText or ""
	end

	return { selectClip = selectClip, resolve = resolve, show = show }
end

return LiveSelection
