import uuid
from dataclasses import replace

import asyncio

import pytest
import httpx
from sqlalchemy import create_engine, select
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.database import Base, get_db
from app import models
from app import main as main_module
app = main_module.app


class ApiTestClient:
    def request(self, method, path, **kwargs):
        async def send():
            transport = httpx.ASGITransport(app=app)
            async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
                return await client.request(method, path, **kwargs)
        return asyncio.run(send())

    def get(self, path, **kwargs):
        return self.request("GET", path, **kwargs)

    def post(self, path, **kwargs):
        return self.request("POST", path, **kwargs)


@pytest.fixture
def client(tmp_path, monkeypatch):
    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    Base.metadata.create_all(engine)
    factory = sessionmaker(bind=engine, expire_on_commit=False)

    async def override_db():
        with factory() as session:
            yield session

    app.dependency_overrides[get_db] = override_db
    monkeypatch.setattr(main_module, "settings", replace(
        main_module.settings,
        token_secret="test-secret-value-that-is-longer-than-32-chars",
        bootstrap_code="owner-bootstrap-code",
        image_root=tmp_path / "images",
    ))
    main_module.login_attempts.clear()
    yield ApiTestClient(), factory
    app.dependency_overrides.clear()
    Base.metadata.drop_all(engine)
    engine.dispose()


def owner_and_store(client):
    response = client.post("/auth/register", json={
        "email": "owner@example.com", "password": "long-secure-password",
        "bootstrap_code": "owner-bootstrap-code",
    })
    assert response.status_code == 201, response.text
    session = response.json()
    auth = {"Authorization": f"Bearer {session['access_token']}"}
    store = client.get("/stores", headers=auth).json()[0]
    return auth, store["store_id"]


def op(store_id, entity, kind, payload, *, base=0, operation_id=None, client_id=None):
    return {
        "id": operation_id or str(uuid.uuid4()), "store_id": store_id,
        "entity_type": entity, "entity_id": "device-1",
        "operation_type": kind, "base_version": base, "payload": payload,
        **({"client_id": client_id} if client_id is not None else {}),
    }


def test_auth_uses_password_hash_and_rotates_refresh_token(client):
    api, factory = client
    _, store_id = owner_and_store(api)
    with factory() as db:
        user = db.scalar(select(models.User))
        assert user.password_hash != "long-secure-password"
        assert "pbkdf2_sha256" in user.password_hash
    wrong = api.post("/auth/login", json={"email": "owner@example.com", "password": "wrong-password"})
    assert wrong.status_code == 401
    signed_in = api.post("/auth/login", json={"email": "owner@example.com", "password": "long-secure-password"}).json()
    refreshed = api.post("/auth/refresh", json={"refresh_token": signed_in["refresh_token"]})
    assert refreshed.status_code == 200
    assert refreshed.json()["refresh_token"] != signed_in["refresh_token"]
    assert api.get("/stores", headers={"Authorization": f"Bearer {refreshed.json()['access_token']}"}).json()[0]["store_id"] == store_id


def test_sync_is_idempotent_and_merges_independent_fields(client):
    api, _ = client
    auth, store_id = owner_and_store(api)
    created = op(store_id, "device", "create", {
        "internal_code": "PH-0001",
        "data": {"brand": "Apple", "model": "13", "purchase_price_centimes": 100},
    }, operation_id="create-op")
    response = api.post("/sync/push", headers=auth, json={"operations": [created]})
    assert response.status_code == 200
    assert response.json()["results"][0]["version"] == 1
    replay = api.post("/sync/push", headers=auth, json={"operations": [created]}).json()
    assert replay["results"][0]["status"] == "accepted"
    assert replay["results"][0]["version"] == 1

    a = op(store_id, "device", "update", {"changes": {"purchase_price_centimes": 200}}, base=1)
    b = op(store_id, "device", "update", {"changes": {"inspections": [{"screen": "original"}]}}, base=1)
    result = api.post("/sync/push", headers=auth, json={"operations": [a, b]}).json()["results"]
    assert [item["status"] for item in result] == ["accepted", "accepted"]
    snapshot = api.get(f"/sync/pull?store_id={store_id}&cursor=0", headers=auth).json()["changes"][-1]["device"]
    assert snapshot["purchase_price_centimes"] == 200
    assert snapshot["inspections"] == [{"screen": "original"}]

    conflict = op(store_id, "device", "update", {"changes": {"purchase_price_centimes": 300}}, base=1)
    conflicted = api.post("/sync/push", headers=auth, json={"operations": [conflict]}).json()["results"][0]
    assert conflicted["status"] == "conflict"
    assert api.get(f"/sync/conflicts?store_id={store_id}", headers=auth).json()


