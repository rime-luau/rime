--!strict

local rime = require("../../src")

-- Primitives
local stringSchema = rime.string():min(1):max(32):regex("^[a-z]+$")
local numberSchema = rime.number():min(0):max(100)
local integerSchema = rime.integer():gt(0)
local booleanSchema = rime.boolean()
local nullSchema = rime.null()
local anySchema = rime.any()
local unknownSchema = rime.unknown()
local neverSchema = rime.never()

type StringValue = rime.Infer<typeof(stringSchema)>
type NumberValue = rime.Infer<typeof(numberSchema)>
type IntegerValue = rime.Infer<typeof(integerSchema)>
type BooleanValue = rime.Infer<typeof(booleanSchema)>
type NullValue = rime.Infer<typeof(nullSchema)>
type AnyValue = rime.Infer<typeof(anySchema)>
type UnknownValue = rime.Infer<typeof(unknownSchema)>
type NeverValue = rime.Infer<typeof(neverSchema)>

local strVal: StringValue = "hello"
local numVal: NumberValue = 3.14
local intVal: IntegerValue = 42
local boolVal: BooleanValue = true
local nullVal: NullValue = nil
local anyVal: AnyValue = { anything = 1 }
local unknownVal: UnknownValue = "opaque"

local _strCheck: string = strVal
local _numCheck: number = numVal
local _intCheck: number = intVal
local _boolCheck: boolean = boolVal
local _nullCheck: nil = nullVal
local function _neverCheck(v: NeverValue): never
	return v
end

-- Literals: bare string/boolean arguments widen to string/boolean in Luau unless annotated
-- as singletons; numeric singletons do not exist in Luau so number literals infer `number`.
local bareStringLiteral = rime.literal("ok")
local singletonStringLiteral = rime.literal("ok" :: "ok")
local bareBoolLiteral = rime.literal(true)
local singletonBoolLiteral = rime.literal(true :: true)
local numberLiteral = rime.literal(42)
local nilLiteral = rime.literal(nil)

type BareStringLiteralValue = rime.Infer<typeof(bareStringLiteral)>
type SingletonStringLiteralValue = rime.Infer<typeof(singletonStringLiteral)>
type BareBoolLiteralValue = rime.Infer<typeof(bareBoolLiteral)>
type SingletonBoolLiteralValue = rime.Infer<typeof(singletonBoolLiteral)>
type NumberLiteralValue = rime.Infer<typeof(numberLiteral)>
type NilLiteralValue = rime.Infer<typeof(nilLiteral)>

local bareStrLitVal: BareStringLiteralValue = "ok"
local singletonStrLitVal: SingletonStringLiteralValue = "ok"
local bareBoolLitVal: BareBoolLiteralValue = true
local singletonBoolLitVal: SingletonBoolLiteralValue = true
local numLitVal: NumberLiteralValue = 42
local nilLitVal: NilLiteralValue = nil

local _bareStrLitCheck: string = bareStrLitVal
local _singletonStrLitCheck: "ok" = singletonStrLitVal
local _bareBoolLitCheck: boolean = bareBoolLitVal
local _singletonBoolLitCheck: true = singletonBoolLitVal
local _numLitCheck: number = numLitVal
local _nilLitCheck: nil = nilLitVal

-- Enums: bare string tables widen to `string` unless annotated as a singleton union.
local bareEnumSchema = rime.enum({ "red", "green", "blue" })
local singletonEnumSchema = rime.enum({ "red", "green", "blue" } :: { "red" | "green" | "blue" })
local mixedEnumSchema = rime.enum({ "a", 1, true })

type BareEnumValue = rime.Infer<typeof(bareEnumSchema)>
type SingletonEnumValue = rime.Infer<typeof(singletonEnumSchema)>
type MixedEnumValue = rime.Infer<typeof(mixedEnumSchema)>

