from __future__ import annotations

import base64
import hashlib
import hmac
import json
import secrets
import time
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Annotated, Any

from fastapi import Depends, FastAPI, HTTPException, Request, Response, WebSocket, WebSocketDisconnect
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel, Field
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from .database import SessionFactory, get_db
from .models import (
    ActivityLog, Conflict, Device, DeviceChange, DeviceImage, Expense, Invitation,
    Membership, RefreshSession, Reservation, Sale, Store, SyncOperation, User, utcnow,
)
from .settings import get_settings

app = FastAPI(title="PhoneStock Local Server", version="0.1.0")
settings = get_settings()
bearer = HTTPBearer(auto_error=False)
login_attempts: dict[str, list[float]] = {}
channels: dict[str, set[WebSocket]] = {}
DEVICE_FIELDS = {
    "brand", "model", "storage", "ram", "color", "category", "imei",
    "serial_number", "purchase_date", "purchase_price_centimes",
    "additional_expenses_centimes", "min_selling_price_centimes",
    "max_selling_price_centimes", "battery_health", "condition_notes",
    "inspections", "notes", "images",
}


def _aware(value):
    return value.replace(tzinfo=timezone.utc) if value.tzinfo is None else value


def _client_time(value: Any, fallback=None):
    if not value:
        return fallback or utcnow()
    try:
        parsed = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
        return _aware(parsed)
    except ValueError:
        raise HTTPException(422, "Invalid ISO timestamp")


def _matches_image_type(content_type: str, content: bytes) -> bool:
    if content_type == "image/jpeg":
        return content.startswith(b"\xff\xd8\xff")
    if content_type == "image/png":
        return content.startswith(b"\x89PNG\r\n\x1a\n")
    if content_type == "image/gif":
        return content.startswith((b"GIF87a", b"GIF89a"))
    if content_type == "image/webp":
        return len(content) >= 12 and content[:4] == b"RIFF" and content[8:12] == b"WEBP"
    return False


def _digest(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def _password_hash(password: str, salt: bytes | None = None) -> str:
    if not 10 <= len(password) <= 256:
        raise HTTPException(422, "Password must be 10 to 256 characters")
    salt = salt or secrets.token_bytes(16)
    key = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, 310_000)
    return f"pbkdf2_sha256$310000${salt.hex()}${key.hex()}"


def _password_matches(password: str, encoded: str) -> bool:
    try:
        scheme, iterations, salt, expected = encoded.split("$")
        actual = hashlib.pbkdf2_hmac("sha256", password.encode(), bytes.fromhex(salt), int(iterations)).hex()
        return scheme == "pbkdf2_sha256" and hmac.compare_digest(actual, expected)
    except (TypeError, ValueError):
        return False


def _b64(value: bytes) -> str:
    return base64.urlsafe_b64encode(value).rstrip(b"=").decode()


def _access_token(user_id: str) -> tuple[str, int]:
    if len(settings.token_secret) < 32:
        raise HTTPException(503, "Server TOKEN_SECRET must have at least 32 characters")
    expires = int(time.time()) + settings.access_token_minutes * 60
    header = _b64(b'{"alg":"HS256","typ":"JWT"}')
    payload = _b64(json.dumps({"sub": user_id, "iss": "phonestock", "exp": expires}, separators=(",", ":")).encode())
    body = f"{header}.{payload}"
    signature = _b64(hmac.new(settings.token_secret.encode(), body.encode(), hashlib.sha256).digest())
    return f"{body}.{signature}", expires


def _verify_access(token: str) -> str:
    try:
        header, payload, signature = token.split(".")
        body = f"{header}.{payload}"
        expected = _b64(hmac.new(settings.token_secret.encode(), body.encode(), hashlib.sha256).digest())
        claims = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
        if not hmac.compare_digest(signature, expected) or claims.get("iss") != "phonestock" or claims["exp"] <= int(time.time()):
            raise ValueError
        return str(claims["sub"])
    except Exception as exc:
        raise HTTPException(401, "Invalid or expired access token") from exc


def _tokens(db: Session, user: User) -> dict[str, Any]:
    access, expires = _access_token(user.id)
    refresh = secrets.token_urlsafe(48)
    db.add(RefreshSession(
        id=str(uuid.uuid4()), user_id=user.id, token_hash=_digest(refresh),
        expires_at=utcnow() + timedelta(days=settings.refresh_token_days),
    ))
    db.commit()
    return {
        "access_token": access, "refresh_token": refresh, "token_type": "bearer",
        "expires_at": expires, "user": {"id": user.id, "email": user.email},
    }


async def current_user(
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)],
    db: Annotated[Session, Depends(get_db)],
) -> User:
    if credentials is None:
        raise HTTPException(401, "Authentication required")
    user = db.get(User, _verify_access(credentials.credentials))
    if user is None or not user.active:
        raise HTTPException(401, "Account unavailable")
    return user


