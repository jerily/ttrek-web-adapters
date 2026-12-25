# One ordered asset list belongs to one page invocation. Names are shared
# across stylesheets and scripts so remove and update need only the name.
oo::class create ::ttrek::web::adapters::PageAssets {
    variable entries hostFields bundles
    constructor {{fields {}} {selected {}}} {
        set entries {}
        set hostFields $fields
        set bundles $selected
    }

    method change {operation name args} {
        if {$operation eq "icon"} {
            if {[llength $args]} {error "Expected asset icon name"}
            package require ttrek-web-components 0.1.1
            return [::ttrek::web::components::icon $name]
        }
        if {![regexp {^[A-Za-z0-9_][A-Za-z0-9_-]*$} $name]} {error "Invalid asset name: $name"}
        if {$operation in {resolve use}} {
            if {[llength $args]} {error "Expected asset $operation bundleName"}
            if {$name ni $bundles} {error "Undeclared asset bundle: $name"}
            package require ttrek-web-components 0.1.1
            set descriptor [::ttrek::web::components::resolve $name]
            if {$operation eq "resolve"} {return $descriptor}
            set items [::ttrek::web::core::bundle_entries $name $descriptor]
            if {[dict exists $entries $name] && [dict get $entries $name] ne $items} {
                error "Asset $name already exists. Use a distinct asset name."
            }
            dict set entries $name $items
            return
        }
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
        set asset [dict create name [list S $name] url [list S [::ttrek::web::cdn::resolve $url]]]
        if {[llength $args] == 2 && ($ext eq "css" || $mode ni {classic module})} {
            error "Only scripts accept a mode of classic or module"
        }
        if {$ext ne "css"} {
            set module [expr {$mode eq "module" || ($mode eq {} && $ext eq "mjs")}]
            if {$mode eq {} && $ext eq "js" && $operation eq "update"} {
                set previous [lindex [dict get $entries $name] end]
                set module [lindex [dict getdef $previous module {BOOL 0}] 1]
            }
            dict set asset module [list BOOL $module]
        }
        if {$operation eq "add" && $exists && [dict get $entries $name] ne [list $asset]} {
            error "Asset $name already exists. Use asset update."
        }
        dict set entries $name [list $asset]
        return
    }

    method empty {} {expr {![dict size $entries] && ![dict size $hostFields]}}

    method contribution {value} {
        foreach kind {css js} {
            if {[dict exists $value fields $kind]} {error "layout.$kind is managed by the asset command"}
        }
        dict set value fields [::ttrek::web::core::merge_page_assets [dict getdef $value fields {}] [concat {*}[dict values $entries]]]
        dict for {name field} $hostFields {dict set value fields $name $field}
        return $value
    }
}
