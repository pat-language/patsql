# names: Expr Col Order col to_value and_ or_ not_
"""SQL expressions: a statement's WHERE and ORDER BY, as a tree the
dialects compile, written as SQLAlchemy's: `col("age") > 18`,
`(col("age") >= 18) & (col("name") != "x")`, `|`, `~` (and the
functions `and_`, `or_`, `not_`; the methods `gt`, `eq`, ...). As in
Python, `&` and `|` bind tighter than comparisons: parenthesize them."""

from value import Value, SqlNull, SqlInt, SqlFloat, SqlText, SqlBool
from std.json import Json, JsonNull, JsonBool, JsonInt, JsonFloat, JsonStr
from patdyn.types import parse_type_desc
from patdyn.typed import encode_box, release_box
from patdyn.dyn import jbox

enum Expr:
    """A SQL expression.

    ColRef: a column (its table, its name).
    Lit: a value (a bound parameter).
    Cmp: a comparison (`=`, `!=`, `<`, `<=`, `>`, `>=`, `LIKE`).
    IsNull: `IS NULL` (true) or `IS NOT NULL` (false).
    InList: `IN (...)`.
    And: every one holds.
    Or: one holds.
    Not: it does not hold.
    """
    ColRef(str, str)
    Lit(Value)
    Cmp(str, Expr, Expr)
    IsNull(Expr, bool)
    InList(Expr, list[Value])
    And(list[Expr])
    Or(list[Expr])
    Not(Expr)

    @trait(BitAnd)
    operator &(self, other: Expr) -> Expr:
        """Both hold (SQLAlchemy's `&`).

        other: the other condition.
        returns: the conjunction.
        """
        var parts: list[Expr] = []
        match self:
            case And(es):
                parts = es.clone()
            case _:
                parts.append(self.clone())
        parts.append(other.clone())
        return And(parts)

    @trait(BitOr)
    operator |(self, other: Expr) -> Expr:
        """One holds (SQLAlchemy's `|`).

        other: the other condition.
        returns: the disjunction.
        """
        var parts: list[Expr] = []
        match self:
            case Or(es):
                parts = es.clone()
            case _:
                parts.append(self.clone())
        parts.append(other.clone())
        return Or(parts)

    @trait(BitNot)
    operator ~(self) -> Expr:
        """It does not hold (SQLAlchemy's `~`).

        returns: the negation.
        """
        return Not(self.clone())

def to_value[T: Clone](x: T) -> Value:
    """A pat value as a SQL value (by its JSON: an int, a float, a str, a
    bool, None).

    x: the value.
    returns: it.
    """
    try:
        var ts = parse_type_desc(type_desc(x))
        var b = jbox(x.clone())
        var j = encode_box(b, ts.root, ts)
        release_box(b)
        match j:
            case JsonInt(i):
                return SqlInt(i)
            case JsonFloat(f):
                return SqlFloat(f)
            case JsonStr(s):
                return SqlText(s)
            case JsonBool(v):
                return SqlBool(v)
            case _:
                return SqlNull
    except ValueError as e:
        panic("to_value: " + e.message())

@clone
class Order:
    """An ORDER BY item.

    expr: what is ordered.
    desc: descending.
    """
    expr: Expr
    desc: bool = false

@clone
class Col:
    """A column in an expression (`col("age")`, `table.c("age")`).

    table: its table ("" for a bare column).
    name: its name.
    """
    table: str
    name: str

    @trait(Compare)
    operator ==[T: Clone](self, v: T) -> Expr:
        """`col == v`: `col = v` (`IS NULL` for None).

        v: the value.
        returns: the condition.
        """
        return self.eq(v)

    @trait(Compare)
    operator !=[T: Clone](self, v: T) -> Expr:
        """`col != v` (`IS NOT NULL` for None).

        v: the value.
        returns: the condition.
        """
        return self.ne(v)

    @trait(Compare)
    operator <[T: Clone](self, v: T) -> Expr:
        """`col < v`.

        v: the value.
        returns: the condition.
        """
        return self.lt(v)

    @trait(Compare)
    operator <=[T: Clone](self, v: T) -> Expr:
        """`col <= v`.

        v: the value.
        returns: the condition.
        """
        return self.le(v)

    @trait(Compare)
    operator >[T: Clone](self, v: T) -> Expr:
        """`col > v`.

        v: the value.
        returns: the condition.
        """
        return self.gt(v)

    @trait(Compare)
    operator >=[T: Clone](self, v: T) -> Expr:
        """`col >= v`.

        v: the value.
        returns: the condition.
        """
        return self.ge(v)

    def as_expr(self) -> Expr:
        """The column as an expression.

        returns: it.
        """
        return ColRef(self.table, self.name)

    def eq[T: Clone](self, v: T) -> Expr:
        """`col = v` (`IS NULL` for None).

        v: the value.
        returns: the expression.
        """
        match to_value(v):
            case SqlNull:
                return IsNull(self.as_expr(), true)
            case x:
                return Cmp("=", self.as_expr(), Lit(x))

    def ne[T: Clone](self, v: T) -> Expr:
        """`col != v` (`IS NOT NULL` for None).

        v: the value.
        returns: the expression.
        """
        match to_value(v):
            case SqlNull:
                return IsNull(self.as_expr(), false)
            case x:
                return Cmp("!=", self.as_expr(), Lit(x))

    def lt[T: Clone](self, v: T) -> Expr:
        """`col < v`.

        v: the value.
        returns: the expression.
        """
        return Cmp("<", self.as_expr(), Lit(to_value(v)))

    def le[T: Clone](self, v: T) -> Expr:
        """`col <= v`.

        v: the value.
        returns: the expression.
        """
        return Cmp("<=", self.as_expr(), Lit(to_value(v)))

    def gt[T: Clone](self, v: T) -> Expr:
        """`col > v`.

        v: the value.
        returns: the expression.
        """
        return Cmp(">", self.as_expr(), Lit(to_value(v)))

    def ge[T: Clone](self, v: T) -> Expr:
        """`col >= v`.

        v: the value.
        returns: the expression.
        """
        return Cmp(">=", self.as_expr(), Lit(to_value(v)))

    def like(self, pattern: str) -> Expr:
        """`col LIKE pattern`.

        pattern: the pattern (`%`, `_`).
        returns: the expression.
        """
        return Cmp("LIKE", self.as_expr(), Lit(SqlText(pattern)))

    def is_null(self) -> Expr:
        """`col IS NULL`.

        returns: the expression.
        """
        return IsNull(self.as_expr(), true)

    def in_[T: Clone](self, vs: list[T]) -> Expr:
        """`col IN (...)`.

        vs: the values.
        returns: the expression.
        """
        return InList(self.as_expr(), [to_value(v) for v in vs])

    def asc(self) -> Order:
        """Ascending order on the column.

        returns: the item.
        """
        return Order(self.as_expr(), false)

    def desc(self) -> Order:
        """Descending order on the column.

        returns: the item.
        """
        return Order(self.as_expr(), true)

def col(name: str, table: str = "") -> Col:
    """A column (qualified by its statement's table when the table is not
    given).

    name: its name.
    table: its table.
    returns: it.
    """
    return Col(table, name)

def and_(es: list[Expr]) -> Expr:
    """Every expression holds.

    es: the expressions.
    returns: the conjunction.
    """
    return And(es.clone())

def or_(es: list[Expr]) -> Expr:
    """One expression holds.

    es: the expressions.
    returns: the disjunction.
    """
    return Or(es.clone())

def not_(e: Expr) -> Expr:
    """The expression does not hold.

    e: the expression.
    returns: its negation.
    """
    return Not(e.clone())
