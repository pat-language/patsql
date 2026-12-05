# names: Session session_of table_for
"""Sessions (SQLModel's): rows as pat objects of a table's class.

    var s = session_of(engine)
    var hero = s.add(Hero(None, "Deadpond", None, "Dive Wilson"))   # the stored row, its key set
    s.commit()
    var found: Option[Hero] = s.get(hero.id.unwrap())
    var page: list[Hero] = s.exec(select(heroes).offset(0).limit(100))

pat's objects are values, not references: `add` returns the row as
stored (its generated key, its defaults), where SQLModel's `refresh`
changes the object in place.
"""

from value import Value, SqlNull, SqlInt, SqlFloat, SqlText, SqlBool, SqlBlob
from driver import Rows, DbError
from engine import Engine, Connection
from dialect import Dialect
from schema import Table, ColumnDef, table_of
from expr import Expr, Cmp, ColRef, Lit
from query import Compiled, Select, select, insert, update, delete, compile_select, compile_insert, compile_update, compile_delete
from std.json import Json, JsonNull, JsonBool, JsonInt, JsonFloat, JsonStr, JsonArray, JsonObject
from patdyn.types import TType, TypeSet, parse_type_desc
from patdyn.typed import FieldError, encode_box, decode_json, release_box
from patdyn.dyn import jbox, cast
import std.sync
from std.sync import Arc, Mutex

def table_for[T: Clone](probe: Option[T]) -> Table:
    """The table of a class (its `type_desc`).

    probe: None, of the class's Option (gives T).
    returns: the table.
    """
    try:
        var ts = parse_type_desc(type_desc(probe))
        var inner = ts.root.args[0]
        var desc = type_desc(probe)
        # the class's own description: its line first
        var lines = desc.split("\n")
        lines[0] = inner.spell()
        return table_of("\n".join(lines))
    except ValueError as e:
        panic("patsql: " + e.message())

def to_sql(j: Json, c: ColumnDef) -> Value:
    """A field's JSON as its column's value.

    j: the JSON.
    c: the column.
    returns: the value.
    """
    match j:
        case JsonNull:
            return SqlNull
        case JsonInt(i):
            return SqlFloat(float(i)) if c.kind == "float" else SqlInt(i)
        case JsonFloat(f):
            return SqlFloat(f)
        case JsonBool(b):
            return SqlBool(b)
        case JsonStr(s):
            return SqlText(s)
        case _:
            return SqlNull

def to_json(v: Value, c: ColumnDef) -> Json:
    """A column's value as its field's JSON.

    v: the value.
    c: the column.
    returns: the JSON.
    """
    match v:
        case SqlNull:
            return JsonNull
        case SqlInt(i):
            if c.kind == "bool":
                return JsonBool(i != 0)
            if c.kind == "float":
                return JsonFloat(float(i))
            return JsonInt(i)
        case SqlFloat(f):
            return JsonFloat(f)
        case SqlText(s):
            return JsonStr(s)
        case SqlBool(b):
            return JsonBool(b)
        case SqlBlob(bs):
            return JsonArray([JsonInt(int(b)) for b in bs])

