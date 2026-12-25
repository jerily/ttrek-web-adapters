proc ::ttrek::web::adapters::broker_operations {} {
    return {db_execute db_increment db_dialect db_tables}
}

proc ::ttrek::web::adapters::bind_persist {child broker} {
    foreach name [broker_operations] {
        interp alias $child ::persist::$name {} {*}$broker $name
    }
}

proc ::ttrek::web::adapters::persist_builders {} {
    return {
        db_col db_table db_star db_null db_value db_param db_expr
        db_eq db_ne db_lt db_le db_gt db_ge db_like db_match db_match_score db_add db_sub db_mul db_div
        db_in db_not_in db_and db_or db_coalesce db_not db_is_null db_is_not_null db_asc db_desc
        db_sum db_avg db_min db_max db_count db_alias db_select db_insert db_update
        db_delete db_on_conflict db_where db_having db_order_by db_group_by db_returning
        db_cte db_with db_union db_limit db_offset db_distinct db_values db_join db_clear db_compile db_define_table db_schema_sql
    }
}

proc ::ttrek::web::adapters::install_persist {child} {
    package require tpersist 0.1.16
    set bindings {}
    set commands {}
    foreach name [persist_builders] {
        dict set bindings ::persist::$name [list ::tpersist::$name]
        dict set commands $name ::persist::$name
    }
    install_aliases $child $bindings
    foreach name [broker_operations] {
        dict set commands $name ::persist::$name
    }
    interp eval $child {
        proc ::persist::db_foreach_row {var query args} {
            if {![llength $args]} {error "Expected a row-processing script"}
            upvar 1 $var row
            set result [persist db_execute $query {*}[lrange $args 0 end-1]]
            set count 0
            foreach row [dict get $result rows] {
                incr count
                set code [catch {uplevel 1 [lindex $args end]} value options]
                switch -- $code {
                    0 - 4 {continue}
                    3 {break}
                    2 {dict incr options -level; return -options $options $value}
                    default {return -options $options $value}
                }
            }
            return $count
        }
    }
    dict set commands db_foreach_row ::persist::db_foreach_row
    interp eval $child [list namespace ensemble create -command ::persist -prefixes false -map $commands]
}
