--!strict

local rime = require("../src")
local harness = require("./harness")

local assertDeepEqual = harness.assertDeepEqual
local assertEqual = harness.assertEqual
local assertFalse = harness.assertFalse
local assertThrows = harness.assertThrows
local assertTrue = harness.assertTrue

local suite: harness.TestSuite = {
	name = "parsing",
	cases = {
		{
			name = "parse raises an error carrying all issues and readable message",
			run = function()
				local schema = rime.string():min(5):regex("^[0-9]+$")
				local err = assertThrows(function()
					schema:parse("abc")
				end)

				local parseErr = err :: rime.ParseError
				assertEqual(type(parseErr), "table", "error is structured table")
				assertEqual(#parseErr.issues, 2, "collects all failing check issues")
				assertEqual(parseErr.issues[1].code, "too_small", "first issue code")
				assertEqual(parseErr.issues[2].code, "invalid_string", "second issue code")
				assertTrue(
					string.find(tostring(parseErr), "at least 5 characters", 1, true) ~= nil,
					"tostring contains message"
				)
			end,
		},
		{
			name = "every issue field is populated with plain sentence message",
			run = function()
				local schema = rime.string():min(3)
				local issues = schema:check("a")
				assertEqual(#issues, 1, "one issue")

				local item = issues[1]
				assertDeepEqual(item.path, {}, "path segments")
				assertEqual(item.code, "too_small", "code")
				assertEqual(item.keyword, "minLength", "keyword")
				assertEqual(item.schemaPath, "#/minLength", "schemaPath")
				assertEqual(item.message, "Value must be at least 3 characters.", "message")
			end,
		},
		{
			name = "safeParse returns tagged success and failure results",
			run = function()
				local schema = rime.integer():min(1)

				local okRes = schema:safeParse(10)
				assertTrue(okRes.success, "success true")
				if okRes.success then
					assertEqual(okRes.data, 10, "data returned")
				end

				local failRes = schema:safeParse(0)
				assertFalse(failRes.success, "success false")
				if not failRes.success then
					assertEqual(#failRes.issues, 1, "issues returned")
					assertEqual(failRes.issues[1].code, "too_small", "issue code")
				end
			end,
		},
		{
			name = "parse and safeParse return a new table value and never mutate input",
			run = function()
				local original: { [string]: any } = {
					name = "alice",
					nested = { count = 1 },
				}
				local parsed = rime.any():parse(original) :: { [string]: any }

				assertTrue(parsed ~= original, "returns new top-level table")
				assertTrue(parsed.nested ~= original.nested, "returns new nested table")
				assertDeepEqual(parsed, original, "cloned contents match")

				parsed.name = "bob"
				parsed.nested.count = 99
				assertEqual(original.name, "alice", "original top-level unmutated")
				assertEqual(original.nested.count, 1, "original nested unmutated")

				local safeRes = rime.unknown():safeParse(original)
				assertTrue(safeRes.success, "safeParse succeeds")
				if safeRes.success then
					local out = safeRes.data :: { [string]: any }
					out.name = "charlie"
					assertEqual(original.name, "alice", "safeParse output isolated from input")
				end
			end,
		},
		{
			name = "cyclic table input is cloned safely without mutating original",
			run = function()
				local cyclic: { [string]: any } = { label = "root" }
				cyclic.selfRef = cyclic

				local cloned = rime.any():parse(cyclic) :: { [string]: any }
				assertTrue(cloned ~= cyclic, "new table")
				assertTrue(cloned.selfRef == cloned, "cycle preserved in clone")
				cloned.label = "changed"
				assertEqual(cyclic.label, "root", "input unchanged")
			end,
		},
	},
}

return suite
