# Layout names are relative to one app's templates. Native mounts select them
# explicitly, even when the package calls every replacement "layout-page.html.jinja".
proc ::ttrek::web::adapters::layout_contexts {document} {
    lassign [dict getdef [lindex $document 1] layoutContexts {M {}}] type entries
    if {$type ne "M"} {error "layoutContexts must be an object"}
    set providers {}
    dict for {name entry} $entries {
        lassign $entry type procName
        if {![regexp {^([A-Za-z0-9_-]+/)*layout-[A-Za-z0-9_][A-Za-z0-9_-]*(\.[A-Za-z0-9_-]+)*\.jinja$} $name] ||
            $type ne "S" || ![regexp {^::app(?:::[A-Za-z_][A-Za-z0-9_-]*)+$} $procName]} {
            error "layoutContexts requires a layout-*.jinja template and a named ::app:: procedure: $name"
        }
        dict set providers $name $procName
    }
    return $providers
}

# Jinja validates syntax and dependencies. For dispatch we need just the
# literal parent, excluding includes, comments and text inside output tags.
proc ::ttrek::web::adapters::template_parent {source} {
    if {[string first "extends" $source] < 0} {return {}}
    set ends [dict create # "#\}" % "%\}" "\{" "\}\}"]
    set pos 0
    while {[regexp -indices -start $pos {\{[%#\{]} $source match]} {
        set tag [string index $source [lindex $match 1]]
        set start [expr {[lindex $match 1] + 1}]
        set end [string first [dict get $ends $tag] $source $start]
        if {$end < 0} {break}
        if {$tag eq "%" && [regexp {^\s*-?\s*extends\s+(["'])(.*)\1\s*-?\s*$} \
                [string range $source $start $end-1] -> quote parent]} {
            set escapes [list "\\n" "\n" "\\t" "\t" "\\\\" "\\" "\\" {}]
            return [string trim [string map $escapes $parent] " \t\r\n\v\f"]
        }
        set pos [expr {$end + 2}]
    }
    return {}
}

# Index inheritance once. A separately registered nested layout owns its
# descendants, and each full page therefore selects at most one provider.
proc ::ttrek::web::adapters::layout_pages {providers templates} {
    if {![dict size $providers]} {return {}}
    foreach name [dict keys $providers] {
        if {![dict exists $templates $name]} {error "Missing registered layout template: $name"}
    }
    set children {}
    dict for {page source} $templates {
        set parent [template_parent $source]
        if {$parent ne {}} {dict lappend children $parent $page}
    }
    set pending [dict keys $providers]
    for {set i 0} {$i < [llength $pending]} {incr i} {
        set master [lindex $pending $i]
        foreach child [dict getdef $children $master {}] {
            if {[dict exists $providers $child]} continue
            dict set providers $child [dict get $providers $master]
            lappend pending $child
        }
    }
    return $providers
}

# Mount only the selected app master's dependencies alongside package pages.
proc ::ttrek::web::adapters::layout_templates {templates name native} {
    package require ttrek-web-widgets
    set templates [dict merge $templates [::ttrek::web::widgets::presentation_templates]]
    set environment [::jinja2::environment -templates $templates]
    try {
        $environment validate $name
        set partials [dict remove [dict filter $templates key {*}[$environment loaded]] $name]
    } finally {$environment destroy}
    foreach partial [dict keys $partials] {
        # A site master may itself extend the shared application base.
        if {$partial eq "layout-base.jinja"} continue
        if {$partial in {widgets.jinja icons.jinja i18n-edit.jinja page-assets.jinja} && [dict getdef $native $partial {}] eq [dict get $partials $partial]} continue
        if {[dict exists $native $partial]} {error "Layout $name includes a reserved package template: $partial"}
    }
    return [dict create master_template [dict get $templates $name] templates $partials]
}

# Standalone launchers and generated apps use the same package template set
# when checking which project partials a master is allowed to import.
proc ::ttrek::web::adapters::mount_layout {package templates name} {
    if {$name eq {}} {return {}}
    set mount [dict get [::ttrek::web::core::manifest $package] mount]
    if {[dict exists $mount editor]} {
        package require $package
        set native [[dict get $mount editor templates]]
    } else {
        switch -- $package {
            ttrek-web-files {set native {layout-page.jinja {} picker.jinja {} library.jinja {} image_picker.jinja {}}}
            ttrek-web-user - ttrek-web-payments {
                package require $package
                set kind [string range $package [string length ttrek-web-] end]
                set native [::ttrek::web::${kind}::prepare_templates]
            }
            default {error "$package does not declare a master template"}
        }
    }
    editor_layout $templates $name $native
}

# Native editors fill body. A project base can expose content to all app pages
# or provide body directly. Keep the original master and its dependencies intact.
proc ::ttrek::web::adapters::editor_layout {templates name native} {
    set layout [layout_templates $templates $name $native]
    set source [dict get $layout master_template]
    if {$name eq "layout-base.jinja" && ![regexp {\{%-?\s*block\s+body\M} $source]} {
        dict set layout templates $name $source
        dict set layout master_template {{% extends "layout-base.jinja" %}{% block content %}{% block body %}{% endblock %}{% endblock %}}
    }
    return $layout
}

# A route can calculate or discard more than one response. Only its returned
# page selects a provider, while the app's original interpreter is still live.
proc ::ttrek::web::adapters::page_render {assets templates providers name fields args} {
    if {![dict exists $providers $name]} {
        if {![$assets empty]} {
            if {[dict exists $fields layout]} {error "The layout field belongs to the page renderer"}
            dict set fields layout [list M [dict get [$assets contribution {}] fields]]
        }
        tailcall render $templates $name $fields {*}$args
    }
    set options [::ttrek::web::core::options {-widgets {} -status 200} {*}$args]
    list layout-page $name $fields [dict get $options -widgets] [dict get $options -status]
}

# The handler has returned. Drop route-only brokers before calling app code
# for the layout, even on a writable POST. The parent owns all alias targets.
proc ::ttrek::web::adapters::enter_layout {child} {
    set accounts [interp alias $child ::accounts]
    set prefs [interp alias $child ::prefs]
    set pack [interp alias $child ::pack]
    set keep {::asset ::widget ::cdn ::json ::markdown ::urlencode ::encode_query ::decode_uri_component
        ::clock ::tcl::info::args ::tcl::info::default ::ttrek_finish_page ::persist::db_tables ::persist::db_dialect}
    foreach name [persist_builders] {lappend keep ::persist::$name}
    foreach alias [interp aliases $child] {
        # Keep the query builders and metadata readers. Narrow execution on
        # the same broker so a POST layout can see the handler's transaction.
        if {$alias eq "::persist::db_execute"} {
            set execute [interp alias $child $alias]
            interp alias $child $alias {} ::ttrek::web::adapters::layout_select $execute
        } elseif {$alias ni $keep} {
            interp alias $child $alias {}
        }
    }
    if {$accounts ne {}} {
        interp alias $child ::accounts {} ::ttrek::web::adapters::read_accounts [list {*}$accounts has_permission]
    }
    if {$prefs ne {}} {interp alias $child ::prefs {} ::ttrek::web::adapters::read_preference $prefs}
    if {$pack ne {}} {interp alias $child ::pack {} ::ttrek::web::adapters::read_pack $pack}
}

proc ::ttrek::web::adapters::layout_select {execute query args} {
    if {[dict get $query kind] ne "select"} {throw {TTREK DATA 403 ttrek-web-adapters} "A layout provider can only read app data"}
    {*}$execute $query {*}$args
}

proc ::ttrek::web::adapters::invoke_page {child templates providers handler request params user {providerOnly false} {layoutFields {}} {bundles {}}} {
    set assets [PageAssets new $layoutFields $bundles]
    try {
        install_aliases $child [dict create ::asset [list $assets change]]
        set call [list $handler $request $params $user]
        if {$providerOnly} {return [$assets contribution [interp eval $child $call]]}
        interp alias $child ::render {} ::ttrek::web::adapters::page_render $assets $templates $providers
        if {![dict size $providers]} {return [interp eval $child $call]}
        install_aliases $child [dict create ::ttrek_enter_layout [list ::ttrek::web::adapters::enter_layout $child] \
            ::ttrek_finish_page [list ::ttrek::web::adapters::finish_page $assets $templates]]
        interp eval $child [list apply {{call providers} {
            set result [{*}$call]
            if {[lindex $result 0] ne "layout-page"} {return $result}
            lassign $result kind name fields widgets status
            set provider [dict get $providers $name]
            ttrek_enter_layout
            ttrek_finish_page $name $fields $widgets [$provider {*}[lrange $call 1 end]] $status
        }} $call $providers]
    } finally {$assets destroy}
}

# Layout fields have their own namespace. Widget slots share the page's
# registry, authorization checks and total instance budget.
proc ::ttrek::web::adapters::layout_parts {contribution} {
    set parts [::ttrek::web::core::options {fields {} widgets {}} {*}$contribution]
    set layout [list M [dict get $parts fields]]
    encode_json $layout
    set widgets [dict get $parts widgets]
    if {$widgets ne {}} {dict size [dict get $widgets instances]}
    return [list $layout $widgets]
}

proc ::ttrek::web::adapters::finish_page {assets templates name fields widgets contribution {status 200}} {
    if {[dict exists $fields layout]} {error "The layout field belongs to the layout context provider"}
    lassign [layout_parts [$assets contribution $contribution]] layout extra
    dict set fields layout $layout
    if {$widgets eq {}} {
        set widgets $extra
    } elseif {$extra ne {}} {
        dict for {slot instance} [dict get $extra instances] {
            if {[dict exists $widgets instances $slot]} {error "Duplicate layout/page widget slot: $slot"}
            dict set widgets instances $slot $instance
        }
    }
    if {$widgets ne {}} {return [render $templates $name $fields -widgets $widgets -status $status]}
    render $templates $name $fields -status $status
}

# Install only the permission check, even when the route can change membership.
proc ::ttrek::web::adapters::read_accounts {check operation args} {
    if {$operation ne "has_permission"} {throw {TTREK DATA 403 ttrek-web-adapters} "A layout provider can only check permissions"}
    if {[llength $args] != 1} {throw {TTREK DATA 422 ttrek-web-adapters} "Expected a permission name."}
    {*}$check [lindex $args 0]
}

proc ::ttrek::web::adapters::read_preference {command operation args} {
    if {$operation ni {get exists choices}} {error "A layout provider can only read preferences"}
    {*}$command $operation {*}$args
}

proc ::ttrek::web::adapters::read_pack {command operation args} {
    if {$operation ni {list lookup presets preview}} {
        throw {TTREK DATA 403 ttrek-web-adapters} "A layout provider can only read data packs"
    }
    {*}$command $operation {*}$args
}

# Mounts are built before all widget sources are available. They retain a
# callback for their selected app master. The host binds the completed site
# before dispatching requests and owns this object's lifetime.
oo::class create ::ttrek::web::adapters::LayoutContexts {
    variable providers runner limit identity prefs widget fragments permissionCheck

    constructor {contexts run maxWidgets} {
        set providers $contexts
        set runner $run
        set limit $maxWidgets
    }

    method callback {master} {
        if {![dict exists $providers $master]} {return {}}
        list [self] fields [dict get $providers $master]
    }

    method bind {currentUser prefsMount collect resolve {check {}}} {
        set permissionCheck $check
        set identity $currentUser
        set prefs $prefsMount
        set widget $collect
        set fragments $resolve
    }

    method fields {provider request context} {
        set user {}
        if {$identity ne {}} {
            set user [dict filter [{*}$identity $request $context] key id display_name]
        }
        set bindings {}
        if {$permissionCheck ne {}} {
            dict set bindings accounts [list ::ttrek::web::adapters::read_accounts [list {*}$permissionCheck [dict getdef $user id {}]]]
        }
        if {$widget ne {}} {dict set bindings widget $widget}
        try {
            if {$prefs ne {}} {
                set state [::ttrek::web::prefs::begin $prefs $request]
                dict set bindings prefs [list ::ttrek::web::adapters::read_preference [list $state preference]]
            }
            set contribution [{*}$runner $provider [dict filter $request key method path] [dict getdef $request pathParameters {}] $user $bindings]
            lassign [::ttrek::web::adapters::layout_parts $contribution] layout plan
            set fields [::ttrek::web::core::page_layout [dict create layout $layout] $context]
            if {$plan ne {}} {
                if {$fragments eq {}} {error "Layout widget rendering is unavailable"}
                if {[dict size [dict get $plan instances]] > $limit} {error "Too many widgets on one page"}
                set fields [dict merge $fields [{*}$fragments $request $context $plan]]
            }
            return $fields
        } finally {if {[info exists state]} {$state destroy}}
    }
}
