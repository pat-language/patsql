# patsql

A small universal SQL library for pat: SQL values, dialects, a query
builder, drivers, and SQLModel-like tables and sessions. It runs SQLite
today (the system's libsqlite3); its SQL is written for SQLite,
PostgreSQL and MySQL/MariaDB, the same as SQLAlchemy's for the same
statement (tests/test_dialects.pat against tools/sqla_refs.py's
references).

```
patsql/
  src/value.pat     Value: SqlNull, SqlInt, SqlFloat, SqlText, SqlBool, SqlBlob
  src/dialect.pat   Dialect: what differs in the SQL (placeholders, types,
                    autoincrement, LIMIT/OFFSET, RETURNING, upserts)
  src/schema.pat    Table, ColumnDef, table_of(type_desc(Class))
  src/expr.pat      Expr, col("age") > 18, &, |, ~ (and_, or_, not_), Order
  src/query.pat     select/insert/update/delete/upsert, their SQL per dialect,
                    CREATE TABLE / INDEX, DROP TABLE
  src/driver.pat    Driver (a record of functions: the engine seam), Rows, DbError
  src/sqlite.pat    SQLite's driver (libsqlite3)
  src/engine.pat    create_engine(url), Engine, Connection, create_all
  src/session.pat   Session: add, get, exec, delete, commit (rows as objects)
```

## Layers

1. **Driver** (one per engine): opens a database and runs SQL text with
   its parameters. A record of functions, so an engine's driver is added
   without touching the core. SQLite's is here; PostgreSQL (libpq) and
   MySQL/MariaDB come as drivers of their own.
2. **Dialect** (data): placeholders (`?`, `$1`, `%s`), types (`SERIAL`,
   `AUTO_INCREMENT`, `VARCHAR(255)`, `BOOL`), `LIMIT offset, count`,
   `RETURNING`, `ON CONFLICT` / `ON DUPLICATE KEY`.
3. **Core**: values, expressions, statements compiled per dialect,
   parameters always bound.
4. **Models**: a pat class is a table; its column settings are in the
   type brackets.

```pat
@clone
class Hero:
    id: Option[int[primary_key=true]] = None
    name: str[index=true]
    age: Option[int[index=true]] = None
    secret_name: str

var engine = create_engine("sqlite:///database.db")
var heroes = table_of(type_desc(Hero))
create_all(engine, [heroes])

var s = session_of(engine)
var hero = s.add(Hero(None, "Deadpond", None, "Dive Wilson"))   # the row as stored
s.commit()
var found: Option[Hero] = s.get(hero.id.unwrap())
var page: list[Hero] = s.exec(select(heroes).where((col("age") >= 18) & (col("name") != "x")).offset(0).limit(100))
```

Conditions are written as SQLAlchemy's: `col("age") > 18` (pat's
`@trait(Compare)`: a comparison that builds an expression), `&`, `|`
and `~` for and, or and not; as in Python, `&` and `|` bind tighter
than comparisons, so each comparison is parenthesized. `col("age") ==
None` is `IS NULL`.

pat's objects are values, not references: `add` returns the row as
stored (its generated key, its defaults) where SQLModel's `refresh`
changes the object in place. A `Session` is a handle: its copies share
its connection.

```toml
[dependencies]
patsql = { github = "pat-language/patsql", tag = "v0.1.0" }
patdyn = { github = "pat-language/patdyn", tag = "v0.1.0" }

[build]
link = ["sqlite3"]
```

## License

Licensed under either of

- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE) or
  <http://www.apache.org/licenses/LICENSE-2.0>)
- MIT license ([LICENSE-MIT](LICENSE-MIT) or
  <http://opensource.org/licenses/MIT>)

at your option.

### Contribution

Unless you explicitly state otherwise, any contribution intentionally
submitted for inclusion in the work by you, as defined in the Apache-2.0
license, shall be dual licensed as above, without any additional terms or
conditions.
