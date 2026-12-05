"""patsql on SQLite: engines, tables, sessions, statements run."""

from patsql.value import SqlInt, SqlText
from patsql.engine import create_engine, create_all
from patsql.schema import table_of
from patsql.session import Session, session_of
from patsql.expr import col
from patsql.query import select, select_count, compile_select
from patsql.driver import DbError

@clone
class Hero:
    """A hero.

    id: the key.
    name: the name.
    age: the age.
    secret_name: the secret name.
    """
    id: Option[int[primary_key=true]] = None
    name: str[index=true]
    age: Option[int[index=true]] = None
    secret_name: str

def test_sessions_store_and_find() throws ValueError, DbError:
    """Add, commit, get, select with a where, update, delete; a
    rollback undoes.

    throws ValueError: never.
    throws DbError: never.
    """
    var e = create_engine("sqlite://")
    var heroes = table_of(type_desc(Hero))
    var s = session_of(e)
    # an in-memory database is the connection's own: its tables made there
    var c = e.connect()
    c.close()
    s.run_sql(
        "CREATE TABLE hero (id INTEGER NOT NULL, name VARCHAR NOT NULL, age INTEGER, secret_name VARCHAR NOT NULL, PRIMARY KEY (id))",
    )
    var a = s.add(Hero(None, "Deadpond", None, "Dive Wilson"))
    var b = s.add(Hero(None, "Spider-Boy", Some(18), "Pedro Parqueador"))
    s.commit()
    assert a.id == Some(1) and b.id == Some(2)
    var found: Option[Hero] = s.get(2)
    assert found.unwrap().secret_name == "Pedro Parqueador"
    var adults: list[Hero] = s.exec(select(heroes).where(col("age").ge(18)))
    assert len(adults) == 1 and adults[0].name == "Spider-Boy"
    var renamed = b.clone()
    renamed.name = "Spider-Man"
    s.add(renamed)
    s.commit()
    var again: Option[Hero] = s.get(2)
    assert again.unwrap().name == "Spider-Man"
    s.delete(a)
    s.rollback()
    var kept: Option[Hero] = s.get(1)
    assert kept.is_some()
    s.delete(a)
    s.commit()
    var gone: Option[Hero] = s.get(1)
    assert gone.is_none()
    s.close()

def test_create_all_on_a_file() throws ValueError, DbError:
    """create_all makes the tables once; a second engine sees them.

    throws ValueError: never.
    throws DbError: never.
    """
    var e = create_engine("sqlite:///patsql_test.db")
    var heroes = table_of(type_desc(Hero))
    var c0 = e.connect()
    c0.run("DROP TABLE IF EXISTS hero", [])
    c0.close()
    create_all(e, [heroes.clone()])
    create_all(e, [heroes.clone()])
    var s = session_of(e)
    s.add(Hero(None, "Rusty-Man", None, "Tommy Sharp"))
    s.commit()
    s.close()
    var s2 = session_of(create_engine("sqlite:///patsql_test.db"))
    var all: list[Hero] = s2.exec(select(heroes))
    assert len(all) == 1 and all[0].age.is_none()
    s2.close()
