# The host supplies the immutable namespace and backend. Never accept either
# as a handler argument. Zero is reserved for the editor itself.
proc ::ttrek::web::adapters::encode_app_id {id} {
    if {![regexp {^(0|[1-9][0-9]{0,18})$} $id] || $id > 9223372036854775807} {
        error "Expected a non-negative integer app_id"
    }
    set encoded {}
    while {1} {
        set encoded [string index 0123456789abcdefghjkmnpqrstvwxyz [expr {$id & 31}]]$encoded
        set id [expr {$id >> 5}]
        if {!$id} {return $encoded}
    }
}

proc ::ttrek::web::adapters::cache_binding {backend id {scope a} {tenant {}}} {
    if {$scope ni {a m r}} {error "Invalid cache scope"}
    set prefix "[encode_app_id $id]:$scope:"
    list ::ttrek::web::adapters::safe_interp_cache $backend $prefix $tenant
}

# Reviewed subset of valkey-tcl's cmddef.h. Arity counts command words too.
# A negative arity is a minimum. Unknown or connection-wide operations fail
# closed. Never infer all key positions from the first key in the C table.
namespace eval ::ttrek::web::adapters {
    variable cacheCommands {}
    foreach {shape entries} {
        plain {
            ECHO 2 PING -1 TIME 1
        }
        first {
            APPEND 3 BITCOUNT -2 BITFIELD -2 BITFIELD_RO -2 BITPOS -3 DECR 2
            DECRBY 3 DUMP 2 EXPIRE -3 EXPIREAT -3 EXPIRETIME 2 GEOADD -5
            GEODIST -4 GEOHASH -2 GEOPOS -2 GEORADIUSBYMEMBER_RO -5 GEORADIUS_RO -6 GEOSEARCH -7
            GET 2 GETBIT 3 GETDEL 2 GETEX -2 GETRANGE 4 GETSET 3
            HDEL -3 HEXISTS 3 HGET 3 HGETALL 2 HINCRBY 4 HINCRBYFLOAT 4
            HKEYS 2 HLEN 2 HMGET -3 HMSET -4 HRANDFIELD -2 HSCAN -3
            HSET -4 HSETNX 4 HSTRLEN 3 HVALS 2 INCR 2 INCRBY 3
            INCRBYFLOAT 3 LINDEX 3 LINSERT 5 LLEN 2 LPOP -2 LPOS -3
            LPUSH -3 LPUSHX -3 LRANGE 4 LREM 4 LSET 4 LTRIM 4
            PERSIST 2 PEXPIRE -3 PEXPIREAT -3 PEXPIRETIME 2 PFADD -2 PSETEX 4
            PTTL 2 RPOP -2 RPUSH -3 RPUSHX -3 SADD -3 SCARD 2
            SET -3 SETBIT 4 SETEX 4 SETNX 3 SETRANGE 4 SISMEMBER 3
            SMEMBERS 2 SMISMEMBER -3 SPOP -2 SRANDMEMBER -2 SREM -3 SSCAN -3
            STRLEN 2 SUBSTR 4 TTL 2 TYPE 2 XACK -4 XADD -5
            XAUTOCLAIM -6 XCLAIM -6 XDEL -3 XLEN 2 XPENDING -3 XRANGE -4
            XREVRANGE -4 XSETID -3 XTRIM -4 ZADD -4 ZCARD 2 ZCOUNT 4
            ZINCRBY 4 ZLEXCOUNT 4 ZMSCORE -3 ZPOPMAX -2 ZPOPMIN -2 ZRANDMEMBER -2
            ZRANGE -4 ZRANGEBYLEX -4 ZRANGEBYSCORE -4 ZRANK -3 ZREM -3 ZREMRANGEBYLEX 4
            ZREMRANGEBYRANK 4 ZREMRANGEBYSCORE 4 ZREVRANGE -4 ZREVRANGEBYLEX -4 ZREVRANGEBYSCORE -4 ZREVRANK -3
            ZSCAN -3 ZSCORE 3
        }
        second {
            MEMORY_USAGE -3 OBJECT_ENCODING 3 OBJECT_FREQ 3 OBJECT_IDLETIME 3 OBJECT_REFCOUNT 3 XGROUP_CREATE -5
            XGROUP_CREATECONSUMER 5 XGROUP_DELCONSUMER 5 XGROUP_DESTROY 4 XGROUP_SETID -5 XINFO_CONSUMERS 4 XINFO_GROUPS 3
            XINFO_STREAM -3
        }
        pair {
            COPY -3 GEOSEARCHSTORE -8 LCS -3 LMOVE 5 RENAME 3 RENAMENX 3
            RPOPLPUSH 3 SMOVE 4 ZRANGESTORE -5
        }
        keys {
            DEL -2 EXISTS -2 MGET -2 PFCOUNT -2 PFMERGE -2 SDIFF -2
            SDIFFSTORE -3 SINTER -2 SINTERSTORE -3 SUNION -2 SUNIONSTORE -3 TOUCH -2
            UNLINK -2
        }
        kv {
            MSET -3 MSETNX -3
        }
        count {
            LMPOP -4 SINTERCARD -3 ZDIFF -3 ZINTER -3 ZINTERCARD -3 ZMPOP -4
            ZUNION -3
        }
        store {
            ZDIFFSTORE -4 ZINTERSTORE -4 ZUNIONSTORE -4
        }
        special {
            BITOP -4 GEORADIUS -6 GEORADIUSBYMEMBER -5 KEYS 2 SCAN -2 SORT -2
            SORT_RO -2 XREAD -4 XREADGROUP -7
        }
        first {LPUSH_TRIM -4 SLIDING_WINDOW_CONSUME 4}
    } {
        foreach {name arity} $entries {dict set cacheCommands $name [list $shape $arity]}
    }
    unset shape entries name arity
}

