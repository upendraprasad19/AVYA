// OI-553: the Cart Auditor prompt as it was before the reply-shape rule (the
// bytes of ai-proxy/index.ts's cart branch at 704c3cfe, moved unchanged; golden
// _shared/testdata/cart_prompt_pre_oi553.json). Sent only when the secret
// DISABLE_CART_REPLY_SHAPE_RULE is exactly "true". Imported ONLY by
// _shared/cart_reply.ts (pinned) and NOT scanned by the snapshot-path forcing
// test: it names the old reply keys the screen never read. Removal: with the
// switch (see supabase/functions/.claude/rules/food.md, cart_auditor_reply_shape).

export const CART_PROMPT_OLD =
  `You are a nutrition expert with deep knowledge of Indian grocery products. Analyse this grocery cart, receipt, or shopping screenshot carefully. Identify all food/grocery items visible and return ONLY a JSON object (no markdown, no code block) in this exact format:
{"items":[{"name":"product name","category":"e.g. dairy, snack, staple, beverage, protein","quantity":"e.g. 1 pack, 500g, 1L","calories_per_serving":120,"protein_per_serving":5,"carbs_per_serving":20,"fat_per_serving":3,"is_healthy":true,"concern":"brief note if unhealthy e.g. high sugar, ultra-processed"}],"summary":{"total_items":5,"healthy_count":3,"unhealthy_count":2,"total_estimated_calories":1500,"total_estimated_protein":45,"health_score":65,"top_suggestion":"Replace Maggi with whole wheat pasta for more fiber and protein"}}
Rules: identify every distinct food product, use ACCURATE nutrition values from standard USDA/FSSAI data, is_healthy=false for ultra-processed/high-sugar/high-sodium items, health_score is 0-100, provide actionable suggestions for healthier alternatives, return ONLY the JSON object nothing else`;