def _member(db: Session, user: User, store_id: str) -> None:
    if db.scalar(select(Membership.id).where(
        Membership.user_id == user.id, Membership.store_id == store_id,
    )) is None:
        raise HTTPException(403, "Store membership required")


def _valid_email(value: str) -> str:
    result = value.strip().lower()
    if len(result) > 320 or result.count("@") != 1 or "." not in result.rsplit("@", 1)[-1]:
        raise HTTPException(422, "Valid email required")
    return result


class AuthInput(BaseModel):
    email: str
    password: str = Field(min_length=1, max_length=256)
    bootstrap_code: str | None = None
    invitation_token: str | None = None


class RefreshInput(BaseModel):
    refresh_token: str = Field(min_length=32, max_length=256)


class StoreInput(BaseModel):
    name: str = Field(min_length=2, max_length=160)


class InvitationInput(BaseModel):
    email: str


class InvitationAcceptInput(BaseModel):
    token: str = Field(min_length=32, max_length=256)


class Operation(BaseModel):
    id: str
    store_id: str
    entity_type: str = Field(max_length=40)
    entity_id: str
    operation_type: str = Field(max_length=40)
    base_version: int = Field(default=0, ge=0)
    client_id: str | None = Field(default=None, max_length=36)
    payload: dict[str, Any]


class PushInput(BaseModel):
    operations: list[Operation] = Field(max_length=100)


class ResolveInput(BaseModel):
    resolution: str = Field(pattern="^(keep_server|apply_client)$")


def _snapshot(device: Device) -> dict[str, Any]:
    return {
        **(device.data or {}),
        "id": device.id, "store_id": device.store_id,
        "internal_code": device.internal_code, "status": device.status,
        "version": device.version, "updated_at": _aware(device.updated_at).isoformat(),
    }


def _record_change(
    db: Session,
    device: Device,
    user: User,
    fields: list[str],
    client_id: str | None = None,
) -> None:
    db.add(DeviceChange(
        store_id=device.store_id, device_id=device.id, version=device.version,
        changed_fields=fields, snapshot=_snapshot(device), actor_id=user.id,
        client_id=client_id,
    ))


def _related_snapshot(db: Session, device: Device) -> dict[str, Any]:
    """A device cursor carries its current typed business rows for local upserts."""
    return {
        "device": _snapshot(device),
        "sales": [{
            "id": row.id, "device_id": row.device_id,
            "operation_id": row.operation_id,
            "actual_selling_price_centimes": row.actual_price_centimes,
            "sold_at": _aware(row.sold_at).isoformat(), "sold_by": row.sold_by,
            "notes": row.data.get("notes"), "version": row.data.get("version", 1),
        } for row in db.scalars(select(Sale).where(Sale.device_id == device.id)).all()],
        "reservations": [{
            "id": row.id, "device_id": row.device_id,
            "customer_name": row.data.get("customer_name"),
            "reserved_at": _aware(row.created_at).isoformat(),
            "expires_at": row.data.get("expires_at"), "notes": row.data.get("notes"),
            "status": row.status, "created_by": row.created_by,
        } for row in db.scalars(select(Reservation).where(Reservation.device_id == device.id)).all()],
        "expenses": [{
            "id": row.id, "device_id": row.device_id,
            "amount_centimes": row.amount_centimes, "description": row.description,
            "version": row.version,
            "created_at": _aware(row.created_at).isoformat(),
        } for row in db.scalars(select(Expense).where(Expense.device_id == device.id)).all()],
        "images": [{
            "id": row.id, "device_id": row.device_id,
            "sha256": row.sha256, "size_bytes": row.size_bytes,
            "content_type": row.content_type, "is_primary": row.is_primary,
            "sort_order": row.sort_order, "download_path": f"/images/{row.id}",
        } for row in db.scalars(select(DeviceImage).where(DeviceImage.device_id == device.id).order_by(DeviceImage.sort_order, DeviceImage.created_at)).all()],
        "activity": [{
            "id": row.id, "store_id": row.store_id, "user_id": row.user_id,
            "entity_type": row.entity_type, "entity_id": row.entity_id,
            "event_type": row.event_type, "metadata": row.metadata_json,
            "created_at": _aware(row.created_at).isoformat(),
        } for row in db.scalars(select(ActivityLog).where(
            ActivityLog.entity_id == device.id,
        ).order_by(ActivityLog.created_at)).all()],
    }


