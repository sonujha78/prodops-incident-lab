"""PostgreSQL and Redis access."""
import os

import psycopg
import redis

DB_URL = os.getenv("DATABASE_URL", "postgresql://app:app@localhost:5432/orders")
REDIS_URL = os.getenv("REDIS_URL", "redis://localhost:6379/0")
QUEUE = "orders"

cache = redis.from_url(REDIS_URL, socket_connect_timeout=2)


def query(sql, params=()):
    # prepare_threshold=None: required for PgBouncer transaction pooling
    with psycopg.connect(DB_URL, connect_timeout=5, prepare_threshold=None) as conn:
        cur = conn.execute(sql, params)
        return cur.fetchone() if cur.description else None


def init_db():
    query("CREATE TABLE IF NOT EXISTS orders ("
          "id SERIAL PRIMARY KEY, item TEXT NOT NULL, "
          "quantity INT NOT NULL, status TEXT NOT NULL DEFAULT 'pending')")


def create_order(item, quantity):
    order_id = query("INSERT INTO orders (item, quantity) VALUES (%s, %s) RETURNING id",
                     (item, quantity))[0]
    cache.lpush(QUEUE, order_id)
    return order_id


def get_order(order_id):
    row = query("SELECT id, item, quantity, status FROM orders WHERE id = %s", (order_id,))
    return dict(zip(("id", "item", "quantity", "status"), row)) if row else None


def ping():
    query("SELECT 1")
    cache.ping()
