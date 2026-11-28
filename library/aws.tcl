# Bind the host's service handles to the AWS operations granted to this request.
proc ::ttrek::web::adapters::bind_aws {commandsVar services capabilities} {
    upvar 1 $commandsVar commands
    set tasks {}
    dict for {name handler} [dict getdef $services lambda tasks {}] {
        if {"aws_lambda:$name" in $capabilities} {dict set tasks $name $handler}
    }
    if {[dict size $tasks]} {
        set config [dict get $services lambda]
        dict set commands aws_lambda [list ::ttrek::web::adapters::aws_lambda $tasks \
            [dict getdef $config context {}] [dict getdef $config options {}]]
    }
    if {"aws_sqs" in $capabilities && [dict exists $services sqs]} {
        set config [dict get $services sqs]
        dict set commands aws_sqs [list ::ttrek::web::adapters::aws_sqs [dict get $config client] [dict get $config queue_url]]
    }
    if {"aws_ses" in $capabilities && [dict exists $services ses]} {
        set config [dict get $services ses]
        dict set commands aws_ses [list ::ttrek::web::adapters::aws_ses [dict get $config client] \
            [dict get $config from] [dict get $config recipients]]
    }
}

# Wake a permitted task on this host, using a local callback or the invoked Lambda.
proc ::ttrek::web::adapters::aws_lambda {tasks context options operation task {arguments {}}} {
    if {$operation ne "invoke_self" || ![dict exists $tasks $task]} {error "Task unavailable"}
    package require ttrek-web-patch 0.1.1
    ::ttrek::web::patch::invoke_self $tasks $task Event $arguments $context $options
}

# Enqueue one text body on the queue selected by the trusted host.
proc ::ttrek::web::adapters::aws_sqs {client queue operation body} {
    if {$operation ne "queue_message"} {error "Queue operation unavailable"}
    if {$body eq {} || [string length [encoding convertto utf-8 $body]] > 65536} {error "Invalid queue message size"}
    if {[catch {{*}$client send_message $queue $body}]} {error "Queue delivery failed"}
    return
}

# Send plain text from the bound identity to one explicitly approved mailbox.
proc ::ttrek::web::adapters::aws_ses {client from recipients operation to subject text} {
    if {$operation ne "send_email"} {error "Mail operation unavailable"}
    if {![regexp {^[^[:space:]@,;<>]+@[^[:space:]@,;<>]+$} $to] || $to ni $recipients} {error "Recipient unavailable"}
    if {$subject eq {} || [regexp {[\r\n]} $subject] || [string length $subject] > 256 ||
        $text eq {} || [string length [encoding convertto utf-8 $text]] > 65536} {error "Invalid email content"}
    if {[catch {{*}$client send_email [dict create from $from to [list $to] subject $subject text $text]}]} {error "Email delivery failed"}
    return
}
