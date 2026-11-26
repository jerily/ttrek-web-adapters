# The app.json manifest

Place `app.json` at the project root. It tells the host which packages to mount, which requests to dispatch to Tcl procedures, and which tables use member-scoped writes. Package versions belong in `ttrek.json`, table definitions in `sql/*.json`, and project settings in `etc/config.ini`.

## Top-level fields

All five fields are required. A static app can use an empty array for each list and serve its homepage from `public/index.html`.

| Field | What to declare |
| --- | --- |
| `format` | The literal string `"ttrek-web-api/1"`. |
| `mounts` | Trusted packages and their URL prefixes. Discover the available packages and required companions with `preview_capabilities`. Declare each companion explicitly. |
| `routerMiddleware` | An empty array. Trusted mounts install their own middleware. |
| `memberWriteProtectedTables` | List every table from `sql/*.json` whose rows only their creator may change. Each name appears once. Use `[]` only when there are no creator-only tables. The app must also enforce its own write rules on every table. |
| `routes` | Up to 32 app routes in registration order. Provide a `GET /` route or a `public/index.html` file. |

## Example

A shop can expose its catalog publicly, let signed-in shoppers update their own cart items, and require an admin grant to change shared product records.

```json
{
  "format": "ttrek-web-api/1",
  "mounts": [{"package": "ttrek-web-user", "prefix": "/account"}],
  "routerMiddleware": [],
  "memberWriteProtectedTables": ["cart_items"],
  "routes": [
    {"id": "catalog", "summary": "Browse products", "methods": ["GET"],
     "path": "/", "handler": ["::app::catalog"]},
    {"id": "cart.add", "summary": "Add a product to the cart", "methods": ["POST"],
     "path": "/cart/items", "handler": ["::app::add_item"],
     "access": {"signedIn": true}, "operations": {"POST": "schemas/add-item.json"}},
    {"id": "product.edit", "summary": "Update a catalog product", "methods": ["POST"],
     "path": "/products/:id", "handler": ["::app::edit_product"],
     "access": {"permission": "app.admin"}}
  ]
}
```

The account package owns `/account` and its descendants. Give each mount a unique single-segment prefix and keep generated routes outside mounted paths. The example also needs a `cart_items` table, the referenced operation file, and a Tcl procedure for each route.

## Route dispatch and access

Each route needs a unique stable lowercase `id`, a nonempty `summary`, a `methods` array containing `GET`, `POST`, or both, a `path`, and a `handler` array with one fully qualified `::app::` procedure name. Define the procedure in `library/*.tcl` or `handlers/app.tcl` with the arguments `{request params user}`. Each method and path combination must be unique. Register literal paths such as `/products/new` before a competing `/products/:id` route. Read the matched ID with `dict get $params id`.

Omit `access` for a public route. For protected routes, mount `ttrek-web-user` and choose exactly one access rule. Use `{"signedIn": true}` for any authenticated member or `{"permission": "app.admin"}` for members with that grant. The host checks access before invoking the handler.

The optional `operations` object maps a method declared on the route to its request schema under `schemas/`. In the example, the host validates the cart POST against `schemas/add-item.json`. The handler can read validated body fields from `dict get $request input body`.

## Table write protection and private reads

Route access determines who can call a handler. For the personal cart above, declare a non-null text `buyer_id` in the app schema. In the signed-in POST, set it from `dict get $user id` on insert and keep it fixed. Match the item and the authenticated buyer in each update or delete. These conditions must enforce the app's policy on their own.

Also include `cart_items` in `memberWriteProtectedTables`. The host creates and populates a separate hidden column with the signed-in creator's ID and uses it to restrict writes. App schemas and handlers use only their declared columns. Reads can span members, so filter the private cart by the authenticated buyer, including when fetching a single item by ID.

For one cart row per buyer and product, declare `{"name":"cart_product","columns":["buyer_id","product_id"],"unique":true,"scope":"member"}` in the table’s `indexes` array. Use both declared columns as the key for an upsert or counter. Ordinary unique keys such as a product’s `public_id` apply across the table.

For shared rows, such as an order updated by both its buyer and fulfillment staff, leave the table out of the creator-only list. Apply the appropriate route permission and row checks for each action.

Use `read_file` on `manuals/handler-adapters/commands.md` for the Tcl handler commands. Run `is_valid` after editing the manifest to check its references and exercise the routes.
