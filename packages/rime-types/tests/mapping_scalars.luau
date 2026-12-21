--!strict

local harness = require("../../../tests/harness")
local runtime = require("../../../tests/runtime")
local rimeTypes = require("../src")

local assertDeepEqual = harness.assertDeepEqual
local assertEqual = harness.assertEqual

local EXPECTED_DIR = "packages/rime-types/tests/expected"

local function assertMatchesExpected(
	document: rimeTypes.JsonSchemaDocument,
	typeName: string,
	expectedFile: string
): ()
	local result = rimeTypes.generate(document, { name = typeName })
	local expectedSource = runtime.readFile(EXPECTED_DIR .. "/" .. expectedFile)
	assertEqual(result.source, expectedSource, expectedFile .. " source")
	assertDeepEqual(result.widened, {}, expectedFile .. " widened")
end

local suite: harness.TestSuite = {
	name = "rime-types-mapping-scalars",
	cases = {
		{
			name = "maps primitive types and null while ignoring value constraints",
			run = function()
				assertMatchesExpected({
					type = "object",
					properties = {
						name = {
							type = "string",
							minLength = 1,
							maxLength = 64,
							pattern = "^[a-z]+$",
						},
						score = {
							type = "number",
							minimum = 0,
							maximum = 100,
							multipleOf = 0.5,
						},
						count = {
							type = "integer",
							exclusiveMinimum = 0,
						},
						active = {
							type = "boolean",
							default = true,
						},
						empty = {
							type = "null",
						},
					},
					required = { "name", "score", "count", "active", "empty" },
				}, "Primitives", "primitives.luau")
			end,
		},
		{
			name = "maps type arrays to Luau unions",
			run = function()
				assertMatchesExpected({
					type = "object",
					properties = {
						id = { type = { "string", "number" } },
						nickname = { type = { "string", "null" } },
						flagOrInt = { type = { "integer", "boolean" } },
					},
					required = { "id", "nickname", "flagOrInt" },
				}, "TypeUnion", "type_union.luau")
			end,
		},
		{
			name = "maps const and enum to singleton unions where Luau supports singletons",
			run = function()
				assertMatchesExpected({
					type = "object",
					properties = {
						strConst = { const = "ready" },
						numConst = { const = 42 },
						boolConst = { const = true },
						strEnum = { enum = { "low", "medium", "high" } },
						numEnum = { enum = { 1, 2, 3 } },
						boolEnum = { enum = { true, false } },
						mixedEnum = { enum = { "auto", 10, false, 20 } },
					},
					required = {
						"strConst",
						"numConst",
						"boolConst",
						"strEnum",
						"numEnum",
						"boolEnum",
						"mixedEnum",
					},
				}, "EnumConst", "enum_const.luau")
			end,
		},
		{
			name = "maps boolean schema true to unknown",
			run = function()
				assertMatchesExpected(true, "Anything", "boolean_true.luau")
			end,
		},
		{
			name = "maps boolean schema false to never",
			run = function()
				assertMatchesExpected(false, "Impossible", "boolean_false.luau")
			end,
		},
		{
			name = "quotes non-identifier and Luau keyword property names",
			run = function()
				assertMatchesExpected({
					type = "object",
					properties = {
						valid_name = { type = "number" },
						["first-name"] = { type = "string" },
						["123"] = { type = "integer" },
						["end"] = { type = "boolean" },
						["function"] = { type = "string" },
						["has space"] = { type = "string" },
						['say "hi"'] = { type = "string" },
						[""] = { type = "string" },
						type = { type = "string" },
						read = { type = "string" },
					},
					required = {
						"valid_name",
						"first-name",
						"123",
						"end",
						"function",
						"has space",
						'say "hi"',
						"",
						"type",
						"read",
					},
				}, "Identifiers", "identifiers.luau")
			end,
		},
	},
}

return suite
