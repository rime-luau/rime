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
	name = "rime-types-mapping-structures",
	cases = {
		{
			name = "maps object properties with required vs optional fields in sorted order",
			run = function()
				assertMatchesExpected({
					type = "object",
					properties = {
						name = { type = "string" },
						age = { type = "integer" },
						choice = { type = { "string", "number" } },
						nullableOptional = { type = { "string", "null" } },
						meta = {
							type = "object",
							properties = {
								note = { type = "string" },
								createdAt = { type = "string" },
							},
							required = { "createdAt" },
						},
					},
					required = { "name" },
				}, "User", "object.luau")
			end,
		},
		{
			name = "maps additionalProperties schemas to string indexers",
			run = function()
				assertMatchesExpected({
					type = "object",
					properties = {
						scores = {
							type = "object",
							additionalProperties = { type = "number" },
						},
						mixed = {
							type = "object",
							properties = {
								id = { type = "string" },
							},
							required = { "id" },
							additionalProperties = { type = "number" },
						},
						closedEmpty = {
							type = "object",
							additionalProperties = false,
						},
						open = {
							type = "object",
						},
					},
					required = { "scores", "mixed", "closedEmpty", "open" },
				}, "AdditionalProperties", "additional_properties.luau")
			end,
		},
		{
			name = "maps items and prefixItems to Luau array types",
			run = function()
				assertMatchesExpected({
					type = "object",
					properties = {
						tags = {
							type = "array",
							items = { type = "string" },
							minItems = 1,
							uniqueItems = true,
						},
						tuple = {
							type = "array",
							prefixItems = {
								{ type = "string" },
								{ type = "integer" },
							},
							items = false,
						},
						prefixAndRest = {
							type = "array",
							prefixItems = {
								{ type = "string" },
								{ type = "number" },
							},
							items = { type = "boolean" },
						},
						nestedObjects = {
							type = "array",
							items = {
								type = "object",
								properties = {
									id = { type = "string" },
								},
								required = { "id" },
							},
						},
						anyList = {
							type = "array",
						},
						emptyOnly = {
							type = "array",
							items = false,
						},
					},
					required = {
						"tags",
						"tuple",
						"prefixAndRest",
						"nestedObjects",
						"anyList",
						"emptyOnly",
					},
				}, "Arrays", "arrays.luau")
			end,
		},
		{
			name = "maps anyOf and oneOf to unions and allOf to intersections",
			run = function()
				assertMatchesExpected({
					type = "object",
					properties = {
						anyBranch = {
							anyOf = {
								{ type = "string" },
								{ type = "number" },
							},
						},
						oneBranch = {
							oneOf = {
								{ const = "ok" },
								{ const = "error" },
							},
						},
						intersected = {
							allOf = {
								{
									type = "object",
									properties = { id = { type = "string" } },
									required = { "id" },
								},
								{
									type = "object",
									properties = { name = { type = "string" } },
									required = { "name" },
								},
							},
						},
						nestedPrecedence = {
							allOf = {
								{
									anyOf = {
										{ type = "string" },
										{ type = "number" },
									},
								},
								{
									type = "object",
									properties = { tag = { enum = { "a", "b" } } },
									required = { "tag" },
								},
							},
						},
					},
					required = { "anyBranch", "oneBranch", "intersected", "nestedPrecedence" },
				}, "Combinators", "combinators.luau")
			end,
		},
		{
			name = "maps local $defs references to exported aliases and omits unreferenced $defs",
			run = function()
				assertMatchesExpected({
					["$defs"] = {
						Address = {
							type = "object",
							properties = {
								city = { type = "string" },
								country = { ["$ref"] = "#/$defs/Country" },
							},
							required = { "city", "country" },
						},
						Country = {
							enum = { "US", "CA", "GB" },
						},
						Unused = {
							type = "boolean",
						},
						["slash/name"] = {
							type = "string",
						},
					},
					type = "object",
					properties = {
						billing = { ["$ref"] = "#/$defs/Address" },
						shipping = { ["$ref"] = "#/$defs/Address" },
						code = { ["$ref"] = "#/$defs/slash~1name" },
					},
					required = { "billing" },
				}, "Order", "refs_defs.luau")
			end,
		},
		{
			name = "maps self-recursive, mutually recursive, and root-recursive references",
			run = function()
				assertMatchesExpected({
					["$defs"] = {
						Node = {
							type = "object",
							properties = {
								value = { type = "string" },
								next = { ["$ref"] = "#/$defs/Node" },
							},
							required = { "value" },
						},
						Expr = {
							anyOf = {
								{ type = "string" },
								{ ["$ref"] = "#/$defs/Call" },
							},
						},
						Call = {
							type = "object",
							properties = {
								callee = { type = "string" },
								args = {
									type = "array",
									items = { ["$ref"] = "#/$defs/Expr" },
								},
							},
							required = { "callee", "args" },
						},
					},
					type = "object",
					properties = {
						label = { type = "string" },
						head = { ["$ref"] = "#/$defs/Node" },
						expr = { ["$ref"] = "#/$defs/Expr" },
						children = {
							type = "array",
							items = { ["$ref"] = "#" },
						},
					},
					required = { "label" },
				}, "Tree", "recursive_defs.luau")
			end,
		},
	},
}

return suite
