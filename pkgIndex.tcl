package ifneeded ttrek-web-adapters 0.3.1 [list source [file join $dir library adapters.tcl]]
package ifneeded ttrek-web-adapters::manifest 0.3.1 [list apply {{dir} {
    package require ttrek-web-core 0.3.3
    ::ttrek::web::core::register ttrek-web-adapters $dir
    package provide ttrek-web-adapters::manifest 0.3.1
}} $dir]
