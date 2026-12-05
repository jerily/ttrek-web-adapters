# ttrek-web-adapters

This private Tcl 9.1 package supplies the commands available to generated web handlers. The trusted interpreter loads the package. Each invocation starts with a fresh safe child.

```tcl
package require ttrek-web-adapters 0.1.23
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

Build `pageProviders` at app load with `::ttrek::web::adapters::layout_pages $layoutContexts $templates`, or pass an empty dictionary for an app without registrations. `invoke_page` supplies the request-local `asset` command and calls the selected master’s provider after the handler returns a page. Each provider takes `{request params user}`. [Layout provider and asset reference](https://github.com/jerily/ttrek.ai/blob/main/docs/render.md#shared-layout-context)

Pass the list of declared catalog bundles as the last optional argument to `invoke_page`, after `providerOnly` and `layoutFields`. A handler or layout provider can call `asset use markdown-editor` to register the bundle's stylesheet and ES module for the current page. For a lazy import, `asset resolve markdown-editor` returns the local module URL in `module` and the stylesheet URLs in `css`. The master can include `page-assets.jinja` once or render `layout.css` and `layout.js` directly.

For HTTP handlers, call `::ttrek::web::adapters::bind_http mountBindings $auth $request $context` before `bind_request`. With an account mount, it registers the core `csrf issue` and `csrf verify $token` commands against that session. Pass an empty `auth` for an app without accounts. The generator gets its disposable CSRF provider from `::ttrek::web::adapters::samples`.

The generator uses `::ttrek::web::adapters::install_clock` and `::ttrek::web::adapters::install_aliases` on its own safe child.

`install` also registers the core `json` command for every handler. [JSON command reference](https://github.com/jerily/ttrek.ai/blob/main/docs/json.md)

Handlers can call `markdown render_to_html $source ?-tables boolean? ?-images on|off|/root?` without a mount. [Markdown reference](https://github.com/jerily/ttrek.ai/blob/main/docs/markdown.md)

Each package declares its safe command in the `mount` object of its `app.json`. For example, `ttrek-web-user` maps `accounts` to `::ttrek::web::user::safe_interp_accounts`, and `ttrek-web-payments` maps `payments` to `::ttrek::web::payments::safe_interp_payments`. The host and generator bind these commands for trusted, active mounts.

A mounted package can also declare a `widgets` object in its manifest. The host and validator derive the available `widget collect` names from those exports. A generated handler returns `render name fields -widgets $plan` to compose a page from authorized provider fragments. [Handler command reference](https://github.com/jerily/ttrek.ai/blob/main/docs/commands.md)


A package with multiple mounted services can declare `"binding": "instances"` inside its top-level `safeInterp` object. The host passes `bind_instances` its trusted catalog, mount prefixes, service command prefixes, and any request context arguments. Each provider key is a package name for the default mount or `package@id` for a named mount. Each safe target receives the default prefix, context arguments, and only that package's services, keyed by instance ID. Packages that omit the binding property keep their existing singleton command signature.

A provider can register its manifest-declared command by calling `::ttrek::web::adapters::register_safe_interp $package` after defining the target in its handler package. Hosts call `::ttrek::web::adapters::registered_command $package {*}$context` to load the handler and obtain a binding for the current request. Patch uses this path for background tasks.
