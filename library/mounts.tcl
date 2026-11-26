proc ::ttrek::web::adapters::fail {status message} {
    return -code error -errorcode [list TTREK DATA $status] $message
}

# Only the host supplies command prefixes. The project selects the mount location.
proc ::ttrek::web::adapters::bind {commandsVar catalog mounts package args} {
    upvar 1 $commandsVar commands
    if {![dict exists $mounts $package]} {return}
    set name [dict get $catalog $package handlerCommand]
    dict set commands $name [list ::ttrek::web::adapters::$name [dict get $mounts $package] {*}$args]
}

# Use the same signatures, argument checks and URL construction as hosted requests.
proc ::ttrek::web::adapters::samples {catalog mounts method user} {
    set commands {}
    bind commands $catalog $mounts ttrek-web-user [list expr true]
    set allowed [expr {$method eq "POST" && [dict exists $user id]}]
    bind commands $catalog $mounts ttrek-web-payments [list expr true] $allowed ::ttrek::web::adapters::sample_payment
    return $commands
}

proc ::ttrek::web::adapters::accounts {prefix enabled operation returnTo} {
    if {$operation ne "google_login"} {fail 400 "Unknown accounts operation."}
    package require ttrek-web-user
    if {[::ttrek::web::user::safe_return_to $returnTo] eq {}} {fail 422 "Expected a local return path."}
    set url {}
    set available [{*}$enabled]
    if {$available} {set url "$prefix/login[::ttrek::web::user::return_query $returnTo]"}
    return [dict create enabled $available login_url $url]
}

proc ::ttrek::web::adapters::payments {prefix available allowed backend operation args} {
    if {$operation eq "availability"} {
        if {[llength $args]} {fail 422 "Expected payments availability without arguments."}
        return [{*}$available]
    }
    if {!$allowed} {fail 403 "Payments require a signed-in same-origin POST on the current preview."}
    switch -- $operation {
        order_checkout {
            lassign $args amount currency
            if {[llength $args] != 2 || ![regexp {^[1-9][0-9]{0,7}$} $amount] || ![regexp {^[a-z]{3}$} $currency]} {
                fail 422 "Expected a positive minor-unit amount and a lowercase currency."
            }
            set order [{*}$backend order_checkout $amount $currency]
            set id [dict get $order id]
            return [dict create id $id checkout_url $prefix/orders/$id]
        }
        payment_status - close_checkout {
            if {[llength $args] != 1 || ![regexp {^checkout_[A-Za-z0-9]{27}$} [lindex $args 0]]} {
                fail 422 "Expected a checkout ID."
            }
            return [{*}$backend $operation [lindex $args 0]]
        }
        default {fail 400 "Unknown payments operation."}
    }
}

proc ::ttrek::web::adapters::sample_payment {operation args} {
    if {$operation eq "order_checkout"} {return [dict create id checkout_000000000000000000000000000]}
    if {$operation eq "close_checkout"} {return canceled}
    return unbound
}
