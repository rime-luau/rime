--!strict

export type Address = {
	city: string,
	country: Country,
}

export type Country = "US" | "CA" | "GB"

export type slash_name = string

export type Order = {
	billing: Address,
	code: slash_name?,
	shipping: Address?,
}

return nil
