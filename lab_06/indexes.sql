SET search_path = marketplace, pg_catalog;
CREATE INDEX IF NOT EXISTS products_category_price_idx ON products (category_id, price DESC, id);
CREATE INDEX IF NOT EXISTS orders_buyer_date_idx ON orders (buyer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS products_attributes_idx ON products USING gin (attributes jsonb_path_ops);
