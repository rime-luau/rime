--!strict

export type JsonSchema = { [string]: any }

export type JsonSchemaDocument = JsonSchema | boolean

export type GenerateOptions = {
	read name: string,
}

export type WidenedEntry = {
	read path: string,
	read keyword: string,
}

export type GenerateResult = {
	read source: string,
	read widened: { WidenedEntry },
}

export type PrimitiveKind = "string" | "number" | "boolean" | "nil" | "unknown" | "never"

export type PropertyEntry = {
	name: string,
	value: TypeNode,
	optional: boolean,
}

export type TypeNode =
	{ kind: "primitive", name: PrimitiveKind }
	| { kind: "string_literal", value: string }
	| { kind: "boolean_literal", value: boolean }
	| { kind: "ref", name: string }
	| { kind: "array", element: TypeNode }
	| {
		kind: "table",
		properties: { PropertyEntry },
		indexer: TypeNode?,
	}
	| { kind: "union", members: { TypeNode } }
	| { kind: "intersection", members: { TypeNode } }

export type ExportedDef = {
	name: string,
	node: TypeNode,
}

return {}
