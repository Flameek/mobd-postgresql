SET search_path = marketplace, pg_catalog;
SET TIME ZONE 'UTC';

\echo 1. COMMIT: две позиции созданы, остатки списаны
SELECT quantity AS stock1_before FROM inventory WHERE product_id = 1 \gset
SELECT quantity AS stock2_before FROM inventory WHERE product_id = 2 \gset
BEGIN;
SELECT place_order(1, ARRAY[1, 2]::bigint[], ARRAY[2, 1]) AS committed_order \gset
COMMIT;
SELECT o.id, o.status, oi.product_id, oi.quantity AS ordered,
       CASE oi.product_id WHEN 1 THEN :stock1_before ELSE :stock2_before END AS before_commit,
       i.quantity AS after_commit
FROM orders o JOIN order_items oi ON oi.order_id = o.id
JOIN inventory i ON i.product_id = oi.product_id
WHERE o.id = :committed_order ORDER BY oi.product_id;

\echo 2. Ошибка на второй позиции и ROLLBACK
SELECT count(*) AS orders_before FROM orders \gset
SELECT count(*) AS items_before FROM order_items \gset
SELECT sum(quantity) AS stock_before FROM inventory WHERE product_id IN (1, 2) \gset
\set ON_ERROR_STOP off
BEGIN;
SELECT place_order(1, ARRAY[1, 2]::bigint[], ARRAY[1, 999999]);
\set failure_state :SQLSTATE
ROLLBACK;
\set ON_ERROR_STOP on
SELECT :'failure_state' = 'P0001'
    AND (SELECT count(*) FROM orders) = :orders_before
    AND (SELECT count(*) FROM order_items) = :items_before
    AND (SELECT sum(quantity) FROM inventory WHERE product_id IN (1, 2)) = :stock_before
    AS verified \gset
\if :verified
SELECT :'failure_state' AS sqlstate, :orders_before AS orders_before,
       (SELECT count(*) FROM orders) AS orders_after, :items_before AS items_before,
       (SELECT count(*) FROM order_items) AS items_after, :stock_before AS stock_before,
       (SELECT sum(quantity) FROM inventory WHERE product_id IN (1, 2)) AS stock_after;
\else
DO $$ BEGIN RAISE EXCEPTION 'Проверка отката не пройдена'; END $$;
\endif

\echo 3. Сводная выручка продавца №1 за январь
SELECT seller_period_revenue(1, '2026-01-01+00', '2026-02-01+00') AS january_revenue;

\echo 4. Аудит записывает изменение цены, повтор той же цены пропускается
BEGIN;
UPDATE products SET price = price + 100 WHERE id = 1;
UPDATE products SET price = price WHERE id = 1;
SELECT product_id, old_price, new_price FROM price_audit WHERE product_id = 1
ORDER BY id DESC LIMIT 1;
ROLLBACK;

\echo 5. Средний рейтинг после вставки, изменения и удаления отзыва
BEGIN;
DELETE FROM reviews WHERE product_id = 1 AND buyer_id = 1;
SELECT rating_count AS count_before FROM products WHERE id = 1 \gset
INSERT INTO reviews (buyer_id, product_id, score, body) VALUES (1, 1, 5, 'Проверка триггера');
SELECT 'INSERT' AS operation, rating_count, rating FROM products WHERE id = 1;
UPDATE reviews SET score = 2 WHERE buyer_id = 1 AND product_id = 1;
SELECT 'UPDATE' AS operation, rating_count, rating FROM products WHERE id = 1;
DELETE FROM reviews WHERE buyer_id = 1 AND product_id = 1;
SELECT 'DELETE' AS operation, rating_count, rating, rating_count = :count_before AS restored
FROM products WHERE id = 1;
ROLLBACK;
