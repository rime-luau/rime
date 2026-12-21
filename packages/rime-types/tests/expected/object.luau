--!strict

export type User = {
	age: number?,
	choice: (string | number)?,
	meta: {
		createdAt: string,
		note: string?,
	}?,
	name: string,
	nullableOptional: string | nil,
}

return nil