def _make_conflict(db: Session, op: Operation, user: User, reason: str, snapshot):
    conflict_id = str(uuid.uuid4())
    db.add(SyncOperation(
        id=op.id, store_id=op.store_id, user_id=user.id,
        entity_type=op.entity_type, entity_id=op.entity_id,
        operation_type=op.operation_type, payload=op.model_dump(mode="json"),
        outcome="conflict", result={"reason": reason, "conflict_id": conflict_id, "server_snapshot": snapshot},
    ))
    db.add(Conflict(
        id=conflict_id, operation_id=op.id, store_id=op.store_id,
        device_id=op.entity_id, client_payload=op.payload,
        server_snapshot=snapshot, reason=reason,
    ))
    return {
        "operation_id": op.id, "status": "conflict", "conflict_id": conflict_id,
        "reason": reason, "server_snapshot": snapshot,
    }


def _apply(db: Session, op: Operation, user: User) -> dict[str, Any]:
    _member(db, user, op.store_id)
    prior = db.get(SyncOperation, op.id)
    if prior:
        if prior.store_id != op.store_id or prior.user_id != user.id:
            raise HTTPException(409, "Operation ID is already used")
        return {"operation_id": op.id, "status": prior.outcome, **(prior.result or {})}

    if op.entity_type == "device" and op.operation_type == "create":
        data = dict(op.payload.get("data") or {})
        code = str(op.payload.get("internal_code") or data.get("internal_code") or "").strip()
        if not code:
            raise HTTPException(422, "Device internal code required")
        previous = db.get(Device, op.entity_id)
        if previous:
            return _make_conflict(db, op, user, "device_id_exists", _snapshot(previous))
        device = Device(
            id=op.entity_id, store_id=op.store_id, internal_code=code,
            data=data, status="available", version=1,
        )
        db.add(device)
        db.flush()
        _record_change(db, device, user, list(data) + ["status"], op.client_id)
        result = {"status": "accepted", "version": device.version}
    elif op.entity_type == "device" and op.operation_type in {"update", "archive"}:
        device = db.scalar(select(Device).where(Device.id == op.entity_id).with_for_update())
        if device is None or device.store_id != op.store_id:
            raise HTTPException(404, "Device not found")
        changes = dict(op.payload.get("changes") or {})
        if set(changes) - DEVICE_FIELDS - {"status"}:
            raise HTTPException(422, "Unsupported device fields")
        if op.operation_type == "archive":
            changes = {"archived": True}
        requested_status = changes.get("status")
        if requested_status in {"reserved", "sold"}:
            return _make_conflict(db, op, user, "status_requires_reservation_or_sale_operation", _snapshot(device))
        since = db.scalars(select(DeviceChange).where(
            DeviceChange.device_id == device.id,
            DeviceChange.version > op.base_version,
        )).all()
        overlapping = {field for row in since for field in row.changed_fields}.intersection(changes)
        foreign_overlap = any(
            bool(set(row.changed_fields).intersection(changes)) and
            (op.client_id is None or row.client_id != op.client_id)
            for row in since
        )
        if overlapping and foreign_overlap:
            reason = "same_fields_changed:" + ",".join(sorted(overlapping))
            return _make_conflict(db, op, user, reason, _snapshot(device))
        device.data = {**(device.data or {}), **changes}
        if requested_status == "available":
            device.status = "available"
            active = db.scalars(select(Reservation).where(
                Reservation.device_id == device.id, Reservation.status == "active",
            )).all()
            for reservation in active:
                reservation.status = "cancelled"
        device.version += 1
        device.updated_at = utcnow()
        _record_change(db, device, user, list(changes), op.client_id)
        result = {
            "status": "accepted", "version": device.version,
            "merged": op.base_version < device.version - 1,
        }
    elif op.entity_type == "sale" and op.operation_type == "sell":
        device = db.scalar(select(Device).where(Device.id == op.entity_id).with_for_update())
        if device is None or device.store_id != op.store_id:
            raise HTTPException(404, "Device not found")
        if device.status not in {"available", "reserved"} or db.scalar(select(Sale.id).where(Sale.device_id == device.id)):
            return _make_conflict(db, op, user, "device_already_sold_or_unavailable", _snapshot(device))
        price = op.payload.get("actual_selling_price_centimes")
        if price is not None and (type(price) is not int or price < 0):
            raise HTTPException(422, "Sale price must be non-negative integer centimes")
        sale_id = str(op.payload.get("sale_id") or op.id)
        db.add(Sale(
            id=sale_id, store_id=op.store_id, device_id=device.id,
            operation_id=op.id, actual_price_centimes=price,
            data=op.payload, sold_by=user.id,
            sold_at=_client_time(op.payload.get("sold_at")),
        ))
        active_reservations = db.scalars(select(Reservation).where(
            Reservation.device_id == device.id, Reservation.status == "active",
        )).all()
        for reservation in active_reservations:
            reservation.status = "completed"
        device.status = "sold"
        device.version += 1
        device.updated_at = utcnow()
        _record_change(db, device, user, ["status"], op.client_id)
        result = {"status": "accepted", "sale_id": sale_id, "version": device.version}
    elif op.entity_type == "sale" and op.operation_type == "correctSale":
        sale_id = str(op.payload.get("sale_id") or "")
        sale = db.scalar(select(Sale).where(
            Sale.id == sale_id, Sale.store_id == op.store_id,
            Sale.device_id == op.entity_id,
        ).with_for_update())
        if sale is None:
            raise HTTPException(404, "Sale not found")
        base_version = int(op.payload.get("base_version", 0))
        current_version = int((sale.data or {}).get("version", 1))
        if base_version != current_version:
            return _make_conflict(
                db, op, user, "sale_changed_since_client_version",
                {"id": sale.id, "version": current_version,
                 "actual_selling_price_centimes": sale.actual_price_centimes,
                 "notes": (sale.data or {}).get("notes")},
            )
        price = op.payload.get("actual_selling_price_centimes")
        if price is not None and (type(price) is not int or price < 0):
            raise HTTPException(422, "Sale price must be non-negative integer centimes")
        sale.actual_price_centimes = price
        sale.data = {**(sale.data or {}), "notes": op.payload.get("notes")}
        device = db.get(Device, sale.device_id)
        if device is not None:
            device.version += 1
            device.updated_at = utcnow()
            _record_change(db, device, user, ["sales"], op.client_id)
        result = {"status": "accepted", "sale_id": sale.id,
                  "version": (sale.data.get("version", 1) + 1)}
        sale.data = {**sale.data, "version": result["version"]}
    elif op.entity_type == "expense" and op.operation_type in {"create", "update"}:
        device = db.scalar(select(Device).where(
            Device.id == op.entity_id, Device.store_id == op.store_id,
        ).with_for_update())
        if device is None:
            raise HTTPException(404, "Device not found")
        expense_id = str(op.payload.get("expense_id") or op.id)
        amount = op.payload.get("amount_centimes")
        description = str(op.payload.get("description") or "").strip()
        if type(amount) is not int or amount < 0 or not description or len(description) > 500:
            raise HTTPException(422, "Expense requires non-negative centimes and a description")
        expense = db.scalar(select(Expense).where(
            Expense.id == expense_id, Expense.store_id == op.store_id,
        ).with_for_update())
        if op.operation_type == "create":
            if expense is not None:
                return _make_conflict(db, op, user, "expense_id_exists", None)
            expense = Expense(
                id=expense_id, store_id=op.store_id, device_id=device.id,
                amount_centimes=amount, description=description, created_by=user.id,
            )
            db.add(expense)
        else:
            if expense is None or expense.device_id != device.id:
                raise HTTPException(404, "Expense not found")
            if op.base_version != expense.version:
                return _make_conflict(db, op, user, "expense_changed_since_client_version", {
                    "id": expense.id, "device_id": expense.device_id,
                    "amount_centimes": expense.amount_centimes,
                    "description": expense.description, "version": expense.version,
                })
            expense.amount_centimes = amount
            expense.description = description
            expense.version += 1
            expense.updated_at = utcnow()
        device.version += 1
        device.updated_at = utcnow()
        _record_change(db, device, user, ["expenses"], op.client_id)
        result = {"status": "accepted", "expense_id": expense_id, "version": device.version}
    elif op.entity_type == "reservation" and op.operation_type == "reserve":
        device = db.scalar(select(Device).where(Device.id == op.entity_id).with_for_update())
        if device is None or device.store_id != op.store_id:
            raise HTTPException(404, "Device not found")
        if device.status != "available":
            return _make_conflict(db, op, user, "device_not_available_for_reservation", _snapshot(device))
        reservation_id = str(op.payload.get("reservation_id") or op.id)
        db.add(Reservation(
            id=reservation_id, store_id=op.store_id, device_id=device.id,
            data=op.payload, status="active", created_by=user.id,
            created_at=_client_time(op.payload.get("reserved_at")),
        ))
        device.status = "reserved"
        device.version += 1
        _record_change(db, device, user, ["status"], op.client_id)
        result = {"status": "accepted", "reservation_id": reservation_id, "version": device.version}
    elif op.entity_type == "reservation" and op.operation_type == "update":
        reservation_id = str(op.payload.get("reservation_id") or "")
        reservation = db.scalar(select(Reservation).where(
            Reservation.id == reservation_id, Reservation.store_id == op.store_id,
        ).with_for_update())
        if reservation is None or reservation.status != "active":
            return _make_conflict(db, op, user, "reservation_not_editable", None)
        changes = dict(op.payload.get("changes") or {})
        base_version = op.base_version
        intervening = db.scalars(select(DeviceChange).where(
            DeviceChange.device_id == reservation.device_id,
            DeviceChange.version > base_version,
        )).all()
        if any(
            ("reservations" in row.changed_fields or "status" in row.changed_fields)
            and (op.client_id is None or row.client_id != op.client_id)
            for row in intervening
        ):
            device = db.get(Device, reservation.device_id)
            return _make_conflict(db, op, user, "reservation_changed_since_client_version",
                                  _snapshot(device) if device else None)
        reservation.data = {**(reservation.data or {}), **changes}
        device = db.get(Device, reservation.device_id)
        if device is not None:
            device.version += 1
            device.updated_at = utcnow()
            _record_change(db, device, user, ["reservations"], op.client_id)
        result = {"status": "accepted", "reservation_id": reservation.id}
    elif op.entity_type == "reservation" and op.operation_type == "cancelReservation":
        reservation_id = str(op.payload.get("reservation_id") or "")
        reservation = db.scalar(select(Reservation).where(
            Reservation.id == reservation_id, Reservation.store_id == op.store_id,
        ).with_for_update())
        if reservation is None or reservation.status != "active":
            return _make_conflict(db, op, user, "reservation_already_closed", None)
        requested_status = op.payload.get("status", "cancelled")
        if requested_status not in {"cancelled", "completed"}:
            raise HTTPException(422, "Reservation status cannot be set by this operation")
        reservation.status = requested_status
        device = db.scalar(select(Device).where(Device.id == reservation.device_id).with_for_update())
        if device is not None and device.status == "reserved":
            device.status = "available"
            device.version += 1
            device.updated_at = utcnow()
            _record_change(db, device, user, ["status"], op.client_id)
        result = {"status": "accepted", "reservation_id": reservation.id}
    else:
        raise HTTPException(422, "Unsupported operation")
    db.add(SyncOperation(
        id=op.id, store_id=op.store_id, user_id=user.id,
        entity_type=op.entity_type, entity_id=op.entity_id,
        operation_type=op.operation_type, payload=op.model_dump(mode="json"),
        outcome="accepted", result=result,
    ))
    db.add(ActivityLog(
        id=str(uuid.uuid4()), store_id=op.store_id, user_id=user.id,
        entity_type=op.entity_type, entity_id=op.entity_id,
        event_type=op.operation_type, metadata_json={"operation_id": op.id},
    ))
    db.flush()
    return {"operation_id": op.id, **result}


