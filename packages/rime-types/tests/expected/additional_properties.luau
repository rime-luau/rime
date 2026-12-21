--!strict

export type AdditionalProperties = {
	closedEmpty: {},
	mixed: {
		[string]: number,
		id: string,
	},
	open: { [string]: unknown },
	scores: { [string]: number },
}

return nil
