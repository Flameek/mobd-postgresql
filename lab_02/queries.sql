SET search_path = marketplace, pg_catalog;
\echo 1. Объём демоданных во всех десяти таблицах
SELECT 'buyers' AS таблица, count(*) AS количество FROM buyers
UNION ALL SELECT 'sellers', count(*) FROM sellers
UNION ALL SELECT 'categories', count(*) FROM categories
UNION ALL SELECT 'products', count(*) FROM products
UNION ALL SELECT 'inventory', count(*) FROM inventory
UNION ALL SELECT 'orders', count(*) FROM orders
UNION ALL SELECT 'order_items', count(*) FROM order_items
UNION ALL SELECT 'payments', count(*) FROM payments
UNION ALL SELECT 'shipments', count(*) FROM shipments
UNION ALL SELECT 'reviews', count(*) FROM reviews;

\echo 2. Уникальные пары «категория и тип товара» с псевдонимами
SELECT DISTINCT category_id AS категория, split_part(title, ' №', 1) AS тип
FROM products
ORDER BY категория, тип;

\echo 3. Составной фильтр AND и OR, диапазон BETWEEN и множество IN
SELECT id, category_id, title, price
FROM products
WHERE is_active
  AND (price BETWEEN 1000 AND 1200 OR category_id IN (6, 8))
ORDER BY id LIMIT 8;

\echo 4. Поиск начала названия через ILIKE
SELECT id, title FROM products
WHERE title COLLATE "und-x-icu" ILIKE 'смартфон nfc%'
ORDER BY id LIMIT 8;

\echo 5. Отзывы с отсутствующим текстом через IS NULL
SELECT buyer_id, product_id, score FROM reviews
WHERE body IS NULL
ORDER BY buyer_id, product_id LIMIT 8;

\echo 6. Вторая страница: цена по убыванию, ID по возрастанию
SELECT id, title, price FROM products
ORDER BY price DESC, id ASC
LIMIT 8 OFFSET 8;

\echo 7. Ценовой фильтр внутри категории для эксперимента №6
SELECT id, title, price FROM products
WHERE category_id = 6 AND price BETWEEN 1000 AND 1200
ORDER BY price DESC, id;
