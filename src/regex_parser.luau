--!strict

export type ShorthandKind = "d" | "D" | "w" | "W" | "s" | "S"

export type CharRange = {
	lo: number,
	hi: number,
}

export type RegexNode =
	{ kind: "empty" }
	| { kind: "literal", codepoint: number }
	| { kind: "dot" }
	| { kind: "shorthand", shorthand: ShorthandKind }
	| { kind: "charClass", negated: boolean, ranges: { CharRange }, shorthands: { ShorthandKind } }
	| { kind: "anchor", anchor: "start" | "end" }
	| { kind: "sequence", items: { RegexNode } }
	| { kind: "alternation", branches: { RegexNode } }
	| { kind: "quantifier", child: RegexNode, min: number, max: number?, lazy: boolean }

type ParserState = {
	chars: { number },
	length: number,
	pos: number,
}

local function toCodepoints(text: string): { number }
	local result: { number } = {}
	if utf8.len(text) ~= nil then
		for _, cp in utf8.codes(text) do
			table.insert(result, cp)
		end
		return result
	end

	for idx = 1, #text do
		local byteVal = string.byte(text, idx)
		table.insert(result, byteVal)
	end
	return result
end

local function isAsciiDigit(cp: number): boolean
	return cp >= 48 and cp <= 57
end

local function isAsciiLetter(cp: number): boolean
	return (cp >= 65 and cp <= 90) or (cp >= 97 and cp <= 122)
end

local function peek(state: ParserState, offset: number?): number?
	local idx = state.pos + (offset or 0)
	if idx < 1 or idx > state.length then
		return nil
	end
	return state.chars[idx]
end

local function advance(state: ParserState): number?
	if state.pos > state.length then
		return nil
	end
	local cp = state.chars[state.pos]
	state.pos += 1
	return cp
end

local function unsupported(construct: string): never
	error("Unsupported regex construct: " .. construct, 0)
end

local function invalidSyntax(detail: string): never
	error("Invalid regex: " .. detail, 0)
end

type EscapeResult =
	{ kind: "literal", codepoint: number }
	| { kind: "shorthand", shorthand: ShorthandKind }

local function parseEscape(state: ParserState, inClass: boolean): EscapeResult
	local cp = advance(state)
	if cp == nil then
		return invalidSyntax("trailing backslash at end of pattern")
	end

	-- Shorthand character classes.
	if cp == 100 then -- 'd'
		return { kind = "shorthand", shorthand = "d" }
	elseif cp == 68 then -- 'D'
		return { kind = "shorthand", shorthand = "D" }
	elseif cp == 119 then -- 'w'
		return { kind = "shorthand", shorthand = "w" }
	elseif cp == 87 then -- 'W'
		return { kind = "shorthand", shorthand = "W" }
	elseif cp == 115 then -- 's'
		return { kind = "shorthand", shorthand = "s" }
	elseif cp == 83 then -- 'S'
		return { kind = "shorthand", shorthand = "S" }
	end

	-- Common whitespace character escapes.
	if cp == 110 then -- 'n'
		return { kind = "literal", codepoint = 10 }
	elseif cp == 114 then -- 'r'
		return { kind = "literal", codepoint = 13 }
	elseif cp == 116 then -- 't'
		return { kind = "literal", codepoint = 9 }
	elseif cp == 102 then -- 'f'
		return { kind = "literal", codepoint = 12 }
	elseif cp == 118 then -- 'v'
		return { kind = "literal", codepoint = 11 }
	end

	-- Explicitly refuse unsupported ECMA-262 escape constructs by name.
	if cp == 98 then -- 'b'
		if inClass then
			unsupported("backspace escape \\b")
		end
		unsupported("word boundary assertion \\b")
	elseif cp == 66 then -- 'B'
		unsupported("non-word boundary assertion \\B")
	elseif cp == 107 then -- 'k'
		unsupported("named backreference \\k<...>")
	elseif cp == 112 then -- 'p'
		unsupported("Unicode property escape \\p{...}")
	elseif cp == 80 then -- 'P'
		unsupported("Unicode property escape \\P{...}")
	elseif cp == 120 then -- 'x'
		unsupported("hexadecimal escape \\x")
	elseif cp == 117 then -- 'u'
		unsupported("Unicode escape \\u")
	elseif cp == 99 then -- 'c'
		unsupported("control escape \\c")
	elseif cp == 48 then -- '0'
		unsupported("null or octal escape \\0")
	elseif cp >= 49 and cp <= 57 then -- '1'..'9'
		local digits = string.char(cp)
		while true do
			local nextCp = peek(state)
			if nextCp ~= nil and isAsciiDigit(nextCp) then
				digits ..= string.char(nextCp)
				advance(state)
			else
				break
			end
		end
		unsupported("backreference \\" .. digits)
	elseif isAsciiLetter(cp) then
		unsupported("escape sequence \\" .. string.char(cp))
	end

	-- Escaped special characters and punctuation literals.
	return { kind = "literal", codepoint = cp }
