# names: Select Insert Update Delete Upsert select select_count insert update delete upsert Compiled compile_select compile_insert compile_update compile_delete compile_upsert create_table create_indexes drop_table
"""Statements and their SQL in a dialect: SQLAlchemy's text for the same
statement (its layout's whitespace aside), parameters bound in order."""

from value import Value, SqlNull
from dialect import Dialect
from schema import Table, ColumnDef
from expr import Expr, ColRef, Lit, Cmp, IsNull, InList, And, Or, Not, Order

@clone
class Compiled:
    """A statement's SQL and its parameters, in order.

    sql: the SQL.
    params: the parameters.
    """
    sql: str
    params: list[Value]

@clone
class Select:
    """A SELECT of a table's rows (`select(t).where(...).limit(10)`).

    table: the table.
    count: `SELECT count(*)` instead of the rows.
    wheres: the conditions (all hold).
    orders: the ORDER BY items.
    offset_n: the rows skipped (-1: none).
    limit_n: the rows at most (-1: no limit).
    """
    table: Table
    count: bool = false
    wheres: list[Expr] = []
    orders: list[Order] = []
    offset_n: int = -1
    limit_n: int = -1

    def where(self, e: Expr) -> Select:
        """The select with one more condition.

        e: the condition.
        returns: it.
        """
        var s = self.clone()
        s.wheres.append(e.clone())
        return s

    def order_by(self, o: Order) -> Select:
        """The select with one more ORDER BY item.

        o: the item.
        returns: it.
        """
        var s = self.clone()
        s.orders.append(o.clone())
        return s

    def offset(self, n: int) -> Select:
        """The select skipping rows.

        n: how many.
        returns: it.
        """
        var s = self.clone()
        s.offset_n = n
        return s

    def limit(self, n: int) -> Select:
        """The select giving rows at most.

        n: how many.
        returns: it.
        """
        var s = self.clone()
        s.limit_n = n
        return s

@clone
class Insert:
    """An INSERT of one row.

    table: the table.
    values: the columns given and their values.
    """
    table: Table
    values: list[(str, Value)]

@clone
class Update:
    """An UPDATE.

    table: the table.
    values: the columns set and their values.
    wheres: the rows' conditions.
    """
    table: Table
    values: list[(str, Value)]
    wheres: list[Expr] = []

@clone
class Delete:
    """A DELETE.

    table: the table.
    wheres: the rows' conditions.
    """
    table: Table
    wheres: list[Expr] = []

@clone
class Upsert:
    """An INSERT that updates the row its key finds (SQLite's and
    PostgreSQL's ON CONFLICT, MySQL's ON DUPLICATE KEY).

    table: the table.
    values: the row.
    conflict: the key's columns.
    updates: the columns set when the row exists.
    """
    table: Table
    values: list[(str, Value)]
    conflict: list[str]
    updates: list[str]

def select(t: Table) -> Select:
    """A SELECT of a table's rows.

    t: the table.
    returns: it.
    """
    return Select(t.clone())

def select_count(t: Table) -> Select:
    """A SELECT count(*) of a table's rows.

    t: the table.
    returns: it.
    """
    return Select(t.clone(), true)

def insert(t: Table, values: list[(str, Value)]) -> Insert:
    """An INSERT of one row.

    t: the table.
    values: the columns and their values.
    returns: it.
    """
    return Insert(t.clone(), values.clone())

def update(t: Table, values: list[(str, Value)], wheres: list[Expr]) -> Update:
    """An UPDATE.

    t: the table.
    values: the columns and their values.
    wheres: the rows' conditions.
    returns: it.
    """
    return Update(t.clone(), values.clone(), wheres.clone())

def delete(t: Table, wheres: list[Expr]) -> Delete:
    """A DELETE.

    t: the table.
    wheres: the rows' conditions.
    returns: it.
    """
    return Delete(t.clone(), wheres.clone())

def upsert(t: Table, values: list[(str, Value)], conflict: list[str], updates: list[str]) -> Upsert:
    """An INSERT updating an existing row.

    t: the table.
    values: the row.
    conflict: the key's columns.
    updates: the columns set when the row exists.
    returns: it.
    """
    return Upsert(t.clone(), values.clone(), conflict.clone(), updates.clone())

