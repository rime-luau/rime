--!strict

local rime = require("../src")
local harness = require("./harness")

local assertDeepEqual = harness.assertDeepEqual
local assertEqual = harness.assertEqual
local assertFalse = harness.assertFalse
local assertThrows = harness.assertThrows
local assertTrue = harness.assertTrue

local function assertSameAcceptance(
	builderSchema: rime.AnySchema,
	samples: { { label: string, value: unknown } }
): ()
	local loaded = rime.fromJsonSchema(builderSchema.definition)
	for _, sample in ipairs(samples) do
		local expectedOk = #builderSchema:check(sample.value) == 0
		local actualOk = #loaded:check(sample.value) == 0
		assertEqual(actualOk, expectedOk, "round trip mismatch for " .. sample.label)
	end
end

local suite: harness.TestSuite = {
	name = "from-json-schema",
	cases = {
		{
			name = "boolean schemas true and false accept and reject every value",
			run = function()
				local allowAll = rime.fromJsonSchema(true)
				assertDeepEqual(allowAll.definition, {}, "true definition")
				assertEqual(allowAll:parse("hello"), "hello", "true accepts string")
				assertEqual(allowAll:parse(nil), nil, "true accepts nil")
				assertEqual(allowAll:parse(false), false, "true accepts false")
				assertDeepEqual(allowAll:parse({ a = 1 }), { a = 1 }, "true accepts table")

				local denyAll = rime.fromJsonSchema(false)
				assertDeepEqual(denyAll.definition, { ["not"] = {} }, "false definition")
				local failRes = denyAll:safeParse("anything")
				assertFalse(failRes.success, "false rejects string")
				if not failRes.success then
					assertEqual(#failRes.issues, 1, "one issue")
					assertEqual(failRes.issues[1].code, "invalid_type", "code")
					assertEqual(failRes.issues[1].keyword, "false", "keyword")
					assertEqual(failRes.issues[1].schemaPath, "#", "schemaPath")
				end
				assertEqual(#denyAll:check(nil), 1, "false rejects nil")
			end,
		},
		{
			name = "type supports single types, type lists, empty table duality, and finite numbers",
			run = function()
				local strSchema = rime.fromJsonSchema({ type = "string" })
				assertEqual(strSchema:parse("hi"), "hi", "string accepted")
				local strFail = strSchema:safeParse(123)
				assertFalse(strFail.success, "number rejected")
				if not strFail.success then
					assertEqual(strFail.issues[1].code, "invalid_type", "code")
					assertEqual(strFail.issues[1].keyword, "type", "keyword")
					assertEqual(strFail.issues[1].schemaPath, "#/type", "schemaPath")
				end

				local intSchema = rime.fromJsonSchema({ type = "integer" })
				assertEqual(intSchema:parse(1.0), 1, "1.0 is integer")
				assertEqual(#intSchema:check(1.5), 1, "1.5 rejected")
				assertEqual(#intSchema:check(0 / 0), 1, "NaN rejected")
				assertEqual(#intSchema:check(math.huge), 1, "inf rejected")

				local numSchema = rime.fromJsonSchema({ type = "number" })
				assertEqual(numSchema:parse(-2.5), -2.5, "float accepted")
				assertEqual(#numSchema:check(0 / 0), 1, "NaN rejected as number")
				assertEqual(#numSchema:check(-math.huge), 1, "-inf rejected as number")

				local boolSchema = rime.fromJsonSchema({ type = "boolean" })
				assertEqual(boolSchema:parse(false), false, "false accepted")
				assertEqual(#boolSchema:check(0), 1, "0 rejected")

				local nullSchema = rime.fromJsonSchema({ type = "null" })
				assertEqual(nullSchema:parse(nil), nil, "nil accepted")
				assertEqual(#nullSchema:check(false), 1, "false rejected")

				local objSchema = rime.fromJsonSchema({ type = "object" })
				local arrSchema = rime.fromJsonSchema({ type = "array" })
				assertEqual(#objSchema:check({}), 0, "empty table accepted as object")
				assertEqual(#arrSchema:check({}), 0, "empty table accepted as array")
				assertEqual(#objSchema:check({ 1, 2 }), 1, "non-empty array rejected as object")
				assertEqual(#arrSchema:check({ a = 1 }), 1, "object rejected as array")
				assertEqual(#arrSchema:check({ [1] = "a", [3] = "c" }), 1, "holed array rejected")

				local unionType = rime.fromJsonSchema({ type = { "string", "null" } })
				assertEqual(unionType:parse("ok"), "ok", "string passes type list")
				assertEqual(unionType:parse(nil), nil, "nil passes type list")
				local unionFail = unionType:safeParse(42)
				assertFalse(unionFail.success, "number rejected by type list")
				if not unionFail.success then
					assertEqual(unionFail.issues[1].code, "invalid_type", "code")
					assertEqual(unionFail.issues[1].keyword, "type", "keyword")
					assertEqual(unionFail.issues[1].schemaPath, "#/type", "schemaPath")
				end
			end,
		},
		{
			name = "const and enum use deep JSON value equality with numeric equivalence",
			run = function()
				local constNum = rime.fromJsonSchema({ const = 1 })
				assertEqual(constNum:parse(1.0), 1, "1.0 equals 1")
				local constFail = constNum:safeParse("1")
				assertFalse(constFail.success, "string 1 fails const 1")
				if not constFail.success then
					assertEqual(constFail.issues[1].code, "invalid_literal", "code")
					assertEqual(constFail.issues[1].keyword, "const", "keyword")
					assertEqual(constFail.issues[1].schemaPath, "#/const", "schemaPath")
				end

				local constFalse = rime.fromJsonSchema({ const = false })
				assertEqual(constFalse:parse(false), false, "const false accepts false")
				assertEqual(#constFalse:check(true), 1, "const false rejects true")

				local constObj = rime.fromJsonSchema({ const = { a = 1, b = { 2, 3 } } })
				assertEqual(
					#constObj:check({ b = { 2.0, 3 }, a = 1.0 }),
					0,
					"deep structural match"
				)
				assertEqual(#constObj:check({ a = 1, b = { 2 } }), 1, "deep structural mismatch")

				local enumSchema = rime.fromJsonSchema({
					enum = { "red", 1, false, { x = 10, y = { 1, 2 } } },
				})
				assertEqual(enumSchema:parse("red"), "red", "string in enum")
				assertEqual(enumSchema:parse(1.0), 1, "1.0 matches 1 in enum")
				assertEqual(enumSchema:parse(false), false, "false in enum")
				assertEqual(
					#enumSchema:check({ y = { 1.0, 2.0 }, x = 10.0 }),
					0,
					"nested table matches enum"
				)
				local enumFail = enumSchema:safeParse({ x = 10, y = { 1, 3 } })
				assertFalse(enumFail.success, "non-matching table rejected")
				if not enumFail.success then
					assertEqual(enumFail.issues[1].code, "invalid_enum_value", "code")
					assertEqual(enumFail.issues[1].keyword, "enum", "keyword")
					assertEqual(enumFail.issues[1].schemaPath, "#/enum", "schemaPath")
				end
			end,
		},
		{
			name = "string keywords validate minLength, maxLength, and pattern only on strings",
			run = function()
				local schema = rime.fromJsonSchema({
					minLength = 2,
					maxLength = 4,
					pattern = "^[a-z\u{00e9}]+$",
				})

				assertEqual(schema:parse("caf\u{00e9}"), "caf\u{00e9}", "4 UTF-8 codepoints pass")
				assertEqual(schema:parse(12345), 12345, "non-strings ignore string keywords")

				local shortFail = schema:safeParse("a")
				assertFalse(shortFail.success, "too short")
				if not shortFail.success then
					assertEqual(shortFail.issues[1].code, "too_small", "code")
					assertEqual(shortFail.issues[1].keyword, "minLength", "keyword")
					assertEqual(shortFail.issues[1].schemaPath, "#/minLength", "schemaPath")
				end

				local longFail = schema:safeParse("abcde")
				assertFalse(longFail.success, "too long")
				if not longFail.success then
					assertEqual(longFail.issues[1].code, "too_big", "code")
					assertEqual(longFail.issues[1].keyword, "maxLength", "keyword")
					assertEqual(longFail.issues[1].schemaPath, "#/maxLength", "schemaPath")
				end

				local patFail = schema:safeParse("AB")
				assertFalse(patFail.success, "pattern mismatch")
				if not patFail.success then
					assertEqual(patFail.issues[1].code, "invalid_string", "code")
					assertEqual(patFail.issues[1].keyword, "pattern", "keyword")
					assertEqual(patFail.issues[1].schemaPath, "#/pattern", "schemaPath")
				end
			end,
		},
		{
			name = "number keywords validate bounds and multipleOf only on finite numbers",
			run = function()
				local inclusive = rime.fromJsonSchema({
					minimum = 0,
					maximum = 10,
					multipleOf = 0.5,
				})
				assertEqual(inclusive:parse(0), 0, "minimum boundary")
				assertEqual(inclusive:parse(10), 10, "maximum boundary")
				assertEqual(inclusive:parse(2.5), 2.5, "multiple of 0.5")
				assertEqual(inclusive:parse("ignored"), "ignored", "non-number ignores bounds")

				local lowFail = inclusive:safeParse(-0.5)
				assertFalse(lowFail.success, "below minimum")
				if not lowFail.success then
					assertEqual(lowFail.issues[1].code, "too_small", "code")
					assertEqual(lowFail.issues[1].keyword, "minimum", "keyword")
					assertEqual(lowFail.issues[1].schemaPath, "#/minimum", "schemaPath")
				end

				local highFail = inclusive:safeParse(10.5)
				assertFalse(highFail.success, "above maximum")
				if not highFail.success then
					assertEqual(highFail.issues[1].code, "too_big", "code")
					assertEqual(highFail.issues[1].keyword, "maximum", "keyword")
					assertEqual(highFail.issues[1].schemaPath, "#/maximum", "schemaPath")
				end

				local multFail = inclusive:safeParse(2.3)
				assertFalse(multFail.success, "not multiple of 0.5")
				if not multFail.success then
					assertEqual(multFail.issues[1].code, "not_multiple_of", "code")
					assertEqual(multFail.issues[1].keyword, "multipleOf", "keyword")
					assertEqual(multFail.issues[1].schemaPath, "#/multipleOf", "schemaPath")
				end

				local decMult = rime.fromJsonSchema({ multipleOf = 0.1 })
				assertEqual(decMult:parse(0.3), 0.3, "decimal 0.3 is multiple of 0.1")
				assertEqual(#decMult:check(0.35), 1, "0.35 fails multipleOf 0.1")

				local exclusive = rime.fromJsonSchema({
					exclusiveMinimum = 0,
					exclusiveMaximum = 10,
				})
				assertEqual(exclusive:parse(5), 5, "strictly inside")

				local exMinFail = exclusive:safeParse(0)
				assertFalse(exMinFail.success, "equal to exclusiveMinimum")
				if not exMinFail.success then
					assertEqual(exMinFail.issues[1].code, "too_small", "code")
					assertEqual(exMinFail.issues[1].keyword, "exclusiveMinimum", "keyword")
					assertEqual(exMinFail.issues[1].schemaPath, "#/exclusiveMinimum", "schemaPath")
				end

				local exMaxFail = exclusive:safeParse(10)
				assertFalse(exMaxFail.success, "equal to exclusiveMaximum")
				if not exMaxFail.success then
					assertEqual(exMaxFail.issues[1].code, "too_big", "code")
					assertEqual(exMaxFail.issues[1].keyword, "exclusiveMaximum", "keyword")
					assertEqual(exMaxFail.issues[1].schemaPath, "#/exclusiveMaximum", "schemaPath")
				end
			end,
		},
		{
			name = "object keywords handle properties, required, patternProperties, additionalProperties, propertyNames, and counts",
			run = function()
				local schema = rime.fromJsonSchema({
					type = "object",
					properties = {
						id = { type = "integer" },
					},
					required = { "id" },
					patternProperties = {
						["^S_"] = { type = "string", minLength = 2 },
					},
					additionalProperties = { type = "boolean" },
					propertyNames = { pattern = "^[A-Za-z_]+$" },
					minProperties = 2,
					maxProperties = 4,
				})

				assertEqual(
					#schema:check({ id = 1, S_tag = "ok", flag = true }),
					0,
					"valid object matching properties, patternProperties, and additionalProperties"
				)

				local propFail = schema:safeParse({ id = "bad", S_tag = "ok" })
				assertFalse(propFail.success, "properties failure")
				if not propFail.success then
					assertEqual(propFail.issues[1].code, "invalid_type", "prop code")
					assertEqual(propFail.issues[1].keyword, "type", "prop keyword")
					assertEqual(
						propFail.issues[1].schemaPath,
						"#/properties/id/type",
						"prop schemaPath"
					)
					assertDeepEqual(propFail.issues[1].path, { "id" }, "prop path")
				end

				local missingReq = schema:safeParse({ S_tag = "ok", flag = true })
				assertFalse(missingReq.success, "missing required fails")
				if not missingReq.success then
					assertEqual(missingReq.issues[1].keyword, "required", "required keyword")
					assertEqual(missingReq.issues[1].schemaPath, "#/required", "required path")
					assertDeepEqual(missingReq.issues[1].path, { "id" }, "required field path")
				end

				local patPropFail = schema:safeParse({ id = 1, S_tag = "x" })
				assertFalse(patPropFail.success, "patternProperties failure")
				if not patPropFail.success then
					assertEqual(patPropFail.issues[1].code, "too_small", "code")
					assertEqual(patPropFail.issues[1].keyword, "minLength", "keyword")
					assertEqual(
						patPropFail.issues[1].schemaPath,
						"#/patternProperties/^S_/minLength",
						"schemaPath"
					)
					assertDeepEqual(patPropFail.issues[1].path, { "S_tag" }, "path")
				end

				local addSchemaFail = schema:safeParse({ id = 1, extra = "not_bool" })
				assertFalse(addSchemaFail.success, "additionalProperties schema rejects string")
				if not addSchemaFail.success then
					assertEqual(addSchemaFail.issues[1].code, "invalid_type", "code")
					assertEqual(addSchemaFail.issues[1].keyword, "type", "keyword")
					assertEqual(
						addSchemaFail.issues[1].schemaPath,
						"#/additionalProperties/type",
						"schemaPath"
					)
					assertDeepEqual(addSchemaFail.issues[1].path, { "extra" }, "path")
				end

				local propNameFail = schema:safeParse({ id = 1, ["bad-key"] = true })
				assertFalse(propNameFail.success, "propertyNames rejects hyphen")
				if not propNameFail.success then
					assertEqual(propNameFail.issues[1].code, "invalid_string", "code")
					assertEqual(propNameFail.issues[1].keyword, "pattern", "keyword")
					assertEqual(
						propNameFail.issues[1].schemaPath,
						"#/propertyNames/pattern",
						"schemaPath"
					)
					assertDeepEqual(propNameFail.issues[1].path, { "bad-key" }, "path")
				end

				local minPropsFail = schema:safeParse({ id = 1 })
				assertFalse(minPropsFail.success, "minProperties fails with 1 key")
				if not minPropsFail.success then
					assertEqual(minPropsFail.issues[1].code, "too_small", "code")
					assertEqual(minPropsFail.issues[1].keyword, "minProperties", "keyword")
					assertEqual(minPropsFail.issues[1].schemaPath, "#/minProperties", "schemaPath")
				end

				local maxPropsFail = schema:safeParse({
					id = 1,
					a = true,
					b = true,
					c = true,
					d = true,
				})
				assertFalse(maxPropsFail.success, "maxProperties fails with 5 keys")
				if not maxPropsFail.success then
					assertEqual(maxPropsFail.issues[1].code, "too_big", "code")
					assertEqual(maxPropsFail.issues[1].keyword, "maxProperties", "keyword")
					assertEqual(maxPropsFail.issues[1].schemaPath, "#/maxProperties", "schemaPath")
				end

				-- additionalProperties = false ignores keys matched by properties OR patternProperties
				local strictPattern = rime.fromJsonSchema({
					type = "object",
					properties = { known = { type = "number" } },
					patternProperties = { ["^x_"] = { type = "string" } },
					additionalProperties = false,
				})
				assertEqual(
					#strictPattern:check({ known = 1, x_custom = "ok" }),
					0,
					"patternProperties key exempt from additionalProperties = false"
				)
				local strictFail = strictPattern:safeParse({ known = 1, x_custom = "ok", bad = 2 })
				assertFalse(strictFail.success, "unmatched key rejected")
				if not strictFail.success then
					assertEqual(strictFail.issues[1].code, "unrecognized_keys", "code")
					assertEqual(strictFail.issues[1].keyword, "additionalProperties", "keyword")
					assertEqual(
						strictFail.issues[1].schemaPath,
						"#/additionalProperties",
						"schemaPath"
					)
					assertDeepEqual(strictFail.issues[1].path, { "bad" }, "path")
				end

				local allowExtra = rime.fromJsonSchema({
					type = "object",
					properties = { known = { type = "number" } },
					additionalProperties = true,
				})
				assertEqual(
					#allowExtra:check({ known = 1, extra = "allowed" }),
					0,
					"additionalProperties = true accepts extra keys"
				)

				local noKeys = rime.fromJsonSchema({ propertyNames = false })
				assertEqual(#noKeys:check({}), 0, "empty object passes propertyNames = false")
				assertEqual(#noKeys:check({ a = 1 }), 1, "non-empty fails propertyNames = false")
			end,
		},
		{
			name = "array keywords handle prefixItems, items, minItems, maxItems, uniqueItems, and contains",
			run = function()
				local tupleAndRest = rime.fromJsonSchema({
					type = "array",
					prefixItems = {
						{ type = "string" },
						{ type = "integer" },
					},
					items = { type = "boolean" },
					minItems = 2,
					maxItems = 4,
				})

				assertEqual(#tupleAndRest:check({ "a", 1 }), 0, "exact prefixItems pass")
				assertEqual(#tupleAndRest:check({ "a", 1, true, false }), 0, "extra booleans pass")

				local badPrefix = tupleAndRest:safeParse({ "a", "nope" })
				assertFalse(badPrefix.success, "prefixItems[1] mismatch")
				if not badPrefix.success then
					assertDeepEqual(badPrefix.issues[1].path, { 2 }, "path")
					assertEqual(badPrefix.issues[1].keyword, "type", "keyword")
					assertEqual(
						badPrefix.issues[1].schemaPath,
						"#/prefixItems/1/type",
						"0-based prefixItems pointer"
					)
				end

				local badTail = tupleAndRest:safeParse({ "a", 1, "not_bool" })
				assertFalse(badTail.success, "items applies after prefixItems")
				if not badTail.success then
					assertDeepEqual(badTail.issues[1].path, { 3 }, "path")
					assertEqual(badTail.issues[1].keyword, "type", "keyword")
					assertEqual(badTail.issues[1].schemaPath, "#/items/type", "items pointer")
				end

				local tooFew = tupleAndRest:safeParse({ "a" })
				assertFalse(tooFew.success, "minItems failure")
				if not tooFew.success then
					assertEqual(tooFew.issues[1].code, "too_small", "code")
					assertEqual(tooFew.issues[1].keyword, "minItems", "keyword")
					assertEqual(tooFew.issues[1].schemaPath, "#/minItems", "schemaPath")
				end

				local tooMany = tupleAndRest:safeParse({ "a", 1, true, false, true })
				assertFalse(tooMany.success, "maxItems failure")
				if not tooMany.success then
					assertEqual(tooMany.issues[1].code, "too_big", "code")
					assertEqual(tooMany.issues[1].keyword, "maxItems", "keyword")
					assertEqual(tooMany.issues[1].schemaPath, "#/maxItems", "schemaPath")
				end

				local fixedTuple = rime.fromJsonSchema({
					type = "array",
					prefixItems = { { type = "string" } },
					items = false,
				})
				assertEqual(#fixedTuple:check({ "only" }), 0, "within prefixItems")
				local extraItem = fixedTuple:safeParse({ "only", "extra" })
				assertFalse(extraItem.success, "items = false rejects extra")
				if not extraItem.success then
					assertDeepEqual(extraItem.issues[1].path, { 2 }, "path")
					assertEqual(extraItem.issues[1].keyword, "items", "keyword")
					assertEqual(extraItem.issues[1].schemaPath, "#/items", "schemaPath")
				end

				local openTuple = rime.fromJsonSchema({
					type = "array",
					prefixItems = { { type = "string" } },
					items = true,
				})
				assertEqual(
					#openTuple:check({ "only", 123, false }),
					0,
					"items = true accepts extra elements"
				)

				local unique = rime.fromJsonSchema({ type = "array", uniqueItems = true })
				assertEqual(#unique:check({ 1, "1", true, { a = 1 } }), 0, "distinct types unique")
				local dupNum = unique:safeParse({ 1, 1.0 })
				assertFalse(dupNum.success, "1 and 1.0 are duplicates")
				if not dupNum.success then
					assertEqual(dupNum.issues[1].code, "not_unique", "code")
					assertEqual(dupNum.issues[1].keyword, "uniqueItems", "keyword")
					assertEqual(dupNum.issues[1].schemaPath, "#/uniqueItems", "schemaPath")
				end
				assertEqual(
					#unique:check({ { a = 1, b = { 2 } }, { b = { 2.0 }, a = 1.0 } }),
					1,
					"deeply equal tables are duplicates"
				)

				local containsSchema = rime.fromJsonSchema({
					type = "array",
					contains = { type = "integer", minimum = 10 },
				})
				assertEqual(#containsSchema:check({ "a", 5, 12 }), 0, "contains matches 12")
				local containsFail = containsSchema:safeParse({ "a", 5 })
				assertFalse(containsFail.success, "contains rejects when no item matches")
				if not containsFail.success then
					assertEqual(containsFail.issues[1].code, "invalid_contains", "code")
					assertEqual(containsFail.issues[1].keyword, "contains", "keyword")
					assertEqual(containsFail.issues[1].schemaPath, "#/contains", "schemaPath")
				end
				assertEqual(#containsSchema:check({}), 1, "empty array fails contains")
			end,
		},
		{
			name = "combinators allOf, anyOf, oneOf, not, and if/then/else enforce exact semantics",
			run = function()
				local allOfSchema = rime.fromJsonSchema({
					allOf = {
						{ type = "integer" },
						{ minimum = 5 },
					},
				})
				assertEqual(allOfSchema:parse(6), 6, "passes allOf")
				local allOfFail = allOfSchema:safeParse(3)
				assertFalse(allOfFail.success, "fails second branch of allOf")
				if not allOfFail.success then
					assertEqual(allOfFail.issues[1].keyword, "minimum", "keyword")
					assertEqual(allOfFail.issues[1].schemaPath, "#/allOf/1/minimum", "schemaPath")
				end

				local anyOfSchema = rime.fromJsonSchema({
					anyOf = {
						{ type = "string", minLength = 3 },
						{ type = "integer", minimum = 10 },
					},
				})
				assertEqual(anyOfSchema:parse("abc"), "abc", "passes first anyOf branch")
				assertEqual(anyOfSchema:parse(10), 10, "passes second anyOf branch")
				local anyOfFail = anyOfSchema:safeParse("a")
				assertFalse(anyOfFail.success, "fails all anyOf branches")
				if not anyOfFail.success then
					assertEqual(anyOfFail.issues[1].code, "invalid_union", "code")
					assertEqual(anyOfFail.issues[1].keyword, "anyOf", "keyword")
					assertEqual(anyOfFail.issues[1].schemaPath, "#/anyOf", "schemaPath")
					assertTrue(anyOfFail.issues[1].errors ~= nil, "branch errors populated")
				end

				local oneOfSchema = rime.fromJsonSchema({
					oneOf = {
						{ type = "integer", multipleOf = 3 },
						{ type = "integer", multipleOf = 5 },
					},
				})
				assertEqual(oneOfSchema:parse(9), 9, "matches only first")
				assertEqual(oneOfSchema:parse(10), 10, "matches only second")

				local oneOfNone = oneOfSchema:safeParse(7)
				assertFalse(oneOfNone.success, "matches neither")
				if not oneOfNone.success then
					assertEqual(oneOfNone.issues[1].code, "invalid_union", "code")
					assertEqual(oneOfNone.issues[1].keyword, "oneOf", "keyword")
					assertEqual(oneOfNone.issues[1].schemaPath, "#/oneOf", "schemaPath")
				end

				local oneOfBoth = oneOfSchema:safeParse(15)
				assertFalse(oneOfBoth.success, "15 matches both oneOf branches")
				if not oneOfBoth.success then
					local item = oneOfBoth.issues[1]
					assertEqual(item.code, "invalid_union", "code")
					assertEqual(item.keyword, "oneOf", "keyword")
					assertEqual(item.schemaPath, "#/oneOf", "schemaPath")
					assertTrue(
						string.find(item.message, "#/oneOf/0", 1, true) ~= nil,
						"message names first matched branch"
					)
					assertTrue(
						string.find(item.message, "#/oneOf/1", 1, true) ~= nil,
						"message names second matched branch"
					)
				end

				local notSchema = rime.fromJsonSchema({
					["not"] = { type = "string", const = "admin" },
				})
				assertEqual(notSchema:parse("guest"), "guest", "non-matching value passes not")
				local notFail = notSchema:safeParse("admin")
				assertFalse(notFail.success, "matching value fails not")
				if not notFail.success then
					assertEqual(notFail.issues[1].code, "invalid_not", "code")
					assertEqual(notFail.issues[1].keyword, "not", "keyword")
					assertEqual(notFail.issues[1].schemaPath, "#/not", "schemaPath")
				end

				local condSchema = rime.fromJsonSchema({
					type = "object",
					properties = {
						kind = { type = "string" },
						code = { type = "string" },
					},
					["if"] = {
						properties = { kind = { const = "us" } },
						required = { "kind" },
					},
					["then"] = {
						properties = { code = { pattern = "^[0-9]{5}$" } },
					},
					["else"] = {
						properties = { code = { minLength = 2 } },
					},
				})
				assertEqual(#condSchema:check({ kind = "us", code = "90210" }), 0, "then passes")
				local thenFail = condSchema:safeParse({ kind = "us", code = "abc" })
				assertFalse(thenFail.success, "then fails")
				if not thenFail.success then
					assertEqual(thenFail.issues[1].keyword, "pattern", "then keyword")
					assertEqual(
						thenFail.issues[1].schemaPath,
						"#/then/properties/code/pattern",
						"then schemaPath"
					)
				end

				assertEqual(#condSchema:check({ kind = "uk", code = "SW1" }), 0, "else passes")
				local elseFail = condSchema:safeParse({ kind = "uk", code = "X" })
				assertFalse(elseFail.success, "else fails")
				if not elseFail.success then
					assertEqual(elseFail.issues[1].keyword, "minLength", "else keyword")
					assertEqual(
						elseFail.issues[1].schemaPath,
						"#/else/properties/code/minLength",
						"else schemaPath"
					)
				end

				-- then/else without if have no effect on checking
				local orphanThenElse = rime.fromJsonSchema({
					["then"] = false,
					["else"] = false,
				})
				assertEqual(orphanThenElse:parse("anything"), "anything", "no-if ignores then/else")
			end,
		},
		{
			name = "metadata and annotation keywords are accepted and have no effect on checking",
			run = function()
				local schema = rime.fromJsonSchema({
					["$schema"] = "https://json-schema.org/draft/2020-12/schema",
					["$id"] = "https://example.com/user.json",
					title = "User",
					description = "A user record",
					default = { name = "anon" },
					examples = { { name = "ada" } },
					deprecated = true,
					readOnly = true,
					writeOnly = false,
					["$comment"] = "internal note",
					type = "object",
					properties = {
						name = { type = "string", default = "fallback" },
					},
				})

				local parsed = schema:parse({})
				assertDeepEqual(parsed, {}, "default annotation does not populate fields")
				assertEqual(#schema:check({ name = "ada" }), 0, "valid value passes")
				assertEqual(#schema:check("not_object"), 1, "invalid value still fails")
			end,
		},
		{
			name = "vendor x- keywords load as passive annotations while other unknown keywords are still refused",
			run = function()
				local schema = rime.fromJsonSchema({
					["x-limen-layer"] = "core",
					["x-limen-version"] = 1,
					type = "object",
					properties = {
						name = { type = "string", ["x-display-name"] = "Name" },
					},
				})

				assertEqual(schema.definition["x-limen-layer"], "core", "root x- keyword kept")
				assertEqual(schema.definition["x-limen-version"], 1, "root x- keyword kept")
				assertEqual(
					schema.definition.properties.name["x-display-name"],
					"Name",
					"nested x- keyword kept"
				)
				assertEqual(
					#schema:check({ name = "ada" }),
					0,
					"x- keywords have no effect on checking"
				)
				assertEqual(#schema:check({ name = 1 }), 1, "underlying rules still enforced")

				assertThrows(function()
					rime.fromJsonSchema({ ["not-x-prefixed"] = true })
				end, 'unknown keyword "not-x-prefixed"')
			end,
		},
		{
			name = "local, cross-document, and recursive references resolve without load-time recursion",
			run = function()
				-- Local $ref to $defs, sibling property, escaped & percent-encoded pointers, array index, and sibling keywords
				local localRefSchema = rime.fromJsonSchema({
					["$defs"] = {
						["non/empty~str"] = { type = "string", minLength = 1 },
						["spaced name"] = { type = "integer", minimum = 0 },
					},
					allOf = {
						{ type = "object" },
					},
					type = "object",
					properties = {
						primary = {
							["$ref"] = "#/$defs/non~1empty~0str",
							maxLength = 5,
						},
						secondary = {
							["$ref"] = "#/properties/primary",
						},
						count = {
							["$ref"] = "#/$defs/spaced%20name",
						},
						nestedObj = {
							["$ref"] = "#/allOf/0",
						},
					},
					required = { "primary" },
				})

				assertEqual(#localRefSchema:check({
					primary = "hi",
					secondary = "ok",
					count = 3,
					nestedObj = {},
				}), 0, "valid local refs")
				assertEqual(
					#localRefSchema:check({ primary = "hi", count = -1 }),
					1,
					"percent-encoded $ref enforced"
				)
				assertEqual(
					#localRefSchema:check({ primary = "hi", nestedObj = "not_obj" }),
					1,
					"0-based array index $ref enforced"
				)
				local sibFail = localRefSchema:safeParse({ primary = "toolong" })
				assertFalse(sibFail.success, "sibling maxLength alongside $ref runs")
				if not sibFail.success then
					assertEqual(sibFail.issues[1].keyword, "maxLength", "sibling keyword")
					assertEqual(
						sibFail.issues[1].schemaPath,
						"#/properties/primary/maxLength",
						"sibling schemaPath"
					)
				end

				local defFail = localRefSchema:safeParse({ primary = "" })
				assertFalse(defFail.success, "target $def minLength runs")
				if not defFail.success then
					assertEqual(defFail.issues[1].keyword, "minLength", "target keyword")
					assertEqual(
						defFail.issues[1].schemaPath,
						"#/$defs/non~1empty~0str/minLength",
						"target schemaPath"
					)
				end

				-- Cross-document $ref (absolute URI, relative URI, and fragment)
				local commonDoc = {
					["$id"] = "https://example.com/schemas/common.json",
					["$defs"] = {
						zip = { type = "string", pattern = "^[0-9]{5}$" },
					},
				}
				local addressDoc = {
					["$id"] = "https://example.com/schemas/address.json",
					type = "object",
					properties = {
						city = { type = "string", minLength = 1 },
						zip = { ["$ref"] = "common.json#/$defs/zip" },
					},
					required = { "city", "zip" },
				}
				local personSchema = rime.fromJsonSchema({
					["$id"] = "https://example.com/schemas/person.json",
					type = "object",
					properties = {
						home = { ["$ref"] = "https://example.com/schemas/address.json" },
						backupZip = { ["$ref"] = "common.json#/$defs/zip" },
					},
					required = { "home" },
				}, {
					documents = { commonDoc, addressDoc },
				})

				assertEqual(#personSchema:check({
					home = { city = "Paris", zip = "75001" },
					backupZip = "10001",
				}), 0, "valid cross-document refs")
				local crossFail = personSchema:safeParse({
					home = { city = "Paris", zip = "ABC" },
				})
				assertFalse(crossFail.success, "cross-doc zip pattern fails")
				if not crossFail.success then
					assertDeepEqual(crossFail.issues[1].path, { "home", "zip" }, "nested path")
					assertEqual(crossFail.issues[1].keyword, "pattern", "keyword")
					assertEqual(
						crossFail.issues[1].schemaPath,
						"https://example.com/schemas/common.json#/$defs/zip/pattern",
						"cross-doc schemaPath"
					)
				end

				-- Self-recursive tree via $defs
				local treeSchema = rime.fromJsonSchema({
					["$defs"] = {
						node = {
							type = "object",
							properties = {
								value = { type = "integer" },
								children = {
									type = "array",
									items = { ["$ref"] = "#/$defs/node" },
								},
							},
							required = { "value" },
						},
					},
					["$ref"] = "#/$defs/node",
				})

				assertEqual(#treeSchema:check({
					value = 1,
					children = {
						{ value = 2 },
						{ value = 3, children = { { value = 4 } } },
					},
				}), 0, "valid recursive tree")
				local treeFail = treeSchema:safeParse({
					value = 1,
					children = {
						{ value = 2, children = { { value = "bad" } } },
					},
				})
				assertFalse(treeFail.success, "deep recursive node failure")
				if not treeFail.success then
					assertDeepEqual(
						treeFail.issues[1].path,
						{ "children", 1, "children", 1, "value" },
						"deep recursive path"
					)
					assertEqual(treeFail.issues[1].keyword, "type", "keyword")
					assertEqual(
						treeFail.issues[1].schemaPath,
						"#/$defs/node/properties/value/type",
						"recursive schemaPath"
					)
				end

				-- Root self-reference via "#"
				local linkedList = rime.fromJsonSchema({
					type = "object",
					properties = {
						head = { type = "string" },
						tail = { ["$ref"] = "#" },
					},
					required = { "head" },
				})
				assertEqual(
					#linkedList:check({ head = "a", tail = { head = "b" } }),
					0,
					"valid root self-ref"
				)
				assertEqual(
					#linkedList:check({ head = "a", tail = { head = 99 } }),
					1,
					"invalid root self-ref"
				)

				-- Cross-document mutual recursion
				local exprDoc = {
					["$id"] = "urn:rime:expr",
					type = "object",
					properties = {
						lit = { type = "integer" },
						group = { ["$ref"] = "urn:rime:group" },
					},
				}
				local groupDoc = {
					["$id"] = "urn:rime:group",
					type = "object",
					properties = {
						inner = { ["$ref"] = "urn:rime:expr" },
					},
					required = { "inner" },
				}
				local mutualSchema = rime.fromJsonSchema(exprDoc, {
					documents = { groupDoc },
				})
				assertEqual(
					#mutualSchema:check({ group = { inner = { lit = 42 } } }),
					0,
					"cross-doc mutual recursion accepts"
				)
				assertEqual(
					#mutualSchema:check({ group = { inner = { lit = "bad" } } }),
					1,
					"cross-doc mutual recursion refuses"
				)

				-- Embedded $id resource inside $defs resolved against parent $id
				local embeddedSchema = rime.fromJsonSchema({
					["$id"] = "https://example.com/schemas/root.json",
					["$defs"] = {
						tag = {
							["$id"] = "tag.json",
							type = "string",
							minLength = 2,
						},
					},
					type = "object",
					properties = {
						label = { ["$ref"] = "https://example.com/schemas/tag.json" },
					},
					required = { "label" },
				})
				assertEqual(
					#embeddedSchema:check({ label = "ok" }),
					0,
					"embedded $id ref accepts valid value"
				)
				assertEqual(
					#embeddedSchema:check({ label = "x" }),
					1,
					"embedded $id ref refuses invalid value"
				)
			end,
		},
		{
			name = "refuses unknown and deferred keywords, malformed values, unsupported regexes, and unresolved refs with JSON Pointers",
			run = function()
				-- Deferred keywords must all be refused by name and JSON Pointer
				local deferredKeywords = {
					"format",
					"dependentRequired",
					"dependentSchemas",
					"unevaluatedProperties",
					"unevaluatedItems",
					"$anchor",
					"$dynamicRef",
				}
				for _, kw in ipairs(deferredKeywords) do
					local doc: { [string]: any } = { [kw] = "anything" }
					local err = assertThrows(function()
						rime.fromJsonSchema(doc)
					end, "#/" .. kw)
					assertTrue(
						string.find(tostring(err), 'unknown keyword "' .. kw .. '"', 1, true) ~= nil,
						"error names deferred keyword " .. kw
					)
				end

				-- Nested unknown keyword names full escaped JSON Pointer
				local nestedUnknownErr = assertThrows(function()
					rime.fromJsonSchema({
						properties = {
							["a/b~c"] = { bogusKeyword = true },
						},
					})
				end, "#/properties/a~1b~0c/bogusKeyword")
				assertTrue(
					string.find(tostring(nestedUnknownErr), "bogusKeyword", 1, true) ~= nil,
					"nested unknown keyword named"
				)

				-- Malformed keyword values name their JSON Pointers
				assertThrows(function()
					rime.fromJsonSchema("not a schema" :: any)
				end, "at #:")
				assertThrows(function()
					rime.fromJsonSchema({ type = "float" })
				end, "#/type")
				assertThrows(function()
					rime.fromJsonSchema({ type = { "string", "string" } })
				end, "#/type/1")
				assertThrows(function()
					rime.fromJsonSchema({ minLength = -1 })
				end, "#/minLength")
				assertThrows(function()
					rime.fromJsonSchema({ maxLength = 1.5 })
				end, "#/maxLength")
				assertThrows(function()
					rime.fromJsonSchema({ minimum = 0 / 0 })
				end, "#/minimum")
				assertThrows(function()
					rime.fromJsonSchema({ multipleOf = 0 })
				end, "#/multipleOf")
				assertThrows(function()
					rime.fromJsonSchema({ required = { "a", "a" } })
				end, "#/required/1")
				assertThrows(function()
					rime.fromJsonSchema({ uniqueItems = "yes" })
				end, "#/uniqueItems")
				assertThrows(function()
					rime.fromJsonSchema({ allOf = {} })
				end, "#/allOf")
				assertThrows(function()
					rime.fromJsonSchema({ prefixItems = {} })
				end, "#/prefixItems")
				assertThrows(function()
					rime.fromJsonSchema({ enum = "not-array" })
				end, "#/enum")
				assertThrows(function()
					rime.fromJsonSchema({ properties = { x = 123 } })
				end, "#/properties/x")
				assertThrows(function()
					rime.fromJsonSchema({ title = 99 })
				end, "#/title")
				assertThrows(function()
					rime.fromJsonSchema({ deprecated = "no" })
				end, "#/deprecated")
				assertThrows(function()
					rime.fromJsonSchema({ ["$id"] = "https://example.com/a#frag" })
				end, "#/$id")

				-- Pattern outside the regex subset names its JSON Pointer
				assertThrows(function()
					rime.fromJsonSchema({
						properties = {
							code = { pattern = "(?=abc)" },
						},
					})
				end, "#/properties/code/pattern")
				assertThrows(function()
					rime.fromJsonSchema({
						patternProperties = {
							["(?<=x)a"] = { type = "string" },
						},
					})
				end, "#/patternProperties/(?<=x)a")

				-- Unresolved references name their JSON Pointers
				assertThrows(function()
					rime.fromJsonSchema({
						properties = {
							missing = { ["$ref"] = "#/$defs/doesNotExist" },
						},
					})
				end, "#/properties/missing/$ref")
				assertThrows(function()
					rime.fromJsonSchema({
						["$ref"] = "https://example.com/missing.json",
					})
				end, "#/$ref")
				-- Plain-name anchor ref names $anchor and its JSON Pointer
				local anchorErr = assertThrows(function()
					rime.fromJsonSchema({
						["$ref"] = "#plainAnchor",
					})
				end, "#/$ref")
				assertTrue(
					string.find(tostring(anchorErr), '"$anchor"', 1, true) ~= nil,
					"plain-name anchor error names $anchor"
				)

				-- Custom $schema metaschema declaring $vocabulary is refused naming $vocabulary
				local customMeta: rime.JsonSchema = {
					["$id"] = "https://example.com/meta/custom.json",
					["$vocabulary"] = {
						["https://json-schema.org/draft/2020-12/vocab/core"] = true,
					},
				}
				local customMetaDocs: { [string]: rime.JsonSchemaDocument } = {
					["https://example.com/meta/custom.json"] = customMeta,
				}
				local vocabErr = assertThrows(function()
					rime.fromJsonSchema({
						["$schema"] = "https://example.com/meta/custom.json",
						type = "number",
					}, {
						documents = customMetaDocs,
					})
				end, "#/$schema")
				assertTrue(
					string.find(tostring(vocabErr), '"$vocabulary"', 1, true) ~= nil,
					"custom metaschema error names $vocabulary"
				)

				-- URI-keyed external documents bind retrieval URI even when $id differs
				local retrievalDoc: rime.JsonSchema = {
					["$id"] = "urn:uuid:11111111-2222-3333-4444-555555555555",
					["$defs"] = {
						label = { type = "string" },
					},
					["$ref"] = "#/$defs/label",
				}
				local retrievalDocs: { [string]: rime.JsonSchemaDocument } = {
					["https://example.com/retrieval.json"] = retrievalDoc,
				}
				local diffIdSchema = rime.fromJsonSchema({
					["$ref"] = "https://example.com/retrieval.json",
				}, {
					documents = retrievalDocs,
				})
				assertEqual(#diffIdSchema:check("ok"), 0, "retrieval URI ref accepts string")
				assertEqual(#diffIdSchema:check(42), 1, "retrieval URI ref rejects number")

				-- multipleOf rejects tiny non-zero numbers and huge overflows cleanly
				local multOne = rime.fromJsonSchema({ multipleOf = 1 })
				assertEqual(#multOne:check(1e-20), 1, "1e-20 is not multiple of 1")
				local multOverflow = rime.fromJsonSchema({ multipleOf = 0.123456789 })
				assertEqual(#multOverflow:check(1e308), 1, "1e308 overflow is rejected")
				assertThrows(function()
					rime.fromJsonSchema({
						type = "string",
						["$ref"] = "#/type",
					})
				end, "#/$ref")

				-- Duplicate $id in options.documents refused
				assertThrows(function()
					rime.fromJsonSchema({ ["$id"] = "urn:dup" }, {
						documents = { { ["$id"] = "urn:dup" } },
					})
				end, 'duplicate "$id"')
			end,
		},
		{
			name = "round trip matches acceptance and refusal for every rime builder",
			run = function()
				local mixedSamples: { { label: string, value: unknown } } = {
					{ label = "nil", value = nil },
					{ label = "empty string", value = "" },
					{ label = "short string", value = "hi" },
					{ label = "alpha string", value = "hello" },
					{ label = "alnum string", value = "dev_42" },
					{ label = "zero", value = 0 },
					{ label = "positive int", value = 6 },
					{ label = "float", value = 2.5 },
					{ label = "negative", value = -3 },
					{ label = "true", value = true },
					{ label = "false", value = false },
					{ label = "empty table", value = {} },
					{ label = "array of strings", value = { "a", "b" } },
					{ label = "array of ints", value = { 1, 2 } },
					{ label = "object", value = { name = "ada", age = 30 } },
				}

				assertSameAcceptance(rime.string(), mixedSamples)
				assertSameAcceptance(
					rime.string():min(3):max(8):regex("^[a-z]"):regex("^[a-z0-9_]+$"),
					mixedSamples
				)
				assertSameAcceptance(rime.string():length(5), mixedSamples)

				assertSameAcceptance(rime.number(), mixedSamples)
				assertSameAcceptance(
					rime.number():min(-2):max(10):gt(-3):lt(11):multipleOf(0.5),
					mixedSamples
				)
				assertSameAcceptance(rime.number():multipleOf(2):multipleOf(3), mixedSamples)
				assertSameAcceptance(rime.number():int(), mixedSamples)

				assertSameAcceptance(rime.integer(), mixedSamples)
				assertSameAcceptance(rime.integer():min(0):max(10):multipleOf(2), mixedSamples)

				assertSameAcceptance(rime.boolean(), mixedSamples)
				assertSameAcceptance(rime.literal("hello"), mixedSamples)
				assertSameAcceptance(rime.literal(6), mixedSamples)
				assertSameAcceptance(rime.literal(false), mixedSamples)
				assertSameAcceptance(rime.literal(nil), mixedSamples)

				assertSameAcceptance(rime.enum({ "hello", 6, false }), mixedSamples)
				assertSameAcceptance(rime.null(), mixedSamples)
				assertSameAcceptance(rime.any(), mixedSamples)
				assertSameAcceptance(rime.unknown(), mixedSamples)
				assertSameAcceptance(rime.never(), mixedSamples)

				assertSameAcceptance(rime.string():nullable(), mixedSamples)

				local objSamples: { { label: string, value: unknown } } = {
					{ label = "valid full", value = { name = "ada", age = 30, nick = "al" } },
					{ label = "valid required only", value = { name = "ada", nick = "al" } },
					{ label = "missing required", value = { age = 30 } },
					{ label = "missing nullable required", value = { name = "ada" } },
					{
						label = "extra key",
						value = { name = "ada", nick = "al", extra = true },
					},
					{ label = "wrong prop type", value = { name = 123, nick = "al" } },
					{ label = "empty table", value = {} },
					{ label = "array", value = { "ada" } },
					{ label = "primitive", value = "ada" },
				}
				local baseObj = rime.object({
					name = rime.string():min(2),
					age = rime.integer():min(0):optional(),
					role = rime.string():default("member"),
					nick = rime.string():nullable(),
				})
				assertSameAcceptance(baseObj, objSamples)
				assertSameAcceptance(baseObj:strict(), objSamples)
				assertSameAcceptance(baseObj:loose(), objSamples)

				local arrSamples: { { label: string, value: unknown } } = {
					{ label = "empty", value = {} },
					{ label = "one valid", value = { "ab" } },
					{ label = "two valid", value = { "ab", "cd" } },
					{ label = "three valid", value = { "ab", "cd", "ef" } },
					{ label = "bad item", value = { "ab", 123 } },
					{ label = "short item", value = { "a" } },
					{ label = "holed", value = { [1] = "ab", [3] = "cd" } },
					{ label = "object", value = { a = "ab" } },
				}
				assertSameAcceptance(rime.array(rime.string():min(2)), arrSamples)
				assertSameAcceptance(rime.array(rime.string():min(2)):nonempty():max(2), arrSamples)
				assertSameAcceptance(rime.array(rime.string():min(2)):length(2), arrSamples)

				assertSameAcceptance(
					rime.union({
						rime.string():min(4),
						rime.integer():min(5),
						rime.object({ name = rime.string() }),
					}),
					mixedSamples
				)

				assertSameAcceptance(rime.string():annotate("x-note", "hi"), mixedSamples)

				local recordSamples: { { label: string, value: unknown } } = {
					{ label = "empty", value = {} },
					{ label = "valid", value = { ab = 1, cd = 2 } },
					{ label = "bad key", value = { AB = 1 } },
					{ label = "bad value", value = { ab = "x" } },
					{ label = "array", value = { 1, 2 } },
					{ label = "primitive", value = "ab" },
				}
				assertSameAcceptance(
					rime.record(rime.string():regex("^[a-z]+$"), rime.integer()),
					recordSamples
				)

				local discSamples: { { label: string, value: unknown } } = {
					{ label = "click", value = { kind = "click", x = 1 } },
					{ label = "key", value = { kind = "key", code = "Enter" } },
					{ label = "wrong click shape", value = { kind = "click", x = "bad" } },
					{ label = "unknown kind", value = { kind = "hover" } },
					{ label = "missing kind", value = { x = 1 } },
					{ label = "primitive", value = "click" },
				}
				assertSameAcceptance(
					rime.discriminatedUnion("kind", {
						rime.object({ kind = rime.literal("click" :: "click"), x = rime.number() }),
						rime.object({ kind = rime.literal("key" :: "key"), code = rime.string() }),
					}),
					discSamples
				)

				local tupleSamples: { { label: string, value: unknown } } = {
					{ label = "exact", value = { "a", 1 } },
					{ label = "short", value = { "a" } },
					{ label = "empty", value = {} },
					{ label = "extra no rest", value = { "a", 1, true } },
					{ label = "bad first", value = { 1, 1 } },
					{ label = "object", value = { a = 1 } },
				}
				assertSameAcceptance(rime.tuple({ rime.string(), rime.number() }), tupleSamples)
				assertSameAcceptance(
					rime.tuple({ rime.string(), rime.number() }, rime.boolean()),
					tupleSamples
				)
			end,
		},
		{
			name = "loaded schemas are immutable, isolate parsed tables, and compose with rime wrappers",
			run = function()
				local rawDoc: { [string]: any } = {
					type = "object",
					properties = {
						tag = { const = "v1" },
					},
				}
				local loaded = rime.fromJsonSchema(rawDoc)
				rawDoc.properties.tag.const = "mutated"

				assertTrue(table.isfrozen(loaded.definition), "definition is frozen")
				assertEqual(
					loaded.definition.properties.tag.const,
					"v1",
					"definition unaffected by caller mutation"
				)
				assertEqual(#loaded:check({ tag = "v1" }), 0, "validator unaffected by mutation")

				local input = { tag = "v1", nested = { count = 1 } }
				local parsed = loaded:parse(input)
				assertTrue(parsed ~= input, "parse returns fresh table")
				assertTrue(parsed.nested ~= input.nested, "parse deep clones nested tables")
				parsed.nested.count = 99
				assertEqual(input.nested.count, 1, "caller input unmutated")

				local composed = rime.object({
					payload = loaded:optional(),
				})
				assertDeepEqual(composed:parse({}), {}, "optional loaded schema works in object")
				local nestedFail = composed:safeParse({ payload = { tag = "v2" } })
				assertFalse(nestedFail.success, "nested loaded schema failure rebases paths")
				if not nestedFail.success then
					assertDeepEqual(nestedFail.issues[1].path, { "payload", "tag" }, "rebased path")
					assertEqual(
						nestedFail.issues[1].schemaPath,
						"#/properties/payload/properties/tag/const",
						"rebased schemaPath"
					)
				end
			end,
		},
	},
}

if not harness.isBatchMode() then
	harness.runSuites({ suite })
end

return suite