@app.get("/health")
async def health(db: Annotated[Session, Depends(get_db)]):
    db.execute(select(1))
    return {"status": "ok", "service": "phonestock-local-server"}


@app.post("/auth/register", status_code=201)
async def register(body: AuthInput, db: Annotated[Session, Depends(get_db)]):
    email = _valid_email(body.email)
    if db.scalar(select(User.id).where(func.lower(User.email) == email)):
        raise HTTPException(409, "Email already registered")
    password = body.password
    if not 10 <= len(password) <= 256:
        raise HTTPException(422, "Password must be 10 to 256 characters")
    user = User(
        id=str(uuid.uuid4()), email=email,
        password_hash=_password_hash(password),
    )
    db.add(user)
    db.flush()
    member_count = db.scalar(select(func.count()).select_from(Membership)) or 0
    if member_count == 0:
        if not settings.bootstrap_code or not body.bootstrap_code or not hmac.compare_digest(body.bootstrap_code, settings.bootstrap_code):
            db.rollback()
            raise HTTPException(403, "First account requires the bootstrap code")
        store = Store(id=str(uuid.uuid4()), name="PhoneStock")
        db.add(store)
        db.flush()
        db.add(Membership(id=str(uuid.uuid4()), store_id=store.id, user_id=user.id, role="partner"))
    else:
        if not body.invitation_token:
            db.rollback()
            raise HTTPException(403, "A store invitation is required")
        invite = db.scalar(select(Invitation).where(
            Invitation.token_hash == _digest(body.invitation_token),
        ).with_for_update())
        if invite is None or invite.accepted_at is not None or _aware(invite.expires_at) <= utcnow() or invite.email != email:
            db.rollback()
            raise HTTPException(403, "Invitation invalid or email mismatch")
        invite.accepted_at = utcnow()
        db.add(Membership(id=str(uuid.uuid4()), store_id=invite.store_id, user_id=user.id, role="partner"))
    return _tokens(db, user)


