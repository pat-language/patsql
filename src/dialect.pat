# names: Dialect sqlite_dialect postgresql_dialect mysql_dialect dialect_named
"""SQL dialects: what differs between engines in the SQL patsql writes
(parameter placeholders, column types, autoincrement keys, LIMIT and
OFFSET, RETURNING, upserts), as data. The text otherwise is SQLAlchemy's
for the same statement."""

@clone
class Dialect:
    """An engine's SQL.

    name: "sqlite", "postgresql", "mysql".
    paramstyle: the placeholders: "qmark" (`?`), "numeric_dollar" (`$1`),
        "format" (`%s`).
    serial_pk: an integer primary key's type when the engine numbers it
        ("SERIAL"), "" for the integer type.
    autoincrement: what follows an integer primary key's NOT NULL
        ("AUTO_INCREMENT"), "".
    text_type: a string without a length ("VARCHAR", "VARCHAR(255)").
    bool_type: a boolean ("BOOLEAN", "BOOL").
    float_type: a float ("FLOAT").
    datetime_type: a datetime ("DATETIME", "TIMESTAMP WITHOUT TIME ZONE").
    limit_comma: LIMIT with an offset as `LIMIT offset, count`.
    returning: an insert returns its primary key with RETURNING.
    upsert: "on_conflict" (`ON CONFLICT (...) DO UPDATE SET`) or
        "on_duplicate_key" (`ON DUPLICATE KEY UPDATE`).
    """
    name: str
    paramstyle: str
    serial_pk: str
    autoincrement: str
    text_type: str
    bool_type: str
    float_type: str
    datetime_type: str
    limit_comma: bool
    returning: bool
    upsert: str

    def placeholder(self, n: int) -> str:
        """The n-th parameter's placeholder (from 1).

        n: its position.
        returns: it.
        """
        match self.paramstyle:
            case "numeric_dollar":
                return "$" + str(n)
            case "format":
                return "%s"
            case _:
                return "?"

def sqlite_dialect() -> Dialect:
    """SQLite's.

    returns: it.
    """
    return Dialect(
        "sqlite",
        "qmark",
        "",
        "",
        "VARCHAR",
        "BOOLEAN",
        "FLOAT",
        "DATETIME",
        false,
        false,
        "on_conflict",
    )

def postgresql_dialect() -> Dialect:
    """PostgreSQL's (libpq's `$n` parameters).

    returns: it.
    """
    return Dialect(
        "postgresql",
        "numeric_dollar",
        "SERIAL",
        "",
        "VARCHAR",
        "BOOLEAN",
        "FLOAT",
        "TIMESTAMP WITHOUT TIME ZONE",
        false,
        true,
        "on_conflict",
    )

def mysql_dialect() -> Dialect:
    """MySQL's and MariaDB's (`%s` parameters).

    returns: it.
    """
    return Dialect(
        "mysql",
        "format",
        "",
        "AUTO_INCREMENT",
        "VARCHAR(255)",
        "BOOL",
        "FLOAT",
        "DATETIME",
        true,
        false,
        "on_duplicate_key",
    )

def dialect_named(name: str) -> Dialect throws ValueError:
    """A dialect by its name.

    name: "sqlite", "postgresql" or "mysql" (also "mariadb").
    returns: it.
    throws ValueError: another name.
    """
    match name:
        case "sqlite":
            return sqlite_dialect()
        case "postgresql":
            return postgresql_dialect()
        case "mysql":
            return mysql_dialect()
        case "mariadb":
            return mysql_dialect()
        case _:
            raise ValueError(f"no SQL dialect {name} (sqlite, postgresql, mysql, mariadb)")
