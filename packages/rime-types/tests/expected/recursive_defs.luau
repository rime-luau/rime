--!strict

export type Call = {
	args: { Expr },
	callee: string,
}

export type Expr = string | Call

export type Node = {
	next: Node?,
	value: string,
}

export type Tree = {
	children: { Tree }?,
	expr: Expr?,
	head: Node?,
	label: string,
}

return nil
