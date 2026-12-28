# KielMail - passwords in the desktop keyring via secret-tool
# (DESIGN.md, section 12)
#
# Passwords are never written to a file, a log or an error message.
# Each password is stored under: service kielmail, account <key>.
# The key is the mail address for the mail password and
# "carddav:<mail address>" for the CardDAV password (section 14).
#
# Usage:
#   keyring::store <key> <password>   ;# "" on success, else error text
#   keyring::lookup <key>             ;# password, or "" if none; raises an
#                                     ;# error with the code KEYRING if the
#                                     ;# keyring cannot be asked
#   keyring::open_lookup <key>        ;# channel to read the password from
#   keyring::delete <key>
#   keyring::cancel                   ;# stop waiting for the keyring
#
# If the keyring is locked, secret-tool waits until the user has unlocked it.
# The first three commands keep the windows alive during that time (event
# loop), so the caller has to lock its buttons.
#
# The generated mbsyncrc and msmtprc fetch the password themselves with
# the command from keyring::lookup_command.

namespace eval keyring {
    variable wait_ms 120000    ;# how long to wait for the user to unlock it
    variable job               ;# job(<n>,...) = state of a running secret-tool
    array set job {}
    variable counter 0
}

# Run secret-tool. input: text for its standard input, "" = none.
# Returns a list of three: 1 if it worked or 0, its output, its messages.
proc keyring::run {arguments {input ""}} {
    variable job
    variable counter
    variable wait_ms
    set n [incr counter]
    # The messages come through a pipe of their own: they must never be
    # taken for the password
    lassign [chan pipe] messages write
    set cmd [list secret-tool {*}$arguments]
    set mode r+
    if {$input eq ""} {
        lappend cmd </dev/null
        set mode r
    }
    if {[catch {open |[concat $cmd [list 2>@ $write]] $mode} fd]} {
        close $messages
        close $write
        return [list 0 "" $fd]           ;# secret-tool could not be started
    }
    close $write                         ;# secret-tool has its own copy now
    # The password goes to secret-tool on standard input, not as an
    # argument: arguments can be seen by every user with "ps".
    # A pipe is used instead of "exec ... << $password", because Tcl
    # writes "<<" data to a temporary file first.
    if {$input ne ""} {
        catch {
            puts -nonewline $fd $input
            chan close $fd write         ;# end of input: secret-tool saves now
        }
    }
    set job($n,output) ""
    set job($n,problem) ""               ;# why we gave up waiting
    set job($n,done) 0
    set job($n,pid) [pid $fd]
    fconfigure $fd -blocking 0
    fileevent $fd readable [list keyring::on_output $fd $n]
    set timer [after $wait_ms [list keyring::give_up $n \
        [mc "The keyring did not answer. Perhaps it is locked."]]]
    if {!$job($n,done)} {
        vwait keyring::job($n,done)
    }
    after cancel $timer
    # Blocking again, so that close reports the exit status
    fileevent $fd readable {}
    fconfigure $fd -blocking 1
    set failed [catch {close $fd}]
    # Not blocking: secret-tool has ended, so all it wrote is there. Another
    # program it may have started could keep the pipe open for long.
    fconfigure $messages -blocking 0
    set text [string trim [read $messages]]
    close $messages
    set output $job($n,output)
    if {$job($n,problem) ne ""} {
        set failed 1
        set text $job($n,problem)
    }
    array unset job $n,*
    return [list [expr {!$failed}] $output $text]
}

# secret-tool has written something, or ended
proc keyring::on_output {fd n} {
    variable job
    append job($n,output) [read $fd]
    if {[eof $fd]} {
        fileevent $fd readable {}
        set job($n,done) 1
    }
}

# Stop one secret-tool. problem: the reason, as a text for the user.
proc keyring::give_up {n problem} {
    variable job
    if {![info exists job($n,pid)]} {
        return
    }
    set job($n,problem) $problem
    catch {exec kill {*}$job($n,pid)}
    set job($n,done) 1
}

# Stop waiting, e.g. because "Cancel" was clicked
proc keyring::cancel {} {
    variable job
    foreach key [array names job *,pid] {
        give_up [lindex [split $key ,] 0] [mc "Cancelled."]
    }
}

# Save a password. Returns "" on success, otherwise the error message
# of secret-tool (which never contains the password).
proc keyring::store {key password} {
    lassign [run [list store --label "KielMail: $key" service kielmail account $key] \
        $password] ok output message
    if {$ok} {
        return ""
    }
    return [expr {$message ne "" ? $message : [mc "secret-tool ended with an error."]}]
}

# Return the password, or "" if there is none. If the keyring cannot be
# asked (not running, locked, cancelled), that is an error: "no password"
# would be wrong, and the user could not know what to do.
proc keyring::lookup {key} {
    lassign [run [list lookup service kielmail account $key]] ok password message
    if {$ok} {
        regsub {\n$} $password "" password
        return $password
    }
    # Without an entry, secret-tool fails as well, but says nothing
    if {$message ne ""} {
        return -code error -errorcode KEYRING $message
    }
    return ""
}

# Like lookup, but for use in the background: returns a channel from
# which the password can be read. A locked keyring can make secret-tool
# wait for the user, and the window must not freeze during that time.
proc keyring::open_lookup {key} {
    return [open |[list secret-tool lookup service kielmail account $key \
        </dev/null 2>/dev/null] r]
}

# Remove the password, e.g. when the account is deleted.
# Errors are ignored: if there is no entry, there is nothing to remove.
proc keyring::delete {key} {
    run [list clear service kielmail account $key]
}

# Command line for PassCmd (mbsync) and passwordeval (msmtp).
# These tools run it with a shell, so the key must only contain a mail
# address checked with accounts::valid_address (no special characters).
proc keyring::lookup_command {key} {
    return "secret-tool lookup service kielmail account $key"
}
