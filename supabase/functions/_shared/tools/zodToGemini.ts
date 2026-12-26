import { z } from "npm:zod@3.25.76";

/** Gemini FunctionDeclaration shape (subset). See https://ai.google.dev/gemini-api/docs/function-calling */
export interface GeminiFunctionDeclaration {
  name: string;
  description: string;
  parameters: GeminiSchema;
}

export interface GeminiSchema {
  type: "STRING" | "NUMBER" | "INTEGER" | "BOOLEAN" | "ARRAY" | "OBJECT";
  description?: string;
  enum?: string[];
  items?: GeminiSchema;
  properties?: Record<string, GeminiSchema>;
  required?: string[];
  nullable?: boolean;
}

/** Convert a Zod schema to a Gemini schema (recursive). Throws on unsupported types. */
export function zodToGeminiSchema(zodType: z.ZodTypeAny): GeminiSchema {
  const def = zodType._def;

  // Handle .describe() metadata
  let description: string | undefined;
  if ("description" in def && typeof def.description === "string") {
    description = def.description;
  }

  // ZodOptional / ZodNullable: unwrap, mark nullable
  if (zodType instanceof z.ZodOptional || zodType instanceof z.ZodNullable) {
    // deno-lint-ignore no-explicit-any
    const inner = zodToGeminiSchema((zodType._def as any).innerType);
    return { ...inner, nullable: true, ...(description ? { description } : {}) };
  }

  // ZodDefault: unwrap, keeping a description given AFTER `.default()` (OI-538 Landing 4c: the wrapper's own
  // `.describe()` was dropped, so the model never saw getNutritionHistory.aggregation's text). A description on the
  // inner schema (`.describe()` BEFORE `.default()`) wins when there is no outer one, as before.
  if (zodType instanceof z.ZodDefault) {
    // deno-lint-ignore no-explicit-any
    const inner = zodToGeminiSchema((zodType._def as any).innerType);
    return description ? { ...inner, description } : inner;
  }

  // ZodEffects (`.refine()` / `.superRefine()` / `.transform()`): unwrap to
  // the PRE-effect schema. Gemini's function-declaration schema describes
  // the WIRE shape the model must send — a `.refine()` adds a business-rule
  // check that runs during `safeParse`, not a different wire shape, so the
  // inner schema is exactly what Gemini should see. Added for
  // swapWorkoutDays.ts's real-calendar-date `.refine()` (Task 27 fix round,
  // F3) — the first tool in this registry to use `.refine()` on a field;
  // every other tool stays on the plain types below, unaffected.
  if (zodType instanceof z.ZodEffects) {
    // deno-lint-ignore no-explicit-any
    const inner = zodToGeminiSchema((zodType._def as any).schema);
    return { ...inner, ...(description ? { description } : {}) };
  }

  if (zodType instanceof z.ZodString) {
    return { type: "STRING", ...(description ? { description } : {}) };
  }

  if (zodType instanceof z.ZodNumber) {
    // deno-lint-ignore no-explicit-any
    const isInt = (zodType._def as any).checks?.some((c: any) => c.kind === "int");
    return { type: isInt ? "INTEGER" : "NUMBER", ...(description ? { description } : {}) };
  }

  if (zodType instanceof z.ZodBoolean) {
    return { type: "BOOLEAN", ...(description ? { description } : {}) };
  }

  if (zodType instanceof z.ZodEnum) {
    return {
      type: "STRING",
      // deno-lint-ignore no-explicit-any
      enum: (zodType._def as any).values,
      ...(description ? { description } : {}),
    };
  }

  if (zodType instanceof z.ZodArray) {
    return {
      type: "ARRAY",
      // deno-lint-ignore no-explicit-any
      items: zodToGeminiSchema((zodType._def as any).type),
      ...(description ? { description } : {}),
    };
  }

  if (zodType instanceof z.ZodObject) {
    // deno-lint-ignore no-explicit-any
    const shape = (zodType._def as any).shape();
    const properties: Record<string, GeminiSchema> = {};
    const required: string[] = [];
    for (const [key, value] of Object.entries(shape)) {
      const v = value as z.ZodTypeAny;
      properties[key] = zodToGeminiSchema(v);
      if (!(v instanceof z.ZodOptional) && !(v instanceof z.ZodDefault)) {
        required.push(key);
      }
    }
    return {
      type: "OBJECT",
      properties,
      ...(required.length > 0 ? { required } : {}),
      ...(description ? { description } : {}),
    };
  }

  throw new Error(`zodToGeminiSchema: unsupported Zod type: ${zodType.constructor.name}`);
}

/** Build a complete Gemini FunctionDeclaration from a tool definition. */
export function toolToFunctionDeclaration(tool: {
  name: string;
  description: string;
  selectionHints?: string;
  schema: z.ZodTypeAny;
}): GeminiFunctionDeclaration {
  const params = zodToGeminiSchema(tool.schema);
  // Top-level must be OBJECT
  if (params.type !== "OBJECT") {
    throw new Error(
      `Tool '${tool.name}' schema must be a Zod object at the top level (got ${params.type}).`,
    );
  }
  const fullDescription = tool.selectionHints
    ? `${tool.description}\n\nWHEN TO USE: ${tool.selectionHints}`
    : tool.description;
  return {
    name: tool.name,
    description: fullDescription,
    parameters: params,
  };
}
