# persist

Call `persist subcommand ?arg ...?` in an app handler. Supply logical table names from the app schema. The host supplies the connection, table prefix, and transaction. A builder returns a new Tcl dictionary each time. Assign its result to keep the added clause.

**Database operations.** Each syntax below follows `persist`.

| Syntax | Purpose |
| --- | --- |
| `db_dialect` | Return the active SQL dialect. |
| `db_tables` | List logical table names declared by the app. |
| `db_execute statement ?-params dict? ?-nulls names?` | Execute a statement. Returns `columns`, `rows` (a list of dictionaries), and `rowcount` (−1 for SELECT). SELECT pages hold at most 100 rows. |
| `db_foreach_row var statement ?-params dict? ?-nulls names? script` | Execute once, bind each returned row to the caller's variable and evaluate the script. Returns the number visited, including a row that triggers `break`. |
| `db_increment table keys column ?-initial dict? ?-types dict?` | Atomically increment an integer counter for a declared unique key. Supply key/value pairs in `keys` and optional creation values in `-initial`. Returns the new count. |

**Expressions.** In grouped rows, each command takes the arguments in the middle column.

| Subcommand | Arguments | Purpose |
| --- | --- | --- |
| `db_table` | `name ?-schema schema? ?-as alias?` | Build a table reference. Use logical app tables for execution. |
| `db_col`, `db_star` | `name ?-table qualifier?` for a column, `?table?` for a star | Reference a column or project all columns. |
| `db_value`, `db_param` | `value ?-type type?`, `name ?-type type?` respectively | Bind a literal or declare a named parameter. |
| `db_null` | none | Construct SQL NULL. |
| `db_expr` | `text` | Parse one SQL-style expression. Use braces around literal expression text. |
| `db_eq`, `db_ne`, `db_lt`, `db_le`, `db_gt`, `db_ge`, `db_like` | `left right` | Compare two expression nodes for equality, inequality, ordering or a LIKE pattern. |
| `db_add`, `db_sub`, `db_mul`, `db_div` | `left right` | Add, subtract, multiply or divide. |
| `db_in`, `db_not_in` | `expression expressionList` | Test membership or its inverse. |
| `db_and`, `db_or` | `expression ?expression ...?` | Combine predicates. |
| `db_not`, `db_is_null`, `db_is_not_null` | `expression` | Negate a predicate or test for NULL or a present value. |
| `db_asc`, `db_desc` | `expression` | Specify ascending or descending sort order. |
| `db_sum`, `db_avg`, `db_min`, `db_max` | `expression` | Compute a sum, average, minimum or maximum. |
| `db_count` | `?expression?` | Count rows by default, or count non-NULL values of the expression. |
| `db_alias` | `expression name` | Name an output column. |

**Statements and schemas.** Each syntax below follows `persist`. Where a clause accepts `-expr text`, predicates take one expression and projections, grouping and ordering accept comma-separated expressions.

| Syntax | Purpose |
| --- | --- |
| `db_select table ?-columns columnList?` or `db_select table -expr text` | Start a SELECT. The default projection is all columns. |
| `db_insert table`, `db_update table`, `db_delete table` | Start an INSERT, UPDATE or DELETE statement. |
| `db_values statement dict ?-expressions?` | Assign columns for INSERT or UPDATE. Values are bound data by default. |
| `db_on_conflict statement columnList assignments ?-expressions?` | Set an INSERT conflict target and update assignments. An empty assignment dictionary skips the conflicting insert. |
| `db_where statement predicate`, `db_having statement predicate` | Add a row or group filter. Both also accept `-expr text` in place of the predicate. |
| `db_join statement table predicate ?-type type?` | Append an inner (default) or left join. The predicate can also be supplied as `-expr text`. |
| `db_order_by statement expr ?expr ...?`, `db_group_by statement expr ?expr ...?` | Append sorting or grouping expressions. Both also accept `-expr text`. |
| `db_returning statement expr ?expr ...?` | Project columns from a write. Also accepts `-expr text`. |
| `db_limit statement count`, `db_offset statement count` | Set a page size or starting offset. |
| `db_distinct statement boolean` | Enable or disable duplicate elimination. |
| `db_clear statement clause` | Remove a previously set clause. |
| `db_compile statement ?-dialect dialect? ?-params dict? ?-nulls names? ?-prefix name?` | Inspect generated SQL, bindings and required parameters without executing. |
| `db_define_table name columnDict ?-schema schema? ?-primary_key names? ?-unique columnLists? ?-foreign_keys definitions?` | Build a table definition in memory. |
| `db_schema_sql definition ?-dialect dialect? ?-prefix name?` | Generate CREATE TABLE SQL for inspection. Declare installed tables in the project's schema files. |

## Expression text

Brace expression text in Tcl. Write column names directly and bind request values with named parameters. For example, the handler can build a search pattern in Tcl and pass it as data.

