--!strict

local rime = require("../src")
local harness = require("./harness")

local assertFalse = harness.assertFalse
local assertThrows = harness.assertThrows
local assertTrue = harness.assertTrue

local suite: harness.TestSuite = {
	name = "regex",
	cases = {
		{
			name = "literals match as substrings when unanchored",
			run = function()
				local schema = rime.string():regex("cat")
				assertTrue(schema:safeParse("cat").success, "exact")
				assertTrue(schema:safeParse("concatenate").success, "substring")
				assertFalse(schema:safeParse("dog").success, "absent")
			end,
		},
		{
			name = "dot matches any character except line terminators",
			run = function()
				local schema = rime.string():regex("^a.c$")
				assertTrue(schema:safeParse("abc").success, "ascii")
				assertTrue(schema:safeParse("a\u{00e9}c").success, "utf8 codepoint")
				assertFalse(schema:safeParse("a\nc").success, "newline rejected")
				assertFalse(schema:safeParse("ac").success, "missing char rejected")
			end,
		},
		{
			name = "character classes support ranges, literals, and negation",
			run = function()
				local hex = rime.string():regex("^[0-9a-fA-F]+$")
				assertTrue(hex:safeParse("deadBEEF09").success, "valid hex")
				assertFalse(hex:safeParse("deadG").success, "invalid hex")

				local negated = rime.string():regex("^[^0-9]+$")
				assertTrue(negated:safeParse("abc!").success, "no digits")
				assertFalse(negated:safeParse("ab3c").success, "digit rejected")

				local hyphen = rime.string():regex("^[-a-c]+$")
				assertTrue(hyphen:safeParse("-a-b-c-").success, "leading hyphen literal")
				assertFalse(hyphen:safeParse("d").success, "outside range")
			end,
		},
		{
			name = "shorthands d w s and negated D W S work outside and inside classes",
			run = function()
				local digits = rime.string():regex("^\\d+$")
				assertTrue(digits:safeParse("0123456789").success, "digits")
				assertFalse(digits:safeParse("12a").success, "non-digit")

				local wordAndSpace = rime.string():regex("^\\w+\\s+\\W\\D\\S$")
				assertTrue(wordAndSpace:safeParse("foo_1 \t!x#").success, "shorthands match")
				assertFalse(wordAndSpace:safeParse("foo_1 a1 ").success, "shorthands reject")

				local inClass = rime.string():regex("^[\\d-]+$")
				assertTrue(inClass:safeParse("123-456").success, "shorthand in class")
				assertFalse(inClass:safeParse("123a456").success, "letter rejected")
			end,
		},
		{
			name = "escapes of special characters match literally",
			run = function()
				local schema = rime.string():regex("^\\$10\\.50\\+\\(tax\\)\\[ok\\]\\{1\\}\\*$")
				assertTrue(schema:safeParse("$10.50+(tax)[ok]{1}*").success, "escaped specials")
				assertFalse(schema:safeParse("$10X50+(tax)[ok]{1}*").success, "dot was literal")
			end,
		},
		{
			name = "anchors ^ and $ enforce start and end boundaries",
			run = function()
				local anchored = rime.string():regex("^hello$")
				assertTrue(anchored:safeParse("hello").success, "exact")
				assertFalse(anchored:safeParse(" hello").success, "leading space")
				assertFalse(anchored:safeParse("hello ").success, "trailing space")

				local emptyOnly = rime.string():regex("^$")
				assertTrue(emptyOnly:safeParse("").success, "empty passes")
				assertFalse(emptyOnly:safeParse("a").success, "non-empty fails")
			end,
		},
		{
			name = "capturing and non-capturing groups scope quantifiers and alternation",
			run = function()
				local schema = rime.string():regex("^(?:ab|cd)+-(ef)$")
				assertTrue(schema:safeParse("abcdab-ef").success, "grouped sequence")
				assertFalse(schema:safeParse("abce-ef").success, "invalid group item")
			end,
		},
		{
			name = "alternation backtracks across branches",
			run = function()
				local schema = rime.string():regex("^(a|ab)c$")
				assertTrue(schema:safeParse("ac").success, "first branch")
				assertTrue(schema:safeParse("abc").success, "backtracks to second branch")
				assertFalse(schema:safeParse("abbc").success, "rejects extra b")
			end,
		},
		{
			name = "quantifiers *, +, and ? match greedily with backtracking",
			run = function()
				local schema = rime.string():regex("^a*b+c?d$")
				assertTrue(schema:safeParse("bd").success, "0 a, 1 b, 0 c")
				assertTrue(schema:safeParse("aaabbbcd").success, "many a and b, 1 c")
				assertFalse(schema:safeParse("ad").success, "missing b")
				assertFalse(schema:safeParse("abccd").success, "too many c")

				local backtrack = rime.string():regex("^a+ab$")
				assertTrue(backtrack:safeParse("aaab").success, "greedy + backtracks")
			end,
		},
		{
			name = "brace quantifiers {n}, {n,}, and {n,m} enforce exact and ranged counts",
			run = function()
				local exact = rime.string():regex("^\\d{4}-\\d{2}-\\d{2}$")
				assertTrue(exact:safeParse("2026-12-21").success, "ISO date")
				assertFalse(exact:safeParse("2026-1-21").success, "short month")

				local atLeast = rime.string():regex("^a{2,}$")
				assertFalse(atLeast:safeParse("a").success, "1 a fails")
				assertTrue(atLeast:safeParse("aa").success, "2 a passes")
				assertTrue(atLeast:safeParse("aaaaa").success, "5 a passes")

				local ranged = rime.string():regex("^x{2,4}$")
				assertFalse(ranged:safeParse("x").success, "1 x fails")
				assertTrue(ranged:safeParse("xx").success, "2 x passes")
				assertTrue(ranged:safeParse("xxxx").success, "4 x passes")
				assertFalse(ranged:safeParse("xxxxx").success, "5 x fails")
			end,
		},
		{
			name = "lazy quantifiers *?, +?, ??, and {n,m}? match properly",
			run = function()
				local lazyStar = rime.string():regex("^<.*?>$")
				assertTrue(lazyStar:safeParse("<>").success, "empty tag")
				assertTrue(lazyStar:safeParse("<div>").success, "non-empty tag")
				assertFalse(lazyStar:safeParse("<div").success, "unclosed tag")

				local lazyPlus = rime.string():regex("^a+?b$")
				assertTrue(lazyPlus:safeParse("aaab").success, "lazy plus expands")
				assertFalse(lazyPlus:safeParse("b").success, "lazy plus requires at least 1")

				local lazyOpt = rime.string():regex("^ab??b$")
				assertTrue(lazyOpt:safeParse("ab").success, "lazy optional takes 0")
				assertTrue(lazyOpt:safeParse("abb").success, "lazy optional expands to 1")

				local lazyBrace = rime.string():regex("^a{1,3}?a$")
				assertTrue(lazyBrace:safeParse("aa").success, "min 1 + trailing a")
				assertTrue(lazyBrace:safeParse("aaaa").success, "max 3 + trailing a")
				assertFalse(lazyBrace:safeParse("aaaaa").success, "exceeds max")
			end,
		},
		{
			name = "zero-width loops and nested quantifiers terminate quickly",
			run = function()
				local zeroWidth = rime.string():regex("^(a*)*b$")
				assertTrue(zeroWidth:safeParse("aaab").success, "matches")
				assertFalse(
					zeroWidth:safeParse("aaaaaaaaaaaaaaaaaaaa").success,
					"terminates on mismatch"
				)

				local nested = rime.string():regex("^(a+)+b$")
				assertFalse(
					nested:safeParse("aaaaaaaaaaaaaaaaaaaaaaaa!").success,
					"no catastrophic blowup"
				)
			end,
		},
		{
			name = "refuses lookahead and lookbehind assertions at schema build time",
			run = function()
				assertThrows(function()
					rime.string():regex("foo(?=bar)")
				end, "positive lookahead")
				assertThrows(function()
					rime.string():regex("foo(?!bar)")
				end, "negative lookahead")
				assertThrows(function()
					rime.string():regex("(?<=foo)bar")
				end, "positive lookbehind")
				assertThrows(function()
					rime.string():regex("(?<!foo)bar")
				end, "negative lookbehind")
			end,
		},
		{
			name = "refuses named groups, backreferences, boundaries, and advanced escapes",
			run = function()
				assertThrows(function()
					rime.string():regex("(?<word>\\w+)")
				end, "named capturing group")
				assertThrows(function()
					rime.string():regex("(?i:abc)")
				end, "group modifier")
				assertThrows(function()
					rime.string():regex("\\bword\\b")
				end, "word boundary")
				assertThrows(function()
					rime.string():regex("\\Bword")
				end, "non-word boundary")
				assertThrows(function()
					rime.string():regex("(a)\\1")
				end, "backreference")
				assertThrows(function()
					rime.string():regex("\\k<name>")
				end, "named backreference")
				assertThrows(function()
					rime.string():regex("\\p{L}")
				end, "Unicode property escape")
				assertThrows(function()
					rime.string():regex("\\x41")
				end, "hexadecimal escape")
				assertThrows(function()
					rime.string():regex("\\u0041")
				end, "Unicode escape")
				assertThrows(function()
					rime.string():regex("\\cA")
				end, "control escape")
				assertThrows(function()
					rime.string():regex("a++")
				end, "possessive quantifier")
				assertThrows(function()
					rime.string():regex("^*")
				end, "quantified anchor")
			end,
		},
		{
			name = "supports empty groups, empty alternatives, and zero brace counts",
			run = function()
				local emptyAlt = rime.string():regex("^(foo|)$")
				assertTrue(emptyAlt:safeParse("foo").success, "matches branch")
				assertTrue(emptyAlt:safeParse("").success, "matches empty branch")
				assertFalse(emptyAlt:safeParse("bar").success, "rejects other")

				local zeroBrace = rime.string():regex("^a{0}b$")
				assertTrue(zeroBrace:safeParse("b").success, "zero count skips atom")
				assertFalse(zeroBrace:safeParse("ab").success, "rejects present atom")
			end,
		},
		{
			name = "refuses malformed regex syntax at schema build time",
			run = function()
				assertThrows(function()
					rime.string():regex("(unclosed")
				end, "unterminated group")
				assertThrows(function()
					rime.string():regex("extra)")
				end, "unmatched closing parenthesis")
				assertThrows(function()
					rime.string():regex("[z-a]")
				end, "range out of order")
				assertThrows(function()
					rime.string():regex("a{3,1}")
				end, "smaller than minimum")
			end,
		},
	},
}

return suite
