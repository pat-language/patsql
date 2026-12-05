# names: Driver Rows DbError
"""The engine seam: a driver is a record of functions (pat has no trait
objects), so an engine's driver is added without touching the rest. A
driver runs SQL text with its parameters and gives every row."""

from value import Value

@clone
class Rows:
    """A statement's outcome.

    columns: the result's column names.
    rows: its rows.
    error: the engine's message ("" when it ran).
    last_id: the key the statement generated (an INSERT's).
    changed: the rows it changed.
    """
    columns: list[str] = []
    rows: list[list[Value]] = []
    error: str = ""
    last_id: int = 0
    changed: int = 0

@clone
class DbError:
    """An engine's error.

    what: the engine's message.
    sql: the statement.
    """
    what: str
    sql: str = ""

    @trait(Error)
    def message(self) -> str:
        """The message.

        returns: the engine's, then the statement.
        """
        return self.what if self.sql == "" else self.what + " [SQL: " + self.sql + "]"

@clone
class Driver:
    """An engine's driver.

    name: the engine ("sqlite").
    open: opens a database from the URL's rest (its handle, or 0 and the
        error).
    run: runs SQL with its parameters.
    close: closes a handle.
    """
    name: str
    open: fn(str) -> (int, str)
    run: fn(int, str, list[Value]) -> Rows
    close: fn(int)
