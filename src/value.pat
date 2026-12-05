# names: Value
"""SQL values: what a statement's parameters bind and a row's columns
hold, the same for every engine."""

from std.json import Json, JsonNull, JsonBool, JsonInt, JsonFloat, JsonStr, JsonArray

enum Value:
    """A SQL value.

    SqlNull: NULL.
    SqlInt: an integer.
    SqlFloat: a floating-point number.
    SqlText: a string.
    SqlBool: a boolean.
    SqlBlob: bytes.
    """
    SqlNull
    SqlInt(int)
    SqlFloat(float)
    SqlText(str)
    SqlBool(bool)
    SqlBlob(list[uint8])

def value_json(v: Value) -> Json:
    """A value as JSON (bytes as an array of numbers).

    v: the value.
    returns: the JSON.
    """
    match v:
        case SqlNull:
            return JsonNull
        case SqlInt(i):
            return JsonInt(i)
        case SqlFloat(f):
            return JsonFloat(f)
        case SqlText(s):
            return JsonStr(s)
        case SqlBool(b):
            return JsonBool(b)
        case SqlBlob(bs):
            return JsonArray([JsonInt(int(b)) for b in bs])