class Writer:
    """SQL being written: the text so far and the parameters bound.

    d: the dialect.
    table: the statement's table (a bare column's).
    params: the parameters.
    """
    d: Dialect
    table: str
    params: list[Value] = []

    def bind(var self, v: Value) -> str:
        """Bind a parameter.

        v: its value.
        returns: its placeholder.
        """
        self.params.append(v.clone())
        return self.d.placeholder(len(self.params))

    def expr(var self, e: Expr, outer: str) -> str:
        """An expression's SQL (parenthesized as SQLAlchemy does: an OR
        inside an AND, an AND inside an OR, a NOT's compound operand).

        e: the expression.
        outer: the enclosing operator ("AND", "OR", "NOT", "").
        returns: the SQL.
        """
        match e:
            case ColRef(t, n):
                return (t if t != "" else self.table) + "." + n
            case Lit(v):
                return self.bind(v)
            case Cmp(op, l, r):
                var ls = self.expr(l, op)
                return ls + " " + op + " " + self.expr(r, op)
            case IsNull(x, yes):
                return self.expr(x, "IS") + (" IS NULL" if yes else " IS NOT NULL")
            case InList(x, vs):
                var xs = self.expr(x, "IN")
                var ps: list[str] = []
                for v in vs:
                    ps.append(self.bind(v))
                return xs + " IN (" + ", ".join(ps) + ")"
            case And(es):
                var parts: list[str] = []
                for x in es:
                    parts.append(self.expr(x, "AND"))
                var s = " AND ".join(parts)
                return "(" + s + ")" if outer == "OR" or outer == "NOT" else s
            case Or(es):
                var parts: list[str] = []
                for x in es:
                    parts.append(self.expr(x, "OR"))
                var s = " OR ".join(parts)
                return "(" + s + ")" if outer == "AND" or outer == "NOT" else s
            case Not(x):
                # SQLAlchemy writes a negated comparison as its opposite
                match x:
                    case Cmp(op, l, r):
                        var opp = negated(op)
                        if opp != "":
                            return self.expr(Cmp(opp, l.clone(), r.clone()), outer)
                    case IsNull(y, yes):
                        return self.expr(IsNull(y.clone(), not yes), outer)
                    case _:
                        pass
                return "NOT " + self.expr(x, "NOT")

    def wheres(var self, ws: list[Expr]) -> str:
        """A statement's WHERE clause.

        ws: its conditions.
        returns: ` WHERE ...`, "" for none.
        """
        if len(ws) == 0:
            return ""
        var parts: list[str] = []
        for w in ws:
            parts.append(self.expr(w, "AND" if len(ws) > 1 else ""))
        return " WHERE " + " AND ".join(parts)

def negated(op: str) -> str:
    """A comparison's opposite.

    op: the comparison.
    returns: its opposite ("" for LIKE).
    """
    match op:
        case "=":
            return "!="
        case "!=":
            return "="
        case "<":
            return ">="
        case "<=":
            return ">"
        case ">":
            return "<="
        case ">=":
            return "<"
        case "LIKE":
            return "NOT LIKE"
        case _:
            return ""

def compile_select(s: Select, d: Dialect) -> Compiled:
    """A SELECT's SQL.

    s: the statement.
    d: the dialect.
    returns: it.
    """
    var w = Writer(d.clone(), s.table.name)
    var t = s.table.name
    var cols = "count(*) AS count_1" if s.count else ", ".join([t + "." + c for c in s.table.column_names()])
    var sql = "SELECT " + cols + " \nFROM " + t
    sql += w.wheres(s.wheres)
    if len(s.orders) > 0:
        var parts: list[str] = []
        for o in s.orders:
            parts.append(w.expr(o.expr, "") + (" DESC" if o.desc else ""))
        sql += " ORDER BY " + ", ".join(parts)
    if s.limit_n >= 0 or s.offset_n >= 0:
        if d.limit_comma:
            if s.offset_n >= 0:
                var off = w.bind(SqlInt(s.offset_n))
                sql += "\n LIMIT " + off + ", " + (w.bind(SqlInt(s.limit_n)) if s.limit_n >= 0 else "18446744073709551615")
            else:
                sql += "\n LIMIT " + w.bind(SqlInt(s.limit_n))
        elif s.limit_n >= 0:
            sql += "\n LIMIT " + w.bind(SqlInt(s.limit_n))
            if s.offset_n >= 0:
                sql += " OFFSET " + w.bind(SqlInt(s.offset_n))
        elif d.name == "sqlite":
            sql += "\n LIMIT " + w.bind(SqlInt(-1)) + " OFFSET " + w.bind(SqlInt(s.offset_n))
        else:
            sql += "\n OFFSET " + w.bind(SqlInt(s.offset_n))
    return Compiled(sql, w.params.clone())

