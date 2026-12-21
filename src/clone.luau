--!strict

local function cloneTable(
	source: { [any]: any },
	seen: { [{ [any]: any }]: { [any]: any } }
): { [any]: any }
	local existing = seen[source]
	if existing ~= nil then
		return existing
	end

	local copy: { [any]: any } = {}
	seen[source] = copy

	for key, val in pairs(source) do
		local clonedKey = if type(key) == "table" then cloneTable(key, seen) else key
		local clonedVal = if type(val) == "table" then cloneTable(val, seen) else val
		copy[clonedKey] = clonedVal
	end

	return copy
end

local function cloneValue(value: unknown): unknown
	if type(value) == "table" then
		return cloneTable(value :: { [any]: any }, {})
	end
	return value
end

local function freezeDeep(target: { [any]: any }): { [any]: any }
	for _, val in pairs(target) do
		if type(val) == "table" and not table.isfrozen(val) then
			freezeDeep(val)
		end
	end
	if not table.isfrozen(target) then
		table.freeze(target)
	end
	return target
end

return {
	cloneValue = cloneValue,
	freezeDeep = freezeDeep,
}
