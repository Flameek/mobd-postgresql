-- Сводка объектов и контрольных значений итоговой схемы.
SET search_path = marketplace, pg_catalog;

\echo 1. Версия PostgreSQL и объекты итоговой схемы
SELECT current_setting('server_version') AS server_version;

SELECT CASE c.relkind WHEN 'r' THEN 'table' WHEN 'v' THEN 'view' END AS object_type,
       count(*) AS object_count,
       string_agg(c.relname, ', ' ORDER BY c.relname)
           FILTER (WHERE c.relkind = 'v') AS view_names
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'marketplace' AND c.relkind IN ('r', 'v')
GROUP BY c.relkind ORDER BY object_type;

\echo 2. Согласованность оплаты по каждому заказу
WITH line_totals AS (
    SELECT order_id, sum(quantity * unit_price) AS amount
    FROM order_items GROUP BY order_id
)
SELECT count(*) FILTER (WHERE o.status = 'paid') AS paid_orders,
       count(p.order_id) AS payments,
       count(*) FILTER (
           WHERE (o.status = 'paid') <> (p.order_id IS NOT NULL)
              OR (p.order_id IS NOT NULL AND p.amount IS DISTINCT FROM t.amount)
       ) AS mismatches,
       sum(p.amount) AS paid_amount
FROM orders o
LEFT JOIN payments p ON p.order_id = o.id
LEFT JOIN line_totals t ON t.order_id = o.id;

\echo 3. Сверка рейтингов и остатков
WITH scores AS (
    SELECT product_id, count(*) AS review_count, sum(score) AS total_score
    FROM reviews GROUP BY product_id
)
SELECT count(*) AS products,
       count(*) FILTER (WHERE i.product_id IS NULL OR i.quantity < 0) AS stock_errors,
       count(*) FILTER (WHERE p.rating_count > 0) AS rated_products,
       sum(p.rating_count) AS cached_reviews,
       count(*) FILTER (
           WHERE p.rating_count <> coalesce(s.review_count, 0)
              OR p.rating_total <> coalesce(s.total_score, 0)
       ) AS rating_errors
FROM products p
LEFT JOIN inventory i ON i.product_id = p.id
LEFT JOIN scores s ON s.product_id = p.id;

\echo 4. Индексы аналитических запросов
SELECT indexname, am.amname AS method
FROM pg_indexes i
JOIN pg_class c ON c.relname = i.indexname AND c.relnamespace = 'marketplace'::regnamespace
JOIN pg_am am ON am.oid = c.relam
WHERE i.schemaname = 'marketplace'
  AND i.indexname IN ('products_category_price_idx', 'orders_buyer_date_idx', 'products_attributes_idx')
ORDER BY i.indexname;
