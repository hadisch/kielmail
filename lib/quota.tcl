# KielMail - storage used by an account (DESIGN.md, section 18)
#
# After a successful fetch, curl asks the IMAP server in the background:
#   GETQUOTAROOT INBOX  ->  * QUOTA INBOX (STORAGE <used> <limit>)
# Both numbers are in KiB. A limit entered in the dialog "Edit accounts"
# (key quota_mb) takes precedence over the limit of the server.
#
# Usage:
#   quota::refresh <id>     ;# ask the server, then update the account row
#   quota::image <id>       ;# image for the account row
#   quota::tip <id>         ;# text for the tooltip ("" = no data)
#   quota::percent <id>     ;# used storage in percent ("" = no data)
#   quota::parse <text>     ;# {used limit} from the answer, or ""
#   quota::level <percent>  ;# green, yellow or red

namespace eval quota {
    variable used           ;# used(<id>) = used storage in KiB
    variable server_limit   ;# server_limit(<id>) = limit of the server in KiB
    variable running        ;# running(<id>) exists while curl is asked
    variable output         ;# output(<id>) = what curl has written so far
    array set used {}
    array set server_limit {}
    array set running {}
    array set output {}
}

# --- Ask the server ----------------------------------------------------------------

# Two steps, both in the background, so the window can still be used:
# get the password from the keyring (it may wait until the user unlocks
# the keyring), then ask the server with curl.
# Any problem simply means: no data, no dot.
proc quota::refresh {id} {
    variable running
    variable output

    # Not without curl and not twice at the same time
    if {![syscheck::have curl] || [info exists running($id)]} {
        return
    }
    # curl separates user and password at the first colon
    if {[string first : [accounts::get $id imap_user]] >= 0} {
        forget $id
        return
    }
    if {[catch {keyring::open_lookup [accounts::get $id address]} fd]} {
        forget $id                       ;# secret-tool could not be started
        return
    }
    set running($id) 1
    set output($id) ""
    fconfigure $fd -encoding utf-8 -blocking 0
    fileevent $fd readable [list quota::on_password $fd $id]
}

# Called when secret-tool has written something, and at its end
proc quota::on_password {fd id} {
    variable running
    variable output

    append output($id) [read $fd]
    if {![eof $fd]} {
        return
    }
    fconfigure $fd -blocking 1
    set failed [catch {close $fd}]
    # Without the line end that secret-tool may add
    regsub {\n$} $output($id) "" password
    set output($id) ""                   ;# no copy of the password stays here
    if {$failed || $password eq ""} {
        unset running($id) output($id)
        forget $id
        return
    }
    ask_server $id $password
}

# Start curl for one account
proc quota::ask_server {id password} {
    variable running
    variable output
    set user [accounts::get $id imap_user]

    # SSL/TLS = imaps://, STARTTLS = imap:// (--ssl-reqd insists on TLS)
    set scheme [expr {[accounts::get $id imap_security] eq "ssl" ? "imaps" : "imap"}]
    set url "$scheme://[accounts::get $id imap_server]:[accounts::get $id imap_port]/"

    # Single arguments, no shell. "--config -": curl reads the login from
    # standard input, because arguments can be seen by every user with "ps".
    set cmd [list curl --silent --show-error --ssl-reqd --max-time 30 \
        --config - --url $url --request "GETQUOTAROOT INBOX" 2>@1]
    if {[catch {open |$cmd r+} fd]} {
        unset running($id) output($id)
        forget $id                       ;# curl could not be started
        return
    }
    # Hand over the login, then end the input so that curl starts
    if {[catch {
        fconfigure $fd -encoding utf-8
        puts $fd "user = \"[config_quote $user:$password]\""
        chan close $fd write
    }]} {
        catch {close $fd}
        unset running($id) output($id)
        forget $id
        return
    }
    fconfigure $fd -blocking 0
    fileevent $fd readable [list quota::on_output $fd $id]
}

# Special characters inside a quoted value of a curl configuration
proc quota::config_quote {text} {
    return [string map [list \\ \\\\ \" \\\" \t \\t \n \\n \r \\r] $text]
}

# Called whenever curl has written something, and at its end
proc quota::on_output {fd id} {
    variable used
    variable server_limit
    variable running
    variable output

    append output($id) [read $fd]
    if {![eof $fd]} {
        return
    }
    # Blocking again, so that close waits for curl and reports its exit status
    fconfigure $fd -blocking 1
    set failed [catch {close $fd}]
    set values [expr {$failed ? "" : [parse $output($id)]}]
    unset running($id) output($id)

    if {$values eq ""} {
        forget $id
    } else {
        lassign $values used($id) server_limit($id)
        show $id
    }
}

# No usable data for this account: the dot disappears
proc quota::forget {id} {
    variable used
    variable server_limit
    unset -nocomplain used($id) server_limit($id)
    show $id
}

# The answer of the server is data: it is only searched for two numbers.
# Returns {used limit} in KiB, or "" if there is no storage quota.
proc quota::parse {text} {
    if {[regexp -line -nocase {^\* QUOTA .*\(.*\mSTORAGE ([0-9]+) ([0-9]+)} \
            $text -> used_kib limit_kib]} {
        return [list $used_kib $limit_kib]
    }
    return ""
}

# --- Values for the display ---------------------------------------------------------

# Limit in KiB: the one entered, otherwise the one of the server, or ""
proc quota::limit {id} {
    variable server_limit
    set entered [accounts::get $id quota_mb]
    if {$entered ne "" && [accounts::valid_quota $entered]} {
        return [expr {$entered * 1024}]
    }
    if {[info exists server_limit($id)]} {
        return $server_limit($id)
    }
    return ""
}

# Used storage in whole percent, rounded down; "" without data
proc quota::percent {id} {
    variable used
    set limit [limit $id]
    if {![info exists used($id)] || $limit eq "" || $limit <= 0} {
        return ""
    }
    return [expr {$used($id) * 100 / $limit}]
}

# Colour of the dot (DESIGN.md, section 18)
proc quota::level {percent} {
    if {$percent < 70} {
        return green
    } elseif {$percent < 90} {
        return yellow
    }
    return red
}

# Image for the account row. Without data a transparent image of the
# same size, so that all account names start at the same position.
proc quota::image {id} {
    set percent [percent $id]
    if {$percent eq ""} {
        return img::quota-none
    }
    return img::quota-[level $percent]
}

# Text for the tooltip, "" without data
proc quota::tip {id} {
    variable used
    set percent [percent $id]
    if {$percent eq ""} {
        return ""
    }
    return [mc "Storage: %d%% used (%d of %d MB)" $percent \
        [expr {$used($id) / 1024}] [expr {[limit $id] / 1024}]]
}

# Put the current image into the account row, if the row still exists
proc quota::show {id} {
    if {[winfo exists .left.tv] && [.left.tv exists account:$id]} {
        .left.tv item account:$id -image [image $id]
    }
}
