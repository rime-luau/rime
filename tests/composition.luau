--!strict

local rime = require("../src")
local harness = require("./harness")

local assertDeepEqual = harness.assertDeepEqual
local assertEqual = harness.assertEqual
local assertFalse = harness.assertFalse
local assertThrows = harness.assertThrows
local assertTrue = harness.assertTrue

local suite: harness.TestSuite = {
	name = "composition",
	cases = {
		{
			name = "annotate keeps x- keys on definition without affecting validation and refuses non x- keys",
			run = function()
				local base = rime.string():min(2)
				local annotated = base:annotate("x-display-name", "Name")

				assertDeepEqual(annotated.definition, {
					type = "string",
					minLength = 2,
					["x-display-name"] = "Name",
				}, "annotation kept on definition")
				assertDeepEqual(
					base.definition,
					{ type = "string", minLength = 2 },
					"base untouched"
				)

				assertEqual(annotated:parse("ok"), "ok", "parse unaffected by annotation")
				assertEqual(#annotated:check("a"), 1, "underlying rules still enforced")

				assertThrows(function()
					base:annotate("note", "nope")
				end, "x-")

				local inObject = rime.object({
					name = rime.string():annotate("x-widget", "input"),
				})
				assertEqual(
					inObject.definition.properties.name["x-widget"],
					"input",
					"annotation survives inside object"
				)
			end,
		},
		{
			name = "record validates keys against the key schema and values against the value schema",
			run = function()
				local schema = rime.record(rime.string():regex("^[a-z]+$"), rime.integer():min(0))

				assertDeepEqual(schema.definition, {
					type = "object",
					propertyNames = { type = "string", pattern = "^[a-z]+$" },
					additionalProperties = { type = "integer", minimum = 0 },
				}, "definition")

				assertDeepEqual(
					schema:parse({ ab = 1, cd = 2 }),
					{ ab = 1, cd = 2 },
					"valid record"
				)

				local badKey = schema:safeParse({ AB = 1 })
				assertFalse(badKey.success, "bad key rejected")
				if not badKey.success then
					assertEqual(#badKey.issues, 1, "one issue for bad key")
					local item = badKey.issues[1]
					assertDeepEqual(item.path, { "AB" }, "path")
					assertEqual(item.schemaPath, "#/propertyNames/pattern", "schemaPath")
				end

				local badValue = schema:safeParse({ ab = -1 })
				assertFalse(badValue.success, "bad value rejected")
				if not badValue.success then
					local item = badValue.issues[1]
					assertDeepEqual(item.path, { "ab" }, "path")
					assertEqual(item.schemaPath, "#/additionalProperties/minimum", "schemaPath")
				end

				assertEqual(#schema:check("nope"), 1, "non-object rejected")

				assertThrows(function()
					rime.record(rime.integer(), rime.string())
				end, "must be a string schema")
				assertThrows(function()
					rime.record("nope" :: any, rime.string())
				end, "record expects a string schema")
			end,
		},
		{
			name = "discriminatedUnion checks only the option its discriminator names",
			run = function()
				local schema = rime.discriminatedUnion("kind", {
					rime.object({ kind = rime.literal("click" :: "click"), x = rime.number() }),
					rime.object({ kind = rime.literal("key" :: "key"), code = rime.string() }),
				})

				assertEqual(schema.definition.oneOf ~= nil, true, "emits oneOf")
				assertEqual(#(schema.definition.oneOf :: { any }), 2, "two branches")

				assertDeepEqual(
					schema:parse({ kind = "click", x = 1 }),
					{ kind = "click", x = 1 },
					"click branch parses"
				)
				assertDeepEqual(
					schema:parse({ kind = "key", code = "Enter" }),
					{ kind = "key", code = "Enter" },
					"key branch parses"
				)

				local wrongShape = schema:safeParse({ kind = "click", x = "nope" })
				assertFalse(wrongShape.success, "matched branch's own issues surface")
				if not wrongShape.success then
					assertEqual(#wrongShape.issues, 1, "only the matched branch's issue")
					assertDeepEqual(wrongShape.issues[1].path, { "x" }, "path from matched branch")
				end

				local unknown = schema:safeParse({ kind = "hover" })
				assertFalse(unknown.success, "unknown discriminator rejected")
				if not unknown.success then
					assertEqual(#unknown.issues, 1, "single issue naming allowed values")
					local message = unknown.issues[1].message
					assertTrue(string.find(message, "click", 1, true) ~= nil, "names click")
					assertTrue(string.find(message, "key", 1, true) ~= nil, "names key")
				end

				local missing = schema:safeParse({})
				assertFalse(missing.success, "missing discriminator rejected")
				assertEqual(#(missing :: any).issues, 1, "single issue for missing discriminator")

				assertThrows(function()
					rime.discriminatedUnion("kind", { rime.string() })
				end, "must be an object schema")
				assertThrows(function()
					rime.discriminatedUnion("kind", { rime.object({ other = rime.string() }) })
				end, 'must have a literal at "kind"')
				assertThrows(function()
					rime.discriminatedUnion("kind", {
						rime.object({ kind = rime.literal("a" :: "a") }),
						rime.object({ kind = rime.literal("a" :: "a") }),
					})
				end, "duplicates the discriminator")
			end,
		},
		{
			name = "tuple validates prefix positions and the optional rest",
			run = function()
				local noRest = rime.tuple({ rime.string(), rime.integer() })
				assertDeepEqual(noRest.definition, {
					type = "array",
					prefixItems = { { type = "string" }, { type = "integer" } },
					items = false,
				}, "definition without rest")

				assertDeepEqual(noRest:parse({ "a", 1 }), { "a", 1 }, "exact tuple parses")
				assertDeepEqual(noRest:parse({ "a" }), { "a" }, "short tuple parses")

				local extra = noRest:safeParse({ "a", 1, true })
				assertFalse(extra.success, "extra element rejected without rest")
				if not extra.success then
					assertEqual(extra.issues[1].keyword, "items", "keyword")
					assertDeepEqual(extra.issues[1].path, { 3 }, "path")
				end

				local withRest = rime.tuple({ rime.string(), rime.integer() }, rime.boolean())
				assertDeepEqual(withRest.definition.items, { type = "boolean" }, "rest definition")
				assertDeepEqual(
					withRest:parse({ "a", 1, true, false }),
					{ "a", 1, true, false },
					"rest elements parse"
				)
				assertEqual(
					#withRest:check({ "a", 1, "nope" }),
					1,
					"rest element checked against rest schema"
				)

				assertThrows(function()
					rime.tuple({ "nope" :: any })
				end, "must be a schema")
			end,
		},
	},
}

if not harness.isBatchMode() then
	harness.runSuites({ suite })
end

return suite
