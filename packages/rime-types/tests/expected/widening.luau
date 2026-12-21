--!strict

export type Widening = {
	cond: unknown,
	dep: {
		[string]: unknown,
		a: string,
	},
	ext: unknown,
	negated: unknown,
	pat: { [string]: unknown },
	patWithProps: {
		[string]: unknown,
		id: string,
	},
}

return nil
