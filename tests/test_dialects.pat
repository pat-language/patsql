"""patsql writes SQLAlchemy's SQL in each dialect: the cases of
tests/expected.json (tools/sqla_refs.py, SQLAlchemy 2 through SQLModel),
compared with their whitespace runs as one space, PostgreSQL's `$n`
numbered in order of appearance, the parameters as values."""

from std.fs import read_file
from patsql.value import Value, SqlNull, SqlInt, SqlFloat, SqlText, SqlBool, value_json
from patsql.dialect import Dialect, dialect_named
from patsql.schema import Table, table_of
from patsql.expr import col
from patsql.query import Compiled, select, select_count, insert, update, delete, upsert, compile_select, compile_insert, compile_update, compile_delete, compile_upsert, create_table, create_indexes, drop_table
from std.json import Json, JsonNull, JsonStr, JsonArray, JsonObject, json_loads, json_dumps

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

@clone
class Team:
    """A team.

    id: the key.
    name: the name.
    headquarters: where.
    score: the score.
    active: whether active.
    """
    id: Option[int[primary_key=true]] = None
    name: str[max_length=50, unique=true]
    headquarters: str
    score: float = 0.0
    active: bool = true

def spaced(s: str) -> str:
    """SQL with its whitespace runs as one space, trimmed.

    s: the SQL.
    returns: it.
    """
    var out = ""
    var space = false
    for c in s.trim():
        if c == ' ' or c == '\n' or c == '\t':
            space = true
            continue
        if space and out != "":
            out += " "
        space = false
        out += str(c)
    return out

def numbered(sql: str, params: list[Json]) -> (str, list[Json]):
    """`$n` placeholders renumbered in order of appearance, the parameters
    in that order.

    sql: the SQL.
    params: the parameters ($1 first).
    returns: both.
    """
    var out = ""
    var order: list[Json] = []
    var i = 0
    var n = sql.byte_len()
    while i < n:
        if sql.byte(i) == 36:
            var j = i + 1
            while j < n and sql.byte(j) >= 48 and sql.byte(j) <= 57:
                j += 1
            if j > i + 1:
                var k = sql.byte_slice(i + 1, j).parse_int().unwrap()
                order.append(params[k - 1].clone())
                out += "$" + str(len(order))
                i = j
                continue
        out += sql.byte_slice(i, i + 1)
        i += 1
    return (out, order)

def check(d: Dialect, name: str, want: Json, got: Compiled) -> str:
    """One case against its reference.

    d: the dialect.
    name: the case.
    want: [sql, params].
    got: patsql's.
    returns: "" when alike, else the difference.
    """
    match want:
        case JsonArray(w):
            var wsql = ""
            match w[0]:
                case JsonStr(s):
                    wsql = spaced(s)
                case _:
                    pass
            var wparams: list[Json] = []
            match w[1]:
                case JsonArray(ps):
                    wparams = ps.clone()
                case _:
                    pass
            var gparams = [value_json(p) for p in got.params]
            var a = (wsql, wparams.clone())
            var b = (spaced(got.sql), gparams.clone())
            if d.paramstyle == "numeric_dollar":
                a = numbered(wsql, wparams)
                b = numbered(spaced(got.sql), gparams)
            if a[0] != b[0] or json_dumps(JsonArray(a[1].clone()), ensure_ascii = false, separators = (",", ":")) != json_dumps(JsonArray(b[1].clone()), ensure_ascii = false, separators = (",", ":")):
                return f"{d.name} {name}:\n  want {a[0]} {json_dumps(JsonArray(a[1].clone()), ensure_ascii=false, separators=(",", ":"))}\n  got  {b[0]} {json_dumps(JsonArray(b[1].clone()), ensure_ascii=false, separators=(",", ":"))}"
            return ""
        case _:
            return f"{d.name} {name}: no reference"

def test_sql_like_sqlalchemy() throws ValueError, IoError:
    """Every case in every dialect.

    throws ValueError: a bad reference file.
    throws IoError: no reference file.
    """
    var expected = json_loads(read_file("expected.json")?)
    var hero = table_of(type_desc(Hero))
    var team = table_of(type_desc(Team))
    var bad: list[str] = []
    var compared = 0
    for dn in ["sqlite", "postgresql", "mysql"]:
        var d = dialect_named(dn)
        var cases = expected.get(dn).unwrap()
        var got: list[(str, Compiled)] = [
            ("create_hero", Compiled(create_table(hero, d), [])),
            ("create_team", Compiled(create_table(team, d), [])),
            ("drop_hero", Compiled(drop_table(hero, d), [])),
            ("insert_hero", compile_insert(insert(hero, [("name", SqlText("Deadpond")), ("age", SqlNull), ("secret_name", SqlText("Dive Wilson"))]), d)),
            ("get_hero", compile_select(select(hero).where(col("id") == 1), d)),
            ("page_heroes", compile_select(select(hero).offset(0).limit(100), d)),
            ("update_hero", compile_update(update(hero, [("name", SqlText("Deadpuddle")), ("age", SqlInt(30))], [col("id") == 1]), d)),
            ("delete_hero", compile_delete(delete(hero, [col("id") == 1]), d)),
            ("where_ops", compile_select(select(hero).where((col("age") >= 18) & (col("age") < 65) & (col("name") != "x")).order_by(col("age").desc()).order_by(col("name").asc()), d)),
            ("where_or_not", compile_select(select(hero).where((col("age") == None) | ~(col("name") == "y")), d)),
            ("where_in_like", compile_select(select(hero).where(col("id").in_([1, 2, 3])).where(col("name").like("Dead%")), d)),
            ("count_heroes", compile_select(select_count(hero), d)),
            ("upsert_team", compile_upsert(upsert(team, [("id", SqlInt(1)), ("name", SqlText("Preventers")), ("headquarters", SqlText("Sharp Tower")), ("score", SqlFloat(1.5)), ("active", SqlBool(true))], ["id"], ["name", "headquarters"]), d)),
        ]
        for g in got:
            compared += 1
            var e = check(d, g[0], cases.get(g[0]).unwrap_or(JsonNull), g[1])
            if e != "":
                bad.append(e)
        match cases.get("create_hero_indexes"):
            case Some(JsonArray(ws)):
                var gs = create_indexes(hero, d)
                for i in range(len(ws)):
                    compared += 1
                    var e = check(
                        d,
                        "create_hero_indexes",
                        JsonArray([ws[i].clone(), JsonArray([])]),
                        Compiled(gs[i] if i < len(gs) else "", []),
                    )
                    if e != "":
                        bad.append(e)
            case _:
                pass
    assert len(bad) == 0, "\n".join(bad)
    assert compared == 45, str(compared)
