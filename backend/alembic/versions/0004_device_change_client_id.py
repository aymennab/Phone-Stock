"""Track the client that originated a device change for safe offline rebasing.

Revision ID: 0004
Revises: 0003
"""
from alembic import op
from sqlalchemy import Column, String, inspect

revision = "0004"
down_revision = "0003"
branch_labels = None
depends_on = None


def upgrade() -> None:
    columns = {column["name"] for column in inspect(op.get_bind()).get_columns("device_changes")}
    if "client_id" not in columns:
        op.add_column("device_changes", Column("client_id", String(36), nullable=True))


def downgrade() -> None:
    columns = {column["name"] for column in inspect(op.get_bind()).get_columns("device_changes")}
    if "client_id" in columns:
        op.drop_column("device_changes", "client_id")