@app.post("/auth/login")
async def login(body: AuthInput, request: Request, db: Annotated[Session, Depends(get_db)]):
    ip = request.client.host if request.client else "unknown"
    now = time.monotonic()
    attempts = [stamp for stamp in login_attempts.get(ip, []) if now - stamp < 60]
    if len(attempts) >= 12:
        raise HTTPException(429, "Too many login attempts")
    attempts.append(now)
    login_attempts[ip] = attempts
    user = db.scalar(select(User).where(func.lower(User.email) == _valid_email(body.email)))
    if user is None or not user.active or not _password_matches(body.password, user.password_hash):
        raise HTTPException(401, "Email or password is incorrect")
    return _tokens(db, user)


@app.post("/auth/refresh")
async def refresh(body: RefreshInput, db: Annotated[Session, Depends(get_db)]):
    row = db.scalar(select(RefreshSession).where(
        RefreshSession.token_hash == _digest(body.refresh_token),
    ).with_for_update())
    if row is None or row.revoked_at is not None or _aware(row.expires_at) <= utcnow():
        raise HTTPException(401, "Refresh token invalid or expired")
    user = db.get(User, row.user_id)
    if user is None or not user.active:
        raise HTTPException(401, "Account unavailable")
    row.revoked_at = utcnow()
    return _tokens(db, user)


