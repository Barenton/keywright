--!strict
-- A small JSON writer and reader, for data Keywright keeps in an attribute of its own (the
-- contacts a working copy remembers). Studio's HttpService does this inside the plugin, but
-- not in the offline tests, so this module does it the same way in both. It handles what
-- Keywright writes: objects with string keys, arrays, strings, finite numbers, booleans.

local Json = {}

local ESCAPES: { [string]: string } = {
	['"'] = '\\"',
	["\\"] = "\\\\",
	["\b"] = "\\b",
	["\f"] = "\\f",
	["\n"] = "\\n",
	["\r"] = "\\r",
	["\t"] = "\\t",
}

local function isArray(value: { [any]: any }): boolean
	local count = 0
	for key in value do
		if type(key) ~= "number" then
			return false
		end
		count += 1
	end
	return count == #value
end

local function write(value: any, out: { string })
	local kind = type(value)
	if kind == "nil" then
		table.insert(out, "null")
	elseif kind == "boolean" then
		table.insert(out, if value then "true" else "false")
	elseif kind == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			error("JSON cannot hold a number that is not finite", 0)
		end
		table.insert(
			out,
			if value == math.floor(value) and math.abs(value) < 1e15
				then string.format("%d", value)
				else string.format("%.17g", value)
		)
	elseif kind == "string" then
		table.insert(out, '"' .. string.gsub(value, '[%c"\\]', function(char: string): string
			return ESCAPES[char] or string.format("\\u%04x", string.byte(char))
		end) .. '"')
	elseif kind == "table" then
		if isArray(value) then
			table.insert(out, "[")
			for index, item in value do
				if index > 1 then
					table.insert(out, ",")
				end
				write(item, out)
			end
			table.insert(out, "]")
		else
			local keys = {}
			for key in value do
				if type(key) ~= "string" then
					error("JSON object keys must be strings", 0)
				end
				table.insert(keys, key)
			end
			-- In a fixed order, so the same data always gives the same text.
			table.sort(keys)
			table.insert(out, "{")
			for index, key in keys do
				if index > 1 then
					table.insert(out, ",")
				end
				write(key, out)
				table.insert(out, ":")
				write(value[key], out)
			end
			table.insert(out, "}")
		end
	else
		error(`JSON cannot hold a {kind}`, 0)
	end
end

function Json.encode(value: any): string
	local out = {}
	write(value, out)
	return table.concat(out)
end

function Json.decode(text: string): any
	local position = 1
	local function fail(what: string): never
		error(`not valid JSON at {position}: {what}`, 0)
	end
	local function skip()
		position = string.find(text, "[^ \t\r\n]", position) or #text + 1
	end
	local read: () -> any
	read = function(): any
		skip()
		local char = string.sub(text, position, position)
		if char == "{" then
			position += 1
			local object = {}
			skip()
			if string.sub(text, position, position) == "}" then
				position += 1
				return object
			end
			while true do
				skip()
				if string.sub(text, position, position) ~= '"' then
					fail("expected a key")
				end
				local key = read()
				skip()
				if string.sub(text, position, position) ~= ":" then
					fail("expected :")
				end
				position += 1
				object[key] = read()
				skip()
				local next = string.sub(text, position, position)
				position += 1
				if next == "}" then
					return object
				elseif next ~= "," then
					fail("expected , or }")
				end
			end
		elseif char == "[" then
			position += 1
			local array = {}
			skip()
			if string.sub(text, position, position) == "]" then
				position += 1
				return array
			end
			while true do
				table.insert(array, read())
				skip()
				local next = string.sub(text, position, position)
				position += 1
				if next == "]" then
					return array
				elseif next ~= "," then
					fail("expected , or ]")
				end
			end
		elseif char == '"' then
			local parts = {}
			position += 1
			while true do
				local stop = string.find(text, '["\\]', position)
				if not stop then
					fail("unfinished string")
				end
				table.insert(parts, string.sub(text, position, (stop :: number) - 1))
				position = stop :: number
				if string.sub(text, position, position) == '"' then
					position += 1
					return table.concat(parts)
				end
				local code = string.sub(text, position + 1, position + 1)
				local plain = ({ b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" } :: { [string]: string })[code]
				if plain then
					table.insert(parts, plain)
					position += 2
				elseif code == "u" then
					local hex = tonumber(string.sub(text, position + 2, position + 5), 16)
					if not hex then
						fail("bad \\u escape")
					end
					table.insert(parts, utf8.char(hex :: number))
					position += 6
				else
					table.insert(parts, code)
					position += 2
				end
			end
		elseif string.sub(text, position, position + 3) == "true" then
			position += 4
			return true
		elseif string.sub(text, position, position + 4) == "false" then
			position += 5
			return false
		elseif string.sub(text, position, position + 3) == "null" then
			position += 4
			return nil
		end
		local number = string.match(text, "^-?%d+%.?%d*[eE]?[-+]?%d*", position)
		if not number or number == "" then
			fail("unexpected character")
		end
		position += #(number :: string)
		return tonumber(number) or fail("bad number")
	end
	local value = read()
	skip()
	if position <= #text then
		fail("text after the value")
	end
	return value
end

return Json
