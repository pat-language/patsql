# names: Table ColumnDef table_of
"""Tables from pat classes (SQLModel's): a class's fields are its
columns, their settings in the type brackets (`int[primary_key=true]`,
`str[index=true]`, `str[max_length=50, unique=true]`); an `Option` is a
nullable column. The table is the class's name in lower case."""

from patdyn.types import TType, TypeSet, ClassType, parse_type_desc
from std.json import Json, JsonNull, JsonBool, JsonInt, JsonStr, json_loads

@clone
class ColumnDef:
    """A column.

    name: its name.
    kind: its value's kind: "int", "float", "str", "bool", "datetime",
        "date", "bytes".
    nullable: whether it holds NULL (an Option field).
    primary_key: whether it is the primary key.
    index: whether it has an index of its own.
    unique: whether its values are unique.
    max_length: a string's length (0: none).
    has_default: whether the field has a default.
    """
    name: str
    kind: str
    nullable: bool
    primary_key: bool
    index: bool
    unique: bool
    max_length: int
    has_default: bool

@clone
class Table:
    """A table.

    name: its name.
    columns: its columns, in the class's order.
    cls: the class's name (patdyn's, to read and make rows).
    desc: the class's type description.
    """
    name: str
    columns: list[ColumnDef]
    cls: str
    desc: str

    def primary_key(self) -> str:
        """The primary key's column.

        returns: its name ("" without one).
        """
        for c in self.columns:
            if c.primary_key:
                return c.name
        return ""

    def column_names(self) -> list[str]:
        """The columns' names.

        returns: them.
        """
        return [c.name for c in self.columns]

def setting(cons: Json, key: str) -> bool:
    """A boolean bracket setting.

    cons: the field's brackets.
    key: the setting.
    returns: it (false when absent).
    """
    match cons.get(key):
        case Some(JsonBool(b)):
            return b
        case _:
            return false

def kind_of(t: TType) -> str throws ValueError:
    """A column's kind from a field's type.

    t: the type (an Option's value).
    returns: the kind.
    throws ValueError: a type no column holds.
    """
    match t.kind:
        case "int":
            return "int"
        case "float":
            return "float"
        case "str":
            return "str"
        case "bool":
            return "bool"
        case "class":
            var parts = t.name.split(".")
            match parts[len(parts) - 1]:
                case "DateTime":
                    return "datetime"
                case "Date":
                    return "date"
                case _:
                    pass
        case "list":
            if t.args[0].kind == "num" and t.args[0].name == "uint8":
                return "bytes"
        case _:
            pass
    raise ValueError(f"a column holds an int, a float, a str, a bool, a DateTime, a Date or bytes, not a {t.spell()}")

def table_of(desc: str) -> Table:
    """A class's table (from its `type_desc`): a class no table holds (a
    field of another type) is a programming error, a panic naming it.

    desc: the class's type description (`type_desc(Hero)`).
    returns: the table.
    """
    try:
        return class_table(desc)
    except ValueError as e:
        panic("patsql: " + e.message())

def class_table(desc: str) -> Table throws ValueError:
    """A class's table.

    desc: the class's type description.
    returns: the table.
    throws ValueError: not a class, or a field no column holds.
    """
    var ts = parse_type_desc(desc)
    if ts.root.kind != "class":
        raise ValueError("a table is a class")
    var c = ts.classes[ts.root.name]
    var cols: list[ColumnDef] = []
    for f in c.fields:
        var t = f[1].args[0] if f[1].kind == "option" else f[1]
        var cons = JsonNull
        match c.constraints.get(f[0]):
            case Some(text):
                cons = json_loads(text)
            case None:
                pass
        var ml = 0
        match cons.get("max_length"):
            case Some(JsonInt(n)):
                ml = n
            case _:
                pass
        cols.append(
            ColumnDef(f[0], kind_of(t), f[1].kind == "option", setting(cons, "primary_key"), setting(cons, "index"), setting(cons, "unique"), ml, f[0] in c.defaults),
        )
    var parts = ts.root.name.split(".")
    return Table(parts[len(parts) - 1].lower(), cols, ts.root.name, desc)
