-- Intent: programme step 6e part 2 (OI-590): the shared food library says which unit its per-100 values and serving are in. Adds ONE nullable text column food_database.weight_unit (NULL or g = grams, ml = millilitres) with a CHECK, and marks the 145 library drinks that the app's asset (assets/data/food_database.json, weight_unit = 'ml') carries as ml.
-- Destructive?: no   -- additive; the one UPDATE rewrites weight_unit on 145 rows (NULL -> 'ml'), forward-only; no other column is read or written, no row is deleted, and the one constraint it drops is its own (absent before this migration)
-- Rollback strategy: inline   -- ALTER TABLE public.food_database DROP COLUMN weight_unit; (drops its CHECK with it; no database object depends on the column TODAY: once part 2b ships, promote-community-item and the coach suggestMeal name it, so roll those back first)
-- Linked diagnose-doc: e6b1f4   -- docs/diagnoses/2026-12-05-custom-food-ml-share-e6b1f4.md (OI-590, the feature this slice belongs to); plan docs/plans/food-database-weight-unit.md

-- Rehearsed and mutation-checked in a local database by
-- test/sql/food_database_weight_unit_local.sh; applied as one transaction (MCP apply_migration).
-- The ids are the library's own: food_database.id is the uuid v5 of 'food_database|<asset id>' (namespace
-- 5a1f0b0c-9dad-11d1-80b4-00c04fd430c8), the same derivation the seed scripts used; all 145 exist live
-- (read by SELECT before this draft). A different count at apply time aborts the whole migration.

SET LOCAL lock_timeout = '5s';

ALTER TABLE public.food_database
  ADD COLUMN IF NOT EXISTS weight_unit text;

ALTER TABLE public.food_database
  DROP CONSTRAINT IF EXISTS food_database_weight_unit_check;
ALTER TABLE public.food_database
  ADD CONSTRAINT food_database_weight_unit_check
  CHECK (weight_unit IS NULL OR weight_unit IN ('g', 'ml'));

COMMENT ON COLUMN public.food_database.weight_unit IS
  'Unit of standard_serving_g and of the per-100 values: NULL or g = grams, ml = millilitres (1 ml scales as 1 g). Same field as the asset rows weight_unit and as user_custom_foods.weight_unit (migration 200).';

DO $do$
DECLARE
  n integer;