@app.post("/auth/logout", status_code=204)
async def logout(body: RefreshInput, user: Annotated[User, Depends(current_user)], db: Annotated[Session, Depends(get_db)]):
    row = db.scalar(select(RefreshSession).where(
        RefreshSession.user_id == user.id,
        RefreshSession.token_hash == _digest(body.refresh_token),
    ))
    if row is not None:
        row.revoked_at = utcnow()
        db.commit()
    return Response(status_code=204)


@app.get("/auth/me")
async def me(user: Annotated[User, Depends(current_user)]):
    return {"id": user.id, "email": user.email}


@app.get("/stores")
async def stores(user: Annotated[User, Depends(current_user)], db: Annotated[Session, Depends(get_db)]):
    rows = db.execute(
        select(Store, Membership.role).join(Membership).where(Membership.user_id == user.id),
    ).all()
    return [{"store_id": store.id, "name": store.name, "role": role} for store, role in rows]


@app.post("/stores", status_code=201)
async def create_store(body: StoreInput, user: Annotated[User, Depends(current_user)], db: Annotated[Session, Depends(get_db)]):
    store = Store(id=str(uuid.uuid4()), name=body.name.strip())
    db.add(store)
    db.flush()
    db.add(Membership(id=str(uuid.uuid4()), store_id=store.id, user_id=user.id, role="partner"))
    db.add(ActivityLog(
        id=str(uuid.uuid4()), store_id=store.id, user_id=user.id,
        entity_type="store", entity_id=store.id, event_type="store_created",
        metadata_json={},
    ))
    db.commit()
    return {"store_id": store.id, "name": store.name}


@app.post("/stores/{store_id}/invitations", status_code=201)
async def invite(store_id: str, body: InvitationInput, user: Annotated[User, Depends(current_user)], db: Annotated[Session, Depends(get_db)]):
    _member(db, user, store_id)
    email = _valid_email(body.email)
    token = secrets.token_urlsafe(36)
    expiry = utcnow() + timedelta(days=7)
    db.add(Invitation(
        id=str(uuid.uuid4()), store_id=store_id, email=email,
        token_hash=_digest(token), expires_at=expiry,
    ))
    db.commit()
    return {"token": token, "email": email, "expires_at": expiry.isoformat()}


@app.post("/stores/invitations/accept")
async def accept_invitation(body: InvitationAcceptInput, user: Annotated[User, Depends(current_user)], db: Annotated[Session, Depends(get_db)]):
    invite = db.scalar(select(Invitation).where(
        Invitation.token_hash == _digest(body.token.strip()),
    ).with_for_update())
    if invite is None or invite.accepted_at is not None or _aware(invite.expires_at) <= utcnow() or invite.email != user.email.lower():
        raise HTTPException(403, "Invitation invalid, expired, or email mismatch")
    invite.accepted_at = utcnow()
    db.add(Membership(id=str(uuid.uuid4()), store_id=invite.store_id, user_id=user.id, role="partner"))
    db.add(ActivityLog(
        id=str(uuid.uuid4()), store_id=invite.store_id, user_id=user.id,
        entity_type="store", entity_id=invite.store_id,
        event_type="partner_joined", metadata_json={},
    ))
    db.commit()
    return {"store_id": invite.store_id}


async def _broadcast(store_id: str, message: dict[str, str]) -> None:
    stale = set()
    for socket in channels.get(store_id, set()):
        try:
            await socket.send_json(message)
        except Exception:
            stale.add(socket)
    channels.get(store_id, set()).difference_update(stale)


@app.post("/sync/push")
async def push(body: PushInput, user: Annotated[User, Depends(current_user)], db: Annotated[Session, Depends(get_db)]):
    results = []
    for operation in body.operations:
        try:
            results.append(_apply(db, operation, user))
            db.commit()
            if results[-1].get("status") == "accepted":
                await _broadcast(operation.store_id, {"type": "changes_available"})
        except HTTPException as exc:
            db.rollback()
            results.append({
                "operation_id": operation.id, "status": "rejected",
                "error": exc.detail, "code": exc.status_code,
            })
        except IntegrityError:
            db.rollback()
            results.append({
                "operation_id": operation.id, "status": "conflict",
                "reason": "concurrent_unique_constraint",
            })
    return {"results": results}


