# Build a response containing text from a restricted handler.
proc ::ttrek::web::adapters::respond {status body {kind text/plain}} {list $status $kind $body}

# Build an empty redirect response for the host to validate.
proc ::ttrek::web::adapters::redirect {location {status 303}} {list $status $location}

proc ::ttrek::web::adapters::decode_uri_component {value} {::twebserver::decode_uri_component $value utf-8}

# Mint an app-owned public identifier in the trusted handler process.
proc ::ttrek::web::adapters::public_id {prefix} {
    if {![regexp {^[a-z][a-z0-9]{0,31}$} $prefix]} {
        error {expected a 1 to 32 character entity prefix starting with a lowercase letter and containing only lowercase letters or digits}
    }
    package require ksuid 1.0.5
    return "${prefix}_[::ksuid::generate_ksuid]"
}

# Encode one bounded tjson node with strict number, size and depth checks.
proc ::ttrek::web::adapters::encode_json {node} {
    ::ttrek::web::core::encode_json $node
}

# Serialize a typed value as the body of a JSON response.
proc ::ttrek::web::adapters::respond_json {status node} {respond $status [encode_json $node] application/json}

# Render a named template with typed scalar, array and object fields.
proc ::ttrek::web::adapters::render {templates name fields args} {
    set templates [dict merge [::ttrek::web::core::widget_templates] $templates]
    if {![dict exists $templates $name]} {error "Unknown app template: $name"}
    set options [::ttrek::web::core::options {-widgets {} -status 200} {*}$args]
    set status [dict get $options -status]
    set plan [dict get $options -widgets]
    if {$plan ne {}} {
        set result [list widget-page $name $fields $plan]
        if {$status != 200} {lappend result $status}
        return $result
    }
    set fields [::ttrek::web::components::icon_fields $templates $fields]
    set fields [::ttrek::web::core::browser_fields $fields]
    respond $status [::jinja2::render [dict get $templates $name] \
        [encode_json [list M $fields]] -templates $templates -path $name] text/html
}
