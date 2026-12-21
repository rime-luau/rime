--!strict

export type Arrays = {
	anyList: { unknown },
	emptyOnly: { never },
	nestedObjects: {
		{
			id: string,
		}
	},
	prefixAndRest: { string | number | boolean },
	tags: { string },
	tuple: { string | number },
}

return nil
