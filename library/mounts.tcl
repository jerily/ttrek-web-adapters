# Only the host supplies command prefixes. The project selects the mount location.
proc ::ttrek::web::adapters::bind {commandsVar catalog mounts package args} {
    upvar 1 $commandsVar commands
    if {![dict exists $mounts $package]} {return}
    if {![dict exists $catalog $package]} {error "untrusted mount package: $package"}
    package require ttrek-web-core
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
    return $commands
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