def compile_insert(s: Insert, d: Dialect) -> Compiled:
    """An INSERT's SQL (PostgreSQL's RETURNING the key it generates).

    s: the statement.
    d: the dialect.
    returns: it.
    """
    var w = Writer(d.clone(), s.table.name)
    var names: list[str] = []
    var ps: list[str] = []
    for kv in s.values:
        names.append(kv[0])
        ps.append(w.bind(kv[1]))
    var sql = "INSERT INTO " + s.table.name + " (" + ", ".join(names) + ") VALUES (" + ", ".join(ps) + ")"
    var pk = s.table.primary_key()
    if d.returning and pk != "" and not names.contains(pk):
        sql += " RETURNING " + s.table.name + "." + pk
    return Compiled(sql, w.params.clone())

def compile_update(s: Update, d: Dialect) -> Compiled:
    """An UPDATE's SQL.

    s: the statement.
    d: the dialect.
    returns: it.
    """
    var w = Writer(d.clone(), s.table.name)
    var sets: list[str] = []
    for kv in s.values:
        sets.append(kv[0] + "=" + w.bind(kv[1]))
    var sql = "UPDATE " + s.table.name + " SET " + ", ".join(sets) + w.wheres(s.wheres)
    return Compiled(sql, w.params.clone())

def compile_delete(s: Delete, d: Dialect) -> Compiled:
    """A DELETE's SQL.

    s: the statement.
    d: the dialect.
    returns: it.
    """
    var w = Writer(d.clone(), s.table.name)
    return Compiled("DELETE FROM " + s.table.name + w.wheres(s.wheres), w.params.clone())

def compile_upsert(s: Upsert, d: Dialect) -> Compiled:
    """An upsert's SQL.

    s: the statement.
    d: the dialect.
    returns: it.
    """
    var w = Writer(d.clone(), s.table.name)
    var names: list[str] = []
    var ps: list[str] = []
    for kv in s.values:
        names.append(kv[0])
        ps.append(w.bind(kv[1]))
    var sql = "INSERT INTO " + s.table.name + " (" + ", ".join(names) + ") VALUES (" + ", ".join(ps) + ")"
    var sets: list[str] = []
    for u in s.updates:
        for kv in s.values:
            if kv[0] == u:
                sets.append(u + " = " + w.bind(kv[1]))
    if d.upsert == "on_duplicate_key":
        sql += " ON DUPLICATE KEY UPDATE " + ", ".join(sets)
    else:
        sql += " ON CONFLICT (" + ", ".join(s.conflict) + ") DO UPDATE SET " + ", ".join(sets)
    return Compiled(sql, w.params.clone())

def column_type(c: ColumnDef, d: Dialect) -> str:
    """A column's type in a dialect (SQLModel's types: a str is a VARCHAR,
    of its max_length when it has one).

    c: the column.
    d: the dialect.
    returns: the type.
    """
    match c.kind:
        case "int":
            return d.serial_pk if c.primary_key and d.serial_pk != "" else "INTEGER"
        case "float":
            return d.float_type
        case "bool":
            return d.bool_type
        case "str":
            return "VARCHAR(" + str(c.max_length) + ")" if c.max_length > 0 else d.text_type
        case "datetime":
            return d.datetime_type
        case "date":
            return "DATE"
        case _:
            return "BLOB" if d.name != "postgresql" else "BYTEA"

def create_table(t: Table, d: Dialect) -> str:
    """A table's CREATE TABLE.

    t: the table.
    d: the dialect.
    returns: the SQL.
    """
    var lines: list[str] = []
    for c in t.columns:
        var l = c.name + " " + column_type(c, d)
        if not c.nullable or c.primary_key:
            l += " NOT NULL"
        if c.primary_key and c.kind == "int" and d.autoincrement != "":
            l += " " + d.autoincrement
        lines.append(l)
    var pk = t.primary_key()
    if pk != "":
        lines.append("PRIMARY KEY (" + pk + ")")
    for c in t.columns:
        if c.unique:
            lines.append("UNIQUE (" + c.name + ")")
    return "\nCREATE TABLE " + t.name + " (\n\t" + ", \n\t".join(lines) + "\n)\n\n"

def create_indexes(t: Table, d: Dialect) -> list[str]:
    """A table's CREATE INDEX statements (`ix_<table>_<column>`), by name.

    t: the table.
    d: the dialect.
    returns: them.
    """
    var names: list[str] = []
    for c in t.columns:
        if c.index:
            names.append(c.name)
    return ["CREATE INDEX ix_" + t.name + "_" + n + " ON " + t.name + " (" + n + ")" for n in sorted(names)]

def drop_table(t: Table, d: Dialect) -> str:
    """A table's DROP TABLE.

    t: the table.
    d: the dialect.
    returns: the SQL.
    """
    return "\nDROP TABLE " + t.name
