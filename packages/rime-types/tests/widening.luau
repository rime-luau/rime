--!strict

local harness = require("../../../tests/harness")
local runtime = require("../../../tests/runtime")
local rimeTypes = require("../src")

local assertDeepEqual = harness.assertDeepEqual
local assertEqual = harness.assertEqual

local EXPECTED_DIR = "packages/rime-types/tests/expected"

local suite: harness.TestSuite = {
	name = "rime-types-widening",
	cases = {
		{
			name = "widens unsupported constructs to unknown and records their paths and keywords",
			run = function()
				local result = rimeTypes.generate({
					type = "object",
					properties = {
						negated = {
							["not"] = { type = "string" },
						},
						cond = {
							["if"] = { type = "string" },
							["then"] = { minLength = 1 },
							["else"] = { type = "number" },
						},
						dep = {
							type = "object",
							properties = {
								a = { type = "string" },
							},
							required = { "a" },
							dependentSchemas = {
								a = {
									properties = { b = { type = "number" } },
									required = { "b" },
								},
							},
						},
						pat = {
							type = "object",
							patternProperties = {
								["^x_"] = { type = "number" },
							},
						},
						patWithProps = {
							type = "object",
							properties = {
								id = { type = "string" },
							},
							required = { "id" },
							patternProperties = {
								["^x_"] = { type = "number" },
							},
						},
						ext = {
							["$ref"] = "https://example.com/other.json",
						},
					},
					required = { "negated", "cond", "dep", "pat", "patWithProps", "ext" },
				}, { name = "Widening" })

				local expectedSource = runtime.readFile(EXPECTED_DIR .. "/widening.luau")
				assertEqual(result.source, expectedSource, "widening source")

				assertDeepEqual(result.widened, {
					{ path = "#/properties/cond/if", keyword = "if" },
					{ path = "#/properties/dep/dependentSchemas", keyword = "dependentSchemas" },
					{ path = "#/properties/ext/$ref", keyword = "$ref" },
					{ path = "#/properties/negated/not", keyword = "not" },
					{ path = "#/properties/pat/patternProperties", keyword = "patternProperties" },
					{
						path = "#/properties/patWithProps/patternProperties",
						keyword = "patternProperties",
					},
				}, "widened entries")
			end,
		},
		{
			name = "records widened paths inside $defs, combinators, arrays, and escaped keys",
			run = function()
				local result = rimeTypes.generate({
					["$defs"] = {
						Remote = {
							["$ref"] = "relative/schema.json#/$defs/Item",
						},
						Unreferenced = {
							["not"] = { type = "boolean" },
						},
					},
					type = "object",
					properties = {
						["a/b~c"] = {
							["not"] = { type = "null" },
						},
						list = {
							type = "array",
							items = {
								anyOf = {
									{ type = "string" },
									{ ["$ref"] = "#/$defs/Remote" },
								},
							},
						},
						anchor = {
							["$ref"] = "#plainAnchor",
						},
					},
				}, { name = "NestedWidening" })

				assertDeepEqual(result.widened, {
					{ path = "#/$defs/Remote/$ref", keyword = "$ref" },
					{ path = "#/properties/anchor/$ref", keyword = "$ref" },
					{ path = "#/properties/a~1b~0c/not", keyword = "not" },
				}, "nested widened entries")
			end,
		},
		{
			name = "omits value-only constraints silently without widening entries",
			run = function()
				local result = rimeTypes.generate({
					type = "object",
					minProperties = 1,
					maxProperties = 5,
					properties = {
						code = {
							type = "string",
							minLength = 2,
							maxLength = 10,
							allOf = {
								{ pattern = "^[A-Z]" },
								{ pattern = "[0-9]$" },
							},
						},
						amount = {
							type = "number",
							minimum = 0,
							exclusiveMaximum = 1000,
							allOf = {
								{ multipleOf = 0.5 },
								{ multipleOf = 0.25 },
							},
						},
					},
					required = { "code", "amount" },
				}, { name = "Constrained" })

				assertDeepEqual(result.widened, {}, "no widening for value constraints")
				assertEqual(
					result.source,
					"--!strict\n\nexport type Constrained = {\n\tamount: number,\n\tcode: string,\n}\n\nreturn nil\n",
					"value-constraint-only allOf branches simplify cleanly"
				)
			end,
		},
	},
}

return suite
