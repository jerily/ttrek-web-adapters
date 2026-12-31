# ttrek-web-adapters

This private Tcl 9.1 package supplies the commands available to generated web handlers. The trusted interpreter loads the package. Each invocation starts with a fresh safe child.

```tcl
package require ttrek-web-adapters 0.3.3
set child [interp create -safe]
try {
    ::ttrek::web::adapters::install $child $templates
    # The worker sets its limits before evaluating app code.
    interp recursionlimit $child 150
    interp limit $child command -value 100000
    interp limit $child time -seconds [expr {[clock seconds] + 1}]
    interp eval $child $module
    ::ttrek::web::adapters::check_handler $child $handler
    ::ttrek::web::adapters::bind_request $child $persistBroker $mountBindings $request $user
    ::ttrek::web::adapters::invoke_page $child $templates $pageProviders $handler $request $params $user
} finally {
    interp delete $child
}
```

`templates` maps app template paths to their contents. `persistBroker` is a trusted command prefix that receives a database operation and its arguments. `mountBindings` maps available handler commands to trusted command prefixes. The host supplies the authenticated request, transaction, mount catalog, process isolation and deadlines. A writable handler can call `support_id shop_orders -prefix ORD` to allocate a spoken order reference. The adapter forwards the operation and its arguments to `persistBroker`. A validator can load and check procedures using the first phase alone.

## PDF conversion

Ordinary request handlers get four calls to `pdf from_text $text`, `pdf from_markdown $markdown`, `pdf to_text ?-pages? -data $bytes` or `pdf metadata -data $bytes`. Existing app procedures named `pdf` keep their meaning. In-memory operations need no Files mount or account.

The alias maps to [tpdf::safe](https://github.com/jerily/tpdf) and translates its errors to `TTREK DATA`. The tpdf package supplies the isolated worker. Conversion returns `503` if the worker cannot start.

## Scoped cache

Before binding request commands, the host sets `dict set mountBindings cache [::ttrek::web::adapters::cache_binding $backend $app_id]`. The backend is a trusted command prefix. Handlers use data commands such as `cache hget settings color`. The generator's `sample_cache` validates the same command shapes and simulates an empty store with successful writes. Layout providers have no cache access.

The broker encodes a nonnegative integer as lowercase Crockford base32. The editor reserves zero. For app 42, `1a:a:`, `1a:m:` and `1a:r:` separate application keys, monitoring history and rate-limit buckets. Only the host chooses a scope. All source and destination keys, key patterns and returned key names are scoped. The reviewed command table in `library/cache.tcl` rejects unknown operations, blocking reads, cross-database copies, arbitrary scripts, raw commands, transactions, subscriptions and administration.

Two fixed atomic operations support the middleware. `cache lpush_trim key value limit ?ttlSeconds?` prepends an entry and caps the list. `cache sliding_window_consume key windowMilliseconds limit` returns 1 for an accepted request or 0 for a full bucket. The host supplies the time and unique member ID. Each middleware invocation runs in its own safe child with only safe command bindings.

## Layouts and packages

Build `pageProviders` at app load with `::ttrek::web::adapters::layout_pages $layoutContexts $templates`, or pass an empty dictionary for an app without registrations. `invoke_page` supplies the request-local `asset` command and calls the selected master’s provider after the handler returns a page. Each provider takes `{request params user}`. [Layout provider and asset reference](https://github.com/jerily/ttrek.ai/blob/main/docs/render.md#shared-layout-context)

Pass the list of declared catalog bundles as the last optional argument to `invoke_page`, after `providerOnly` and `layoutFields`. A handler or layout provider can call `asset use markdown-editor` to register the bundle's stylesheet and ES module for the current page. For a lazy import, `asset resolve markdown-editor` returns the local module URL in `module` and the stylesheet URLs in `css`. The master can include `page-assets.jinja` once or render `layout.css` and `layout.js` directly.

For HTTP handlers, call `::ttrek::web::adapters::bind_http mountBindings $auth $request $context` before `bind_request`. With an account mount, it registers the core `csrf issue` and `csrf verify $token` commands against that session. Pass an empty `auth` for an app without accounts. The generator gets its disposable CSRF provider from `::ttrek::web::adapters::samples`.

The generator uses `::ttrek::web::adapters::install_clock`, `::ttrek::web::adapters::install_csv` and `::ttrek::web::adapters::install_aliases` on its own safe children.

`install` also registers the core `json` command for every handler. [JSON command reference](https://github.com/jerily/ttrek.ai/blob/main/docs/json.md)

Handlers can use `csv parse $text` and `csv encode $rows` without a mount.
Both accept `-delimiter` followed by a comma, tab, semicolon or pipe. The parent
loads `tcsv` and exposes only in-memory operations. Layouts and middleware have
no CSV binding. Parsing preserves strings and headers. Encoding quotes every
field and ends records with CRLF. Each call accepts up to 1 MiB of input and
output, 16,385 records, 64 fields per record, 262,144 cells and 64 KiB per field.

Handlers can call `markdown render_to_html $source ?-tables boolean? ?-images on|off|/root?` without a mount. [Markdown reference](https://github.com/jerily/ttrek.ai/blob/main/docs/markdown.md)

Each package declares its safe command in the `mount` object of its `app.json`. For example, `ttrek-web-user` maps `accounts` to `::ttrek::web::user::safe_interp_accounts`, and `ttrek-web-payments` maps `payments` to `::ttrek::web::payments::safe_interp_payments`. The host and generator bind these commands for trusted, active mounts.

A mounted package can also declare a `widgets` object in its manifest. The host and validator derive the available `widget collect` names from those exports. A generated handler returns `render name fields -widgets $plan` to compose a page from authorized provider fragments. [Handler command reference](https://github.com/jerily/ttrek.ai/blob/main/docs/commands.md)


A package with multiple mounted services can declare `"binding": "instances"` inside its top-level `safeInterp` object. The host passes `bind_instances` its trusted catalog, mount prefixes, service command prefixes, and any request context arguments. Each provider key is a package name for the default mount or `package@id` for a named mount. Each safe target receives the default prefix, context arguments, and only that package's services, keyed by instance ID. Packages that omit the binding property keep their existing singleton command signature.

A provider can register its manifest-declared command by calling `::ttrek::web::adapters::register_safe_interp $package` after defining the target in its handler package. Hosts call `::ttrek::web::adapters::registered_command $package {*}$context` to load the handler and obtain a binding for the current request. Patch uses this path for background tasks.

## Registered assets

Keep the input to `asset add` and `asset update` local. For a registered `public/style.css`, use `asset add theme /style.css`. The current request's trusted CDN mapping supplies the final URL. Mounted package paths such as `/files/_assets/picker.js` follow the same rule. A path without a CDN entry remains local. The adapter rejects external script or stylesheet URLs supplied by a handler.
