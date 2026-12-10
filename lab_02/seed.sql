SET search_path = marketplace, pg_catalog;
SET TIME ZONE 'UTC';
BEGIN;
-- Перезапись демоданных. Скрипт выполняется после lab_01/schema.sql.
TRUNCATE buyers, sellers, categories, products, inventory, orders, order_items,
    payments, shipments, reviews RESTART IDENTITY CASCADE;

INSERT INTO buyers(name, email)
SELECT 'Покупатель ' || i, 'buyer' || i || '@example.test'
FROM generate_series(1, 1500) AS g(i) ORDER BY i;

INSERT INTO sellers(name, email)
SELECT 'Продавец ' || i, 'seller' || i || '@example.test'
FROM generate_series(1, 48) AS g(i) ORDER BY i;

INSERT INTO categories(name) VALUES ('Электроника'), ('Книги'), ('Одежда');
INSERT INTO categories(parent_id, name) VALUES
    (1, 'Смартфоны'), (1, 'Наушники'), (2, 'Учебники'),
    (2, 'Художественная литература'), (3, 'Куртки'), (3, 'Футболки'),
    (4, 'Смартфоны с NFC');

INSERT INTO products(seller_id, category_id, sku, title, price, is_active)
SELECT 1 + (i * 13 + i / 11) % 48, 4 + (i - 1) % 7, 'SKU-' || lpad(i::text, 5, '0'),
       (ARRAY['Смартфон', 'Наушники', 'Учебник', 'Роман', 'Куртка', 'Футболка', 'Смартфон NFC'])
         [1 + (i - 1) % 7] || ' №' || i,
       500 + ((i * 173) % 950) * 50,
       i % 23 <> 0 OR i = 1
FROM generate_series(1, 24000) AS g(i) ORDER BY i;

INSERT INTO orders(buyer_id, created_at, status)
SELECT 1 + (i - 1) % 1500,
       timestamptz '2026-01-01 09:00+00' + ((i - 1) % 90) * interval '1 day'
           + (i % 540) * interval '1 minute',
       CASE WHEN i % 11 = 0 THEN 'cancelled' WHEN i % 7 = 0 THEN 'pending' ELSE 'paid' END
FROM generate_series(1, 16000) AS g(i) ORDER BY i;

INSERT INTO order_items(order_id, product_id, quantity, unit_price)
SELECT o.id, p.id, (o.id + d.i + o.id / 29) % 4 + 1,
       round(p.price * (CASE WHEN o.id % 5 = 0 THEN 0.90 ELSE 1.00 END), 2)
FROM orders o
CROSS JOIN generate_series(0, 1) AS d(i)
JOIN products p ON p.id = 1 + ((o.id - 1) * 17 + d.i * 319) % 24000;

INSERT INTO inventory(product_id, quantity)
SELECT id, 10 + id % 120 FROM products ORDER BY id;

INSERT INTO payments(order_id, amount, paid_at)
SELECT o.id, sum(oi.quantity * oi.unit_price), o.created_at + interval '10 minute'
FROM orders o JOIN order_items oi ON oi.order_id = o.id
WHERE o.status = 'paid'
GROUP BY o.id;

INSERT INTO shipments(order_id, tracking_code, shipped_at)
SELECT order_id, 'DEMO-' || order_id, paid_at + interval '2 days'
FROM payments WHERE order_id % 4 <> 0;

INSERT INTO reviews(buyer_id, product_id, score, body, created_at)
SELECT DISTINCT ON (o.buyer_id, oi.product_id)
       o.buyer_id, oi.product_id, 1 + (o.id + oi.product_id) % 5,
       CASE WHEN o.id % 9 = 0 THEN NULL ELSE 'Учебный отзыв' END,
       s.shipped_at + interval '3 days'
FROM orders o JOIN shipments s ON s.order_id = o.id
JOIN order_items oi ON oi.order_id = o.id
WHERE o.id % 3 = 0
ORDER BY o.buyer_id, oi.product_id, s.shipped_at DESC, o.id DESC;

COMMIT;
ANALYZE;
