# KielMail - list of known mail providers (DESIGN.md, section 13)
#
# The data is in data/providers.conf (INI format, see there).
#
# Usage:
#   providers::load <file>        ;# once at start
#   providers::ids                ;# ids of all providers, in file order
#   providers::get <id> <key>     ;# e.g. providers::get posteo imap_server
#   providers::for_address <a>    ;# id of the provider, or "" if unknown
#   providers::server_keys        ;# keys a provider fills in (imap_server, ...)

namespace eval providers {
    variable data [dict create]    ;# id -> {key value ...}
    # Keys that are copied into an account
    variable server_keys {
        imap_server imap_port imap_security
        smtp_server smtp_port smtp_security
    }
}

proc providers::load {file} {
    variable data
    set data [settings::parse_file $file]
}

proc providers::ids {} {
    variable data
    return [dict keys $data]
}

proc providers::get {id key} {
    variable data
    if {[dict exists $data $id $key]} {
        return [dict get $data $id $key]
    }
    return ""
}

# Which provider does the domain of this address belong to?
proc providers::for_address {address} {
    variable data
    # Domain = everything after the last "@", in lower case
    set domain [string tolower [lindex [split $address @] end]]
    if {$domain eq "" || [string first @ $address] < 0} {
        return ""
    }
    dict for {id values} $data {
        if {$domain in [get $id domains]} {
            return $id
        }
    }
    return ""
}

# Keys of the server values a provider fills in
proc providers::server_keys {} {
    variable server_keys
    return $server_keys
}
