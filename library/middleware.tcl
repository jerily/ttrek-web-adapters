# Only the trusted host loads these packages. Their source is data here and
# is evaluated exclusively in a fresh safe child. No child chooses a target
# command, a router, a connection, an identity or another mount's namespace.
proc ::ttrek::web::adapters::register_middleware {name path} {
    variable middlewareModules
    if {$name ni {reqmon ratelimit}} {error "Unknown operational middleware"}
    dict set middlewareModules $name [::ttrek::web::core::read_text $path]
    set ns ::ttrek::web::$name
    namespace eval $ns {}
    interp alias {} ${ns}::mount {} ::ttrek::web::adapters::middleware_mount $name
    interp alias {} ${ns}::fields {} ::ttrek::web::adapters::middleware_fields $name
    if {$name eq "reqmon"} {
        interp alias {} ${ns}::logs {} ::ttrek::web::adapters::middleware_logs
    }
}

proc ::ttrek::web::adapters::middleware_call {name cache bindings callback args} {
    variable middlewareModules
    set child [interp create -safe]
    try {
        install_base $child {}
        interp recursionlimit $child 150
        interp limit $child command -value 500000
        interp limit $child time -seconds [expr {[::clock seconds] + 3}]
        interp eval $child [dict get $middlewareModules $name]
        dict set bindings cache $cache
        dict set bindings public_id ::ttrek::web::adapters::public_id
        install_aliases $child $bindings
        return [interp eval $child [list ::app::$callback {*}$args]]
    } finally {interp delete $child}
}

proc ::ttrek::web::adapters::middleware_mount {name router args} {
    set mount [::ttrek::web::core::options [list -prefix /$name -settings {} -user {} -cache {}] {*}$args]
    set cache [dict get $mount -cache]
    if {$cache eq {}} {error "A scoped cache command is required"}
    set settings [dict get $mount -settings]
    if {[string length [encoding convertto utf-8 [dict getdef $settings route_limits {}]]] > 32768} {
        error "route_limits is too large"
    }
    set config [middleware_call $name $cache {} mount $settings]
    set service [dict create -prefix [dict get $mount -prefix] -cache $cache config $config]
    if {$name eq "reqmon"} {
        $router add_middleware -enter_proc [list ::ttrek::web::adapters::observe_enter $router] \
            -leave_proc [list ::ttrek::web::adapters::observe_leave $service]
    } else {
        $router add_middleware -enter_proc [list ::ttrek::web::adapters::enforce_enter $service $router [dict get $mount -user]]
    }
    return $service
}

proc ::ttrek::web::adapters::middleware_fields {name service properties request context} {
    middleware_call $name [dict get $service -cache] {} fields [dict get $service config]
}

proc ::ttrek::web::adapters::middleware_logs {cache {count 100} {revision {}}} {
    middleware_call reqmon $cache {} logs $count $revision
}

# Resolve only the current request's identity. The session, cookie and
# signing key never enter the interpreter.
proc ::ttrek::web::adapters::request_bucket {auth context request scope kind} {
    switch -- $kind {
        ip {set value [dict getdef $context addr unknown]}
        session {
            if {$auth eq {}} {return {}}
            set token [::ttrek::web::user::cookie_token $auth $request]
            set row [::ttrek::web::user::session [dict get $auth -store] $token]
            if {[dict getdef $row kind {}] ne "auth"} {return {}}
            set value [dict get $row id]
        }
        default {error "Invalid identity"}
    }
    if {$auth eq {}} {
        package require thashlib
        return [::thashlib::sha256 -hex [list $scope $kind $value]]
    }
    ::ttrek::web::user::tag [dict get $auth -store] [list $scope $kind $value] ratelimit
}

proc ::ttrek::web::adapters::enforce_enter {service router auth context request} {
    set method [dict get $request method]
    set match [$router match $method [dict get $request path]]
    set bindings [dict create request_bucket [list ::ttrek::web::adapters::request_bucket $auth $context $request]]
    if {[catch {
        middleware_call ratelimit [dict get $service -cache] $bindings enter \
            [dict get $service config] "$method [dict getdef $match expression {}]"
    } response]} {
        set response [dict create statusCode 503 headers {Cache-Control no-store} body {Rate limiter unavailable}]
    }
    if {$response ne {}} {return -code error -options [dict filter $response key statusCode headers body]}
    return $request
}

proc ::ttrek::web::adapters::observe_enter {router context request} {
    set match [$router match [dict get $request method] [dict get $request path]]
    dict set request reqmon_route [dict getdef $match expression {(unmatched)}]
    dict set request reqmon_started [::clock microseconds]
    return $request
}

# Bound the body before crossing the interpreter boundary and pass only its
# media type. Live requests never reach this conversion.
proc ::ttrek::web::adapters::body_input {message} {
    set type [string tolower [string trim [lindex [split [::ttrek::web::core::header $message content-type] {;}] 0]]]
    set body [dict getdef $message body {}]
    if {[dict getdef $message isBase64Encoded false]} {
        if {[string length $body] > 349528 || [catch {
            encoding convertfrom -profile strict utf-8 [binary decode base64 -strict $body]
        } body]} {return [list application/octet-stream omitted]}
    }
    if {[string length $body] > 262144} {return [list text/plain {[oversized body omitted]}]}
    return [list $type $body]
}

proc ::ttrek::web::adapters::observe_leave {service context request response} {
    if {[dict getdef $response streamed false]} {return $response}
    set config [dict get $service config]
    set finished [::clock microseconds]
    if {[catch {
        set input [dict filter $request key reqmon_route reqmon_started method path]
        if {[dict get $config capture_params]} {
            dict set input query [dict getdef $request queryString {}]
            dict set input params [dict getdef $request pathParameters {}]
        }
        if {[dict get $config capture_bodies]} {
            dict set input request [body_input $request]
            dict set input response [body_input $response]
        }
        middleware_call reqmon [dict get $service -cache] {} leave $config $input $finished [dict get $response statusCode]
    }]} {puts stderr "request monitor could not record a completed request"}
    return $response
}
