# KielMail - fetch mail with mbsync (DESIGN.md, section 12, "Fetch mail")
#
# The accounts are fetched one after the other with
#   mbsync -c ~/.config/kielmail/mbsyncrc <id>
# mbsync runs in the background (open | with fileevent), so the window
# can still be used. Progress and errors are shown in the status line.
#
# Usage:
#   fetch::start            ;# once at start: fetch all, then the timer
#   fetch::all              ;# F5 / File -> Get mail
#   fetch::show_errors      ;# click on the error in the status line

namespace eval fetch {
    variable queue {}          ;# accounts waiting to be fetched
    variable running ""        ;# account being fetched right now ("" = none)
    variable output ""         ;# what mbsync has written so far
    variable last              ;# last(<id>) = time of the last fetch (seconds)
    array set last {}
    variable errors            ;# errors(<id>) = message of mbsync, if it failed
    array set errors {}
}

# Once at start: fetch all accounts, then check every minute
# whether an account is due (interval from the tab "General").
proc fetch::start {} {
    all
    after 60000 fetch::tick
}

# Fetch all accounts (F5, menu, start)
proc fetch::all {} {
    foreach id [accounts::ids] {
        add $id
    }
}

# Put one account into the queue and start, if nothing is running
proc fetch::add {id} {
    variable queue
    variable running
    # Not twice: already running or already waiting
    if {$id eq $running || $id in $queue} {
        return
    }
    # Accounts with invalid values are not in the mbsyncrc
    if {[llength [accounts::check $id]] > 0} {
        return
    }
    lappend queue $id
    if {$running eq ""} {
        next
    }
}

# Start mbsync for the next account in the queue
proc fetch::next {} {
    variable queue
    variable running
    variable output
    variable errors

    # Queue empty: all done
    if {[llength $queue] == 0} {
        set running ""
        show_result
        return
    }
    # Take the first account from the queue
    set id [lindex $queue 0]
    set queue [lrange $queue 1 end]
    # The account may have been removed in the meantime
    if {$id ni [accounts::ids]} {
        next
        return
    }
    set running $id
    set output ""
    mainwindow::status [mc "Fetching mail: %s …" [accounts::get $id name]]

    # The configuration is normally written when the accounts are saved;
    # write it here only if it is missing (e.g. deleted by hand)
    if {![file exists [toolconf::mbsyncrc]]} {
        toolconf::write_all
    }

    # Single arguments, no shell. 2>@1: error messages together with
    # the normal output; </dev/null: mbsync never waits for input.
    set cmd [list mbsync -c [toolconf::mbsyncrc] $id </dev/null 2>@1]
    if {[catch {open |$cmd r} fd]} {
        # mbsync could not be started at all
        set errors($id) $fd
        done $id
        return
    }
    fconfigure $fd -encoding utf-8 -blocking 0
    fileevent $fd readable [list fetch::on_output $fd $id]
}

# Called whenever mbsync has written something, and at its end
proc fetch::on_output {fd id} {
    variable output
    variable errors
    append output [read $fd]
    if {![eof $fd]} {
        return
    }
    # Blocking again, so that close waits for mbsync and reports
    # its exit status as an error if it failed
    fconfigure $fd -blocking 1
    if {[catch {close $fd}]} {
        set errors($id) [string trim $output]
        # mbsync failed without saying why
        if {$errors($id) eq ""} {
            set errors($id) [mc "mbsync ended with an error."]
        }
    } else {
        unset -nocomplain errors($id)    ;# this time it worked
    }
    done $id
}

# One account is finished (with or without success): go on with the next
proc fetch::done {id} {
    variable last
    variable running
    set last($id) [clock seconds]
    set running ""
    foldertree::fill                     ;# new folders appear at once
    next
}

# Status line after the last account: time, or the failed accounts
proc fetch::show_result {} {
    variable errors
    set names {}
    foreach id [accounts::ids] {
        if {[info exists errors($id)]} {
            lappend names [accounts::get $id name]
        }
    }
    if {[llength $names] > 0} {
        mainwindow::status [mc "Fetching failed: %s (click for details)" \
            [join $names ", "]] error
    } else {
        mainwindow::status [mc "Mail fetched at %s" \
            [clock format [clock seconds] -format %H:%M]]
    }
}

# Click on the error in the status line: the messages of mbsync,
# untranslated (DESIGN.md, section 10)
proc fetch::show_errors {} {
    variable errors
    set detail ""
    foreach id [accounts::ids] {
        if {[info exists errors($id)]} {
            append detail "[accounts::get $id name]:\n$errors($id)\n\n"
        }
    }
    if {$detail eq ""} {
        return
    }
    tk_messageBox -parent . -icon error -title "KielMail" \
        -message [mc "Fetching mail failed."] -detail [string trim $detail]
}

# Every minute: fetch the accounts whose interval has passed.
# The interval is read anew each time, so changes in the dialog
# "Edit accounts" count at once.
proc fetch::tick {} {
    variable last
    set now [clock seconds]
    foreach id [accounts::ids] {
        set minutes [accounts::get $id fetch_minutes]
        # 0 (or anything that is not a number) = only by hand
        if {![string is integer -strict $minutes] || $minutes <= 0} {
            continue
        }
        # Never fetched yet (e.g. account just added): fetch now
        if {![info exists last($id)] || $now - $last($id) >= $minutes * 60} {
            add $id
        }
    }
    after 60000 fetch::tick
}
