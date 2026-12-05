# names: Engine Connection create_engine create_all
"""Engines and connections: a URL names the engine (SQLAlchemy's:
`sqlite:///database.db`, `sqlite://` in memory, `postgresql://...`), which
gives its dialect and its driver."""

from value import Value, SqlText
from dialect import Dialect, dialect_named
from driver import Driver, Rows, DbError
from sqlite import sqlite_driver
from schema import Table
from query import Compiled, create_table, create_indexes

@clone
class Engine:
    """A database: its URL, dialect and driver.

    url: the URL.
    dialect: the engine's SQL.
    driver: the engine's driver.
    target: what the driver opens (a SQLite file's path).
    """
    url: str
    dialect: Dialect
    driver: Driver
    target: str

    def connect(self) -> Connection throws DbError:
        """A new connection.

        returns: it.
        throws DbError: the engine refuses.
        """
        var o = self.driver.open(self.target)
        if o[1] != "":
            raise DbError(o[1])
        return Connection(self.clone(), o[0])

class Connection:
    """A connection.

    engine: its engine.
    handle: the driver's handle.
    in_tx: whether a transaction is open.
    """
    engine: Engine
    handle: int
    in_tx: bool = false

    def run(var self, sql: str, params: list[Value]) -> Rows throws DbError:
        """Run SQL.

        sql: the SQL.
        params: its parameters.
        returns: the outcome.
        throws DbError: the engine's error.
        """
        var r = self.engine.driver.run(self.handle, sql, params)
        if r.error != "":
            raise DbError(r.error, sql.trim())
        return r

    def execute(var self, c: Compiled) -> Rows throws DbError:
        """Run a compiled statement.

        c: the statement.
        returns: the outcome.
        throws DbError: the engine's error.
        """
        return self.run(c.sql, c.params)

    def begin(var self) throws DbError:
        """Open a transaction (unless one is open).

        throws DbError: the engine's error.
        """
        if not self.in_tx:
            self.run("BEGIN", [])
            self.in_tx = true

    def commit(var self) throws DbError:
        """Commit the open transaction.

        throws DbError: the engine's error.
        """
        if self.in_tx:
            self.in_tx = false
            self.run("COMMIT", [])

    def rollback(var self) throws DbError:
        """Roll the open transaction back.

        throws DbError: the engine's error.
        """
        if self.in_tx:
            self.in_tx = false
            self.run("ROLLBACK", [])

    def close(var self):
        """Close the connection (an open transaction rolled back)."""
        if self.handle != 0:
            if self.in_tx:
                self.engine.driver.run(self.handle, "ROLLBACK", [])
                self.in_tx = false
            self.engine.driver.close(self.handle)
            self.handle = 0

def create_engine(url: str) -> Engine throws ValueError:
    """An engine from its URL (`sqlite:///database.db`, `sqlite://`,
    `sqlite:////abs/path.db`).

    url: the URL.
    returns: the engine.
    throws ValueError: a URL no driver serves.
    """
    var colon = url.find("://")
    if colon < 0:
        raise ValueError(f"a database URL is `engine://...`, not `{url}`")
    var scheme = url.byte_slice(0, colon)
    var plus = scheme.find("+")
    var name = scheme.byte_slice(0, plus) if plus >= 0 else scheme
    var rest = url.byte_slice(colon + 3, url.byte_len())
    var d = dialect_named(name)
    if name == "sqlite":
        var path = rest
        if path.starts_with("/"):
            path = path.byte_slice(1, path.byte_len())
        return Engine(url, d, sqlite_driver(), path if path != "" else ":memory:")
    raise ValueError(f"no driver for {name} yet: patsql writes its SQL ({name} dialect) but runs SQLite only")

def table_exists(c: var Connection, name: str) -> bool throws DbError:
    """Whether a table exists.

    c: the connection.
    name: the table.
    returns: it.
    throws DbError: TODO
    """
    if c.engine.dialect.name == "sqlite":
        return len(c.run("SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?", [SqlText(name)]).rows) > 0
    var p = c.engine.dialect.placeholder(1)
    return len(c.run("SELECT table_name FROM information_schema.tables WHERE table_name = " + p, [SqlText(name)]).rows) > 0

def create_all(e: Engine, tables: list[Table]) throws DbError:
    """Create the tables that do not exist yet, with their indexes
    (SQLModel's `metadata.create_all`).

    e: the engine.
    tables: the tables.
    throws DbError: the engine's error.
    """
    var c = e.connect()
    for t in tables:
        if not table_exists(c, t.name):
            c.run(create_table(t, e.dialect), [])
            for ix in create_indexes(t, e.dialect):
                c.run(ix, [])
    c.close()
