--!strict
local Selection = require("../../src/Preview/LiveSelection")
local viewer = Selection.new()
local a = { id = "clip_1", name = "Walk", changedAt = 1 }
local b = { id = "clip_2", name = "Walk", changedAt = 2 }
local old = { id = "clip_3", name = "Idle", changedAt = 0 }

assert(viewer.resolve({}) == nil)
assert(viewer.resolve({ old }) == nil, "restored clips wait for a choice or edit")
viewer.selectClip(old.id)
assert(viewer.resolve({ old }) == old.id)
assert(viewer.resolve({ a, b }) == b.id, "follow the newest after discard")
viewer.selectClip(a.id)
b.changedAt = 3
assert(viewer.resolve({ b, a }) == a.id, "edits and duplicate names cannot change the selection")
assert(viewer.resolve({ a }) == a.id)
assert(viewer.resolve({ a, b }) == a.id, "keep the selection when a new tab appears")
assert(viewer.show(a.id, "") == "")
assert(viewer.show(a.id, "fix step") == nil, "same clip reload preserves cursor")
assert(viewer.show(b.id, "fix step") == "")
assert(viewer.show(a.id, "check arm") == "fix step")
assert(viewer.show(b.id, "") == "check arm")
assert(viewer.show(a.id, "") == "", "a sent note stays cleared")
viewer.selectClip(nil)
assert(viewer.resolve({ a, b }) == b.id)
viewer.selectClip(b.id)
local nextId, chosen = viewer.resolve({ a })
assert(nextId == a.id and chosen == nil)
assert(viewer.resolve({}) == nil)
assert(viewer.show(nil, "draft") == "")
viewer.resolve({})
assert(viewer.show(a.id, "") == "", "a discarded copy leaves no draft on a restored tab")
print("Live View selection and draft checks passed")
