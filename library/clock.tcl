namespace eval ::ttrek::web::adapters {}

proc ::ttrek::web::adapters::clock {subcommand args} {
    switch -exact -- $subcommand {
        seconds - milliseconds - microseconds {
            return [::clock $subcommand {*}$args]
        }
        format - scan {
            lassign $args value option fmt
            if {[llength $args] != 3 || $option ne "-format" ||
                $fmt ni {%Y-%m-%d %Y-%m-%dT%H:%M %Y-%m-%dT%H:%M:%S}} {
                error "clock $subcommand requires -format and a supported date format"
            }
            if {$subcommand eq "format"} {
                # The three forms represent four-digit years in the common era.
                if {![string is wideinteger -strict $value] || $value < -62135769600 || $value > 253402300799} {
                    error {clock format requires integer seconds within years 0001 to 9999}
                }
                return [::clock format $value -format $fmt -timezone :UTC -locale C]
            }
            if {[string length $value] > 19 || ![regexp {^[0-9]{4}-} $value]} {
                error {date does not match the requested format}
            }
            set seconds [::clock scan $value -format $fmt -timezone :UTC -locale C -validate true]
            # Tcl also accepts unpadded fields and normalizes some inputs.
            if {[::clock format $seconds -format $fmt -timezone :UTC -locale C] ne $value} {
                error {date does not match the requested format}
            }
            return $seconds
        }
        add {
            if {[llength $args] % 2 != 1} {
                error {usage: clock add seconds ?count unit ...?}
            }
            set seconds [lindex $args 0]
            if {![string is wideinteger -strict $seconds]} {
                error {clock add requires an integer timestamp in seconds}
            }
            set offsets [lrange $args 1 end]
            foreach {count unit} $offsets {
                if {![string is wideinteger -strict $count]} {
                    error {clock add requires an integer count for each unit}
                }
                if {$unit ni {second seconds minute minutes hour hours day days weekday weekdays week weeks month months year years}} {
                    error {unsupported clock add unit}
                }
            }
            return [::clock add $seconds {*}$offsets -timezone :UTC -locale C]
        }
        default {error {clock supports seconds, milliseconds, microseconds, add, format, and scan}}
    }
}

# Remove Tcl's native entry points before installing the restricted command.
proc ::ttrek::web::adapters::install_clock {child} {
    interp eval $child {
        rename ::clock {}
        namespace delete ::tcl::clock
    }
    install_aliases $child [dict create ::clock [list ::ttrek::web::adapters::clock]]
}
