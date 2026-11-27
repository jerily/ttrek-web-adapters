# Only the host supplies command prefixes. The project selects the mount location.
proc ::ttrek::web::adapters::bind {commandsVar catalog mounts package args} {
    upvar 1 $commandsVar commands
    if {![dict exists $mounts $package]} {return}
    if {![dict exists $catalog $package]} {error "untrusted mount package: $package"}
    package require ttrek-web-core 0.2.0
    set spec [dict get [::ttrek::web::core::manifest $package] mount]
    if {![dict exists $spec safeInterpCommand]} {return}
    set name [dict get $spec safeInterpCommand]
    package require ${package}::handler 1.0
    set target [dict get $spec safeInterpTarget]
    if {[namespace which -command $target] eq {}} {error "missing handler target: $target"}
    dict set commands $name [list $target [dict get $mounts $package] {*}$args]
}

# Use the same signatures, argument checks and URL construction as hosted requests.
proc ::ttrek::web::adapters::samples {catalog mounts method user {permission {}} {groups {}}} {
    set commands {}
    set writer {}
    if {$method eq "POST" && [dict exists $user id] && $permission eq "app.admin"} {
        set writer [list ::ttrek::web::adapters::sample_membership $groups]
    }
    bind commands $catalog $mounts ttrek-web-user [dict create google_login [list expr true] permissions [list $permission] membership $writer]
    set allowed [expr {$method eq "POST" && [dict exists $user id]}]
    bind commands $catalog $mounts ttrek-web-payments [list expr true] $allowed ::ttrek::web::adapters::sample_payment
    set elements [widget_catalog $catalog $mounts]
    if {[dict size $elements]} {
        dict set commands widget [list ::ttrek::web::adapters::widget_command $elements]
        dict set commands -widget-page [list ::ttrek::web::adapters::sample_widgets $elements $user $permission]
    }
    return $commands
}

proc ::ttrek::web::adapters::widget_catalog {catalog mounts} {
    foreach package [dict keys $mounts] {
        if {![dict exists $catalog $package]} {error "untrusted mount package: $package"}
    }
    package require ttrek-web-widgets 0.1.1
    ::ttrek::web::widgets::catalog [dict keys $mounts]
}

proc ::ttrek::web::adapters::widget_command {elements operation args} {
    if {$operation ne "collect"} {error "unknown widget operation: $operation"}
    ::ttrek::web::widgets::collect $elements {*}$args
}

# Validation exercises the same property and access contracts with an empty
# display fragment for each eligible slot. Live preview uses the real providers.
proc ::ttrek::web::adapters::sample_widgets {elements user permission plan} {
    set order {}
    set fragments {}
    dict for {key instance} [::ttrek::web::widgets::selections $elements $plan] {
        set rule [dict get $elements [lindex $instance 0] access]
        if {$rule ne {} && (![dict exists $user id] ||
            ([dict exists $rule permission] && [dict get $rule permission] ne $permission))} continue
        lappend order [list S $key]
        dict set fragments $key {S {}}
    }
    dict create widget_order [list L $order] widget_fragments [list M $fragments]
}

proc ::ttrek::web::adapters::sample_membership {groups operation group uid} {
    if {![dict exists $groups $group]} {return -code error -errorcode {TTREK DATA 404} "Unknown group."}
    return {}
}

proc ::ttrek::web::adapters::sample_payment {operation args} {
    if {$operation eq "order_checkout"} {return [dict create id checkout_000000000000000000000000000]}
    if {$operation eq "close_checkout"} {return canceled}
    return unbound
}