proc ::ttrek::web::adapters::cache_invalid {} {
    throw {TTREK DATA 400} "Invalid or unsupported cache command"
}

# Accept only a grammar whose key positions are known, including destinations,
# indirect SORT patterns and stream names. Values are never parsed as Tcl.
proc ::ttrek::web::adapters::cache_plan {prefix command args} {
    variable cacheCommands
    set command [string toupper $command]
    set name $command
    if {$command in {MEMORY OBJECT XGROUP XINFO}} {
        if {![llength $args]} {cache_invalid}
        lset args 0 [string toupper [lindex $args 0]]
        append name _ [lindex $args 0]
    } elseif {[string match {XGROUP_*} $name] || [string match {XINFO_*} $name] ||
              [string match {OBJECT_*} $name] || $name eq "MEMORY_USAGE"} {
        cache_invalid
    }
    if {![dict exists $cacheCommands $name]} {cache_invalid}
    lassign [dict get $cacheCommands $name] shape arity
    set n [llength $args]
    if {$n + 1 < abs($arity) || ($arity > 0 && $n + 1 != $arity)} {cache_invalid}
    set first 0
    set end 1
    set step 1
    switch -- $shape {
        plain {set end 0}
        first {
            if {$command eq "LPUSH_TRIM" && $n > 4} {cache_invalid}
            if {$command in {HSET HMSET} && $n % 2 == 0} {cache_invalid}
        }
        second {set first 1; set end 2}
        keys {set end $n}
        pair {
            if {$command eq "COPY" && ($n > 3 || ($n == 3 && ![string equal -nocase [lindex $args 2] REPLACE]))} {
                cache_invalid
            }
            set end 2
        }
        kv {
            if {$n % 2} {cache_invalid}
            set step 2
            set end $n
        }
        count - store {
            if {$shape eq "store"} {
                lset args 0 $prefix[lindex $args 0]
                incr first
            }
            set count [lindex $args $first]
            incr first
            if {![regexp {^[1-9][0-9]{0,8}$} $count] || $count > $n - $first} {cache_invalid}
            set end [expr {$first + $count}]
        }
        special {
            switch -- $command {
                BITOP {set first 1; set end $n}
                KEYS {}
                SCAN {
                    if {$n % 2 != 1} {cache_invalid}
                    set pattern *
                    set options {}
                    foreach {option value} [lrange $args 1 end] {
                        switch -- [string toupper $option] {
                            MATCH {set pattern $value}
                            COUNT - TYPE {lappend options $option $value}
                            default {cache_invalid}
                        }
                    }
                    set args [list [lindex $args 0] MATCH $prefix$pattern {*}$options]
                    set end 0
                }
                GEORADIUS - GEORADIUSBYMEMBER {
                    for {set i [expr {abs($arity)-1}]} {$i < $n} {incr i} {
                        switch -- [string toupper [lindex $args $i]] {
                            WITHCOORD - WITHDIST - WITHHASH - ASC - DESC - ANY {}
                            COUNT {incr i}
                            STORE - STOREDIST {
                                if {[incr i] >= $n} {cache_invalid}
                                lset args $i $prefix[lindex $args $i]
                            }
                            default {cache_invalid}
                        }
                    }
                }
                SORT - SORT_RO {
                    for {set i 1} {$i < $n} {incr i} {
                        set option [string toupper [lindex $args $i]]
                        switch -- $option {
                            ASC - DESC - ALPHA {}
                            LIMIT {incr i 2}
                            BY - GET - STORE {
                                if {[incr i] >= $n} {cache_invalid}
                                set value [lindex $args $i]
                                if {($option eq "GET" && $value eq "#") ||
                                    ($option eq "BY" && [string equal -nocase $value nosort])} continue
                                lset args $i $prefix$value
                            }
                            default {cache_invalid}
                        }
                    }
                }
                XREAD - XREADGROUP {
                    set first 0
                    if {$command eq "XREADGROUP"} {
                        if {![string equal -nocase [lindex $args 0] GROUP]} {cache_invalid}
                        set first 3
                    }
                    while {$first < $n} {
                        switch -- [string toupper [lindex $args $first]] {
                            COUNT {incr first 2}
                            NOACK {incr first}
                            STREAMS {incr first; break}
                            default {cache_invalid}
                        }
                    }
                    if {$first >= $n || ($n - $first) % 2} {cache_invalid}
                    set end [expr {($n + $first) / 2}]
                }
            }
        }
        default {cache_invalid}
    }
    for {set i $first} {$i < $end} {incr i $step} {
        lset args $i $prefix[lindex $args $i]
    }
    return [list $command {*}$args]
}

