# The parent owns the native extension. Only in-memory conversions cross the alias.
proc ::ttrek::web::adapters::install_csv {child} {
    if {![interp issafe $child]} {error "Expected a safe interpreter"}
    package require tcsv 0.1.0
    install_aliases $child {::csv ::ttrek::web::adapters::safe_interp_csv}
}

# Keep the safe surface fixed even if the native library gains more operations.
proc ::ttrek::web::adapters::safe_interp_csv {operation value args} {
    if {$operation ni {parse encode}} {error "Expected csv parse or csv encode"}
    if {![llength $args]} {return [::tcsv::csv $operation $value]}
    lassign $args option delimiter
    if {[llength $args] != 2 || $option ne "-delimiter" || $delimiter ni [list , "\t" ";" |]} {
        error "Expected -delimiter with comma, tab, semicolon or pipe"
    }
    return [::tcsv::csv $operation $value -delimiter $delimiter]
}
