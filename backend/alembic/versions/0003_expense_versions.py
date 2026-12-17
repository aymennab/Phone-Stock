"""Add optimistic versions to expense records.

Revision ID: 0003
Revises: 0002
"""
from alembic import op
from sqlalchemy import Column, Integer, inspect

revision = "0003"
down_revision = "0002"
branch_labels = None
depends_on = None


def upgrade() -> None:
    columns = {column["name"] for column in inspect(op.get_bind()).get_columns("expenses")}
    if "version" not in columns:
        op.add_column("expenses", Column("version", Integer, nullable=False, server_default="1"))


def downgrade() -> None:
    columns = {column["name"] for column in inspect(op.get_bind()).get_columns("expenses")}
    if "version" in columns:
        op.drop_column("expenses", "version")
