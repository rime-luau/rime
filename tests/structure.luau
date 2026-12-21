--!strict

local rime = require("../src")
local harness = require("./harness")

local assertDeepEqual = harness.assertDeepEqual
local assertEqual = harness.assertEqual
local assertFalse = harness.assertFalse
local assertThrows = harness.assertThrows
local assertTrue = harness.assertTrue

local suite: harness.TestSuite = {
	name = "structure",
	cases = {
		{
			name = "object builds sorted definition and validates required properties",
			run = function()
				local shape = {
					zebra = rime.boolean(),
					alpha = rime.string():min(2),
					note = rime.string():optional(),
				}
				local schema = rime.object(shape)
				shape.extra = rime.number()

				assertDeepEqual(schema.definition, {
					type = "object",
					properties = {
						alpha = { type = "string", minLength = 2 },
						note = { type = "string" },
						zebra = { type = "boolean" },
					},
					required = { "alpha", "zebra" },
				}, "definition")
				assertTrue(table.isfrozen(schema.definition), "definition frozen")
				assertTrue(table.isfrozen(schema.definition.required), "required frozen")

				local parsed = schema:parse({ alpha = "ok", zebra = true })
				assertDeepEqual(parsed, { alpha = "ok", zebra = true }, "valid object parsed")

				local failMissing = schema:safeParse({ zebra = false })
				assertFalse(failMissing.success, "missing required key rejected")
				if not failMissing.success then
					assertEqual(#failMissing.issues, 1, "one missing issue")
					local item = failMissing.issues[1]
					assertDeepEqual(item.path, { "alpha" }, "path")
					assertEqual(item.code, "invalid_type", "code")
					assertEqual(item.keyword, "required", "keyword")
					assertEqual(item.schemaPath, "#/required", "schemaPath")
					assertEqual(item.message, 'Field "alpha" is required.', "message")
				end

				local failNotObject = schema:safeParse("nope")
				assertFalse(failNotObject.success, "non-table rejected")
				if not failNotObject.success then
					assertEqual(failNotObject.issues[1].code, "invalid_type", "code")
					assertEqual(failNotObject.issues[1].keyword, "type", "keyword")
					assertEqual(failNotObject.issues[1].schemaPath, "#/type", "schemaPath")
				end

				assertEqual(#schema:check({ 1, 2, 3 }), 1, "non-empty array rejected as object")
				assertEqual(
					#schema:check({ alpha = "ok", zebra = true, [1] = "bad" }),
					1,
					"mixed table rejected as object"
				)

				assertThrows(function()
					rime.object({ a = "not a schema" :: any })
				end, "must be a schema")
			end,
		},
		{
			name = "object strips unknown keys by default and supports strict and loose modes",
			run = function()
				local base = rime.object({
					name = rime.string(),
				})
				local strictObj = base:strict()
				local looseObj = base:loose()

				assertEqual(
					base.definition.additionalProperties,
					nil,
					"base omits additionalProperties"
				)
				assertEqual(strictObj.definition.additionalProperties, false, "strict sets false")
				assertEqual(
					looseObj.definition.additionalProperties,
					nil,
					"loose omits additionalProperties"
				)

				local input: { [string]: any } = {
					name = "ada",
					extra = { nested = 1 },
					secondExtra = "drop",
				}

				local stripped = base:parse(input)
				assertDeepEqual(stripped, { name = "ada" }, "unknown keys stripped")
				assertEqual(input.secondExtra, "drop", "input not mutated by strip")
				assertEqual(#base:check(input), 0, "check accepts unknown keys in strip mode")

				local strictFail = strictObj:safeParse(input)
				assertFalse(strictFail.success, "strict rejects unknown keys")
				if not strictFail.success then
					assertEqual(#strictFail.issues, 2, "two unknown key issues")
					assertDeepEqual(
						strictFail.issues[1].path,
						{ "extra" },
						"sorted first unknown key"
					)
					assertEqual(strictFail.issues[1].code, "unrecognized_keys", "code")
					assertEqual(strictFail.issues[1].keyword, "additionalProperties", "keyword")
					assertEqual(
						strictFail.issues[1].schemaPath,
						"#/additionalProperties",
						"schemaPath"
					)
					assertDeepEqual(
						strictFail.issues[2].path,
						{ "secondExtra" },
						"sorted second key"
					)
				end

				local looseParsed = looseObj:parse(input)
				assertDeepEqual(looseParsed, input, "loose keeps unknown keys")
				assertTrue(looseParsed ~= input, "loose returns new top-level table")
				assertTrue(
					looseParsed.extra ~= input.extra,
					"loose deep-clones unknown nested table"
				)
				looseParsed.extra.nested = 99
				assertEqual(input.extra.nested, 1, "input unmutated after loose output edit")
			end,
		},
		{
			name = "array validates items, bounds, and nonempty while staying immutable",
			run = function()
				local base = rime.array(rime.integer():min(0))
				local bounded = base:min(1):max(3)
				local exact = base:length(2)
				local nonEmpty = base:nonempty()

				assertDeepEqual(base.definition, {
					type = "array",
					items = { type = "integer", minimum = 0 },
				}, "base definition")
				assertDeepEqual(bounded.definition, {
					type = "array",
					items = { type = "integer", minimum = 0 },
					minItems = 1,
					maxItems = 3,
				}, "bounded definition")
				assertDeepEqual(exact.definition, {
					type = "array",
					items = { type = "integer", minimum = 0 },
					minItems = 2,
					maxItems = 2,
				}, "exact definition")
				assertEqual(nonEmpty.definition.minItems, 1, "nonempty sets minItems = 1")

				local input = { 1, 2 }
				local parsed = bounded:parse(input)
				assertDeepEqual(parsed, { 1, 2 }, "valid array parsed")
				assertTrue(parsed ~= input, "returns new array table")
				parsed[1] = 999
				assertEqual(input[1], 1, "input array unmutated")

				local tooSmall = nonEmpty:safeParse({})
				assertFalse(tooSmall.success, "empty fails nonempty")
				if not tooSmall.success then
					assertEqual(tooSmall.issues[1].code, "too_small", "code")
					assertEqual(tooSmall.issues[1].keyword, "minItems", "keyword")
					assertEqual(tooSmall.issues[1].schemaPath, "#/minItems", "schemaPath")
				end

				local tooBig = bounded:safeParse({ 1, 2, 3, 4 })
				assertFalse(tooBig.success, "4 items fails max 3")
				if not tooBig.success then
					assertEqual(tooBig.issues[1].code, "too_big", "code")
					assertEqual(tooBig.issues[1].keyword, "maxItems", "keyword")
					assertEqual(tooBig.issues[1].schemaPath, "#/maxItems", "schemaPath")
				end

				local badItem = bounded:safeParse({ 1, -5 })
				assertFalse(badItem.success, "negative item rejected")
				if not badItem.success then
					assertEqual(#badItem.issues, 1, "one item issue")
					assertDeepEqual(badItem.issues[1].path, { 2 }, "item path")
					assertEqual(badItem.issues[1].code, "too_small", "item code")
					assertEqual(badItem.issues[1].schemaPath, "#/items/minimum", "item schemaPath")
				end

				assertThrows(function()
					base:min(-1)
				end, "non-negative integer")
				assertThrows(function()
					rime.array("bad" :: any)
				end, "item schema")
			end,
		},
		{
			name = "empty table is accepted by both object and array",
			run = function()
				local emptyObj = rime.object({})
				local emptyArr = rime.array(rime.string())
				local input: { [any]: any } = {}

				assertDeepEqual(emptyObj.definition, {
					type = "object",
					properties = {},
				}, "empty object definition omits required")

				local parsedObj = emptyObj:parse(input)
				local parsedArr = emptyArr:parse(input)
				assertDeepEqual(parsedObj, {}, "empty table parsed as object")
				assertDeepEqual(parsedArr, {}, "empty table parsed as array")
				assertTrue(parsedObj ~= input, "object parse returns new table")
				assertTrue(parsedArr ~= input, "array parse returns new table")
			end,
		},
		{
			name = "array rejects tables with nil holes and non-index keys with clear issue",
			run = function()
				local schema = rime.array(rime.string())

				local holed: { [number]: string } = { [1] = "a", [3] = "c" }
				local resHole = schema:safeParse(holed)
				assertFalse(resHole.success, "holed array rejected")
				if not resHole.success then
					assertEqual(#resHole.issues, 1, "one issue")
					assertEqual(resHole.issues[1].code, "invalid_type", "code")
					assertEqual(resHole.issues[1].keyword, "type", "keyword")
					assertEqual(resHole.issues[1].schemaPath, "#/type", "schemaPath")
					assertTrue(
						string.find(resHole.issues[1].message, "hole", 1, true) ~= nil,
						"issue mentions hole"
					)
				end

				local leadingHole: { [number]: string } = { [2] = "b" }
				local resLeading = schema:safeParse(leadingHole)
				assertFalse(resLeading.success, "leading hole rejected")
				if not resLeading.success then
					assertTrue(
						string.find(resLeading.issues[1].message, "hole", 1, true) ~= nil,
						"leading hole mentions hole"
					)
				end

				assertEqual(#schema:check({ a = "x" }), 1, "object table rejected as array")
				assertEqual(#schema:check({ [0] = "x" }), 1, "zero-indexed table rejected")
				assertEqual(#schema:check({ "a", extra = "b" }), 1, "mixed table rejected")
				assertEqual(#schema:check(42), 1, "number rejected")
			end,
		},
		{
			name = "optional and nullable accept nil and emit expected JSON Schema",
			run = function()
				local optStr = rime.string():min(3):optional()
				assertDeepEqual(optStr.definition, {
					type = "string",
					minLength = 3,
				}, "optional keeps inner definition")
				assertEqual(optStr:parse(nil), nil, "optional accepts nil")
				assertEqual(optStr:parse("hello"), "hello", "optional accepts valid string")
				assertEqual(#optStr:check("a"), 1, "optional validates non-nil")

				local nullStr = rime.string():min(3):nullable()
				assertDeepEqual(nullStr.definition, {
					anyOf = {
						{ type = "string", minLength = 3 },
						{ type = "null" },
					},
				}, "nullable wraps with anyOf null")
				assertEqual(nullStr:parse(nil), nil, "nullable accepts nil (rime.null value)")
				assertEqual(nullStr:parse("hello"), "hello", "nullable accepts valid string")

				local nullFail = nullStr:safeParse("a")
				assertFalse(nullFail.success, "nullable validates non-nil")
				if not nullFail.success then
					assertEqual(nullFail.issues[1].code, "too_small", "code")
					assertEqual(nullFail.issues[1].schemaPath, "#/anyOf/0/minLength", "schemaPath")
				end

				local objWithNullable = rime.object({
					nick = rime.string():nullable(),
					maybeA = rime.string():nullable():optional(),
					maybeB = rime.string():optional():nullable(),
				})
				assertDeepEqual(
					objWithNullable.definition.required,
					{ "nick" },
					"nullable is required"
				)
				assertEqual(#objWithNullable:check({}), 1, "missing nullable key fails required")
				assertDeepEqual(
					objWithNullable:parse({ nick = "ada" }),
					{ nick = "ada" },
					"present nullable key passes while nullable+optional keys may be omitted"
				)
			end,
		},
		{
			name = "default applies deep copy per parse and interacts cleanly with optional in objects",
			run = function()
				local seedTags = { "core" }
				local tagsSchema = rime.array(rime.string()):default(seedTags)
				table.insert(seedTags, "mutated_after_build")

				assertDeepEqual(tagsSchema.definition, {
					type = "array",
					items = { type = "string" },
					default = { "core" },
				}, "definition carries frozen copy of default")

				local first = tagsSchema:parse(nil)
				table.insert(first, "added_on_first_parse")
				local second = tagsSchema:parse(nil)
				assertDeepEqual(second, { "core" }, "default not shared between parses")

				local boolWithDefault = rime.boolean():default(true)
				assertEqual(boolWithDefault:parse(false), false, "false does not trigger default")
				assertEqual(boolWithDefault:parse(nil), true, "nil triggers default")

				local cfgSchema = rime.object({
					host = rime.string(),
					retries = rime.integer():default(3),
					note = rime.string():optional(),
					optThenDef = rime.string():optional():default("filled"),
					defThenOpt = rime.string():default("unused"):optional(),
					meta = rime.object({ active = rime.boolean() }):default({ active = true }),
				})

				assertDeepEqual(
					cfgSchema.definition.required,
					{ "host" },
					"only non-optional non-defaulted keys are required"
				)

				local rawInput: { [string]: any } = { host = "localhost", ignored = 123 }
				assertEqual(#cfgSchema:check(rawInput), 0, "check succeeds without mutating input")
				assertEqual(rawInput.retries, nil, "check does not apply defaults to input")

				local parsedA = cfgSchema:parse(rawInput)
				assertDeepEqual(parsedA, {
					host = "localhost",
					retries = 3,
					optThenDef = "filled",
					meta = { active = true },
				}, "defaults applied, defThenOpt omitted, unknown stripped")
				assertEqual(parsedA.note, nil, "optional absent")
				assertEqual(
					parsedA.defThenOpt,
					nil,
					"outer optional wins over inner default on nil"
				)

				parsedA.meta.active = false
				local parsedB = cfgSchema:parse({ host = "localhost" })
				assertEqual(
					parsedB.meta.active,
					true,
					"nested object default not shared between parses"
				)
			end,
		},
		{
			name = "union returns first matching parsed value and reports all option issues on failure",
			run = function()
				local opt1 = rime.object({
					kind = rime.literal("user"),
					role = rime.string():default("member"),
				})
				local opt2 = rime.object({
					kind = rime.literal("user"),
					role = rime.string():default("fallback"),
					extra = rime.string():optional(),
				})
				local firstWins = rime.union({ opt1, opt2 })

				assertDeepEqual(firstWins.definition, {
					anyOf = { opt1.definition, opt2.definition },
				}, "union definition uses anyOf")

				local winner = firstWins:parse({ kind = "user", extra = "strip_me" })
				assertDeepEqual(
					winner,
					{ kind = "user", role = "member" },
					"first matching option wins with its transform"
				)

				local idSchema = rime.union({
					rime.string():min(3),
					rime.integer():min(1),
				})
				assertEqual(idSchema:parse("abc"), "abc", "matches first branch")
				assertEqual(idSchema:parse(5), 5, "matches second branch")

				local failRes = idSchema:safeParse("a")
				assertFalse(failRes.success, "short string fails both branches")
				if not failRes.success then
					assertEqual(#failRes.issues, 1, "one invalid_union issue")
					local top = failRes.issues[1]
					assertDeepEqual(top.path, {}, "union issue path")
					assertEqual(top.code, "invalid_union", "union issue code")
					assertEqual(top.keyword, "anyOf", "union issue keyword")
					assertEqual(top.schemaPath, "#/anyOf", "union issue schemaPath")
					assertTrue(top.errors ~= nil, "errors field populated")
					if top.errors ~= nil then
						assertEqual(#top.errors, 2, "one issue list per option")
						assertEqual(top.errors[1][1].code, "too_small", "option 1 code")
						assertEqual(
							top.errors[1][1].schemaPath,
							"#/anyOf/0/minLength",
							"option 1 schemaPath"
						)
						assertEqual(top.errors[2][1].code, "invalid_type", "option 2 code")
						assertEqual(
							top.errors[2][1].schemaPath,
							"#/anyOf/1/type",
							"option 2 schemaPath"
						)
					end
				end

				assertThrows(function()
					rime.union({})
				end, "non-empty")
			end,
		},
		{
			name = "nested paths and schema paths propagate three levels deep including union options",
			run = function()
				local schema = rime.object({
					users = rime.array(rime.object({
						name = rime.string():min(3),
						contact = rime.union({
							rime.string():min(5),
							rime.integer():min(100),
						}):optional(),
					}):strict()),
				})

				local failRes = schema:safeParse({
					users = {
						{ name = "alice" },
						{ name = "bo", contact = false, rogue = 1 },
					},
				})
				assertFalse(failRes.success, "nested failures reported")
				if not failRes.success then
					assertEqual(#failRes.issues, 3, "name + contact + rogue issues collected")

					local contactIssue = failRes.issues[1]
					assertDeepEqual(contactIssue.path, { "users", 2, "contact" }, "contact path")
					assertEqual(contactIssue.code, "invalid_union", "contact code")
					assertEqual(
						contactIssue.schemaPath,
						"#/properties/users/items/properties/contact/anyOf",
						"contact schemaPath"
					)
					assertTrue(contactIssue.errors ~= nil, "nested union carries branch errors")
					if contactIssue.errors ~= nil then
						assertDeepEqual(
							contactIssue.errors[1][1].path,
							{ "users", 2, "contact" },
							"nested union branch 1 path"
						)
						assertEqual(
							contactIssue.errors[1][1].schemaPath,
							"#/properties/users/items/properties/contact/anyOf/0/type",
							"nested union branch 1 schemaPath"
						)
						assertEqual(
							contactIssue.errors[2][1].schemaPath,
							"#/properties/users/items/properties/contact/anyOf/1/type",
							"nested union branch 2 schemaPath"
						)
					end

					local nameIssue = failRes.issues[2]
					assertDeepEqual(nameIssue.path, { "users", 2, "name" }, "3-level path")
					assertEqual(nameIssue.code, "too_small", "name code")
					assertEqual(nameIssue.keyword, "minLength", "name keyword")
					assertEqual(
						nameIssue.schemaPath,
						"#/properties/users/items/properties/name/minLength",
						"3-level schemaPath"
					)
					assertEqual(
						nameIssue.message,
						'Field "users[2].name" must be at least 3 characters.',
						"3-level message"
					)

					local rogueIssue = failRes.issues[3]
					assertDeepEqual(rogueIssue.path, { "users", 2, "rogue" }, "strict nested path")
					assertEqual(rogueIssue.code, "unrecognized_keys", "strict nested code")
					assertEqual(
						rogueIssue.schemaPath,
						"#/properties/users/items/additionalProperties",
						"strict nested schemaPath"
					)
				end

				local escaped = rime.object({
					["a/b~c"] = rime.string():min(2),
				})
				local escIssues = escaped:check({ ["a/b~c"] = "x" })
				assertEqual(
					escIssues[1].schemaPath,
					"#/properties/a~1b~0c/minLength",
					"RFC 6901 pointer escaping for property names"
				)
			end,
		},
	},
}

if not harness.isBatchMode() then
	harness.runSuites({ suite })
end

return suite