local bareEnumVal: BareEnumValue = "red"
local singletonEnumVal: SingletonEnumValue = "green"
local mixedEnumVal: MixedEnumValue = 1

local _bareEnumCheck: string = bareEnumVal
local _singletonEnumCheck: "red" | "green" | "blue" = singletonEnumVal
local _mixedEnumCheck: string | number | boolean = mixedEnumVal

-- Objects: strip, strict, loose, nested, and empty
local userSchema = rime.object({
	name = rime.string():min(1),
	age = rime.integer():optional(),
	role = rime.string():default("member"),
	meta = rime.object({
		active = rime.boolean(),
		tags = rime.array(rime.string()),
	}),
})
local strictUserSchema = userSchema:strict()
local looseUserSchema = userSchema:loose()
local emptyObjectSchema = rime.object({})

type UserValue = rime.Infer<typeof(userSchema)>
type StrictUserValue = rime.Infer<typeof(strictUserSchema)>
type LooseUserValue = rime.Infer<typeof(looseUserSchema)>
type EmptyObjectValue = rime.Infer<typeof(emptyObjectSchema)>

local userVal: UserValue = {
	name = "ada",
	role = "admin",
	meta = { active = true, tags = { "core" } },
}
local strictUserVal: StrictUserValue = {
	name = "ada",
	age = 30,
	role = "admin",
	meta = { active = true, tags = {} },
}
local looseUserVal: LooseUserValue = {
	name = "ada",
	role = "member",
	meta = { active = false, tags = {} },
	extra = 123,
}
local emptyObjVal: EmptyObjectValue = {}

local _userName: string = userVal.name
local _userAge: number? = userVal.age
local _userRole: string = userVal.role
local _userActive: boolean = userVal.meta.active
local _strictName: string = strictUserVal.name
local _looseName: string = looseUserVal.name
local _looseExtra: any = looseUserVal.extra

-- Arrays: primitive, bounded, optional items, and nested objects
local stringArraySchema = rime.array(rime.string()):min(1):max(5):nonempty()
local objectArraySchema = rime.array(rime.object({
	id = rime.integer(),
	label = rime.string():optional(),
}))

type StringArrayValue = rime.Infer<typeof(stringArraySchema)>
type ObjectArrayValue = rime.Infer<typeof(objectArraySchema)>

local strArrVal: StringArrayValue = { "a", "b" }
local objArrVal: ObjectArrayValue = { { id = 1 }, { id = 2, label = "two" } }

local _strArrCheck: { string } = strArrVal
local _objArrCheck: { { id: number, label: string? } } = objArrVal

-- Unions: primitives and discriminated objects
local idSchema = rime.union({ rime.string(), rime.number() })
local eventSchema = rime.union({
	rime.object({ kind = rime.literal("click" :: "click"), x = rime.number() }),
	rime.object({ kind = rime.literal("key" :: "key"), code = rime.string() }),
})

type IdValue = rime.Infer<typeof(idSchema)>
type EventValue = rime.Infer<typeof(eventSchema)>

local idStrVal: IdValue = "abc"
local idNumVal: IdValue = 7
local eventClickVal: EventValue = { kind = "click", x = 10 }
local eventKeyVal: EventValue = { kind = "key", code = "Enter" }

local _idCheck: string | number = idStrVal
local _eventCheck: { kind: "click", x: number } | { kind: "key", code: string } = eventClickVal

-- Record: table whose keys match the key schema and whose values match the value schema.
local recordSchema = rime.record(rime.string(), rime.integer())

type RecordValue = rime.Infer<typeof(recordSchema)>

local recordVal: RecordValue = { a = 1, b = 2 }

local _recordCheck: { [string]: number } = recordVal

-- DiscriminatedUnion: checked only against the option its discriminator names.
local discSchema = rime.discriminatedUnion("kind", {
	rime.object({ kind = rime.literal("click" :: "click"), x = rime.number() }),
	rime.object({ kind = rime.literal("key" :: "key"), code = rime.string() }),
})

