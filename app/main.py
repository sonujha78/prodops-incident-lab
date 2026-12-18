"""Order API."""
import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI, HTTPException, Request
from prometheus_client import Counter, make_asgi_app
from pydantic import BaseModel, Field

import store

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("api")
REQUESTS = Counter("http_requests_total", "HTTP requests", ["method", "status"])


@asynccontextmanager
async def lifespan(_app):
    store.init_db()
    yield


app = FastAPI(title="Order API", lifespan=lifespan)
app.mount("/metrics", make_asgi_app())


@app.middleware("http")
async def count_requests(request: Request, call_next):
    try:
        response = await call_next(request)
    except Exception:
        REQUESTS.labels(request.method, "500").inc()
        raise
    REQUESTS.labels(request.method, str(response.status_code)).inc()
    return response


class Order(BaseModel):
    item: str = Field(min_length=1, max_length=100)
    quantity: int = Field(gt=0, le=1000)


@app.get("/health")
def health():
    try:
        store.ping()
    except Exception as exc:
        log.error("health check failed: %s", exc)
        raise HTTPException(503, "dependency unavailable")
    return {"status": "ok"}


@app.post("/orders", status_code=201)
def create(order: Order):
    return {"id": store.create_order(order.item, order.quantity)}


@app.get("/orders/{order_id}")
def read(order_id: int):
    order = store.get_order(order_id)
    if not order:
        raise HTTPException(404, "order not found")
    return order


@app.get("/report")
def report():
    """Deliberately slow query: stands in for a heavy report that holds a database connection."""
    store.query("SELECT pg_sleep(0.5)")
    return {"status": "done"}
