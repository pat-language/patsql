"""The reference SQL for patsql's dialect tests: SQLAlchemy 2's (through
SQLModel's types, as patsql's models mirror SQLModel), for SQLite,
PostgreSQL (libpq's $n parameters) and MySQL (%s parameters).

usage: python tools/sqla_refs.py > tests/expected.json   (in a venv with sqlmodel)

Each case: {"sqlite": [sql, params], "postgresql": [...], "mysql": [...]};
SQL with its whitespace runs as one space.
"""
import json, re
import sqlalchemy as sa
from sqlalchemy.dialects import sqlite, postgresql, mysql
from sqlalchemy.dialects.sqlite import insert as sqlite_insert
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.dialects.mysql import insert as mysql_insert
from sqlalchemy.schema import CreateTable, CreateIndex, DropTable
from sqlmodel import Field, SQLModel, select, col

class Hero(SQLModel, table=True):
    id: int | None = Field(default=None, primary_key=True)
    name: str = Field(index=True)
    age: int | None = Field(default=None, index=True)
    secret_name: str

class Team(SQLModel, table=True):
    id: int | None = Field(default=None, primary_key=True)
    name: str = Field(max_length=50, unique=True)
    headquarters: str
    score: float = 0.0
    active: bool = True

DIALECTS = {
    "sqlite": sqlite.dialect(),
    "postgresql": postgresql.dialect(paramstyle="numeric_dollar"),
    "mysql": mysql.dialect(),
}
INSERTS = {"sqlite": sqlite_insert, "postgresql": pg_insert, "mysql": mysql_insert}
H = Hero.__table__
T = Team.__table__

def one(stmt, d):
    c = stmt.compile(dialect=d, compile_kwargs={"render_postcompile": True})
    sql = re.sub(r"\s+", " ", str(c)).strip()
    params = []
    if getattr(c, "positiontup", None):
        params = [c.params[k] for k in c.positiontup]
    return [sql, params]

def cases(name):
    out = {}
    for dn, d in DIALECTS.items():
        ins = INSERTS[dn]
        out[dn] = {
            "create_hero": one(CreateTable(H), d),
            "create_hero_indexes": [one(CreateIndex(i), d)[0] for i in sorted(H.indexes, key=lambda i: i.name)],
            "create_team": one(CreateTable(T), d),
            "drop_hero": one(DropTable(H), d),
            "insert_hero": one(sa.insert(H).values(name="Deadpond", age=None, secret_name="Dive Wilson"), d),
            "get_hero": one(select(Hero).where(Hero.id == 1), d),
            "page_heroes": one(select(Hero).offset(0).limit(100), d),
            "update_hero": one(sa.update(H).where(H.c.id == 1).values(name="Deadpuddle", age=30), d),
            "delete_hero": one(sa.delete(H).where(H.c.id == 1), d),
            "where_ops": one(select(Hero).where(col(Hero.age) >= 18, col(Hero.age) < 65, Hero.name != "x").order_by(col(Hero.age).desc(), Hero.name), d),
            "where_or_not": one(select(Hero).where(sa.or_(col(Hero.age).is_(None), sa.not_(Hero.name == "y"))), d),
            "where_in_like": one(select(Hero).where(col(Hero.id).in_([1, 2, 3]), col(Hero.name).like("Dead%")), d),
            "count_heroes": one(select(sa.func.count()).select_from(H), d),
            "upsert_team": one(
                ins(T).values(id=1, name="Preventers", headquarters="Sharp Tower", score=1.5, active=True).on_duplicate_key_update(name="Preventers", headquarters="Sharp Tower")
                if dn == "mysql" else
                ins(T).values(id=1, name="Preventers", headquarters="Sharp Tower", score=1.5, active=True).on_conflict_do_update(index_elements=["id"], set_={"name": "Preventers", "headquarters": "Sharp Tower"}),
                d),
        }
    return out

print(json.dumps(cases("all"), indent=1, default=str))
