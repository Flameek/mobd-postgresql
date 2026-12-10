SET search_path = marketplace, pg_catalog;
SET TIME ZONE 'UTC';
\echo 1. INNER JOIN товаров, категорий и продавцов
SELECT p.id, p.title, c.name AS category, s.name AS seller
FROM products p
JOIN categories c ON c.id = p.category_id
JOIN sellers s ON s.id = p.seller_id
ORDER BY p.id LIMIT 6;

\echo 2. LEFT JOIN: товары без отзывов
SELECT p.id, p.title
FROM products p LEFT JOIN reviews r ON r.product_id = p.id
WHERE r.product_id IS NULL ORDER BY p.id LIMIT 6;

\echo 3. Товары и средняя цена в каждой категории
SELECT c.name, count(p.id) AS products, round(avg(p.price), 2) AS avg_price
FROM categories c LEFT JOIN products p ON p.category_id = c.id
GROUP BY c.id, c.name ORDER BY c.id;

\echo 4. HAVING: продавцы с выручкой выше 30000000
SELECT s.name, sum(ps.revenue) AS revenue
FROM sellers s JOIN paid_sales ps ON ps.seller_id = s.id
GROUP BY s.id, s.name HAVING sum(ps.revenue) > 30000000
ORDER BY revenue DESC, s.id LIMIT 6;

\echo 5. Скалярный подзапрос: товары дороже средней цены
SELECT id, title, price FROM products
WHERE price > (SELECT avg(price) FROM products)
ORDER BY id LIMIT 6;

\echo 6. IN с подзапросом: товары в дочерних категориях электроники
SELECT id, title FROM products
WHERE category_id IN (SELECT id FROM categories WHERE parent_id = 1)
ORDER BY id LIMIT 6;

\echo 7. Коррелированный EXISTS: товары с оценкой 5
SELECT p.id, p.title FROM products p
WHERE EXISTS (SELECT 1 FROM reviews r WHERE r.product_id = p.id AND r.score = 5)
ORDER BY p.id LIMIT 6;

\echo 8. CTE: самые крупные оплаченные заказы
WITH totals AS (
    SELECT order_id, sum(revenue) AS total FROM paid_sales GROUP BY order_id
)
SELECT order_id, total FROM totals
WHERE total > 250000 ORDER BY total DESC, order_id LIMIT 6;

\echo 9. Рекурсивный обход дерева категорий
WITH RECURSIVE tree AS (
    SELECT id, name, 0 AS depth, ARRAY[id] AS path
    FROM categories WHERE parent_id IS NULL
    UNION ALL
    SELECT c.id, c.name, t.depth + 1, t.path || c.id
    FROM categories c JOIN tree t ON c.parent_id = t.id
)
SELECT id, depth, repeat('  ', depth) || name AS category
FROM tree ORDER BY path;

\echo 10. Чтение аналитических представлений каталога и выручки
SELECT category, product_count, average_price FROM category_catalog ORDER BY category_id;
SELECT seller, order_count, revenue FROM seller_revenue
ORDER BY revenue DESC, seller_id LIMIT 6;

\echo 11. История заказов покупателя для эксперимента №6
SELECT id, created_at, status FROM orders
WHERE buyer_id = 37
  AND created_at >= timestamptz '2026-01-01 00:00+00'
  AND created_at < timestamptz '2026-04-01 00:00+00'
ORDER BY created_at DESC;
