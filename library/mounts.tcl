package require ttrek-web-i18n 0.1.6
package require ttrek-web-core 0.2.16

# Add safe commands backed by the account mount for this HTTP request.
proc ::ttrek::web::adapters::bind_http {commandsVar auth request context} {
    upvar 1 $commandsVar commands
    foreach {command package} {ai ttrek-web-ai email ttrek-web-mail-sender patch ttrek-web-patch} {
        if {[dict exists $commands $command]} {
            dict set commands $command [list ::ttrek::web::adapters::localized_service $package $context [dict get $commands $command]]
        }
    }
    if {[dict exists $context i18n_mount]} {
        dict set commands package_copy [list ::ttrek::web::adapters::route_copy $context]
    }
    if {$auth ne {}} {
        dict set commands csrf [list ::ttrek::web::core::safe_interp_csrf [list ::ttrek::web::user::csrf $auth] $request $context]
    }
}

proc ::ttrek::web::adapters::localized_service {package context command args} {
    try {
        {*}$command {*}$args
    } trap {TTREK DATA} {message options} {
        return -options $options [::ttrek::web::i18n::display_message $package $context $message]
    }
}

# Restricted package routes can read only their own shipped UI catalogs.
proc ::ttrek::web::adapters::route_copy {context package {output widgets}} {
    set catalogs {ttrek-web-team team_ui ttrek-web-ticket-tracker ticket_tracker_ui}
    set page [dict get $catalogs $package]
    package require ttrek-web-i18n 0.1.6
    if {$output eq "labels"} {return [::ttrek::web::i18n::labels $package $page $context]}
    ::ttrek::web::i18n::package_fields $package $page $context
}

# Bind a trusted package's safe command using its declared mount or instance convention.
proc ::ttrek::web::adapters::bind {commandsVar catalog mounts package args} {
    upvar 1 $commandsVar commands
    set providers [dict filter $mounts key $package "$package@*"]
    if {![dict size $providers]} {return}
    if {![dict exists $catalog $package]} {error "untrusted mount package: $package"}
    set spec [::ttrek::web::core::manifest $package]
    if {![dict exists $spec safeInterp command]} {return}
    set name [dict get $spec safeInterp command]
    package require ${package}::handler 1.0
    set target [dict get $spec safeInterp target]
    if {[namespace which -command $target] eq {}} {error "missing handler target: $target"}
    set prefix [dict getdef $providers $package {}]
    if {[dict getdef $spec safeInterp binding mount] eq "instances"} {
        set services [lindex $args end]
        set instances {}
        foreach key [dict keys $providers] {
            if {![dict exists $services $key]} {continue}
            set id [lindex [split $key @] 1]
            if {$id eq {}} {set id default}
            dict set instances $id [dict get $services $key]
        }
        if {![dict size $instances]} {return}
        set args [lreplace $args end end $instances]
    }
    dict set commands $name [list $target $prefix {*}$args]
    if {$package eq "ttrek-web-address-book"} {
        dict set commands address_book_picker [list $target $prefix {*}$args picker]
    }
}

# Bind every package represented by the host's per-instance services.
proc ::ttrek::web::adapters::bind_instances {commandsVar catalog mounts services args} {
    upvar 1 $commandsVar commands
    set packages {}
    foreach key [dict keys $services] {dict set packages [lindex [split $key @] 0] 1}
    foreach package [dict keys $packages] {
        if {![dict exists $catalog $package]} {error "untrusted mount package: $package"}
        set spec [::ttrek::web::core::manifest $package]
        if {[dict getdef $spec safeInterp binding mount] eq "instances"} {
            bind commands $catalog $mounts $package {*}$args $services
        }
    }
}

# Provide an empty data source when the generator checks a mounted service.
proc ::ttrek::web::adapters::sample_service {args} {
    return {}
}

