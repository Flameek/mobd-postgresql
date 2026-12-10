SET search_path = marketplace, pg_catalog;

CREATE OR REPLACE VIEW category_catalog AS
SELECT c.id AS category_id, c.name AS category,
       count(p.id) AS product_count, round(avg(p.price), 2) AS average_price
FROM categories c LEFT JOIN products p ON p.category_id = c.id
GROUP BY c.id, c.name;

-- Выручка определяется по оплаченным заказам и исторической цене позиции.
CREATE OR REPLACE VIEW paid_sales AS
SELECT o.id AS order_id, o.created_at, p.seller_id, p.category_id,
       oi.product_id, oi.quantity, oi.quantity * oi.unit_price AS revenue
FROM orders o JOIN order_items oi ON oi.order_id = o.id
JOIN products p ON p.id = oi.product_id
WHERE o.status = 'paid';

CREATE OR REPLACE VIEW seller_revenue AS
SELECT s.id AS seller_id, s.name AS seller, count(DISTINCT ps.order_id) AS order_count,
       coalesce(sum(ps.revenue), 0) AS revenue
FROM sellers s LEFT JOIN paid_sales ps ON ps.seller_id = s.id
GROUP BY s.id, s.name;
