# Only bind after app definitions have been checked. Respect older apps
# which already own the global command name.
proc ::ttrek::web::adapters::install_pdf {child} {
    if {[interp eval $child {info commands ::pdf}] eq {}} {
        # Count calls in the trusted interpreter even if the app renames its command.
        variable pdfCalls
        set pdfCalls($child) 0
        trace add command $child delete [list ::ttrek::web::adapters::release_pdf $child]
        interp alias $child ::pdf {} ::ttrek::web::adapters::safe_interp_pdf $child
    }
}

proc ::ttrek::web::adapters::release_pdf {child args} {
    variable pdfCalls
    unset -nocomplain pdfCalls($child)
}

proc ::ttrek::web::adapters::safe_interp_pdf {child args} {
    variable pdfCalls
    if {![info exists pdfCalls($child)] || [incr pdfCalls($child)] > 4} {
        throw {TTREK DATA 429} "PDF request limit reached."
    }
    package require tpdf::safe 0.1.2
    try {
        ::tpdf::safe::pdf {*}$args
    } trap {TPDF} {message options} {
        set code [lindex [dict get $options -errorcode] 1]
        set status [dict getdef {LIMIT 413 INVALID 422 BUSY 429} $code 503]
        throw [list TTREK DATA $status] $message
    }
}