@app.get("/sync/pull")
async def pull(
    store_id: str,
    user: Annotated[User, Depends(current_user)],
    cursor: int = 0,
    limit: int = 250,
    db: Session = Depends(get_db),
):
    _member(db, user, store_id)
    limit = min(max(limit, 1), 500)
    rows = db.scalars(select(DeviceChange).where(
        DeviceChange.store_id == store_id, DeviceChange.id > cursor,
    ).order_by(DeviceChange.id).limit(limit)).all()
    next_cursor = rows[-1].id if rows else cursor
    changes = []
    for row in rows:
        device = db.get(Device, row.device_id)
        related = _related_snapshot(db, device) if device is not None else {
            "device": row.snapshot, "sales": [], "reservations": [],
            "expenses": [], "images": [], "activity": [],
        }
        changes.append({
            "cursor": row.id, **related,
            "changed_fields": row.changed_fields, "actor_id": row.actor_id,
        })
    return {
        "changes": changes,
        "next_cursor": next_cursor, "has_more": len(rows) == limit,
    }


@app.get("/sync/conflicts")
async def conflicts(store_id: str, user: Annotated[User, Depends(current_user)], db: Annotated[Session, Depends(get_db)]):
    _member(db, user, store_id)
    rows = db.scalars(select(Conflict).where(
        Conflict.store_id == store_id, Conflict.status == "open",
    )).all()
    return [{
        "id": row.id, "operation_id": row.operation_id, "device_id": row.device_id,
        "client_payload": row.client_payload, "server_snapshot": row.server_snapshot,
        "reason": row.reason,
    } for row in rows]