def test_server_accepts_only_one_sale_and_persists_conflict(client):
    api, factory = client
    auth, store_id = owner_and_store(api)
    create = op(store_id, "device", "create", {"internal_code": "PH-0001", "data": {"brand": "Apple"}})
    assert api.post("/sync/push", headers=auth, json={"operations": [create]}).json()["results"][0]["status"] == "accepted"
    sale_one = op(store_id, "sale", "sell", {"sale_id": "sale-1", "actual_selling_price_centimes": 500}, operation_id="sale-op-1")
    sale_two = op(store_id, "sale", "sell", {"sale_id": "sale-2", "actual_selling_price_centimes": 600}, operation_id="sale-op-2")
    results = api.post("/sync/push", headers=auth, json={"operations": [sale_one, sale_two]}).json()["results"]
    assert [item["status"] for item in results] == ["accepted", "conflict"]
    with factory() as db:
        assert len(db.scalars(select(models.Sale)).all()) == 1
        assert len(db.scalars(select(models.Conflict)).all()) == 1


def test_store_membership_is_required_for_private_sync(client):
    api, _ = client
    auth, store_id = owner_and_store(api)
    unauth = api.get(f"/sync/pull?store_id={store_id}")
    assert unauth.status_code == 401
    assert api.get("/sync/pull?store_id=other-store", headers=auth).status_code == 403


def test_pull_contains_sales_reservations_expenses_and_activity(client):
    api, _ = client
    auth, store_id = owner_and_store(api)
    create = op(store_id, "device", "create", {
        "internal_code": "PH-TYPED", "data": {"brand": "Apple", "model": "15"},
    }, operation_id="typed-device-create")
    device_id = create["entity_id"]
    assert api.post("/sync/push", headers=auth, json={"operations": [create]}).json()["results"][0]["status"] == "accepted"
    reserve = op(store_id, "reservation", "reserve", {
        "reservation_id": "typed-reservation", "customer_name": "Customer", "notes": "hold",
    }, operation_id="typed-reserve")
    assert api.post("/sync/push", headers=auth, json={"operations": [reserve]}).json()["results"][0]["status"] == "accepted"
    cancel = op(store_id, "reservation", "cancelReservation", {
        "reservation_id": "typed-reservation",
    }, operation_id="typed-cancel")
    assert api.post("/sync/push", headers=auth, json={"operations": [cancel]}).json()["results"][0]["status"] == "accepted"
    expense = op(store_id, "expense", "create", {
        "expense_id": "typed-expense", "amount_centimes": 12500, "description": "Repair",
    }, operation_id="typed-expense-op")
    assert api.post("/sync/push", headers=auth, json={"operations": [expense]}).json()["results"][0]["status"] == "accepted"
    sale = op(store_id, "sale", "sell", {
        "sale_id": "typed-sale", "actual_selling_price_centimes": 240000, "notes": "cash",
    }, operation_id="typed-sale-op")
    assert api.post("/sync/push", headers=auth, json={"operations": [sale]}).json()["results"][0]["status"] == "accepted"
    page = api.get(f"/sync/pull?store_id={store_id}&cursor=0", headers=auth).json()
    latest = page["changes"][-1]
    assert latest["device"]["status"] == "sold"
    assert latest["sales"][0]["actual_selling_price_centimes"] == 240000
    assert latest["reservations"][0]["status"] == "cancelled"
    assert latest["expenses"][0]["amount_centimes"] == 12500
    assert latest["activity"]


def test_image_upload_replay_is_idempotent_and_pulled(client):
    api, _ = client
    auth, store_id = owner_and_store(api)
    create = op(store_id, "device", "create", {
        "internal_code": "PH-IMAGE", "data": {"brand": "Apple"},
    }, operation_id="image-device-create")
    device_id = create["entity_id"]
    api.post("/sync/push", headers=auth, json={"operations": [create]})
    headers = {**auth, "Content-Type": "image/png", "X-Operation-ID": "image-op-1",
               "X-Image-Primary": "true", "X-Image-Sort-Order": "0"}
    content = b"\x89PNG\r\n\x1a\nphonestock-test"
    first = api.post(f"/devices/{device_id}/images", headers=headers, content=content)
    second = api.post(f"/devices/{device_id}/images", headers=headers, content=content)
    assert first.status_code == second.status_code == 201
    assert first.json()["id"] == second.json()["id"]
    assert len(api.get(f"/devices/{device_id}/images", headers=auth).json()) == 1
    page = api.get(f"/sync/pull?store_id={store_id}&cursor=0", headers=auth).json()
    assert page["changes"][-1]["images"][0]["sha256"] == first.json()["sha256"]