proc ::ttrek::web::adapters::cache_key {prefix key} {
    if {[string first $prefix $key] != 0} {error "Unexpected cache reply"}
    string range $key [string length $prefix] end
}

# Only host-defined scripts reach the backend. Adopt an older mount key in
# the same operation as its first use, preserving any remaining expiry.
proc ::ttrek::web::adapters::cache_script {backend key legacy script args} {
    if {$legacy eq {}} {return [{*}$backend EVAL $script 1 $key {*}$args]}
    set migrate {
        if redis.call('EXISTS', KEYS[1]) == 0 and redis.call('EXISTS', KEYS[2]) == 1 then
            redis.call('RENAMENX', KEYS[2], KEYS[1])
        end
    }
    return [{*}$backend EVAL $migrate$script 2 $key $legacy {*}$args]
}

# Both atomic operations are available to every cache caller. The host
# determines the script, key count, time and unique arrival ID.
proc ::ttrek::web::adapters::cache_atomic {backend legacy operation key value limit {ttl 0}} {
    if {![regexp {^[1-9][0-9]{0,8}$} $limit]} {cache_invalid}
    if {$operation eq "LPUSH_TRIM"} {
        if {![regexp {^(0|[1-9][0-9]{0,8})$} $ttl]} {cache_invalid}
        return [cache_script $backend $key $legacy {
            redis.call('LPUSH', KEYS[1], ARGV[1])
            redis.call('LTRIM', KEYS[1], 0, ARGV[2])
            if tonumber(ARGV[3]) > 0 then redis.call('EXPIRE', KEYS[1], ARGV[3]) end
            return 1
        } $value [expr {$limit - 1}] $ttl]
    }
    if {![regexp {^[1-9][0-9]{0,8}$} $value]} {cache_invalid}
    set member [binary encode hex [::twebserver::random_bytes 16]]
    return [cache_script $backend $key $legacy {
        local t = redis.call('TIME')
        local now = tonumber(t[1]) * 1000 + math.floor(tonumber(t[2]) / 1000)
        local window = tonumber(ARGV[1])
        redis.call('ZREMRANGEBYSCORE', KEYS[1], '-inf', now - window)
        if redis.call('ZCARD', KEYS[1]) >= tonumber(ARGV[2]) then return 0 end
        redis.call('ZADD', KEYS[1], now, ARGV[3])
        redis.call('PEXPIRE', KEYS[1], window)
        return 1
    } $value $limit $member]
}

