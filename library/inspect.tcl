# Preserve native introspection for checking procedures after app code has loaded.
proc ::ttrek::web::adapters::protect_inspectors {child} {
    set bindings {}
    foreach subcommand {args default} {
        set command ::tcl::info::$subcommand
        set hidden inspect_$subcommand
        interp eval $child [list rename $command ::$hidden]
        interp hide $child $hidden
        dict set bindings $command [list ::interp invokehidden $child $hidden]
    }
    install_aliases $child $bindings
}

# Require an actual Tcl procedure with three mandatory arguments.
proc ::ttrek::web::adapters::check_handler {child handler} {
    if {[catch {interp invokehidden $child inspect_args $handler} arguments]} {
        error "Missing handler procedure $handler in the app's Tcl files"
    }
    set expected {request params user}
    if {$arguments ne $expected} {
        error "Handler $handler must take exactly {request params user}"
    }
    foreach arg $expected {
        if {[interp invokehidden $child inspect_default $handler $arg ::tcl::info::defaultValue]} {
            error "Handler $handler must declare $arg without a default"
        }
    }
}