BEGIN
  UPDATE public.food_database
     SET weight_unit = 'ml'
   WHERE id IN (
    ('0f297091-62ba-58f0-8989-d33692ab81f8'),  -- F0031 Milk (Toned)
    ('8a8c8c66-e990-5292-b9ef-7068e16aeb0a'),  -- F0032 Milk (Full Cream)
    ('3e37fe21-a6d7-58f6-95f0-2cd603e3771f'),  -- F0033 Buttermilk (Chaas)
    ('2f16254d-e6c3-5292-814d-398db5c5786a'),  -- F0034 Lassi (Sweet)
    ('c63e250d-b57b-54aa-aef9-ca40967a465a'),  -- F0062 Chai (Milk Tea)
    ('f9d01b0c-5364-5441-9be0-ccca84288034'),  -- F0063 Black Coffee
    ('fb0e2b19-9400-5e52-b85e-ce7eb4e913b1'),  -- F0064 Nimbu Pani
    ('ed2d9060-816f-5755-ba84-c827a2eb3bf3'),  -- F0065 Coconut Water
    ('b0b1881e-55bc-5439-baa1-906742fbde84'),  -- F0066 Mango Shake
    ('00db3394-9393-59e4-bf47-2a45228b270e'),  -- F0067 Protein Shake (Whey + Milk)
    ('d0997c5e-0c72-5ff8-bd71-53ade5a2b9b1'),  -- F0068 Cold Coffee
    ('00af1786-92e5-5622-8334-400fd33b4255'),  -- F0188 Rasam
    ('19201a11-174c-522f-8e49-8ecdb92e9176'),  -- F0189 Tomato Rasam
    ('f7036690-4ce7-59e0-b8c2-04be60c31bc2'),  -- F0190 Mysore Rasam
    ('defe782a-7295-51a4-bd29-2a1c94ffe8a6'),  -- F0191 Pepper Rasam
    ('4303910c-1345-50a6-bc7d-bdabac6b12c9'),  -- F0192 Lemon Rasam
    ('797bfecf-e49c-5cdd-9602-03f56ec7a1f8'),  -- F0377 Cow Milk (Whole)
    ('f29d941c-0c08-53f6-a097-52411418b4a6'),  -- F0378 Cow Milk (Skimmed)
    ('a11bfb61-9434-52cc-9467-fc16308e78e2'),  -- F0379 Buffalo Milk
    ('f3d73f7f-4072-5588-835b-6cd1891fdb96'),  -- F0380 Almond Milk (Unsweetened)
    ('b9b20df7-a7a9-5996-ba8b-35ad26618808'),  -- F0381 Soy Milk (Unsweetened)
    ('febddd98-379c-5722-8021-e9977b9f56e4'),  -- F0382 Oat Milk
    ('b22b4e22-56f9-5050-8f56-22cc1625a622'),  -- F0383 Coconut Milk (Canned)
    ('b6f8afee-5431-5f7a-a977-f3d83614f512'),  -- F0387 Yakult
    ('3b04e3eb-76f2-51cd-9fd9-8ad5cceb11de'),  -- F0409 Evaporated Milk
    ('dcecadca-3916-5537-a318-07959f3ac636'),  -- F0485 Masala Chai
    ('8e543b2e-7809-5216-90b8-e71529971189'),  -- F0486 Cutting Chai
    ('038784a0-c9e7-544e-9654-bc4450e5e547'),  -- F0487 Ginger Chai
    ('374a4ff6-befa-586f-a486-de759478d4ef'),  -- F0488 Cardamom Chai
    ('da846d86-8d24-5aa0-8b6e-1b6d4a00a831'),  -- F0489 Lemon Tea
    ('8fee5aff-2562-56e6-8e31-07d417e34411'),  -- F0490 Green Tea
    ('847f8805-08ea-5f8f-a8f5-0de156c32f4f'),  -- F0491 Kashmiri Kahwa
    ('867fb1d1-9d9d-5d06-bc47-a09472e19e19'),  -- F0492 Filter Coffee
    ('e426fb50-360f-5d83-b1cc-872236fae5b5'),  -- F0493 South Indian Filter Coffee
    ('f621e75b-8d82-5f7e-b6ba-0e1efb4cf0cb'),  -- F0494 Cappuccino
    ('236fc959-1d0b-5107-9fd4-fa9f4add4815'),  -- F0495 Latte
    ('2151beef-43a7-55e7-90c6-8e4a8fcbe024'),  -- F0496 Iced Tea (Sweetened)
    ('58f74ab6-6ba2-577a-a735-171a2e206d26'),  -- F0497 Hot Chocolate
    ('8f34374c-6921-5bd9-b4c5-31a8be5a459e'),  -- F0498 Bournvita with Milk
    ('7d799d33-c21d-5f28-9af5-5cff457b07ba'),  -- F0499 Horlicks with Milk
    ('de9cadcc-bcf4-5993-bd1a-4b98febed44f'),  -- F0500 Boost with Milk
    ('7fe83a8f-9834-5f3e-aa5f-d3c7be3d1fda'),  -- F0501 Complan with Milk
    ('a47e2dc9-4236-5468-873f-2b2424c4de2d'),  -- F0502 Fresh Lime Soda (Sweet)
    ('1ffffd59-8f59-51a9-9408-13f747014a47'),  -- F0503 Fresh Lime Soda (Salty)
    ('83da49c1-3353-5b1a-b7d1-126b33630ce8'),  -- F0504 Jaljeera
    ('7c918536-f3de-5972-9d7f-015d866fdcb1'),  -- F0505 Aam Panna
    ('5ff5d1cf-c186-5a9a-bbca-a1c291a0a085'),  -- F0506 Sugarcane Juice
    ('ae888668-b798-5e31-8859-68c002ded20e'),  -- F0507 Orange Juice (Fresh)
    ('9e2842dc-5c23-5b57-843b-ec442fda1fb7'),  -- F0508 Mosambi Juice
    ('37c573c6-0c74-51b5-8c21-698283222f0b'),  -- F0509 Watermelon Juice
    ('ac9817ca-0cff-598b-b311-9356eecddfc4'),  -- F0510 Pineapple Juice
    ('43d8b354-b7aa-5298-bc6e-ac7ebc65ec58'),  -- F0511 Pomegranate Juice
    ('2cf200c0-0389-576b-a4d2-4b3d68dab5ed'),  -- F0512 Mango Lassi
    ('42ee97cf-5e69-5205-8389-f1eb71a22027'),  -- F0513 Salted Lassi
    ('c84b9e3d-5ff6-590b-836d-157bc235e635'),  -- F0514 Sweet Lassi
    ('df92fca1-89e2-53e9-8266-d51439fdc57d'),  -- F0515 Banana Shake
    ('6a171a09-288e-538c-8462-204f08e07096'),  -- F0516 Chocolate Shake
    ('b9f42970-a5f2-508c-8e1f-62c6466b5f34'),  -- F0517 Strawberry Shake
    ('a72a281d-315c-5ac5-9480-1cb1708de90f'),  -- F0518 Vanilla Shake
    ('719895fb-9cb1-5579-a258-e419f22425b6'),  -- F0519 Cola (Coke)
    ('1c0e59be-385a-5bd8-beb2-12115fb77618'),  -- F0520 Pepsi
    ('95938b64-a315-5c9b-95b5-c8f9e2f43ecb'),  -- F0521 Sprite
    ('afdf16d2-3cf6-5371-8caf-48cf68ab56e9'),  -- F0522 Thums Up
    ('85630679-ff70-5eca-8d1e-92c084d37656'),  -- F0523 Limca
    ('070fa5dc-97d0-5247-9ce8-d60ff71be1ab'),  -- F0524 Maaza Mango
    ('d09f7893-04f1-5d8a-852d-db14544373d7'),  -- F0525 Frooti
    ('5ac02f40-40ae-504a-9d53-f52b84e170a2'),  -- F0526 Slice
    ('eddae3e8-fa95-5f1d-988f-bc1bb93bb7b9'),  -- F0527 Real Mixed Fruit Juice
    ('55c2e9f5-24ef-595f-ae8c-e76dbc4517c0'),  -- F0528 Tropicana Orange
    ('b910bc4c-8ee4-5a76-ba35-877dd74adb6a'),  -- F0529 Red Bull
    ('163434e1-85ae-5f0c-b612-a705516c7ac1'),  -- F0530 Sting Energy Drink
    ('81b9d009-3ba3-52ff-bb90-6058a2d8eaf4'),  -- F0531 Gatorade
    ('2f41e7cd-a761-5080-ad53-54985d8a5d98'),  -- F0532 Glucon-D Drink
    ('d7483238-d035-527e-9a08-d16d6d4a792a'),  -- F0533 Beer (Lager)
    ('cf933ddf-108a-5f78-bb21-ea83a34324c3'),  -- F0534 Whisky (40% ABV)
    ('b461207a-e5a8-55cb-90a5-798f2944d70d'),  -- F0535 Vodka (40% ABV)
    ('9f7efd71-b8b4-51b9-aa3b-a81aa08f2085'),  -- F0536 Rum (40% ABV)
    ('ed88a0b6-4f03-561e-9296-1905f225ab9b'),  -- F0537 Gin (40% ABV)
    ('f09c2425-10e6-562f-89ac-af5c7c8cf2ec'),  -- F0622 Falooda
    ('605a9156-ad73-5cbe-88ee-4f7770e6c107'),  -- F0740 Sweet Corn Soup
    ('bdbe7197-9823-5b0c-9718-c88ada6af664'),  -- F0741 Manchow Soup
    ('0936c659-0999-5873-8178-fb4814cfb08c'),  -- F0742 Hot and Sour Soup
    ('d172d776-e647-5fb2-93d1-05909609b3ae'),  -- F0743 Tomato Soup
    ('ccf8b3b5-7a91-524e-bac2-c3b341cc1693'),  -- F0744 Veg Clear Soup
    ('cdbc8d37-5e18-5e4f-90c9-3b9c3b5d23ae'),  -- F0745 Tom Yum Soup (Veg)
    ('570643e4-2c18-5611-bd24-0a5b88eea9cd'),  -- F0746 Tom Yum Soup (Chicken)
    ('23503826-5cb3-5c9b-91de-beeab1fb25f9'),  -- F0889 Lactose-Free Milk
    ('461a0b53-17bf-5768-bbab-5ec5ad9ae424'),  -- F0890 A2 Milk
    ('5fd77ce7-a79a-54a6-922f-93c82780421e'),  -- F0959 Protein Smoothie (Whey + Banana + Milk)
    ('64a7b7eb-6b2d-5cbd-9788-4cf2618da242'),  -- F0960 Protein Smoothie (Vegan, Pea + Banana)
    ('a6266fa3-4ed4-5243-97c7-d08175491608'),  -- F0961 Mass Gainer Shake (with Milk)
    ('669b4a28-4157-5159-8b04-b004c96443df'),  -- F0962 Coffee Pre-Workout (Black)
    ('1485a719-0476-579f-9a24-a104eff9517c'),  -- F0963 Bulletproof Coffee
    ('26d424a0-6f13-56a7-9d26-038219f548e0'),  -- F0964 Cold Brew Coffee
    ('ef51c482-f47c-55b4-9cff-fbe6ab5a3610'),  -- F0965 Espresso Shot
    ('e238fcd3-97ef-5d4b-ab95-1bf0e9472a45'),  -- F0966 Americano (Black)
    ('042b2309-0d9a-59d6-a2a3-4f712afa00bf'),  -- F1094 Whole Milk (3.5%)
    ('e70d5b9e-ed84-50e5-b077-ac902c8588ce'),  -- F1095 2% Milk
    ('ae726be8-8e0b-5abf-bace-53866d6fd81c'),  -- F1096 1% Milk
    ('e0c2d901-a77b-518d-9ebb-b49ecc292af3'),  -- F1097 Skim Milk
    ('09dcdd93-5045-5b08-b7ae-041dec7bb88c'),  -- F1100 Buttermilk (Cultured)
    ('6df82339-6b55-5b59-bf81-b14a7f185b16'),  -- F1105 Almond Milk (Sweetened, Vanilla)
    ('a9009e44-bbdb-5919-96ba-9a3308ac1892'),  -- F1106 Cashew Milk
    ('452d9106-73b5-54e2-a641-168417801040'),  -- F1107 Rice Milk
    ('5377edfd-2bb4-5ec1-a9cf-c26657fb5ce9'),  -- F1108 Hemp Milk
    ('f30452ac-9450-5b40-a84c-7e9452daeb3b'),  -- F1109 Coconut Milk (Carton)
    ('f81494f5-d3bb-5f36-b1fb-cc46aea57b3f'),  -- F1208 Coca-Cola Original Taste
    ('894a1c8a-1fa1-5dcf-9af9-d3a31ecad57e'),  -- F1212 Sting Energy
    ('67fff33f-7bfa-56dc-a106-529d00113aa0'),  -- F1213 Red Bull Energy Drink
    ('7cbfdc7d-1019-5860-9d22-b884ac1adb36'),  -- F1220 HELL
    ('aab13b05-0e60-541c-b408-036ec9cc0ca0'),  -- F1224 thumsup thums up
    ('0be2ea89-e520-5f4d-b87b-16fef9753eba'),  -- F1228 Maaza Original 600ml
    ('5d1a1bdb-6065-5c47-9c1f-ab2b061be718'),  -- F1229 Red bull sugar free
    ('f92f03aa-3696-5ffa-bd00-d7da010d5f67'),  -- F1232 Coca-Cola Thumsup
    ('2cd91abc-923a-5edd-be9c-b1758838bd34'),  -- F1233 Amul Masti Spiced Buttermilk 200ml
    ('73a7c600-01ac-51d4-947c-f042c20f86b0'),  -- F1235 Coca Cola Sprite
    ('58bf60f8-b626-5a09-a97e-2cc131e7043a'),  -- F1244 Pepsi Cola Pepsi
    ('b5b06b53-571b-5b04-bde6-15b9828a893c'),  -- F1246 Storia Foods & Beverages Storia 100% Tender Coconut Water 1L
    ('714a8b8d-3eee-53d2-a7b2-2a3ba3a5512e'),  -- F1247 Amul Taaza Milky Milk
    ('71f26eb4-15c8-59bd-a343-04d966c4f89f'),  -- F1248 HINDUSTAN COCA-COLA BEVERAGES PVT LTD. Maaza Original 1.2ltr
    ('d639cbde-4e54-5e8a-b625-275ba2191fc8'),  -- F1251 Cola Thumsup
    ('8c04e36e-ff53-5f92-97c5-c3a9d6fe3622'),  -- F1254 Coca-Cola Company Sprite
    ('a9024b63-7500-54b0-80eb-7daa7f726e14'),  -- F1260 Thums Up  (Coca-Cola)
    ('47fb82ba-dc24-5bf5-9ce5-ee097caa57df'),  -- F1268 Thumbs Up
    ('75db4565-cc0d-54bd-a086-1ad0dcda3d26'),  -- F1280 Storia Tender Coconut Water
    ('997dca76-e86c-5646-a871-aedf33a42db4'),  -- F1290 Coca Cola CocaCola
    ('14e0462d-40a9-5355-a687-865533c93632'),  -- F1291 Amul Taaza 1ltr
    ('4e2ce17c-962b-5e0d-9ceb-7828ccd838fe'),  -- F1299 PepsiCo Mango Slice
    ('e60f23b3-49d5-50eb-a652-60be51d4b39c'),  -- F1303 Amul Vanilla ice cream
    ('e1487383-06fb-51f0-a815-8bade5ac8251'),  -- F1306 SMOODH CHOCLATE FLAVORED MILK
    ('e900acff-49c3-5465-8fe8-35da22f4e58e'),  -- F1318 Coca-Cola Thums Up
    ('1d296923-fa80-574c-ab39-71a49a61ee82'),  -- F1327 Pepsico Tropicana Fruitz
    ('7cd4497a-b657-53de-9dd4-5b4876fcd8f5'),  -- F1330 campa cola
    ('d5a5a549-dc30-58c8-a831-1a660ca2956f'),  -- F1342 Thums Up Charged berry bolt
    ('beacad82-ec2d-5cc7-933b-00bd96872c2f'),  -- F1352 Pepsico Mountain Dew
    ('5173d0aa-c449-50fd-b4b8-011f030627bc'),  -- F1377 Dabur real
    ('1f649d2d-800f-54f4-8741-ca46256a3d4c'),  -- F1378 Pepsico Gatorade orange flv
    ('350056ee-ef59-529b-97bc-ee840b991074'),  -- F1379 B Natural Guava Juice 1ltr
    ('d51fdfd4-ab36-564f-a465-ccd2c65af7e4'),  -- F1380 Cavins Covins chocolate milkshake 180ml
    ('748b6cee-a938-5950-ab13-92d90ba6e235'),  -- F1382 Ocean Fruit drink Mango & Passion fruit Flv 500ml
    ('686846f6-3ec6-5614-b7aa-991983606e64'),  -- F1393 Amul Cow Milk
    ('cd99f270-8908-5b32-b0ee-d62be2f8cfe7'),  -- F1397 CAMPA COLA RAS KIK MANGO
    ('0a7bb5c7-9616-5070-8ef7-0a79643164d2'),  -- F1411 Artos Carbonated Water
    ('6cfc9fff-51f1-5b71-93a9-1a5fdeba4d2c'),  -- F1425 Amul Masti Spiced Buttermilk
    ('0d25ab8a-1b8c-5c46-89e0-f45c4324e37c')  -- F1429 Amul kool elaichi 180ml
   );
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 145 THEN
    RAISE EXCEPTION 'food_database_weight_unit: expected 145 ml rows, updated %', n;
  END IF;
END
$do$;

-- Rollback (inline, run by hand; nothing else depends on the column, and the CHECK goes with it):
-- ALTER TABLE public.food_database DROP COLUMN weight_unit;
