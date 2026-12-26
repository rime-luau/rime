--!strict

-- Type functions run in Luau's compile-time sandbox (only `types` and pure local helpers;
-- no I/O, require, runtime state, or cross-type-function calls). They stay local and are
-- exported via type aliases because `export type function` resolves to `*error-type*`.

type function _Infer(schema: type)
	local function extract(t: type): type
		if t:is("any") then
			return types.any
		end
		if t:is("never") then
			return types.never
		end
		if t:is("union") then
			local parts: { type } = {}
			for _, comp in t:components() do
				table.insert(parts, extract(comp))
			end
			if #parts == 0 then
				return types.never
			elseif #parts == 1 then
				return parts[1]
			end
			return types.unionof(table.unpack(parts))
		end
		if t:is("intersection") then
			for _, comp in t:components() do
				if comp:is("table") then
					local parseProp = comp:readproperty(types.singleton("parse"))
					if parseProp and parseProp:is("function") then
						local ret = parseProp:returns().head
						if ret and #ret > 0 then
							return ret[1]
						end
					end
				end
			end
			error("Infer expects a rime schema type")
		end
		if not t:is("table") then
			error("Infer expects a rime schema type")
		end
		local parseProp = t:readproperty(types.singleton("parse"))
		if not parseProp or not parseProp:is("function") then
			error("Infer expects a rime schema type with a parse method")
		end
		local ret = parseProp:returns().head
		if not ret or #ret == 0 then
			error("Infer expects a schema parse method with a return type")
		end
		return ret[1]
	end

	return extract(schema)
end

type function _InferObject(shape: type)
	local function extract(t: type): type
		if t:is("any") then
			return types.any
		end
		if t:is("never") then
			return types.never
		end
		if t:is("union") then
			local parts: { type } = {}
			for _, comp in t:components() do
				table.insert(parts, extract(comp))
			end
			if #parts == 0 then
				return types.never
			elseif #parts == 1 then
				return parts[1]
			end
			return types.unionof(table.unpack(parts))
		end
		if not t:is("table") then
			error("object shape property must be a rime schema")
		end
		local parseProp = t:readproperty(types.singleton("parse"))
		if not parseProp or not parseProp:is("function") then
			error("object shape property must be a rime schema")
		end
		local ret = parseProp:returns().head
		if not ret or #ret == 0 then
			error("object shape property must be a rime schema")
		end
		return ret[1]
	end

	if shape:is("any") then
		local fallback = types.newtable()
		fallback:setindexer(types.string, types.any)
		return fallback
	end
	if not shape:is("table") then
		error("object expects a table mapping string keys to schemas")
	end

	local result = types.newtable()
	for key, prop in shape:properties() do
		local propType = prop.read
		if propType then
			result:setproperty(key, extract(propType))
		end
	end

	local idx = shape:indexer()
	if idx then
		result:setindexer(idx.index, extract(idx.readresult))
	end

	return result
end

type function _LooseObject(t: type)
	if not t:is("table") then
		local fallback = types.newtable()
		fallback:setindexer(types.string, types.any)
		return fallback
	end

	local result = types.newtable()
	for key, prop in t:properties() do
		if prop.read and prop.write then
			if prop.read == prop.write then
				result:setproperty(key, prop.read)
			else
				result:setreadproperty(key, prop.read)
				result:setwriteproperty(key, prop.write)
			end
		elseif prop.read then
			result:setreadproperty(key, prop.read)
		elseif prop.write then
			result:setwriteproperty(key, prop.write)
		end
	end
	result:setindexer(types.string, types.any)
	return result
end

type function _InferUnion(options: type)
	local function extract(t: type): type
		if t:is("any") then
			return types.any
		end
		if t:is("never") then
			return types.never
		end
		if t:is("union") then
			local parts: { type } = {}
			for _, comp in t:components() do
				table.insert(parts, extract(comp))
			end
			if #parts == 0 then
				return types.never
			elseif #parts == 1 then
				return parts[1]
			end
			return types.unionof(table.unpack(parts))
		end
		if not t:is("table") then
			error("union options must be rime schemas")
		end
		local parseProp = t:readproperty(types.singleton("parse"))
		if not parseProp or not parseProp:is("function") then
			error("union options must be rime schemas")
		end
		local ret = parseProp:returns().head
		if not ret or #ret == 0 then
			error("union options must be rime schemas")
		end
		return ret[1]
	end

	if options:is("any") then
		return types.any
	end
	if not options:is("table") then
		error("union expects a list of rime schemas")
	end
	local idx = options:indexer()
	if not idx then
		return types.never
	end
	return extract(idx.readresult)
end

type function _InferTuple(items: type, rest: type)
	local function extract(t: type): type
		if t:is("any") then
			return types.any
		end
		if t:is("never") then
			return types.never
		end
		if t:is("union") then
			local parts: { type } = {}
			for _, comp in t:components() do
				table.insert(parts, extract(comp))
			end
			if #parts == 0 then
				return types.never
			elseif #parts == 1 then
				return parts[1]
			end
			return types.unionof(table.unpack(parts))
		end
		if not t:is("table") then
			error("tuple items must be rime schemas")
		end
		local parseProp = t:readproperty(types.singleton("parse"))
		if not parseProp or not parseProp:is("function") then
			error("tuple items must be rime schemas")
		end
		local ret = parseProp:returns().head
		if not ret or #ret == 0 then
			error("tuple items must be rime schemas")
		end
		return ret[1]
	end

	local parts: { type } = {}
	if items:is("any") then
		table.insert(parts, types.any)
	elseif items:is("table") then
		local idx = items:indexer()
		if idx then
			table.insert(parts, extract(idx.readresult))
		end
		for _, prop in items:properties() do
			local propType = prop.read
			if propType then
				table.insert(parts, extract(propType))
			end
		end
	end

	-- Only a real schema value (always a table) counts as a provided rest argument;
	-- an omitted optional generic never resolves to a table type.
	if rest:is("table") then
		table.insert(parts, extract(rest))
	end

	if #parts == 0 then
		return types.never
	elseif #parts == 1 then
		return parts[1]
	end
	return types.unionof(table.unpack(parts))
end

export type Infer<S> = _Infer<S>
export type InferObject<Shape> = _InferObject<Shape>
export type LooseObject<T> = _LooseObject<T>
export type InferUnion<Options> = _InferUnion<Options>
export type InferTuple<Items, Rest> = _InferTuple<Items, Rest>

return {}
