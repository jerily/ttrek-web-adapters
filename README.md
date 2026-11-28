# ttrek-web-adapters

This private Tcl 9.1 package supplies the commands available to generated web handlers. The trusted interpreter loads the package. Each invocation starts with a fresh safe child.

```tcl
package require ttrek-web-adapters 1.0.0
set child [interp create -safe]
try {
    ::ttrek::web::adapters::install $child $templates
    # The worker sets its limits before evaluating app code.
    interp recursionlimit $child 150
    interp limit $child command -value 100000
    interp limit $child time -seconds [expr {[clock seconds] + 1}]
    interp eval $child $module
    ::ttrek::web::adapters::check_handler $child $handler
    ::ttrek::web::adapters::bind_request $child $persistBroker $mountBindings
    interp eval $child [list $handler $request $params $user]
} finally {
    interp delete $child
}
```

`templates` maps app template paths to their contents. `persistBroker` is a trusted command prefix that receives a database operation and its arguments. `mountBindings` maps available handler commands to trusted command prefixes. The host supplies the authenticated request, transaction, mount catalog, process isolation and deadlines. A validator can load and check procedures using the first phase alone.

The generator uses `::ttrek::web::adapters::install_clock` and `::ttrek::web::adapters::install_aliases` on its own safe child.

Each package declares its safe command in the `mount` object of its `app.json`. For example, `ttrek-web-user` maps `accounts` to `::ttrek::web::user::safe_interp_accounts`, and `ttrek-web-payments` maps `payments` to `::ttrek::web::payments::safe_interp_payments`. The host and generator bind these commands for trusted, active mounts.

A mounted package can also declare a `widgets` object in its manifest. The host and validator derive the available `widget collect` names from those exports. A generated handler returns `render name fields -widgets $plan` to compose a page from authorized provider fragments. [Handler command reference](https://github.com/jerily/ttrek.ai/blob/main/docs/commands.md)


A package with multiple mounted services can declare `"safeInterpBinding": "instances"` alongside its safe command and target. The host passes `bind_instances` its trusted catalog, mount prefixes, service command prefixes, and any request context arguments. Each provider key is a package name for the default mount or `package@id` for a named mount. Each safe target receives the default prefix, context arguments, and only that package's services, keyed by instance ID. Packages that omit the binding property keep their existing singleton command signature.

### The `aws` command in a safe handler

A trusted host calls `bind_aws commands $services $capabilities` for the authorized request. The safe handler receives one `aws` command when at least one subcommand is granted. Each route grant enables only the matching subcommand. The host supplies the service clients and destinations.

| Safe command | Route capability | Trusted service configuration |
| --- | --- | --- |
| `aws invoke_lambda TASK ?typedArgumentDict?` | `aws_lambda:TASK` | `lambda tasks` maps approved task names to Tcl command prefixes. Optional `context` and `options` are host-owned. |
| `aws queue_message BODY` | `aws_sqs` | `sqs client` is an SDK client and `sqs queue_url` is the app's queue. |
| `aws send_email TO SUBJECT TEXT` | `aws_ses` | `ses client`, `ses from` and an exact `ses recipients` list fix the sender and allowed recipients. |

For member mail, resolve the approved mailbox from the authenticated account in trusted code. Self-invocation is asynchronous. Queue bodies and email text accept up to 64 KiB of UTF-8.