@clone
class Session:
    """A unit of work on a connection: its statements in one transaction,
    committed by `commit`. A session is a handle: its copies (a request's
    dependency, the handler's parameter) share the connection.

    conn: the connection, shared.
    """
    conn: Arc[Mutex[Connection]]

    def run(self, c: Compiled) -> Rows throws DbError:
        """Run a statement in the session's transaction.

        c: the statement.
        returns: the outcome.
        throws DbError: the engine's error.
        """
        var g = self.conn.lock()
        g.begin()
        return g.execute(c)

    def run_sql(self, sql: str) throws DbError:
        """Run SQL text in the session's transaction.

        sql: the SQL.
        throws DbError: the engine's error.
        """
        var g = self.conn.lock()
        g.begin()
        g.run(sql, [])

    def dialect(self) -> Dialect:
        """The engine's dialect.

        returns: it.
        """
        var g = self.conn.lock()
        return g.engine.dialect.clone()

    def row_values[T: Clone](self, x: T, t: Table) -> list[(str, Value)]:
        """An object's columns and values.

        x: the object.
        t: its table.
        returns: them.
        """
        try:
            var ts = parse_type_desc(type_desc(x))
            var b = jbox(x.clone())
            var j = encode_box(b, ts.root, ts)
            release_box(b)
            var out: list[(str, Value)] = []
            for c in t.columns:
                out.append((c.name, to_sql(j.get(c.name).unwrap_or(JsonNull), c)))
            return out
        except ValueError as e:
            panic("patsql: " + e.message())

    def to_object[T: Clone](self, row: list[Value], t: Table, probe: Option[T]) -> T throws DbError:
        """A row as an object of the table's class.

        row: the row, in the table's column order.
        t: the table.
        probe: None (gives T).
        returns: the object.
        throws DbError: a row its class does not take.
        """
        var members: dict[str, Json] = {}
        for i in range(len(t.columns)):
            members[t.columns[i].name] = to_json(row[i], t.columns[i])
        try:
            var ts = parse_type_desc(type_desc(probe))
            var errs: list[FieldError] = []
            var b = decode_json(JsonObject(members), ts.root.args[0], ts, [], errs)
            if b == 0:
                raise DbError("a row of " + t.name + " does not fit its class: " + errs[0].msg)
            var x: T = cast(b)
            release_box(b)
            return x
        except ValueError as e:
            raise DbError("patsql: " + e.message())

    def add[T: Clone](self, x: T) -> T throws DbError:
        """Store an object: an INSERT (its key generated when it has none),
        or an UPDATE of the row its key names.

        x: the object.
        returns: the row as stored.
        throws DbError: the engine's error.
        """
        var t = table_for(Some(x.clone()))
        var vals = self.row_values(x, t)
        var pk = t.primary_key()
        var key = SqlNull
        var given: list[(str, Value)] = []
        for kv in vals:
            if kv[0] == pk:
                key = kv[1].clone()
            else:
                given.append((kv[0], kv[1].clone()))
        var d = self.dialect()
        var id = 0
        match key:
            case SqlInt(k):
                var r = self.run(
                    compile_update(update(t, given, [Cmp("=", ColRef(t.name, pk), Lit(SqlInt(k)))]), d),
                )
                if r.changed == 0:
                    self.run(compile_insert(insert(t, vals), d))
                id = k
            case _:
                var r = self.run(compile_insert(insert(t, given), d))
                id = r.last_id
                if len(r.rows) > 0:
                    match r.rows[0][0]:
                        case SqlInt(k):
                            id = k
                        case _:
                            pass
        var probe: Option[T] = None
        match self.get_in(t, id, probe):
            case Some(row):
                return row
            case None:
                raise DbError("the row added to " + t.name + " is not found")

    def get_in[T: Clone](self, t: Table, key: int, probe: Option[T]) -> Option[T] throws DbError:
        """The row of a key.

        t: the table.
        key: the key.
        probe: None (gives T).
        returns: its object, None when absent.
        throws DbError: the engine's error.
        """
        var r = self.run(
            compile_select(select(t).where(Cmp("=", ColRef(t.name, t.primary_key()), Lit(SqlInt(key)))), self.dialect()),
        )
        if len(r.rows) == 0:
            return None
        return Some(self.to_object(r.rows[0], t, probe))

    def get[T: Clone](self, key: int) -> Option[T] throws DbError:
        """The row of a key (`session.get(Hero, id)`; the class from the
        expected type: `var h: Option[Hero] = s.get(1)`).

        key: the key.
        returns: its object, None when absent.
        throws DbError: the engine's error.
        """
        var probe: Option[T] = None
        return self.get_in(table_for(probe), key, probe)

    def exec[T: Clone](self, s: Select) -> list[T] throws DbError:
        """The rows a SELECT gives, as objects.

        s: the statement.
        returns: them.
        throws DbError: the engine's error.
        """
        var probe: Option[T] = None
        var r = self.run(compile_select(s, self.dialect()))
        var out: list[T] = []
        for row in r.rows:
            out.append(self.to_object(row, s.table, probe))
        return out

    def delete[T: Clone](self, x: T) throws DbError:
        """Delete an object's row (by its key).

        x: the object.
        throws DbError: the engine's error.
        """
        var t = table_for(Some(x.clone()))
        var pk = t.primary_key()
        var key = SqlNull
        for kv in self.row_values(x, t):
            if kv[0] == pk:
                key = kv[1].clone()
        self.run(
            compile_delete(delete(t, [Cmp("=", ColRef(t.name, pk), Lit(key))]), self.dialect()),
        )

    def commit(self) throws DbError:
        """Commit the session's work.

        throws DbError: the engine's error.
        """
        var g = self.conn.lock()
        g.commit()

    def rollback(self) throws DbError:
        """Undo the session's work.

        throws DbError: the engine's error.
        """
        var g = self.conn.lock()
        g.rollback()

    def close(self):
        """End the session (uncommitted work rolled back)."""
        var g = self.conn.lock()
        g.close()

def session_of(e: Engine) -> Session throws DbError:
    """A session on a new connection.

    e: the engine.
    returns: it.
    throws DbError: the engine refuses.
    """
    return Session(Arc(Mutex(e.connect())))