```tcl
set pattern "%$search%"
set q [persist db_select products -expr {category, COUNT(*) AS matches}]
set q [persist db_where $q -expr {title LIKE :pattern AND price >= :minimum}]
set q [persist db_group_by $q -expr {category}]
set q [persist db_order_by $q -expr {matches DESC, category ASC}]
set q [persist db_limit $q 20]
set result [persist db_execute $q -params [dict create pattern $pattern minimum 0]]
set rows [dict get $result rows]
```

The parser accepts the following operators in order of binding strength, strongest first.

| Operators | Meaning |
| --- | --- |
| Unary `+`, `-` | Numeric sign |
| `*`, `/` | Multiplication and division |
| Binary `+`, `-` | Addition and subtraction |
| `=`, `!=`, `<>`, `<`, `<=`, `>`, `>=`, `[NOT] IN (...)`, `[NOT] LIKE`, `IS [NOT] NULL` | Comparison |
| `NOT` | Logical negation |
| `AND` | Both predicates |
| `OR` | Either predicate |

Use parentheses for grouping. Arithmetic at the same precedence groups left to right. Write ranges as `price >= :low AND price <= :high`. For membership use `category IN (:first, :second)` with one binding per item. An empty IN list evaluates to false, and an empty NOT IN list evaluates to true.

Function calls support `COUNT`, `SUM`, `AVG`, `MIN`, and `MAX`. Use `COUNT(*)` for rows and `COUNT(column)` for present values. Calculate other transformations in Tcl or express them with supported operators. Projection aliases require `AS`. Use `ASC` or `DESC` in ordering. A standalone `db_expr` parses a single expression. Use the clause's `-expr` form for a comma-separated list.

Keywords ignore case. Bare identifiers and parameter names start with an ASCII letter or underscore, followed by letters, digits, or underscores. Use `table.column` for a qualified reference. Double quotes or backticks delimit identifiers, and doubling the enclosing quote escapes it. Single quotes delimit string literals, with two single quotes for an embedded quote. Other literals include decimal integers, fractional or exponent numbers, TRUE, FALSE, and NULL. The parser accepts expression syntax only. A `TPERSIST PARSE n` error locates the **one-based character position in the expression text**.

## Composing and binding statements

Repeated WHERE and HAVING clauses combine with AND. JOIN, GROUP BY, ORDER BY, and RETURNING append entries. LIMIT and OFFSET take nonnegative integers and replace their previous values. In builder form, pass expression nodes to operators. For example:

```tcl
set q [persist db_select products -columns {title price}]
set price [persist db_col price]
set minimum [persist db_param minimum -type integer]
set q [persist db_where $q [persist db_ge $price $minimum]]
set result [persist db_execute $q -params {minimum 100}]
```

Parameter dictionary keys omit the colon. Supply each named parameter once. Bind SQL NULL with `-nulls {name ...}` and omit those names from `-params`. The default type is `auto`. Explicit types are `text`, `integer`, `bigint`, `real`, `double`, `boolean`, `binary`, `decimal`, `date`, and `timestamp`.

For writes, `db_values` merges assignment dictionaries. Repeated keys replace earlier values. With `-expressions`, supply a node for every assigned value. A signed-in, same-origin POST can update the current seller's product as follows.

```tcl
set q [persist db_values [persist db_update products] [dict create title $title]]
set q [persist db_where $q -expr {public_id = :product AND seller_id = :seller}]
set result [persist db_execute $q -params [dict create product $id seller [dict get $user id]]]
set changed [dict get $result rowcount]
```

Use `db_clear` to drop a clause such as `where`, `having`, `group_by`, `order_by`, `joins`, `returning`, `limit`, `offset`, `distinct`, `values`, or `on_conflict`. Clearing `where` on an update or delete removes the app’s row filter.

For conflict updates, pass the columns of a declared unique key and the assignments for the existing row. For counters, pass a dictionary of non-null unique key values and the name of a non-null integer or bigint column. The optional `-initial` dictionary supplies additional fields for a new row. Any `-types` entries must match the declared column types. On member-scoped indexes, use the declared app columns. See [Persistence](commands.md#persistence) for the cart example and ownership rules.

## Inspecting a statement or schema

`db_compile` returns a dictionary with `sql`, `params`, `types`, `required`, and `dialect`. Unbound names appear in `required`. Compilation defaults to SQLite and supports `sqlite`, `postgresql`, and `mysql`. To inspect the active dialect, pass `-dialect [persist db_dialect]`.

For `db_define_table`, map column names to dictionaries with a required `type` and optional constraints such as `not_null`, `primary_key`, or `unique`. For example:

```tcl
set definition [persist db_define_table products {id {type integer primary_key 1} title {type text not_null 1}}]
set ddl [persist db_schema_sql $definition]
```

Declare tables for installation in the app's schema files. See the [app manifest manual](app-json.md).