def test_expense_versions_preserve_and_resolve_competing_edits(client):
    api, factory = client
    auth, store_id = owner_and_store(api)
    create = op(store_id, "device", "create", {
        "internal_code": "PH-EXP", "data": {"brand": "Apple"},
    }, operation_id="expense-device")
    device_id = create["entity_id"]
    api.post("/sync/push", headers=auth, json={"operations": [create]})
    create_expense = op(store_id, "expense", "create", {
        "expense_id": "exp-1", "amount_centimes": 1000, "description": "Part",
    }, operation_id="expense-create")
    api.post("/sync/push", headers=auth, json={"operations": [create_expense]})
    edit_a = op(store_id, "expense", "update", {
        "expense_id": "exp-1", "amount_centimes": 1200, "description": "Part A",
    }, base=1, operation_id="expense-edit-a")
    accepted = api.post("/sync/push", headers=auth, json={"operations": [edit_a]}).json()["results"][0]
    assert accepted["status"] == "accepted"
    edit_b = op(store_id, "expense", "update", {
        "expense_id": "exp-1", "amount_centimes": 1300, "description": "Part B",
    }, base=1, operation_id="expense-edit-b")
    conflicted = api.post("/sync/push", headers=auth, json={"operations": [edit_b]}).json()["results"][0]
    assert conflicted["status"] == "conflict"
    resolved = api.post(
        f"/sync/conflicts/{conflicted['conflict_id']}/resolve",
        headers=auth, json={"resolution": "apply_client"},
    )
    assert resolved.status_code == 200
    with factory() as db:
        row = db.get(models.Expense, "exp-1")
        assert row.amount_centimes == 1300
        assert row.version == 3


def test_two_members_merge_independent_edits_and_only_confirm_one_offline_sale(client):
    api, factory = client
    owner_auth, store_id = owner_and_store(api)
    invitation = api.post(
        f"/stores/{store_id}/invitations", headers=owner_auth,
        json={"email": "partner@example.com"},
    ).json()
    partner = api.post("/auth/register", json={
        "email": "partner@example.com", "password": "partner-secure-password",
        "invitation_token": invitation["token"],
    }).json()
    partner_auth = {"Authorization": f"Bearer {partner['access_token']}"}
    create = op(store_id, "device", "create", {
        "internal_code": "PH-TWO-CLIENT", "data": {
            "brand": "Apple", "model": "14", "purchase_price_centimes": 100000,
            "inspections": [{"id": "check-screen", "component": "screen", "condition": "original"}],
        },
    }, operation_id="two-client-create")
    api.post("/sync/push", headers=owner_auth, json={"operations": [create]})
    price = op(store_id, "device", "update", {
        "changes": {"purchase_price_centimes": 120000},
    }, base=1, operation_id="owner-price-edit")
    inspection = op(store_id, "device", "update", {
        "changes": {"inspections": [{"id": "check-camera", "component": "camera", "condition": "replaced"}]},
    }, base=1, operation_id="partner-inspection-edit")
    first = api.post("/sync/push", headers=owner_auth, json={"operations": [price]}).json()["results"][0]
    second = api.post("/sync/push", headers=partner_auth, json={"operations": [inspection]}).json()["results"][0]
    assert first["status"] == second["status"] == "accepted"
    snapshot = api.get(f"/sync/pull?store_id={store_id}&cursor=0", headers=partner_auth).json()["changes"][-1]["device"]
    assert snapshot["purchase_price_centimes"] == 120000
    assert snapshot["inspections"][0]["component"] == "camera"

    sale_a = op(store_id, "sale", "sell", {
        "sale_id": "two-client-sale-a", "actual_selling_price_centimes": 200000,
    }, operation_id="two-client-sale-op-a")
    sale_b = op(store_id, "sale", "sell", {
        "sale_id": "two-client-sale-b", "actual_selling_price_centimes": 210000,
    }, operation_id="two-client-sale-op-b")
    result_a = api.post("/sync/push", headers=owner_auth, json={"operations": [sale_a]}).json()["results"][0]
    result_b = api.post("/sync/push", headers=partner_auth, json={"operations": [sale_b]}).json()["results"][0]
    assert result_a["status"] == "accepted"
    assert result_b["status"] == "conflict"
    with factory() as db:
        assert len(db.scalars(select(models.Sale)).all()) == 1
        conflicts = db.scalars(select(models.Conflict)).all()
        assert len(conflicts) == 1
        assert conflicts[0].client_payload["sale_id"] == "two-client-sale-b"


def test_same_client_offline_edit_chain_rebases_but_other_client_conflicts(client):
    api, _ = client
    auth, store_id = owner_and_store(api)
    create = op(store_id, "device", "create", {
        "internal_code": "PH-CHAIN", "data": {"brand": "Apple", "purchase_price_centimes": 100},
    }, operation_id="chain-create", client_id="client-a")
    api.post("/sync/push", headers=auth, json={"operations": [create]})
    own_followup = op(store_id, "device", "update", {
        "changes": {"purchase_price_centimes": 120},
    }, base=0, operation_id="chain-update", client_id="client-a")
    result = api.post("/sync/push", headers=auth, json={"operations": [own_followup]}).json()["results"][0]
    assert result["status"] == "accepted"
    remote_conflict = op(store_id, "device", "update", {
        "changes": {"purchase_price_centimes": 130},
    }, base=0, operation_id="chain-remote-update", client_id="client-b")
    result = api.post("/sync/push", headers=auth, json={"operations": [remote_conflict]}).json()["results"][0]
    assert result["status"] == "conflict"
