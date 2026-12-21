--!strict

export type Combinators = {
	anyBranch: string | number,
	intersected: {
		id: string,
	} & {
		name: string,
	},
	nestedPrecedence: (string | number) & {
		tag: "a" | "b",
	},
	oneBranch: "ok" | "error",
}

return nil