end

local function parseCharClass(state: ParserState): RegexNode
	local negated = false
	if peek(state) == 94 then -- '^'
		negated = true
		advance(state)
	end

	local ranges: { CharRange } = {}
	local shorthands: { ShorthandKind } = {}

	while true do
		local cp = peek(state)
		if cp == nil then
			return invalidSyntax("unterminated character class")
		end
		if cp == 93 then -- ']'
			advance(state)
			return {
				kind = "charClass",
				negated = negated,
				ranges = ranges,
				shorthands = shorthands,
			}
		end

		local firstAtom: EscapeResult
		if cp == 92 then -- '\'
			advance(state)
			firstAtom = parseEscape(state, true)
		else
			advance(state)
			firstAtom = { kind = "literal", codepoint = cp }
		end

		-- Check for a range such as a-z (unless '-' is immediately before ']').
		if peek(state) == 45 and peek(state, 1) ~= 93 and peek(state, 1) ~= nil then
			advance(state) -- consume '-'
			local nextCp = peek(state)
			if nextCp == nil then
				return invalidSyntax("unterminated character class")
			end

			local secondAtom: EscapeResult
			if nextCp == 92 then -- '\'
				advance(state)
				secondAtom = parseEscape(state, true)
			else
				advance(state)
				secondAtom = { kind = "literal", codepoint = nextCp }
			end

			if firstAtom.kind == "literal" and secondAtom.kind == "literal" then
				if firstAtom.codepoint > secondAtom.codepoint then
					error("Invalid regex: character class range out of order", 0)
				end
				table.insert(ranges, { lo = firstAtom.codepoint, hi = secondAtom.codepoint })
			else
				error("Invalid regex: character class range cannot include a shorthand class", 0)
			end
		else
			if firstAtom.kind == "shorthand" then
				table.insert(shorthands, firstAtom.shorthand)
			else
				table.insert(ranges, { lo = firstAtom.codepoint, hi = firstAtom.codepoint })
			end
		end
	end
end

local function parseNumber(state: ParserState): number?
	local startPos = state.pos
	local digits = ""
	while true do
		local cp = peek(state)
		if cp ~= nil and isAsciiDigit(cp) then
			digits ..= string.char(cp)
			advance(state)
		else
			break
		end
	end

	if state.pos == startPos then
		return nil
	end
	return tonumber(digits)
end

local function parseBraceQuantifier(state: ParserState): (number, number?)
	-- Opening '{' was already peeked; consume it.
	advance(state)
	local minCount = parseNumber(state)
	if minCount == nil then
		error("Invalid regex: expected quantifier count after '{'", 0)
	end

	local nextCp = peek(state)
	if nextCp == 125 then -- '}'
		advance(state)
		return minCount, minCount
	elseif nextCp == 44 then -- ','
		advance(state)
		if peek(state) == 125 then -- '}'
			advance(state)
			return minCount, nil
		end

		local maxCount = parseNumber(state)
		if maxCount == nil or peek(state) ~= 125 then
			error("Invalid regex: malformed brace quantifier", 0)
		end
		advance(state) -- consume '}'
		if maxCount < minCount then
			error("Invalid regex: quantifier maximum is smaller than minimum", 0)
		end
		return minCount, maxCount
	end

	error("Invalid regex: unterminated brace quantifier", 0)
end

local parseAlternation: (state: ParserState, inGroup: boolean) -> RegexNode

