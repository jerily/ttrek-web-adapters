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

# Collect the strict JSONL encoder's UTF-8 output in memory.
proc ::ttrek::web::adapters::json_sink {operation channel args} {
    switch -- $operation {
        initialize {return {initialize finalize watch write}}
        write {
            set bytes [lindex $args 0]
            variable jsonBytes
            append jsonBytes($channel) $bytes
            return [string length $bytes]
        }
        finalize - watch {return}
    }
}

# Encode one bounded tjson node with strict number, size and depth checks.
proc ::ttrek::web::adapters::encode_json {node} {
    variable jsonBytes
    set sink [chan create write ::ttrek::web::adapters::json_sink]
    set jsonBytes($sink) {}
    try {
        fconfigure $sink -translation binary -buffering none
        ::tjson::jsonl_puts $sink $node
        return [encoding convertfrom -profile strict utf-8 [string range $jsonBytes($sink) 0 end-1]]
    } finally {
        close $sink
        unset jsonBytes($sink)
    }
}

# Serialize a typed value as the body of a JSON response.
proc ::ttrek::web::adapters::respond_json {status node} {respond $status [encode_json $node] application/json}

# Render a named template with typed scalar, array and object fields.
proc ::ttrek::web::adapters::render {templates name fields args} {
    if {![dict exists $templates $name]} {error "Unknown app template: $name"}
    if {[llength $args]} {
        if {[llength $args] != 2 || [lindex $args 0] ne "-widgets"} {error "expected render name fields ?-widgets plan?"}
        # The host resolves this terminal response after the handler exits.
        return [list widget-page $name $fields [lindex $args 1]]
    }
    respond 200 [::jinja2::render [dict get $templates $name] \
        [encode_json [list M $fields]] -templates $templates -path $name] text/html
}
