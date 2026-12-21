--!strict

local rime = require("../src")
local harness = require("./harness")

local assertDeepEqual = harness.assertDeepEqual
local assertEqual = harness.assertEqual
local assertFalse = harness.assertFalse
local assertThrows = harness.assertThrows
local assertTrue = harness.assertTrue

local suite: harness.TestSuite = {
	name = "primitives",
	cases = {
		{
			name = "string accepts strings and rejects non-strings",
			run = function()
				local schema = rime.string()
				assertDeepEqual(schema.definition, { type = "string" }, "definition")
				assertEqual(schema:parse("hello"), "hello", "parse string")
				assertEqual(schema:parse(""), "", "parse empty string")

				local failRes = schema:safeParse(123)
				assertFalse(failRes.success, "number rejected")
				if not failRes.success then
					assertEqual(#failRes.issues, 1, "issue count")
					assertEqual(failRes.issues[1].code, "invalid_type", "code")
					assertEqual(failRes.issues[1].keyword, "type", "keyword")
					assertEqual(failRes.issues[1].schemaPath, "#/type", "schemaPath")
				end
			end,
		},
		{
			name = "number accepts finite numbers and rejects non-numbers, NaN, and infinity",
			run = function()
				local schema = rime.number()
				assertDeepEqual(schema.definition, { type = "number" }, "definition")
				assertEqual(schema:parse(0), 0, "zero")
				assertEqual(schema:parse(-3.14), -3.14, "negative float")

				assertEqual(#schema:check("42"), 1, "string rejected")
				assertEqual(#schema:check(0 / 0), 1, "NaN rejected")
				assertEqual(#schema:check(math.huge), 1, "infinity rejected")
				assertEqual(#schema:check(-math.huge), 1, "negative infinity rejected")
			end,
		},
		{
			name = "integer accepts 1.0 and whole numbers and rejects fractions",
			run = function()
				local schema = rime.integer()
				assertDeepEqual(schema.definition, { type = "integer" }, "definition")
				assertEqual(schema:parse(1.0), 1, "1.0 is an integer")
				assertEqual(schema:parse(0), 0, "0 is an integer")
				assertEqual(schema:parse(-7), -7, "-7 is an integer")

				local failFrac = schema:safeParse(1.5)
				assertFalse(failFrac.success, "1.5 rejected")
				if not failFrac.success then
					assertEqual(failFrac.issues[1].code, "invalid_type", "code")
					assertEqual(failFrac.issues[1].keyword, "type", "keyword")
					assertEqual(failFrac.issues[1].schemaPath, "#/type", "schemaPath")
				end

				assertEqual(#schema:check("1"), 1, "string rejected")
				assertEqual(#schema:check(math.huge), 1, "infinity rejected")
			end,
		},
		{
			name = "boolean accepts true/false and rejects other types",
			run = function()
				local schema = rime.boolean()
				assertDeepEqual(schema.definition, { type = "boolean" }, "definition")
				assertEqual(schema:parse(true), true, "true")
				assertEqual(schema:parse(false), false, "false")

				local failRes = schema:safeParse(1)
				assertFalse(failRes.success, "number rejected")
				if not failRes.success then
					assertEqual(failRes.issues[1].code, "invalid_type", "code")
					assertEqual(failRes.issues[1].keyword, "type", "keyword")
					assertEqual(failRes.issues[1].schemaPath, "#/type", "schemaPath")
				end
			end,
		},
		{
			name = "literal accepts exact value and rejects others",
			run = function()
				local strLit = rime.literal("ok")
				assertDeepEqual(strLit.definition, { const = "ok" }, "string const")
				assertEqual(strLit:parse("ok"), "ok", "matches literal")

				local failStr = strLit:safeParse("nope")
				assertFalse(failStr.success, "mismatch rejected")
				if not failStr.success then
					assertEqual(failStr.issues[1].code, "invalid_literal", "code")
					assertEqual(failStr.issues[1].keyword, "const", "keyword")
					assertEqual(failStr.issues[1].schemaPath, "#/const", "schemaPath")
				end

				local numLit = rime.literal(42)
				assertDeepEqual(numLit.definition, { const = 42 }, "number const")
				assertEqual(numLit:parse(42), 42, "matches 42")
				assertEqual(#numLit:check("42"), 1, "type mismatch")

				local boolLit = rime.literal(false)
				assertDeepEqual(boolLit.definition, { const = false }, "bool const")
				assertEqual(boolLit:parse(false), false, "matches false")
				assertEqual(#boolLit:check(true), 1, "true rejected")

				assertThrows(function()
					rime.literal({} :: any)
				end, "literal expects")
			end,
		},
		{
			name = "enum accepts listed values, rejects others, and copies input list",
			run = function()
				local list = { "red", "green", "blue" }
				local schema = rime.enum(list)
				list[1] = "mutated"

				assertDeepEqual(
					schema.definition,
					{ enum = { "red", "green", "blue" } },
					"definition unaffected by caller mutation"
				)
				assertEqual(schema:parse("red"), "red", "red accepted")
				assertEqual(schema:parse("blue"), "blue", "blue accepted")

				local failRes = schema:safeParse("mutated")
				assertFalse(failRes.success, "mutated value rejected")
				if not failRes.success then
					assertEqual(failRes.issues[1].code, "invalid_enum_value", "code")
					assertEqual(failRes.issues[1].keyword, "enum", "keyword")
					assertEqual(failRes.issues[1].schemaPath, "#/enum", "schemaPath")
				end

				assertThrows(function()
					rime.enum({})
				end, "non-empty")
			end,
		},
		{
			name = "null accepts nil and rejects non-nil values",
			run = function()
				local schema = rime.null()
				assertDeepEqual(schema.definition, { type = "null" }, "definition")
				assertEqual(schema:parse(nil), nil, "parse nil")

				local okRes = schema:safeParse(nil)
				assertTrue(okRes.success, "safeParse nil succeeds")
				if okRes.success then
					assertEqual(okRes.data, nil, "safeParse data is nil")
				end

				local failRes = schema:safeParse(false)
				assertFalse(failRes.success, "false rejected")
				if not failRes.success then
					assertEqual(failRes.issues[1].code, "invalid_type", "code")
					assertEqual(failRes.issues[1].keyword, "type", "keyword")
					assertEqual(failRes.issues[1].schemaPath, "#/type", "schemaPath")
				end
			end,
		},
		{
			name = "any accepts every value and exposes empty JSON Schema",
			run = function()
				local schema = rime.any()
				assertDeepEqual(schema.definition, {}, "definition")
				assertEqual(schema:parse("x"), "x", "string")
				assertEqual(schema:parse(nil), nil, "nil")
				assertEqual(schema:parse(false), false, "false")
				assertEqual(#schema:check({ a = 1 }), 0, "table")
			end,
		},
		{
			name = "unknown accepts every value and exposes empty JSON Schema",
			run = function()
				local schema = rime.unknown()
				assertDeepEqual(schema.definition, {}, "definition")
				assertEqual(schema:parse(99), 99, "number")
				assertEqual(schema:parse(nil), nil, "nil")
				assertEqual(#schema:check(true), 0, "boolean")
			end,
		},
		{
			name = "never rejects every value and exposes not empty schema",
			run = function()
				local schema = rime.never()
				assertDeepEqual(schema.definition, { ["not"] = {} }, "definition")

				local failRes = schema:safeParse("anything")
				assertFalse(failRes.success, "string rejected")
				if not failRes.success then
					assertEqual(failRes.issues[1].code, "invalid_type", "code")
					assertEqual(failRes.issues[1].keyword, "not", "keyword")
					assertEqual(failRes.issues[1].schemaPath, "#/not", "schemaPath")
				end

				assertEqual(#schema:check(nil), 1, "nil rejected")
			end,
		},
	},
}

return suite