proc ::ttrek::web::adapters::safe_interp_cache {backend prefix tenant {operation {}} args} {
    set plan [cache_plan $prefix $operation {*}$args]
    set command [lindex $plan 0]
    try {
        set legacy {}
        if {$tenant ne {}} {
            set key [lindex $args 0]
            if {[string match *:m: $prefix] && $key eq "events"} {
                set legacy "ttrek:reqmon:${tenant}:events"
                if {$command eq "LRANGE"} {
                    return [cache_script $backend $prefix$key $legacy {
                        return redis.call('LRANGE', KEYS[1], ARGV[1], ARGV[2])
                    } {*}[lrange $args 1 end]]
                }
            } elseif {[string match *:r: $prefix] && $command eq "SLIDING_WINDOW_CONSUME" && [regexp {^[a-f0-9]+$} $key]} {
                set legacy "ttrek:ratelimit:${tenant}:$key"
            }
        }
        if {$command in {LPUSH_TRIM SLIDING_WINDOW_CONSUME}} {return [cache_atomic $backend $legacy {*}$plan]}
        set reply [{*}$backend {*}$plan]
        switch -- $command {
            KEYS {return [lmap key $reply {cache_key $prefix $key}]}
            SCAN {
                lassign $reply cursor keys
                return [list $cursor [lmap key $keys {cache_key $prefix $key}]]
            }
            LMPOP - ZMPOP {
                if {[llength $reply]} {lset reply 0 [cache_key $prefix [lindex $reply 0]]}
            }
            XREAD - XREADGROUP {
                set reply [lmap stream $reply {lset stream 0 [cache_key $prefix [lindex $stream 0]]}]
            }
        }
        return $reply
    } trap {TTREK DATA 400} {} {
        cache_invalid
    } on error {} {
        throw {TTREK DATA 503} "Cache unavailable"
    }
}

# The generator validates the same command grammar without opening a connection.
# Simulate an empty store and successful writes, like the other sample providers.
proc ::ttrek::web::adapters::sample_cache {{operation {}} args} {
    set plan [cache_plan sample: $operation {*}$args]
    switch -- [lindex $plan 0] {
        SCAN - HSCAN - SSCAN - ZSCAN {return {0 {}}}
        SET - SETEX - PSETEX - MSET - HMSET - LTRIM - RENAME {return OK}
        TYPE {return none}
        TTL - PTTL - EXPIRETIME - PEXPIRETIME {return -2}
        INCR - HINCRBY - HSET - LPUSH - RPUSH - ZADD - SADD - LPUSH_TRIM - SLIDING_WINDOW_CONSUME {return 1}
        EXISTS - DEL - UNLINK - HEXISTS - HLEN - LLEN - ZCARD - SCARD - STRLEN - SISMEMBER - ZCOUNT {return 0}
        MGET {return [lrepeat [llength $args] {}]}
        HMGET {return [lrepeat [expr {[llength $args]-1}] {}]}
        default {return {}}
    }
}