# Use the same signatures, argument checks and URL construction as hosted requests.
proc ::ttrek::web::adapters::samples {catalog mounts method user {permission {}} {groups {}} {capabilities {}} {googleAvailable false}} {
    set commands {}
    set writer {}
    if {$method eq "POST" && [dict exists $user id] && $permission eq "groups.manage"} {
        set writer [list ::ttrek::web::adapters::sample_membership $groups]
    }
    set accountContext [dict create google_login [list string is true -strict $googleAvailable] permissions [list $permission] membership $writer]
    if {[dict exists $user id]} {
        if {$permission eq "groups.permissions.manage"} {
            dict set accountContext list_groups [list lsort [dict keys $groups]]
            if {$method eq "POST"} {dict set accountContext manage_named_group [list apply {{op group} {return $group}}]}
        }
        if {$method eq "POST" && [dict exists $mounts ttrek-web-team]} {
            dict set accountContext create_workspace_group [list apply {{workspace} {return workspace_sample}}]
        }
        dict set accountContext public_profile [list apply {{uid} {return {display_name Member}}}]
    }
    bind commands $catalog $mounts ttrek-web-user $accountContext
    if {[dict exists $mounts ttrek-web-user]} {
        dict set commands csrf [list ::ttrek::web::core::safe_interp_csrf [list ::ttrek::web::adapters::sample_csrf $user] {} {}]
    }
    set allowed [expr {$method eq "POST" && [dict exists $user id]}]
    set access [expr {$allowed && $permission eq "payments.publish" ? "catalog_admin" : ($method eq "GET" && [dict exists $user id] ? "account_read" : $allowed)}]
    if {$allowed && "checkout_submit" in $capabilities} {
        set access [dict create access $access checkout_actions checkout_submit]
    }
    bind commands $catalog $mounts ttrek-web-payments [list expr true] $access ::ttrek::web::adapters::sample_payment
    set services {}
    foreach key [dict keys $mounts] {
        set package [lindex [split $key @] 0]
        if {![dict exists $catalog $package]} {error "untrusted mount package: $package"}
        set spec [::ttrek::web::core::manifest $package]
        if {[dict getdef $spec safeInterp binding mount] eq "instances"} {
            set service ::ttrek::web::adapters::sample_service
            package require ${package}::handler 1.0
            set sample [dict get $spec safeInterp target]_sample
            if {[namespace which -command $sample] ne {}} {set service [list $sample [dict get $mounts $key] $allowed]}
            dict set services $key $service
        }
    }
    bind_instances commands $catalog $mounts $services [dict getdef $user id {}]
    route_packages commands $mounts
    set elements [widget_catalog $catalog $mounts]
    if {[dict size $elements]} {
        dict set commands widget [list ::ttrek::web::adapters::widget_command $elements]
        dict set commands -widget-page [list ::ttrek::web::adapters::sample_widgets $elements $user $permission]
    }
    return $commands
}

# Read widget declarations for the trusted providers and their named instances.
proc ::ttrek::web::adapters::widget_catalog {catalog mounts} {
    foreach provider [dict keys $mounts] {
        set package [lindex [split $provider @] 0]
        if {![dict exists $catalog $package]} {error "untrusted mount package: $package"}
    }
    package require ttrek-web-widgets 0.1.7
    ::ttrek::web::widgets::catalog [dict keys $mounts]
}

# Collect a safe handler's selections from the mounted widget catalog.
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

# Disposable validation sessions have no account store or signing keys.
proc ::ttrek::web::adapters::sample_csrf {user operation request context submitted} {
    set token [expr {[dict exists $user id] ? "sample-csrf" : ""}]
    if {$operation eq "issue"} {return $token}
    expr {$token ne "" && $submitted eq $token}
}

# Check that a sample membership change names a configured group.
proc ::ttrek::web::adapters::sample_membership {groups operation group uid} {
    if {![dict exists $groups $group]} {return -code error -errorcode {TTREK DATA 404 ttrek-web-adapters} "Unknown group."}
    return {}
}

# A disposable checkout used for handler validation without a provider connection.
proc ::ttrek::web::adapters::sample_checkout {id operation args} {
    set terms {amount 100 currency usd credits 0}
    set mode payment
    set title "Order payment"
    switch -- $operation {
        order_checkout {dict set terms amount [lindex $args 0]; dict set terms currency [lindex $args 1]}
        offer_checkout {set title [lindex $args 0]}
        setup_checkout {
            set title "Save a payment method"
            set terms {currency usd usage off_session}
            set mode setup
        }
    }
    dict create id $id mode $mode title $title terms $terms fields postal_code \
        allowed_payment_methods card link_wallet never publishable_key pk_test_sample
}

proc ::ttrek::web::adapters::sample_confirmation {flow card {cards {}}} {
    set mode [expr {[dict get $flow mode] eq "setup" ? "setup" : "payment"}]
    set result [dict create mode $mode client_secret sample_secret]
    if {$card ne {}} {
        if {$mode eq "setup"} {throw {TTREK DATA 400} "Saved-card selection is unavailable for this checkout."}
        if {$card ni [lmap choice $cards {dict get $choice id}]} {throw {TTREK DATA 404} "Saved card unavailable."}
        dict set result payment_method pm_sample
    }
    return $result
}

