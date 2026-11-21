# KielMail - search with notmuch (DESIGN.md, section 20)
#
# This step: keep the search index up to date. After every fetch
#   notmuch new --quiet
# runs in the background (open | with fileevent), so the window can
# still be used. notmuch only reads the mails, it never changes them
# (settings in toolconf::write_notmuch).
#
# Usage:
#   search::update_index  ;# bring the index up to date
#   search::show_error    ;# click on the error in the status line

namespace eval search {
    variable running 0     ;# 1 while notmuch new is running
    variable again 0       ;# 1 if mails changed during the run: run once more
    variable first 0       ;# 1 while the index is built for the first time
    variable output ""     ;# what notmuch has written so far
    variable last_error "" ;# message of notmuch after a failed run
}

# Bring the index up to date. Does nothing without notmuch.
proc search::update_index {} {
    variable running
    variable again
    variable first
    variable output

    if {![syscheck::have notmuch]} {
        return
    }
    # mbsync is at work: the end of the fetch calls this procedure again
    if {$fetch::running ne ""} {
        return
    }
    # Only one notmuch at a time; run again when this one has finished
    if {$running} {
        set again 1
        return
    }

    # No index yet: this run can take minutes, so say what is going on.
    # An error in the status line stays visible.
    set first [expr {![file isdirectory [file join [toolconf::notmuch_db] xapian]]}]
    if {$first && $mainwindow::status_kind ne "error"} {
        mainwindow::status [mc "Building the search index for the first time. This can take a few minutes …"]
    }

    # Single arguments, no shell. 2>@1: error messages together with
    # the normal output; </dev/null: notmuch never waits for input.
    set output ""
    set cmd [list notmuch new --quiet </dev/null 2>@1]
    if {[catch {open |$cmd r} fd]} {
        # notmuch could not be started at all
        finished 0 $fd
        return
    }
    set running 1
    fconfigure $fd -encoding utf-8 -blocking 0
    fileevent $fd readable [list search::on_output $fd]
}

# Called whenever notmuch has written something, and at its end
proc search::on_output {fd} {
    variable output
    variable running
    append output [read $fd]
    if {![eof $fd]} {
        return
    }
    # Blocking again, so that close waits for notmuch and reports
    # its exit status as an error if it failed
    fconfigure $fd -blocking 1
    set failed [catch {close $fd} message]
    set running 0
    # Without any output of its own, the message of close explains it
    set text [string trim $output]
    if {$text eq ""} {
        set text $message
    }
    finished [expr {!$failed}] $text
}

# A run has ended. ok: 1 = index is up to date, 0 = error (text: its message)
proc search::finished {ok text} {
    variable again
    variable first
    variable last_error

    # The first build is done: replace the hint
    if {$ok && $first && $mainwindow::status_kind ne "error"} {
        mainwindow::status [mc "The search index is ready."]
    }
    # Mails changed during the run. A failure may come from a file that
    # was moved meanwhile, so the next run decides.
    if {$again} {
        set again 0
        update_index
        return
    }
    if {!$ok} {
        set last_error $text
        mainwindow::status [mc "The search index could not be updated (click for details)"] \
            error search::show_error
    }
}

# Click on the error in the status line: the message of notmuch,
# untranslated (DESIGN.md, section 10)
proc search::show_error {} {
    variable last_error
    tk_messageBox -parent . -icon error -title "KielMail" \
        -message [mc "The search index could not be updated."] -detail $last_error
}