local function parseAtom(state: ParserState): RegexNode?
	local cp = peek(state)
	if cp == nil then
		return nil
	end

	-- Terminators for sequence.
	if cp == 124 or cp == 41 then -- '|' or ')'
		return nil
	end

	if cp == 42 or cp == 43 or cp == 63 or cp == 123 then -- '*', '+', '?', '{'
		invalidSyntax("quantifier has nothing to repeat")
	end

	if cp == 94 then -- '^'
		advance(state)
		return { kind = "anchor", anchor = "start" }
	elseif cp == 36 then -- '$'
		advance(state)
		return { kind = "anchor", anchor = "end" }
	elseif cp == 46 then -- '.'
		advance(state)
		return { kind = "dot" }
	elseif cp == 91 then -- '['
		advance(state)
		return parseCharClass(state)
	elseif cp == 92 then -- '\'
		advance(state)
		local escaped = parseEscape(state, false)
		if escaped.kind == "shorthand" then
			return { kind = "shorthand", shorthand = escaped.shorthand }
		end
		return { kind = "literal", codepoint = escaped.codepoint }
	elseif cp == 40 then -- '('
		advance(state)
		if peek(state) == 63 then -- '?'
			advance(state)
			local ext = peek(state)
			if ext == 58 then -- ':'
				advance(state)
			elseif ext == 61 then -- '='
				unsupported("positive lookahead (?=...)")
			elseif ext == 33 then -- '!'
				unsupported("negative lookahead (?!...)")
			elseif ext == 60 then -- '<'
				local afterAngle = peek(state, 1)
				if afterAngle == 61 then -- '='
					unsupported("positive lookbehind (?<=...)")
				elseif afterAngle == 33 then -- '!'
					unsupported("negative lookbehind (?<!...)")
				else
					unsupported("named capturing group (?<name>...)")
				end
			else
				unsupported("group modifier or extension (?...)")
			end
		end

		local inner = parseAlternation(state, true)
		if peek(state) ~= 41 then -- ')'
			invalidSyntax("unterminated group")
		end
		advance(state)
		return inner
	end

	advance(state)
	return { kind = "literal", codepoint = cp }
end

local function parseQuantified(state: ParserState): RegexNode?
	local atom = parseAtom(state)
	if atom == nil then
		return nil
	end

	local cp = peek(state)
	local minCount: number? = nil
	local maxCount: number? = nil

	if cp == 42 then -- '*'
		advance(state)
		minCount = 0
		maxCount = nil
	elseif cp == 43 then -- '+'
		advance(state)
		minCount = 1
		maxCount = nil
	elseif cp == 63 then -- '?'
		advance(state)
		minCount = 0
		maxCount = 1
	elseif cp == 123 then -- '{'
		minCount, maxCount = parseBraceQuantifier(state)
	end

	if minCount == nil then
		return atom
	end

	if atom.kind == "anchor" then
		unsupported("quantified anchor")
	end

	local lazy = false
	if peek(state) == 63 then -- '?'
		advance(state)
		lazy = true
	end

	local trailing = peek(state)
	if trailing == 43 then -- '+'
		unsupported("possessive quantifier")
	elseif trailing == 42 or trailing == 63 or trailing == 123 then
		invalidSyntax("stacked quantifier")
	end

	return {
		kind = "quantifier",
		child = atom,
		min = minCount,
		max = maxCount,
		lazy = lazy,
	}
end

local function parseSequence(state: ParserState): RegexNode
	local items: { RegexNode } = {}
	while true do
		local item = parseQuantified(state)
		if item == nil then
			break
		end
		table.insert(items, item)
	end

	if #items == 0 then
		return { kind = "empty" }
	elseif #items == 1 then
		return items[1]
	end
	return { kind = "sequence", items = items }
end

parseAlternation = function(state: ParserState, _inGroup: boolean): RegexNode
	local branches: { RegexNode } = { parseSequence(state) }
	while peek(state) == 124 do -- '|'
		advance(state)
		table.insert(branches, parseSequence(state))
	end

	if #branches == 1 then
		return branches[1]
	end
	return { kind = "alternation", branches = branches }
end

local function parse(pattern: string): RegexNode
	if type(pattern) ~= "string" then
		error("Regex pattern must be a string", 0)
	end

	local chars = toCodepoints(pattern)
	local state: ParserState = {
		chars = chars,
		length = #chars,
		pos = 1,
	}

	local ast = parseAlternation(state, false)
	if state.pos <= state.length then
		if peek(state) == 41 then -- ')'
			invalidSyntax("unmatched closing parenthesis ')'")
		end
		invalidSyntax("unexpected token in pattern")
	end
	return ast
end

return {
	toCodepoints = toCodepoints,
	parse = parse,
}