proc ::ttrek::web::adapters::sample_payment {operation args} {
    if {$operation eq "update_card_expiry"} {throw {TTREK DATA 404} "Saved card unavailable."}
    if {$operation in {catalog saved_cards}} {return {}}
    set reservations {order_checkout offer_checkout setup_checkout}
    if {$operation in $reservations} {
        return [dict create id [format "checkout_%027d" [lsearch -exact $reservations $operation]]]
    }
    if {$operation in {checkout_submit checkout_details}} {
        set id [lindex $args 0]
        foreach reserve $reservations {
            if {$id eq [dict get [sample_payment $reserve] id]} {
                set flow [sample_checkout $id $reserve 100 usd]
                if {$operation eq "checkout_submit"} {return [sample_confirmation $flow [lindex $args 1]]}
                return $flow
            }
        }
        throw {TTREK DATA 404} "Unknown checkout"
    }
    if {$operation eq "billing_summary"} {
        set result [dict create support_id ACCT-100-000-001 sections {}]
        if {[lindex $args 0] eq "history_only"} {return $result}
        return [dict merge $result {groups {} scheduled {} switches {} balance 0 enabled 0 minimum 0 notice {} agreement {} cancellation_modes period_end automatic 0 switch_mode immediate recover 0 publishable_key {}}]
    }
    if {$operation eq "group_status"} {return [dict create state available]}
    if {$operation eq "create_offer"} {return [dict create product_id prod_sample price_id price_sample lookup_key [lindex $args 0]]}
    if {$operation eq "close_checkout"} {return canceled}
    return unbound
}

# Team and tracker store their data through the app's request transaction.
proc ::ttrek::web::adapters::route_packages {commandsVar mounts} {
    upvar 1 $commandsVar commands
    foreach package {ttrek-web-team ttrek-web-ticket-tracker} {
        if {[dict exists $mounts $package]} {dict set commands -route-packages $package [dict get $mounts $package]}
    }
}

# Evaluate a list constructed by trusted code in the restricted route interpreter.
proc ::ttrek::web::adapters::route_service {child procedure request user operation args} {
    interp eval $child [list $procedure $request $user $operation {*}$args]
}

proc ::ttrek::web::adapters::bind_route_packages {child commandsVar packages request user} {
    upvar 1 $commandsVar commands
    if {[dict size $packages] && ![dict exists $commands package_copy]} {
        dict set commands package_copy [list ::ttrek::web::adapters::route_copy {}]
    }
    dict for {package prefix} $packages {
        switch -- $package {
            ttrek-web-team {set procedure ::app::team_command}
            ttrek-web-ticket-tracker {set procedure ::app::ticket_tracker_command}
            default {error "Unknown safe route package: $package"}
        }
        package require ${package}::handler 1.0
        set spec [::ttrek::web::core::manifest $package]
        set name [dict get $spec safeInterp command]
        set services [dict create workspace [list ::ttrek::web::adapters::route_service $child $procedure $request $user]]
        if {$package eq "ttrek-web-team" && [dict exists $commands $name]} {
            set invitation [list {*}[dict get $commands $name] invitation]
            dict set commands invitation $invitation
            dict set services invitation $invitation
        }
        dict set commands $name [list [dict get $spec safeInterp target] $prefix [dict getdef $user id {}] $services]
    }
}

# Packages register their manifest-declared target when their handler loads.
proc ::ttrek::web::adapters::register_safe_interp {package} {
    variable registered
    set declaration [dict get [::ttrek::web::core::manifest $package] safeInterp]
    set name [dict get $declaration command]
    set target [dict get $declaration target]
    if {[namespace which -command $target] eq {}} {error "Missing safe interpreter target: $target"}
    dict set registered $package [list $name $target]
}

# Return a registered command with context fixed by the current request or callback.
proc ::ttrek::web::adapters::registered_command {package args} {
    variable registered
    package require ${package}::handler 1.0
    if {![info exists registered] || ![dict exists $registered $package]} {
        error "Package did not register its safe interpreter command: $package"
    }
    lassign [dict get $registered $package] name target
    return [dict create $name [list $target {*}$args]]
}
