# Safe interpreter commands

Generated route handlers declare three arguments, `{request params user}`, and return a response. In the syntax below, `?arg?` marks an optional argument and `...` means an argument may repeat.

## Responses and templates

| Syntax | Purpose |
| --- | --- |
| `respond status body ?kind?` | Return a response. The default kind is `text/plain`. Other supported kinds are `text/html` and `application/json`. |
| `respond_json status node` | Serialize a tjson typed node and return an `application/json` response. |
| `redirect location ?status?` | Send an empty redirect response with a Location header. Defaults to 303 See Other. Use 302 for an explicit temporary redirect. |
| `render name fields ?-widgets plan?` | Render a template by its path relative to `templates/`. Pass a dictionary of field names to typed nodes. Return this response from the handler to render an authorized widget plan. |
| `widget collect selection ?selection ...?` | Build a plan for explicitly named widgets exported by this app's trusted mounts. Each selection is `{namespace/name ?properties? ?instance_name?}`. Collection performs zero database reads. |

For `respond` and `respond_json`, supported status codes are 200, 201, 204, 400, 401, 403, 404, 409 and 422. Use an empty body for 204. The response body limit is 1 MiB in UTF-8.

```tcl
proc ::app::welcome {request params user} {
    set name [dict getdef $user display_name Guest]
    return [render welcome.jinja [dict create name [list S $name]]]
}
```

After a successful add-to-cart POST, use `return [redirect /cart]`. The browser follows with a GET, so refreshing the cart page repeats the GET. Return validation feedback directly when the POST fails.

```tcl
proc ::app::dashboard {request params user} {
    set plan [widget collect user/account_actions {forum/recent_discussions {limit 5}}]
    return [render dashboard.jinja {} -widgets $plan]
}
```

Include `widgets.jinja` and use `{{ widget("user/account_actions") }}` for an individual slot. To lay out all explicitly selected slots, include `widgets/collection.jinja`, `widgets/grid.jinja` or `widgets/tabs.jinja`. The grid and tabs use `/_ttrek/widgets/widgets.css` and the module `/_ttrek/widgets/widgets.js`. Denied slots are omitted. A hosted page may request up to 10 instances. The host resolves providers only when the handler returns the widget page.

Supply a path starting with a single `/`, optionally followed by a query string and fragment, such as `/cart?added=1#items`. Use at most 4096 printable ASCII characters. Percent-encode spaces and non-ASCII values with `urlencode`. Backslashes and leading double slashes (including an encoded second slash or backslash) are rejected.

Use `[list S $text]` for a string, `[list N $number]` for a number, `[list BOOL $flag]` for a boolean, `{N null}` for null, `[list L $nodes]` for an array and `[list M $fields]` for an object.

## Identifiers and URLs

| Syntax | Purpose |
| --- | --- |
| `public_id prefix` | Generate a public ID such as `listing_<ksuid>` during a handler call. The prefix starts with a lowercase ASCII letter and contains up to 32 lowercase letters and digits. |
| `urlencode value` | Percent-encode one path segment or query parameter in UTF-8. A literal plus becomes `%2B` and a space becomes `%20`. |
| `decode_uri_component value` | Decode percent escapes using UTF-8. A bare plus becomes a space. |
| `encode_query query` | Encode an assembled query string. Spaces become plus signs. Query delimiters and existing percent escapes are preserved. |

To build a link from a search term, use `set url "/search?q=[urlencode $term]"`. Templates have the corresponding `{{ term|urlencode }}` filter.

## Clock

| Syntax | Purpose |
| --- | --- |
| `clock seconds`, `clock milliseconds`, `clock microseconds` | Read the current Unix time at the indicated precision. |
| `clock scan text -format fmt` | Parse a calendar value into Unix seconds. |
| `clock format seconds -format fmt` | Format Unix seconds as a calendar value. |
| `clock add seconds ?count unit ...?` | Apply integer calendar offsets in order. Units are second, minute, hour, day, weekday, week, month and year, in singular or plural. |

Calendar operations use UTC and the C locale. Scan and format accept `%Y-%m-%d`, `%Y-%m-%dT%H:%M` and `%Y-%m-%dT%H:%M:%S`, with zero-padded fields and years 0001 through 9999.

## Persistence

See the [persist command reference](persist.md) for signatures, expression grammar, and worked queries.

Use `persist subcommand ?arg ...?`. Builders return reusable Tcl dictionaries. The host supplies the connection and table prefix. Writes require a signed-in, same-origin POST. Generate each write so the app enforces its own authorization even without host row protection. Also declare creator-only tables in `app.json` under `memberWriteProtectedTables`. On insert, the host records the signed-in creator in a hidden column accessible only to the host.

For example, declare `seller_id` as non-null text on `listings`. Set it on insert from `dict get $user id`. Accept editable fields such as `title` from the request and keep the seller fixed. In an update or delete, include both the requested listing and the authenticated seller in `db_where`. Check the resulting `rowcount` before reporting success.

Reads can span members on every table. For a signed-in “My listings” page, bind the seller on the list query. To fetch a private detail page, also match the requested `public_id` in the same query.

```tcl
set query [persist db_select listings -columns {public_id title}]
set query [persist db_where $query -expr {seller_id = :seller}]
set result [persist db_execute $query -params [dict create seller [dict get $user id]]]
set rows [dict get $result rows]
```

**Full-text search.** Use `search MATCH :q` to find rows containing any indexed word in the query. Here `search` is a virtual full-text field declared on `listings` with its integer document ID and source columns. `MATCH_SCORE(search, :q)` returns relevance for the same query. Sort it descending to show the strongest matches first.

```tcl
set query [persist db_select listings -expr {public_id, title, MATCH_SCORE(search, :q) AS score}]
set query [persist db_where $query -expr {search MATCH :q}]
set query [persist db_order_by $query -expr {score DESC, public_id ASC}]
set result [persist db_execute $query -params [dict create q {linen jacket}]]
```

For a creator-only cart, list `cart_items` in `memberWriteProtectedTables`. For upserts and counters, declare a unique index with `"scope":"member"` on the non-null app columns `buyer_id` and `product_id`. Pass those columns as the conflict target or counter keys. Bind the buyer from the authenticated user. The host adds its hidden key internally. With a non-null integer `quantity` column, a signed-in add-to-cart POST can increment the quantity for the selected product.

```tcl
set keys [dict create buyer_id [dict get $user id] product_id [dict get $request input body product_id]]
set quantity [persist db_increment cart_items $keys quantity]
```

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
