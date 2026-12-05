# names: sqlite_driver
"""SQLite's driver, on the system's libsqlite3 (`link = ["sqlite3"]`)."""

from value import Value, SqlNull, SqlInt, SqlFloat, SqlText, SqlBool, SqlBlob
from driver import Driver, Rows

extern "C":
    fn sqlite3_open_v2(filename: str, db: ptr[int], flags: int32, vfs: int) -> int32
    fn sqlite3_close_v2(db: int) -> int32
    fn sqlite3_errmsg(db: int) -> ptr[uint8]
    fn sqlite3_prepare_v2(db: int, sql: str, n: int32, stmt: ptr[int], tail: int) -> int32
    fn sqlite3_step(stmt: int) -> int32
    fn sqlite3_finalize(stmt: int) -> int32
    fn sqlite3_bind_null(stmt: int, i: int32) -> int32
    fn sqlite3_bind_int64(stmt: int, i: int32, v: int) -> int32
    fn sqlite3_bind_double(stmt: int, i: int32, v: float) -> int32
    fn sqlite3_bind_text(stmt: int, i: int32, s: str, n: int32, destructor: int) -> int32
    fn sqlite3_bind_blob(stmt: int, i: int32, b: ptr[uint8], n: int32, destructor: int) -> int32
    fn sqlite3_column_count(stmt: int) -> int32
    fn sqlite3_column_name(stmt: int, i: int32) -> ptr[uint8]
    fn sqlite3_column_type(stmt: int, i: int32) -> int32
    fn sqlite3_column_int64(stmt: int, i: int32) -> int
    fn sqlite3_column_double(stmt: int, i: int32) -> float
    fn sqlite3_column_text(stmt: int, i: int32) -> ptr[uint8]
    fn sqlite3_column_blob(stmt: int, i: int32) -> ptr[uint8]
    fn sqlite3_column_bytes(stmt: int, i: int32) -> int32
    fn sqlite3_last_insert_rowid(db: int) -> int
    fn sqlite3_changes(db: int) -> int32
    fn sqlite3_busy_timeout(db: int, ms: int32) -> int32
    fn strlen(s: ptr[uint8]) -> int

# SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
var OPEN_FLAGS = 2 | 4 | 65536
var TRANSIENT = -1

def c_text(p: ptr[uint8]) -> str:
    """A C string's text.

    p: the string.
    returns: it ("" for NULL).
    """
    unsafe:
        if p.is_null():
            return ""
        return p.to_str(strlen(p))

def sqlite_open(path: str) -> (int, str):
    """Open a database file (created when absent; `:memory:` in memory).

    path: the file.
    returns: (its handle, "") or (0, the error).
    """
    unsafe:
        var h: ptr[int] = alloc(1)
        var rc = sqlite3_open_v2(path, h, int32(OPEN_FLAGS), 0)
        var db = h[0]
        h.free()
        if int(rc) != 0:
            var e = c_text(sqlite3_errmsg(db))
            sqlite3_close_v2(db)
            return (0, e)
        sqlite3_busy_timeout(db, int32(5000))
        return (db, "")

def sqlite_close(db: int):
    """Close a database.

    db: its handle.
    """
    unsafe:
        sqlite3_close_v2(db)

def sqlite_run(db: int, sql: str, params: list[Value]) -> Rows:
    """Run a statement: bind, step through every row, finalize.

    db: the handle.
    sql: the statement.
    params: its parameters, in order.
    returns: the outcome.
    """
    var out = Rows()
    unsafe:
        var sh: ptr[int] = alloc(1)
        var rc = sqlite3_prepare_v2(db, sql, int32(-1), sh, 0)
        var st = sh[0]
        sh.free()
        if int(rc) != 0:
            out.error = c_text(sqlite3_errmsg(db))
            return out
        for i in range(len(params)):
            var k = int32(i + 1)
            match params[i]:
                case SqlNull:
                    sqlite3_bind_null(st, k)
                case SqlInt(v):
                    sqlite3_bind_int64(st, k, v)
                case SqlFloat(v):
                    sqlite3_bind_double(st, k, v)
                case SqlText(v):
                    sqlite3_bind_text(st, k, v, int32(v.byte_len()), TRANSIENT)
                case SqlBool(v):
                    sqlite3_bind_int64(st, k, 1 if v else 0)
                case SqlBlob(bs):
                    var b: ptr[uint8] = alloc(len(bs) + 1)
                    for j in range(len(bs)):
                        b[j] = bs[j]
                    sqlite3_bind_blob(st, k, b, int32(len(bs)), TRANSIENT)
                    b.free()
        var n = int(sqlite3_column_count(st))
        for i in range(n):
            out.columns.append(c_text(sqlite3_column_name(st, int32(i))))
        while true:
            var step = int(sqlite3_step(st))
            if step == 100:
                var row: list[Value] = []
                for i in range(n):
                    var k = int32(i)
                    match int(sqlite3_column_type(st, k)):
                        case 1:
                            row.append(SqlInt(sqlite3_column_int64(st, k)))
                        case 2:
                            row.append(SqlFloat(sqlite3_column_double(st, k)))
                        case 3:
                            var len_ = int(sqlite3_column_bytes(st, k))
                            var p = sqlite3_column_text(st, k)
                            row.append(SqlText(p.to_str(len_) if len_ > 0 else ""))
                        case 4:
                            var len_ = int(sqlite3_column_bytes(st, k))
                            var p = sqlite3_column_blob(st, k)
                            var bs: list[uint8] = []
                            for j in range(len_):
                                bs.append(p[j])
                            row.append(SqlBlob(bs))
                        case _:
                            row.append(SqlNull)
                out.rows.append(row)
            elif step == 101:
                break
            else:
                out.error = c_text(sqlite3_errmsg(db))
                break
        sqlite3_finalize(st)
        out.last_id = sqlite3_last_insert_rowid(db)
        out.changed = int(sqlite3_changes(db))
    return out

def sqlite_driver() -> Driver:
    """SQLite's driver.

    returns: it.
    """
    return Driver("sqlite", sqlite_open, sqlite_run, sqlite_close)