@app.post("/sync/conflicts/{conflict_id}/resolve")
async def resolve(
    conflict_id: str,
    body: ResolveInput,
    user: Annotated[User, Depends(current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    conflict = db.scalar(select(Conflict).where(Conflict.id == conflict_id).with_for_update())
    if conflict is None:
        raise HTTPException(404, "Conflict not found")
    _member(db, user, conflict.store_id)
    operation = db.get(SyncOperation, conflict.operation_id)
    if operation is None or conflict.status != "open":
        raise HTTPException(409, "Conflict already resolved")
    if body.resolution == "apply_client":
        queued = operation.payload.get("payload", {})
        if operation.entity_type == "device" and operation.operation_type in {"update", "archive"}:
            device = db.get(Device, conflict.device_id)
            changes = queued.get("changes", {})
            if device is None:
                raise HTTPException(404, "Device not found")
            if changes.get("status") in {"sold", "reserved"}:
                raise HTTPException(409, "Sale and reservation state must use their transaction")
            device.data = {**(device.data or {}), **changes}
            device.version += 1
            device.updated_at = utcnow()
            _record_change(db, device, user, list(changes), operation.payload.get("client_id"))
            operation.result = {"status": "accepted", "version": device.version, "resolved": True}
        elif operation.entity_type == "expense" and operation.operation_type == "update":
            expense_id = str(queued.get("expense_id") or "")
            expense = db.scalar(select(Expense).where(
                Expense.id == expense_id, Expense.store_id == conflict.store_id,
                Expense.device_id == conflict.device_id,
            ).with_for_update())
            if expense is None:
                raise HTTPException(404, "Expense not found")
            amount = queued.get("amount_centimes")
            description = str(queued.get("description") or "").strip()
            if type(amount) is not int or amount < 0 or not description or len(description) > 500:
                raise HTTPException(422, "Invalid expense")
            expense.amount_centimes = amount
            expense.description = description
            expense.version += 1
            expense.updated_at = utcnow()
            device = db.get(Device, expense.device_id)
            if device is not None:
                device.version += 1
                device.updated_at = utcnow()
                _record_change(db, device, user, ["expenses"], operation.payload.get("client_id"))
            operation.result = {"status": "accepted", "version": expense.version, "resolved": True}
        else:
            raise HTTPException(409, "This operation cannot be forced; keep the server result")
        operation.outcome = "accepted"
    else:
        operation.outcome = "superseded_by_explicit_resolution"
        device = db.get(Device, conflict.device_id)
        if device is not None:
            _record_change(db, device, user, [], operation.payload.get("client_id"))
    conflict.status = body.resolution
    conflict.resolved_at = utcnow()
    db.add(ActivityLog(
        id=str(uuid.uuid4()), store_id=conflict.store_id, user_id=user.id,
        entity_type="device", entity_id=conflict.device_id,
        event_type="sync_conflict_resolved",
        metadata_json={"conflict_id": conflict.id, "resolution": body.resolution,
                       "operation_id": operation.id},
    ))
    db.commit()
    return {"status": "resolved", "resolution": body.resolution}


@app.post("/devices/{device_id}/images", status_code=201)
async def upload_image(
    device_id: str,
    request: Request,
    user: Annotated[User, Depends(current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    device = db.get(Device, device_id)
    if device is None:
        raise HTTPException(404, "Device not found")
    _member(db, user, device.store_id)
    content = await request.body()
    content_type = request.headers.get("content-type", "")
    if not content or len(content) > settings.max_image_bytes or not _matches_image_type(content_type, content):
        raise HTTPException(415, "Invalid image or image exceeds size limit")
    operation_id = request.headers.get("x-operation-id")
    if operation_id:
        existing = db.scalar(select(DeviceImage).where(DeviceImage.operation_id == operation_id))
        if existing is not None:
            if existing.device_id != device_id or existing.store_id != device.store_id:
                raise HTTPException(409, "Image operation ID already used")
            return {
                "id": existing.id, "sha256": existing.sha256,
                "size_bytes": existing.size_bytes,
                "download_path": f"/images/{existing.id}",
            }
    is_primary = request.headers.get("x-image-primary", "false").lower() == "true"
    try:
        sort_order = max(0, int(request.headers.get("x-image-sort-order", "0")))
    except ValueError as exc:
        raise HTTPException(422, "Image sort order must be an integer") from exc
    image_id = str(uuid.uuid4())
    relative = Path(device.store_id) / device_id / f"{image_id}.img"
    root = settings.image_root.resolve()
    target = (root / relative).resolve()
    if root not in target.parents:
        raise HTTPException(400, "Invalid image path")
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(content)
    digest = hashlib.sha256(content).hexdigest()
    if is_primary:
        db.query(DeviceImage).filter(DeviceImage.device_id == device_id).update({DeviceImage.is_primary: False})
    db.add(DeviceImage(
        id=image_id, store_id=device.store_id, device_id=device_id,
        relative_path=relative.as_posix(), sha256=digest, size_bytes=len(content),
        content_type=content_type, is_primary=is_primary, sort_order=sort_order,
        operation_id=operation_id,
    ))
    db.add(ActivityLog(
        id=str(uuid.uuid4()), store_id=device.store_id, user_id=user.id,
        entity_type="device", entity_id=device_id, event_type="image_added",
        metadata_json={"image_id": image_id, "sha256": digest},
    ))
    _record_change(db, device, user, ["images"], request.headers.get("x-client-id"))
    db.commit()
    await _broadcast(device.store_id, {"type": "changes_available"})
    return {"id": image_id, "sha256": digest, "size_bytes": len(content), "download_path": f"/images/{image_id}"}


@app.get("/devices/{device_id}/images")
async def list_images(device_id: str, user: Annotated[User, Depends(current_user)], db: Annotated[Session, Depends(get_db)]):
    device = db.get(Device, device_id)
    if device is None:
        raise HTTPException(404, "Device not found")
    _member(db, user, device.store_id)
    images = db.scalars(select(DeviceImage).where(
        DeviceImage.device_id == device_id,
    ).order_by(DeviceImage.sort_order, DeviceImage.created_at)).all()
    return [{
        "id": image.id, "device_id": image.device_id,
        "sha256": image.sha256, "size_bytes": image.size_bytes,
        "content_type": image.content_type, "is_primary": image.is_primary,
        "sort_order": image.sort_order, "download_path": f"/images/{image.id}",
    } for image in images]


@app.get("/images/{image_id}")
async def download_image(
    image_id: str,
    user: Annotated[User, Depends(current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    image = db.get(DeviceImage, image_id)
    if image is None:
        raise HTTPException(404, "Image not found")
    _member(db, user, image.store_id)
    root = settings.image_root.resolve()
    target = (root / image.relative_path).resolve()
    if root not in target.parents or not target.is_file():
        raise HTTPException(404, "Image file not found")
    return Response(
        target.read_bytes(), media_type=image.content_type,
        headers={"ETag": image.sha256, "Cache-Control": "private, max-age=86400"},
    )


@app.websocket("/ws/{store_id}")
async def updates(websocket: WebSocket, store_id: str, token: str):
    try:
        user_id = _verify_access(token)
        with SessionFactory() as db:
            membership = db.scalar(select(Membership.id).where(
                Membership.user_id == user_id, Membership.store_id == store_id,
            ))
        if membership is None:
            await websocket.close(code=4403)
            return
    except HTTPException:
        await websocket.close(code=4401)
        return
    await websocket.accept()
    await websocket.send_json({"type": "connected", "user_id": user_id})
    channels.setdefault(store_id, set()).add(websocket)
    try:
        while True:
            # The socket is only a hint to poll durable changes; sync correctness
            # never depends on continuous server availability.
            await websocket.receive_text()
    except WebSocketDisconnect:
        pass
    finally:
        channels.get(store_id, set()).discard(websocket)
