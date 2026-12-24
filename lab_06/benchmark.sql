SET search_path = marketplace, pg_catalog;
\echo 1. Извлечение полей JSONB и поиск по @>
SELECT id, title, attributes -> 'storage_gb' AS storage_json,
       attributes ->> 'nfc' AS nfc_text
FROM products WHERE attributes @> '{"nfc": true}'
ORDER BY id LIMIT 6;

\echo 1b. Наличие ключа и его булево значение — разные условия
SELECT count(*) FILTER (WHERE attributes ? 'nfc') AS key_present,
       count(*) FILTER (WHERE attributes @> '{"nfc": true}') AS value_true,
       count(*) FILTER (WHERE attributes @> '{"nfc": false}') AS value_false
FROM products;

DROP INDEX IF EXISTS products_category_price_idx, orders_buyer_date_idx, products_attributes_idx;
ANALYZE products;
ANALYZE orders;

-- Первый прогон в каждой фазе прогревает данные. В отчёте используется второй.
\echo 1a. Прогрев до индексов
\ir plans.sql
\echo 2. Измерение до индексов
\ir plans.sql

\ir indexes.sql
\echo 2a. Прогрев после индексов
\ir plans.sql
\echo 3. Измерение после индексов
\ir plans.sql

\echo 4. Массовая вставка: 30000 одинаковых строк в каждую временную таблицу
CREATE TEMP TABLE benchmark_source AS
SELECT i AS id, 1 + i % 7 AS category_id, 100 + i % 1500 AS price,
       jsonb_build_object('limited_edition', i % 997 = 0, 'group', i % 80) AS attributes
FROM generate_series(1, 30000) AS g(i);
CREATE TEMP TABLE insert_plain (LIKE benchmark_source);
CREATE TEMP TABLE insert_indexed (LIKE benchmark_source);
CREATE INDEX ON insert_indexed (category_id, price DESC, id);
CREATE INDEX ON insert_indexed USING gin (attributes jsonb_path_ops);
\echo 5. Вставка без индексов
EXPLAIN (ANALYZE, BUFFERS) INSERT INTO insert_plain SELECT * FROM benchmark_source;
\echo 6. Вставка с B-tree и GIN
EXPLAIN (ANALYZE, BUFFERS) INSERT INTO insert_indexed SELECT * FROM benchmark_source;
SELECT (SELECT count(*) FROM insert_plain) AS no_indexes,
       (SELECT count(*) FROM insert_indexed) AS with_indexes;
