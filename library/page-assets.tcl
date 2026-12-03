# One ordered asset list belongs to one page invocation. Names are shared
# across stylesheets and scripts so remove and update need only the name.
oo::class create ::ttrek::web::adapters::PageAssets {
    variable entries hostFields
    constructor {{fields {}}} {set entries {}; set hostFields $fields}

    method change {operation name args} {
        if {![regexp {^[A-Za-z0-9_][A-Za-z0-9_-]*$} $name]} {error "Invalid asset name: $name"}
        if {$operation eq "remove" && ![llength $args]} {
            dict unset entries $name
            return
        }
        if {$operation ni {add update} || [llength $args] ni {1 2}} {
            error "Expected asset add|update name path ?classic|module? or asset remove name"
        }
        set exists [dict exists $entries $name]
        if {$operation eq "update" && !$exists} {error "Unknown asset: $name"}
        lassign $args url mode
        if {![regexp {^/(?:[A-Za-z0-9_-][A-Za-z0-9_.-]*/)*[A-Za-z0-9_-][A-Za-z0-9_.-]*\.(css|js|mjs)$} $url -> ext]} {
            error "Expected a local .css, .js or .mjs asset path"
        }
        set asset [dict create name [list S $name] url [list S $url]]
        if {[llength $args] == 2 && ($ext eq "css" || $mode ni {classic module})} {
            error "Only scripts accept a mode of classic or module"
        }
        if {$ext ne "css"} {
            set module [expr {$mode eq "module" || ($mode eq {} && $ext eq "mjs")}]
            if {$mode eq {} && $ext eq "js" && $operation eq "update"} {
                set module [lindex [dict getdef $entries $name module {BOOL 0}] 1]
            }
            dict set asset module [list BOOL $module]
        }
        if {$operation eq "add" && $exists && [dict get $entries $name] ne $asset} {
            error "Asset $name already exists. Use asset update."
        }
        dict set entries $name $asset
        return
    }

    method empty {} {expr {![dict size $entries] && ![dict size $hostFields]}}

    method contribution {value} {
        set css {}
        set js {}
        foreach asset [dict values $entries] {
            if {[dict exists $asset module]} {lappend js [list M $asset]} else {lappend css [list M $asset]}
        }
        foreach kind {css js} {
            if {[dict exists $value fields $kind]} {error "layout.$kind is managed by the asset command"}
            dict set value fields $kind [list L [set $kind]]
        }
        dict for {name field} $hostFields {dict set value fields $name $field}
        return $value
    }
}
