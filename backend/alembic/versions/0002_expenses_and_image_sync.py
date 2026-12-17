"""Add typed expenses and retry-safe ordered image metadata.

Revision ID: 0002
Revises: 0001
"""
from alembic import op
from sqlalchemy import BigInteger, Column, DateTime, ForeignKey, Integer, String, inspect

from app.models import utcnow

revision = "0002"
down_revision = "0001"
branch_labels = None
depends_on = None


def upgrade() -> None:
    bind = op.get_bind()
    inspector = inspect(bind)
    tables = set(inspector.get_table_names())
    if "expenses" not in tables:
        op.create_table(
            "expenses",
            Column("id", String(36), primary_key=True),
            Column("store_id", String(36), ForeignKey("stores.id", ondelete="CASCADE"), nullable=False),
            Column("device_id", String(36), ForeignKey("devices.id", ondelete="CASCADE"), nullable=False),
            Column("amount_centimes", BigInteger, nullable=False),
            Column("description", String(500), nullable=False),
            Column("created_by", String(36), ForeignKey("users.id"), nullable=False),
            Column("created_at", DateTime(timezone=True), nullable=False, default=utcnow),
            Column("updated_at", DateTime(timezone=True), nullable=False, default=utcnow),
        )
        op.create_index("ix_expenses_store_id", "expenses", ["store_id"])
        op.create_index("ix_expenses_device_id", "expenses", ["device_id"])

    columns = {column["name"] for column in inspect(bind).get_columns("device_images")}
    if "sort_order" not in columns:
        op.add_column("device_images", Column("sort_order", Integer, nullable=False, server_default="0"))
    if "operation_id" not in columns:
        op.add_column("device_images", Column("operation_id", String(36), nullable=True))
    uniques = inspect(bind).get_unique_constraints("device_images")
    indexes = inspect(bind).get_indexes("device_images")
    has_operation_unique = any(
        unique.get("column_names") == ["operation_id"] for unique in uniques
    ) or any(
        index.get("column_names") == ["operation_id"] and index.get("unique")
        for index in indexes
    )
    if not has_operation_unique:
        op.create_index("uq_device_images_operation_id", "device_images", ["operation_id"], unique=True)


def downgrade() -> None:
    bind = op.get_bind()
    inspector = inspect(bind)
    indexes = {index["name"] for index in inspector.get_indexes("device_images")}
    if "uq_device_images_operation_id" in indexes:
        op.drop_index("uq_device_images_operation_id", table_name="device_images")
    columns = {column["name"] for column in inspect(bind).get_columns("device_images")}
    if "operation_id" in columns:
        op.drop_column("device_images", "operation_id")
    if "sort_order" in columns:
        op.drop_column("device_images", "sort_order")
    if "expenses" in inspect(bind).get_table_names():
        op.drop_index("ix_expenses_device_id", table_name="expenses")
        op.drop_index("ix_expenses_store_id", table_name="expenses")
        op.drop_table("expenses")
