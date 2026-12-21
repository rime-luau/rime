--!strict

local regexParser = require("./regex_parser")

type CharRange = regexParser.CharRange
type RegexNode = regexParser.RegexNode
type ShorthandKind = regexParser.ShorthandKind

type Instruction =
	{ op: "literal", codepoint: number }
	| { op: "dot" }
	| { op: "shorthand", shorthand: ShorthandKind }
	| { op: "charClass", negated: boolean, ranges: { CharRange }, shorthands: { ShorthandKind } }
	| { op: "startAnchor" }
	| { op: "endAnchor" }
	| { op: "jump", target: number }
	| { op: "split", first: number, second: number }
	| { op: "match" }

export type CompiledRegex = {
	pattern: string,
	instructions: { Instruction },
}

local MAX_INSTRUCTIONS = 50000

local function matchesShorthand(kind: ShorthandKind, cp: number): boolean
	if kind == "d" then
		return cp >= 48 and cp <= 57
	elseif kind == "D" then
		return cp < 48 or cp > 57
	elseif kind == "w" then
		return (cp >= 48 and cp <= 57)
			or (cp >= 65 and cp <= 90)
			or (cp >= 97 and cp <= 122)
			or cp == 95
	elseif kind == "W" then
		return not (
			(cp >= 48 and cp <= 57)
			or (cp >= 65 and cp <= 90)
			or (cp >= 97 and cp <= 122)
			or cp == 95
		)
	elseif kind == "s" then
		return cp == 32
			or (cp >= 9 and cp <= 13)
			or cp == 160
			or cp == 65279
			or cp == 8232
			or cp == 8233
	end
	-- kind == "S"
	return not (
		cp == 32
		or (cp >= 9 and cp <= 13)
		or cp == 160
		or cp == 65279
		or cp == 8232
		or cp == 8233
	)
end

local function matchesDot(cp: number): boolean
	return cp ~= 10 and cp ~= 13 and cp ~= 8232 and cp ~= 8233
end

local function matchesCharClass(
	negated: boolean,
	ranges: { CharRange },
	shorthands: { ShorthandKind },
	cp: number
): boolean
	local matched = false
	for _, range in ipairs(ranges) do
		if cp >= range.lo and cp <= range.hi then
			matched = true
			break
		end
	end

	if not matched then
		for _, kind in ipairs(shorthands) do
			if matchesShorthand(kind, cp) then
				matched = true
				break
			end
		end
	end

	if negated then
		return not matched
	end
	return matched
end

local function emit(instructions: { Instruction }, inst: Instruction): number
	if #instructions >= MAX_INSTRUCTIONS then
		error("Unsupported regex construct: compiled pattern exceeds size limit", 0)
	end
	table.insert(instructions, inst)
	return #instructions
end

local compileNode: (instructions: { Instruction }, node: RegexNode) -> ()

local function compileZeroOrMore(instructions: { Instruction }, child: RegexNode, lazy: boolean): ()
	local splitInst: { op: "split", first: number, second: number } = {
		op = "split",
		first = 0,
		second = 0,
	}
	local splitPc = emit(instructions, splitInst)
	local bodyStart = #instructions + 1
	compileNode(instructions, child)
	emit(instructions, { op = "jump", target = splitPc })
	local exitPc = #instructions + 1

	if lazy then
		splitInst.first = exitPc
		splitInst.second = bodyStart
	else
		splitInst.first = bodyStart
		splitInst.second = exitPc
	end
end

local function compileOptional(instructions: { Instruction }, child: RegexNode, lazy: boolean): ()
	local splitInst: { op: "split", first: number, second: number } = {
		op = "split",
		first = 0,
		second = 0,
	}
	emit(instructions, splitInst)
	local bodyStart = #instructions + 1
	compileNode(instructions, child)
	local exitPc = #instructions + 1

	if lazy then
		splitInst.first = exitPc
		splitInst.second = bodyStart
	else
		splitInst.first = bodyStart
		splitInst.second = exitPc
	end
end

