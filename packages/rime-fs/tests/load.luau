--!strict

local harness = require("../../../tests/harness")
local rimeFs = require("../src")

local assertDeepEqual = harness.assertDeepEqual
local assertFalse = harness.assertFalse
local assertThrows = harness.assertThrows
local assertTrue = harness.assertTrue

local FIXTURES_DIR = "packages/rime-fs/tests/fixtures"
local ORDER_PATH = FIXTURES_DIR .. "/order.json"
local ITEM_PATH = FIXTURES_DIR .. "/item.json"
local ITEM_NO_ID_PATH = FIXTURES_DIR .. "/item-no-id.json"
local EXPECTED_USER_PATH = FIXTURES_DIR .. "/expected-user.json"
local INVALID_JSON_PATH = FIXTURES_DIR .. "/invalid.json"
local BAD_SCHEMA_PATH = FIXTURES_DIR .. "/bad-schema.json"
local MISSING_PATH = FIXTURES_DIR .. "/does-not-exist.json"

local suite: harness.TestSuite = {
	name = "rime-fs-load",
	cases = {
		{
			name = "load compiles a schema file and validates values",
			run = function()
				local itemSchema = rimeFs.load(ITEM_PATH)
				local valid = itemSchema:parse({ sku = "BOOK-1", qty = 2 })
				assertDeepEqual(valid, { sku = "BOOK-1", qty = 2 }, "valid item")

				local badSku = itemSchema:safeParse({ sku = "bad sku", qty = 2 })
				assertFalse(badSku.success, "invalid sku rejected")

				local badQty = itemSchema:safeParse({ sku = "BOOK-1", qty = 0 })
				assertFalse(badQty.success, "qty below minimum rejected")
			end,
		},
		{
			name = "load resolves cross-file references via options.documents path array and URI map",
			run = function()
				local orderFromList = rimeFs.load(ORDER_PATH, {
					documents = { ITEM_PATH },
				})

				local validOrder = {
					id = 42,
					items = {
						{ sku = "BOOK-1", qty = 2 },
						{ sku = "PEN-9", qty = 5 },
					},
				}
				assertDeepEqual(orderFromList:parse(validOrder), validOrder, "valid order")

				local invalidItemOrder = {
					id = 42,
					items = {
						{ sku = "bad!", qty = 1 },
					},
				}
				assertFalse(
					orderFromList:safeParse(invalidItemOrder).success,
					"invalid referenced item rejected"
				)

				local docMap: { [string]: string } = {
					["https://example.com/schemas/item.json"] = ITEM_NO_ID_PATH,
				}
				local orderFromMap = rimeFs.load(ORDER_PATH, {
					documents = docMap,
				})
				assertDeepEqual(
					orderFromMap:parse(validOrder),
					validOrder,
					"map-loaded valid order"
				)
				assertFalse(
					orderFromMap:safeParse(invalidItemOrder).success,
					"map-loaded invalid item rejected"
				)
			end,
		},
		{
			name = "refusals for missing file, invalid JSON, and schema errors name the file path",
			run = function()
				assertThrows(function()
					rimeFs.load(MISSING_PATH)
				end, MISSING_PATH)

				assertThrows(function()
					rimeFs.load(ORDER_PATH, {
						documents = { MISSING_PATH },
					})
				end, MISSING_PATH)

				assertThrows(function()
					rimeFs.load(INVALID_JSON_PATH)
				end, INVALID_JSON_PATH)

				assertThrows(function()
					rimeFs.load(ORDER_PATH, {
						documents = { INVALID_JSON_PATH },
					})
				end, INVALID_JSON_PATH)

				local schemaErr = assertThrows(function()
					rimeFs.load(BAD_SCHEMA_PATH)
				end, BAD_SCHEMA_PATH)
				assertTrue(
					string.find(tostring(schemaErr), "bogusKeyword", 1, true) ~= nil,
					"schema error preserves offending keyword"
				)

				assertThrows(function()
					rimeFs.load("")
				end, "file path")

				assertThrows(function()
					rimeFs.encode({} :: any)
				end, "Rime schema")

				assertThrows(function()
					rimeFs.emit({} :: any, EXPECTED_USER_PATH)
				end, "Rime schema")

				assertThrows(function()
					rimeFs.matches({} :: any, EXPECTED_USER_PATH)
				end, "Rime schema")

				assertThrows(function()
					rimeFs.load(ITEM_PATH, { unknownOption = true } :: any)
				end, "unknownOption")
			end,
		},
	},
}

return suite
