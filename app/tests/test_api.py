from fastapi.testclient import TestClient

import main
import store

client = TestClient(main.app)


def test_health_ok(monkeypatch):
    monkeypatch.setattr(store, "ping", lambda: None)
    assert client.get("/health").status_code == 200


def test_health_fails_when_dependency_down(monkeypatch):
    def down():
        raise ConnectionError("db down")
    monkeypatch.setattr(store, "ping", down)
    assert client.get("/health").status_code == 503


def test_create_order(monkeypatch):
    monkeypatch.setattr(store, "create_order", lambda item, qty: 1)
    res = client.post("/orders", json={"item": "book", "quantity": 2})
    assert res.status_code == 201 and res.json() == {"id": 1}


def test_rejects_bad_quantity():
    assert client.post("/orders", json={"item": "book", "quantity": 0}).status_code == 422


def test_missing_order(monkeypatch):
    monkeypatch.setattr(store, "get_order", lambda _id: None)
    assert client.get("/orders/99").status_code == 404


def test_report(monkeypatch):
    monkeypatch.setattr(store, "query", lambda sql, params=(): None)
    assert client.get("/report").json() == {"status": "done"}
