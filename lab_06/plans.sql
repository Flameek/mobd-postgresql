\echo A. Фильтр по категории и цене с сортировкой
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, title, price FROM products
WHERE category_id = 6 AND price BETWEEN 1000 AND 1200
ORDER BY price DESC, id;

\echo B. История заказов покупателя за период
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, created_at, status FROM orders
WHERE buyer_id = 37
  AND created_at >= timestamptz '2026-01-01 00:00+00'
  AND created_at < timestamptz '2026-04-01 00:00+00'
ORDER BY created_at DESC;

\echo C. Поиск редкой характеристики через JSONB @>
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, title FROM products WHERE attributes @> '{"limited_edition": true}';
