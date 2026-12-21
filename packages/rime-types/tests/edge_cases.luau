--!strict

local harness = require("../../../tests/harness")
local runtime = require("../../../tests/runtime")
local rimeTypes = require("../src")

local assertDeepEqual = harness.assertDeepEqual
local assertEqual = harness.assertEqual
local assertThrows = harness.assertThrows
local assertTrue = harness.assertTrue

local EXPECTED_DIR = "packages/rime-types/tests/expected"

local suite: harness.TestSuite = {
	name = "rime-types-edge-cases",
	cases = {
		{
			name = "output uses LF line endings, tab indentation, and a single trailing newline",
			run = function()
				local result = rimeTypes.generate({
					type = "object",
					properties = {
						z = { type = "string" },
						a = { type = "number" },
					},
					required = { "a", "z" },
				}, { name = "Stable" })

				assertEqual(string.find(result.source, "\r", 1, true), nil, "no CR characters")
				assertEqual(string.sub(result.source, -1), "\n", "trailing LF")
				assertTrue(string.sub(result.source, -2) ~= "\n\n", "single trailing LF")
				assertTrue(
					string.find(result.source, "\n\ta: number,\n\tz: string,\n", 1, true) ~= nil,
					"tabbed sorted properties"
				)
			end,
		},
		{
			name = "repeated calls produce byte-identical output",
			run = function()
				local doc = {
					["$defs"] = {
						B = { type = "boolean" },
						A = { type = "string" },
					},
					type = "object",
					properties = {
						delta = { ["$ref"] = "#/$defs/B" },
						alpha = { ["$ref"] = "#/$defs/A" },
						gamma = { type = "integer" },
						beta = { type = "number" },
					},
					required = { "alpha", "gamma" },
				}

				local first = rimeTypes.generate(doc, { name = "Deterministic" })
				local second = rimeTypes.generate(doc, { name = "Deterministic" })
				assertEqual(first.source, second.source, "stable source across runs")
			end,
		},
		{
			name = "disambiguates $defs names colliding with root name, keywords, or builtins",
			run = function()
				local result = rimeTypes.generate({
					["$defs"] = {
						Root = {
							type = "object",
							properties = {
								value = { type = "string" },
							},
							required = { "value" },
						},
						["end"] = { type = "boolean" },
						["string"] = { type = "number" },
						["a-b"] = { const = "first" },
						["a b"] = { const = "second" },
					},
					type = "object",
					properties = {
						r = { ["$ref"] = "#/$defs/Root" },
						e = { ["$ref"] = "#/$defs/end" },
						s = { ["$ref"] = "#/$defs/string" },
						x = { ["$ref"] = "#/$defs/a-b" },
						y = { ["$ref"] = "#/$defs/a%20b" },
					},
					required = { "r", "e", "s", "x", "y" },
				}, { name = "Root" })

				assertTrue(
					string.find(result.source, "export type Root_2 =", 1, true) ~= nil,
					"root collision renamed"
				)
				assertTrue(
					string.find(result.source, "export type end_ = boolean", 1, true) ~= nil,
					"keyword def renamed"
				)
				assertTrue(
					string.find(result.source, "export type string_ = number", 1, true) ~= nil,
					"builtin def renamed"
				)
				assertTrue(
					string.find(result.source, 'export type a_b = "second"', 1, true) ~= nil,
					"first sanitized name"
				)
				assertTrue(
					string.find(result.source, 'export type a_b_2 = "first"', 1, true) ~= nil,
					"second colliding sanitized name"
				)
			end,
		},
		{
			name = "breaks direct unguarded cyclic alias to unknown without looping",
			run = function()
				local result = rimeTypes.generate({
					["$defs"] = {
						Loop = { ["$ref"] = "#/$defs/Loop" },
					},
					["$ref"] = "#/$defs/Loop",
				}, { name = "DirectLoop" })

				assertEqual(
					result.source,
					"--!strict\n\nexport type Loop = unknown\n\nexport type DirectLoop = Loop\n\nreturn nil\n",
					"direct alias cycle broken safely"
				)
			end,
		},
		{
			name = "wraps long unions cleanly and handles sibling keywords with type, enum, and $ref",
			run = function()
				local longResult = rimeTypes.generate({
					type = "string",
					enum = {
						"alpha_status_value",
						"beta_status_value",
						"gamma_status_value",
						"delta_status_value",
						"epsilon_status_value",
					},
				}, { name = "LongStatus" })
				local expectedLong = runtime.readFile(EXPECTED_DIR .. "/long_union.luau")
				assertEqual(longResult.source, expectedLong, "wrapped long union matches expected")

				local siblingRef = rimeTypes.generate({
					["$defs"] = {
						Base = {
							type = "object",
							properties = { id = { type = "string" } },
							required = { "id" },
						},
					},
					["$ref"] = "#/$defs/Base",
					type = "object",
					properties = { extra = { type = "number" } },
					required = { "extra" },
				}, { name = "Extended" })
				assertTrue(
					string.find(siblingRef.source, "export type Extended = Base & {", 1, true)
						~= nil,
					"sibling keywords intersect with $ref"
				)

				local nullableObj = rimeTypes.generate({
					type = { "object", "null" },
					properties = { x = { type = "number" } },
					required = { "x" },
				}, { name = "MaybePoint" })
				assertEqual(
					nullableObj.source,
					"--!strict\n\nexport type MaybePoint = {\n\tx: number,\n} | nil\n\nreturn nil\n",
					"object+null union attaches properties to object branch"
				)

				local barePattern = rimeTypes.generate({
					patternProperties = { ["^x_"] = { type = "number" } },
				}, { name = "BarePattern" })
				assertEqual(
					barePattern.source,
					"--!strict\n\nexport type BarePattern = unknown\n\nreturn nil\n",
					"bare patternProperties without object type widens to unknown"
				)
				assertDeepEqual(barePattern.widened, {
					{ path = "#/patternProperties", keyword = "patternProperties" },
				}, "bare patternProperties widened entry")
			end,
		},
		{
			name = "refuses invalid documents, invalid options, and invalid type names",
			run = function()
				assertThrows(function()
					rimeTypes.generate("not-a-schema" :: any, { name = "Bad" })
				end, "object table or boolean")

				assertThrows(function()
					rimeTypes.generate({ 1, 2, 3 } :: any, { name = "Bad" })
				end, "object table or boolean")

				assertThrows(function()
					rimeTypes.generate(true, nil :: any)
				end, "options table")

				assertThrows(function()
					rimeTypes.generate(true, { name = "Ok", extra = true } :: any)
				end, "unknown option")

				assertThrows(function()
					rimeTypes.generate(true, { name = "" })
				end, "valid Luau type identifier")

				assertThrows(function()
					rimeTypes.generate(true, { name = "123Bad" })
				end, "valid Luau type identifier")

				assertThrows(function()
					rimeTypes.generate(true, { name = "end" })
				end, "valid Luau type identifier")

				assertThrows(function()
					rimeTypes.generate(true, { name = "string" })
				end, "valid Luau type identifier")
			end,
		},
	},
}

return suite