compileNode = function(instructions: { Instruction }, node: RegexNode): ()
	if node.kind == "empty" then
		return
	elseif node.kind == "literal" then
		emit(instructions, { op = "literal", codepoint = node.codepoint })
	elseif node.kind == "dot" then
		emit(instructions, { op = "dot" })
	elseif node.kind == "shorthand" then
		emit(instructions, { op = "shorthand", shorthand = node.shorthand })
	elseif node.kind == "charClass" then
		emit(instructions, {
			op = "charClass",
			negated = node.negated,
			ranges = node.ranges,
			shorthands = node.shorthands,
		})
	elseif node.kind == "anchor" then
		if node.anchor == "start" then
			emit(instructions, { op = "startAnchor" })
		else
			emit(instructions, { op = "endAnchor" })
		end
	elseif node.kind == "sequence" then
		for _, item in ipairs(node.items) do
			compileNode(instructions, item)
		end
	elseif node.kind == "alternation" then
		local count = #node.branches
		if count == 0 then
			return
		elseif count == 1 then
			compileNode(instructions, node.branches[1])
			return
		end

		local endJumps: { { op: "jump", target: number } } = {}
		for idx = 1, count - 1 do
			local splitInst: { op: "split", first: number, second: number } = {
				op = "split",
				first = 0,
				second = 0,
			}
			emit(instructions, splitInst)
			splitInst.first = #instructions + 1
			compileNode(instructions, node.branches[idx])

			local jumpInst: { op: "jump", target: number } = { op = "jump", target = 0 }
			emit(instructions, jumpInst)
			table.insert(endJumps, jumpInst)
			splitInst.second = #instructions + 1
		end

		compileNode(instructions, node.branches[count])
		local endPc = #instructions + 1
		for _, jumpInst in ipairs(endJumps) do
			jumpInst.target = endPc
		end
	elseif node.kind == "quantifier" then
		for _ = 1, node.min do
			compileNode(instructions, node.child)
		end

		local maxCount = node.max
		if maxCount == nil then
			compileZeroOrMore(instructions, node.child, node.lazy)
		else
			local optionalCount = maxCount - node.min
			for _ = 1, optionalCount do
				compileOptional(instructions, node.child, node.lazy)
			end
		end
	end
end

local function compile(pattern: string): CompiledRegex
	local ast = regexParser.parse(pattern)
	local instructions: { Instruction } = {}
	compileNode(instructions, ast)
	emit(instructions, { op = "match" })

	return {
		pattern = pattern,
		instructions = instructions,
	}
end

local function matchFrom(
	instructions: { Instruction },
	codepoints: { number },
	length: number,
	startPos: number
): boolean
	local stride = length + 2
	local visited: { [number]: boolean } = {}
	local stackPc: { number } = { 1 }
	local stackPos: { number } = { startPos }
	local top = 1

	while top > 0 do
		local pc = stackPc[top]
		local pos = stackPos[top]
		top -= 1

		local key = pc * stride + pos
		if not visited[key] then
			visited[key] = true
			local inst = instructions[pc]

			if inst.op == "match" then
				return true
			elseif inst.op == "jump" then
				top += 1
				stackPc[top] = inst.target
				stackPos[top] = pos
			elseif inst.op == "split" then
				-- Push second branch first so first branch is popped and explored first.
				top += 1
				stackPc[top] = inst.second
				stackPos[top] = pos

				top += 1
				stackPc[top] = inst.first
				stackPos[top] = pos
			elseif inst.op == "startAnchor" then
				if pos == 1 then
					top += 1
					stackPc[top] = pc + 1
					stackPos[top] = pos
				end
			elseif inst.op == "endAnchor" then
				if pos == length + 1 then
					top += 1
					stackPc[top] = pc + 1
					stackPos[top] = pos
				end
			elseif pos <= length then
				local cp = codepoints[pos]
				local matched = false
				if inst.op == "literal" then
					matched = cp == inst.codepoint
				elseif inst.op == "dot" then
					matched = matchesDot(cp)
				elseif inst.op == "shorthand" then
					matched = matchesShorthand(inst.shorthand, cp)
				elseif inst.op == "charClass" then
					matched = matchesCharClass(inst.negated, inst.ranges, inst.shorthands, cp)
				end

				if matched then
					top += 1
					stackPc[top] = pc + 1
					stackPos[top] = pos + 1
				end
			end
		end
	end

	return false
end

local function test(compiled: CompiledRegex, input: string): boolean
	local codepoints = regexParser.toCodepoints(input)
	local length = #codepoints
	local instructions = compiled.instructions

	for startPos = 1, length + 1 do
		if matchFrom(instructions, codepoints, length, startPos) then
			return true
		end
	end
	return false
end

return {
	compile = compile,
	test = test,
}
