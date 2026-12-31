package require -exact ttrek-web-adapters::manifest 0.3.3
package require Tcl 9.1
namespace eval ::ttrek::web::adapters {
    variable root [file dirname [file dirname [file normalize [info script]]]]
    foreach module {clock csv pdf response persist inspect cache middleware mounts page-assets layout} {
        source [file join $root library $module.tcl]
    }
    unset module
}

# Collect provider completions for one request and run them after its transaction closes.
proc ::ttrek::web::adapters::with_request {script} {
    variable completions
    if {[info exists completions]} {return [uplevel 1 $script]}
    set completions {}
    try {uplevel 1 $script} finally {
        set pending $completions
        unset completions
        foreach command $pending {
            if {[catch {{*}$command}]} {puts stderr "Could not finalize a package operation."}
        }
    }
}

# Defer a provider operation when the caller owns a request transaction.
proc ::ttrek::web::adapters::after_request {command} {
    variable completions
    if {![info exists completions]} {return 0}
    lappend completions $command
    return 1
}

# Bind trusted command prefixes as Tcl lists, including any fixed arguments.
proc ::ttrek::web::adapters::install_aliases {child bindings} {
    dict for {name prefix} $bindings {
        interp alias $child $name {} {*}$prefix
    }
}

# Prepare a fresh child for evaluating generated app definitions.
proc ::ttrek::web::adapters::install {child templates} {
    install_base $child $templates
    install_csv $child
}

# Middleware shares the basic bindings without the handler's CSV command.
proc ::ttrek::web::adapters::install_base {child templates} {
    if {![interp issafe $child]} {error "Expected a safe handler interpreter"}
    package require cmark_gfm 0.1.1
    package require jinja2 0.2.0
    package require tjson 1.0.30
    package require twebserver 1.47.60
    foreach name {interp after update vwait package chan puts read gets flush fileevent coroutine} {
        if {$name in [interp eval $child {info commands}]} {interp hide $child $name restricted_$name}
    }
    interp eval $child {namespace eval ::app {}; namespace eval ::persist {}}
    install_clock $child
    install_aliases $child [dict create \
        ::encode_query ::twebserver::encode_query \
        ::urlencode ::twebserver::encode_uri_component \
        ::decode_uri_component ::ttrek::web::adapters::decode_uri_component \
        ::markdown ::ttrek::web::adapters::markdown \
        ::json ::ttrek::web::core::safe_interp_json \
        ::respond ::ttrek::web::adapters::respond \
        ::respond_json ::ttrek::web::adapters::respond_json \
        ::redirect ::ttrek::web::adapters::redirect \
        ::render [list ::ttrek::web::adapters::render $templates]]
    protect_inspectors $child
    install_persist $child
}

proc ::ttrek::web::adapters::markdown {subcommand source args} {
    if {$subcommand ne "render_to_html"} {error "expected markdown render_to_html"}
    return [::cmark_gfm::render_gfm_html $source -images off {*}$args]
}

# The worker enables these operations after checking the loaded procedures.
proc ::ttrek::web::adapters::bind_request {child persistBroker mountBindings {request {}} {user {}}} {
    install_pdf $child
    set packages [dict getdef $mountBindings -route-packages {}]
    dict unset mountBindings -route-packages
    bind_route_packages $child mountBindings $packages $request $user
    set bindings [dict create ::public_id ::ttrek::web::adapters::public_id \
        ::support_id [list {*}$persistBroker support_id]]
    bind_persist $child $persistBroker
    dict for {name prefix} [dict remove $mountBindings -widget-page] {dict set bindings ::$name $prefix}
    install_aliases $child $bindings
}

package provide ttrek-web-adapters 0.3.3
