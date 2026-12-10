SET search_path = marketplace, pg_catalog;
UPDATE products SET attributes =
    CASE category_id
        WHEN 4 THEN jsonb_build_object('storage_gb', 64 * (1 + id % 4), 'nfc', false)
        WHEN 5 THEN jsonb_build_object('wireless', id % 2 = 0, 'color', 'black')
        WHEN 6 THEN jsonb_build_object('pages', 120 + id % 350, 'language', 'ru')
        WHEN 7 THEN jsonb_build_object('pages', 180 + id % 400, 'cover', 'hard')
        WHEN 8 THEN jsonb_build_object('size', 'M', 'season', 'winter')
        WHEN 9 THEN jsonb_build_object('size', 'L', 'fabric', 'cotton')
        WHEN 10 THEN jsonb_build_object('storage_gb', 128, 'nfc', true)
        ELSE '{}'::jsonb
    END || CASE WHEN id % 997 = 0
           THEN '{"limited_edition": true}'::jsonb ELSE '{}'::jsonb END;
ANALYZE products;
ANALYZE orders;
