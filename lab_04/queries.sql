SET search_path = marketplace, pg_catalog;
SET TIME ZONE 'UTC';

\echo 1. ROW_NUMBER, RANK, DENSE_RANK и одинаковые цены
SELECT category_id, id, price,
       row_number() OVER (PARTITION BY category_id ORDER BY price DESC, id) AS row_num,
       rank() OVER prices AS rank,
       dense_rank() OVER prices AS dense_rank
FROM products
WINDOW prices AS (PARTITION BY category_id ORDER BY price DESC)
ORDER BY category_id, price DESC, id LIMIT 12;

\echo 2. Три наиболее дорогих товара в каждой категории каталога
WITH ranked AS (
    SELECT id, category_id, title, price,
           row_number() OVER (PARTITION BY category_id ORDER BY price DESC, id) AS place
    FROM products
)
SELECT category_id, place, title, price FROM ranked WHERE place <= 3
ORDER BY category_id, place;

\echo 3. Нарастающий итог выручки по дням
WITH daily AS (
    SELECT created_at::date AS day, sum(revenue) AS revenue
    FROM paid_sales GROUP BY created_at::date
)
SELECT day, revenue, sum(revenue) OVER (ORDER BY day ROWS UNBOUNDED PRECEDING) AS running_total
FROM daily ORDER BY day LIMIT 8;

\echo 4. Доля продавца в выручке категории
WITH per_seller AS (
    SELECT category_id, seller_id, sum(revenue) AS revenue
    FROM paid_sales GROUP BY category_id, seller_id
)
SELECT category_id, seller_id, revenue,
       round(100 * revenue / NULLIF(sum(revenue) OVER (PARTITION BY category_id), 0), 2) AS share_pct
FROM per_seller ORDER BY category_id, revenue DESC, seller_id LIMIT 8;

\echo 5. LAG и LEAD: предыдущий и следующий дни, прирост к предыдущему
WITH daily AS (
    SELECT created_at::date AS day, sum(revenue) AS revenue
    FROM paid_sales GROUP BY created_at::date
)
SELECT day, revenue, lag(revenue) OVER dates AS previous_day,
       lead(revenue) OVER dates AS next_day, revenue - lag(revenue) OVER dates AS difference
FROM daily WINDOW dates AS (ORDER BY day)
ORDER BY day LIMIT 8;

\echo 6. GROUP BY и оконное среднее: один итог или детали рядом с итогом
SELECT category_id, round(avg(price), 2) AS avg_price
FROM products GROUP BY category_id ORDER BY category_id;
SELECT category_id, id, price, round(avg(price) OVER (PARTITION BY category_id), 2) AS avg_price
FROM products ORDER BY category_id, id LIMIT 8;
