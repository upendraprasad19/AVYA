// supabase/functions/_shared/tools/null_as_absent.ts
//
// A `null` the declaration allows is not refused (OI-538 Landing 3d-iv).
//
// `zodToGemini.ts` declares every `.optional()` field `nullable: true`, so the
// model may send `null` for a field it means to leave out. `.optional()`
// itself refuses `null`, so before this the call came back `invalid_args`.
// `runToolLoop` passes the model's args through `nullAsAbsent` right before
// `safeParse`: a `null` on an OPTIONAL or DEFAULTED field that is NOT
// nullable is left out, which is the omitted case every tool already handles
// (a defaulted field then takes its default). A `.nullable()` / `.nullish()`
// field keeps its `null`; a required field keeps it too (still refused).
//
// The walk returns a NEW object and never mutates its input: the loop logs
// `call.args` as sent on `invalid_args`, and the args sit in the model turn.
// A removed key is OMITTED, never set to `undefined` (zod keeps an
// `undefined`-valued key present).
//
// `isOptional()` / `isNullable()` run `safeParse`, which runs refinements; a
// refinement that throws must not break every tool call, so any throw falls
// back to the args as given and logs one line (the error's name only).

// deno-lint-ignore no-explicit-any
type AnySchema = any;

const WRAPPERS = new Set(["ZodOptional", "ZodNullable", "ZodDefault"]);

/** The schema under the Optional / Nullable / Default / Effects wrappers. */
function core(schema: AnySchema): AnySchema {
  let s = schema;
  for (let i = 0; i < 32 && s?._def; i++) {
    const t = s._def.typeName;
    if (WRAPPERS.has(t)) s = s._def.innerType;
    else if (t === "ZodEffects") s = s._def.schema;
    else break;
  }
  return s;
}

function isPlainObject(v: unknown): v is Record<string, unknown> {
  if (typeof v !== "object" || v === null || Array.isArray(v)) return false;
  const proto = Object.getPrototypeOf(v);
  return proto === Object.prototype || proto === null;
}

function walk(schema: AnySchema, value: unknown): unknown {
  const c = core(schema);
  const t = c?._def?.typeName;
  if (t === "ZodObject" && isPlainObject(value)) {
    const shape = c._def.shape();
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value)) {
      // Own keys of the shape only: a model key such as "constructor" or
      // "__proto__" must not read Object.prototype (B-pass seats A, B, C).
      const field = Object.hasOwn(shape, k) ? shape[k] : undefined;
      if (
        field && v === null && field.isOptional() && !field.isNullable()
      ) {
        continue;
      }
      // A key not in the shape is kept as sent (zod strips it, or refuses it
      // under .strict()). Written with defineProperty so a "__proto__" key is
      // always an own data key and never reaches the Object.prototype
      // __proto__ setter, whatever the runtime does with a plain assignment
      // (Deno CLI makes an own key either way; the edge runtime is not
      // measured here). Pinned by the inherited-key test (delta seat P3).
      Object.defineProperty(out, k, {
        value: field ? walk(field, v) : v,
        enumerable: true,
        writable: true,
        configurable: true,
      });
    }
    return out;
  }
  if (t === "ZodArray" && Array.isArray(value)) {
    return value.map((e) => walk(c._def.type, e));
  }
  return value;
}

/**
 * The model's args with every `null` on an optional or defaulted, non-nullable
 * field left out. Anything that is not a plain object is returned as given;
 * any throw returns the args as given.
 */
export function nullAsAbsent(schema: AnySchema, args: unknown): unknown {
  if (!isPlainObject(args)) return args;
  try {
    return walk(schema, args);
  } catch (err) {
    console.warn(
      `[null_as_absent] walk failed (${
        err instanceof Error ? err.name : typeof err
      }); args validated as sent`,
    );
    return args;
  }
}
