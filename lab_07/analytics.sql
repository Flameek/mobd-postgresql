SET search_path = marketplace, pg_catalog;
SET TIME ZONE 'UTC';

\echo 1. Сводка площадки по статусам заказов
SELECT o.status, count(DISTINCT o.id) AS orders, count(oi.product_id) AS lines,
       sum(oi.quantity * oi.unit_price) AS order_value
FROM orders o JOIN order_items oi ON oi.order_id = o.id
GROUP BY o.status ORDER BY o.status;

\echo 2. Лидеры по выручке в каждой категории каталога
WITH totals AS (
    SELECT category_id, seller_id, sum(revenue) AS revenue
    FROM paid_sales GROUP BY category_id, seller_id
), ranked AS (
    SELECT *, row_number() OVER (PARTITION BY category_id ORDER BY revenue DESC, seller_id) AS place
    FROM totals
)
SELECT c.name AS category, s.name AS seller, r.place, r.revenue
FROM ranked r JOIN categories c ON c.id = r.category_id
JOIN sellers s ON s.id = r.seller_id
WHERE r.place <= 2
ORDER BY c.id, r.place;

\echo 3. Лимитированные товары, участвовавшие хотя бы в одной оплаченной продаже
SELECT p.id, p.title, p.rating, p.attributes ->> 'limited_edition' AS limited
FROM products p
WHERE p.attributes @> '{"limited_edition": true}'
  AND EXISTS (SELECT 1 FROM paid_sales ps WHERE ps.product_id = p.id)
ORDER BY p.id LIMIT 8;

\echo 4. Сверка целостности и выручки
SELECT
    (SELECT count(*) FROM orders o
     WHERE NOT EXISTS (SELECT 1 FROM order_items oi WHERE oi.order_id = o.id)) AS empty_orders,
    (SELECT count(*) FROM inventory WHERE quantity < 0) AS negative_stock,
    (SELECT sum(amount) FROM payments) = (SELECT sum(revenue) FROM paid_sales) AS payments_match,
    NOT EXISTS (
        SELECT 1 FROM products p
        LEFT JOIN (SELECT product_id, round(avg(score), 2) AS rating
                   FROM reviews GROUP BY product_id) r ON r.product_id = p.id
        WHERE p.rating IS DISTINCT FROM r.rating
    ) AS ratings_match;