type DiscValue = rime.Infer<typeof(discSchema)>

local discClickVal: DiscValue = { kind = "click", x = 10 }
local discKeyVal: DiscValue = { kind = "key", code = "Enter" }

local _discCheck: { kind: "click", x: number } | { kind: "key", code: string } = discClickVal

-- Tuple: fixed positions, plus an optional rest schema for trailing elements.
local tupleSchema = rime.tuple({ rime.string(), rime.integer() })
local tupleWithRestSchema = rime.tuple({ rime.string(), rime.integer() }, rime.boolean())

type TupleValue = rime.Infer<typeof(tupleSchema)>
type TupleWithRestValue = rime.Infer<typeof(tupleWithRestSchema)>

local tupleVal: TupleValue = { "a", 1 }
local tupleWithRestVal: TupleWithRestValue = { "a", 1, true }

local _tupleCheck: { string | number } = tupleVal
local _tupleWithRestCheck: { string | number | boolean } = tupleWithRestVal

-- Wrappers: optional, nullable (maps to T? because Luau has no separate null), and default.
-- Calling :default(...) after :optional()/:nullable() on WrappedSchema<T> retains T? to
-- avoid non-regular recursive generic expansion between Schema<T> and WrappedSchema<T?>.
local optionalSchema = rime.string():optional()
local nullableSchema = rime.number():nullable()
local defaultSchema = rime.boolean():default(false)
local defaultThenOptionalSchema = rime.string():default("fallback"):optional()
local optionalThenDefaultSchema = rime.string():optional():default("fallback")

type OptionalValue = rime.Infer<typeof(optionalSchema)>
type NullableValue = rime.Infer<typeof(nullableSchema)>
type DefaultValue = rime.Infer<typeof(defaultSchema)>
type DefaultThenOptionalValue = rime.Infer<typeof(defaultThenOptionalSchema)>
type OptionalThenDefaultValue = rime.Infer<typeof(optionalThenDefaultSchema)>

local optPresent: OptionalValue = "present"
local optAbsent: OptionalValue = nil
local nullPresent: NullableValue = 10
local nullAbsent: NullableValue = nil
local defVal: DefaultValue = true
local defOptVal: DefaultThenOptionalValue = nil
local optDefVal: OptionalThenDefaultValue = "fallback"

local _optCheck: string? = optPresent
local _nullCheckWrap: number? = nullPresent
local _defCheck: boolean = defVal
local _defOptCheck: string? = defOptVal
local _optDefCheck: string? = optDefVal

-- Annotate: x- vendor keys carry no static information and do not change the inferred type.
local annotatedSchema = rime.string():annotate("x-note", "hi")

type AnnotatedValue = rime.Infer<typeof(annotatedSchema)>

local annotatedVal: AnnotatedValue = "hello"

local _annotatedCheck: string = annotatedVal

return {
	_strCheck,
	_numCheck,
	_intCheck,
	_boolCheck,
	_nullCheck,
	anyVal,
	unknownVal,
	_neverCheck,
	_bareStrLitCheck,
	_singletonStrLitCheck,
	_bareBoolLitCheck,
	_singletonBoolLitCheck,
	_numLitCheck,
	_nilLitCheck,
	_bareEnumCheck,
	_singletonEnumCheck,
	_mixedEnumCheck,
	_userName,
	_userAge,
	_userRole,
	_userActive,
	_strictName,
	_looseName,
	_looseExtra,
	emptyObjVal,
	_strArrCheck,
	_objArrCheck,
	_idCheck,
	idNumVal,
	_eventCheck,
	eventKeyVal,
	_recordCheck,
	_discCheck,
	discKeyVal,
	_tupleCheck,
	_tupleWithRestCheck,
	_optCheck,
	optAbsent,
	_nullCheckWrap,
	nullAbsent,
	_defCheck,
	_defOptCheck,
	_optDefCheck,
	_annotatedCheck,
}
