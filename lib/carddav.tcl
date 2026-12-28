# KielMail - sync contacts with vdirsyncer (DESIGN.md, section 14)
#
# For every account with a CardDAV address, in the background:
#   vdirsyncer -c ~/.config/kielmail/vdirsyncer discover --no-list <id>
#   vdirsyncer -c ~/.config/kielmail/vdirsyncer sync --force-delete <id>
#
# The address book on the server is only ever read: its storage is marked
# "read_only" (toolconf::write_vdirsyncer). The vCards under
# ~/.local/share/kielmail/kontakte/<id>/ are just a copy of it. That is why
# --force-delete is harmless: an address book emptied on the server may
# empty the copy, and nothing else.
#
# Usage:
#   carddav::start              ;# once at start: sync when due
#   carddav::sync_all           ;# menu "Sync contacts"
#   carddav::sync_changed       ;# after "Edit accounts"
#   carddav::show_errors        ;# click on the error in the status line

namespace eval carddav {
    variable queue {}          ;# accounts waiting
    variable running ""        ;# account being synced ("" = none)
    variable step ""           ;# discover or sync
    variable output ""         ;# what vdirsyncer has written so far
    variable by_hand 0         ;# 1 = started from the menu: report the result
    variable last              ;# last(<id>) = time of the last sync (seconds)
    array set last {}
    variable errors            ;# errors(<id>) = message of the last sync
    array set errors {}
}

# Once at start, then every minute
proc carddav::start {} {
    sync_changed
    tick
}

# Accounts whose interval has passed are synced. The interval is read
# anew each time, so changes in "Edit accounts" count at once.
proc carddav::tick {} {
    variable last
    if {[syscheck::have vdirsyncer]} {
        set now [clock seconds]
        foreach id [accounts::ids] {
            if {[accounts::get $id carddav_url] eq ""} {
                continue
            }
            set minutes [accounts::get $id carddav_minutes]
            if {![string is integer -strict $minutes] || $minutes <= 0} {
                continue
            }
            if {![info exists last($id)] || $now - $last($id) >= $minutes * 60} {
                add $id
            }
        }
    }
    after 60000 carddav::tick
}

# Menu "Sync contacts": all accounts, and the result is always shown
proc carddav::sync_all {} {
    variable by_hand
    set ids [lmap id [accounts::ids] {
        if {[accounts::get $id carddav_url] eq ""} {
            continue
        }
        set id
    }]
    if {[llength $ids] == 0} {
        tk_messageBox -parent . -icon info -title "KielMail" \
            -message [mc "No CardDAV address is set up. You can enter one under Accounts -> Edit accounts, tab \"Contacts\"."]
        return
    }
    set by_hand 1
    foreach id $ids {
        add $id
    }
}

# The accounts changed: an address that was removed takes its copy with
# it, a new or different address is synced at once.
proc carddav::sync_changed {} {
    set changed 0
    foreach id [accounts::ids] {
        set url [accounts::get $id carddav_url]
        if {$url eq "" && [file exists [accounts::contacts_dir $id]]} {
            accounts::forget_contacts $id
            accounts::put $id carddav_synced_url ""
            settings::save
            set changed 1
        } elseif {$url ne "" && $url ne [accounts::get $id carddav_synced_url]} {
            add $id
        }
    }
    if {$changed} {
        toolconf::write_khard
        contacts::forget_book
    }
}

# Put an account into the queue and start, if nothing is running
proc carddav::add {id} {
    variable queue
    variable running
    if {![syscheck::have vdirsyncer] || $id eq $running || $id in $queue} {
        return
    }
    lappend queue $id
    if {$running eq ""} {
        next
    }
}

# Start the next account
proc carddav::next {} {
    variable queue
    variable running
    variable errors
    variable by_hand

    if {[llength $queue] == 0} {
        set running ""
        toolconf::write_khard            ;# the address books may have changed
        contacts::forget_book            ;# completion reads them anew
        show_result
        set by_hand 0
        return
    }
    set id [lindex $queue 0]
    set queue [lrange $queue 1 end]
    if {$id ni [accounts::ids]} {
        next
        return
    }
    set running $id
    if {$by_hand} {
        mainwindow::status [mc "Syncing contacts: %s …" [accounts::get $id name]]
    }
    # Values that cannot go into the configuration file
    if {![accounts::carddav_ok $id]} {
        set errors($id) [mc "The CardDAV address or user is not valid."]
        finish $id
        return
    }
    # Another address: the old copy belongs to another address book
    set url [accounts::get $id carddav_url]
    if {$url ne [accounts::get $id carddav_synced_url]} {
        accounts::forget_contacts $id
    }
    toolconf::write_vdirsyncer

    # "discover" asks before it creates the local folder of a new address
    # book. With "from a" it only ever creates folders on our side, so
    # every question is answered with yes.
    run $id discover [list discover --no-list $id << [string repeat "y\n" 200]]
}

# Start vdirsyncer in the background. Single arguments, no shell.
proc carddav::run {id what arguments} {
    variable step $what
    variable output ""
    variable errors
    set cmd [list vdirsyncer -c [toolconf::vdirsyncer_conf] {*}$arguments 2>@1]
    if {[catch {open |$cmd r} fd]} {
        set errors($id) $fd
        finish $id
        return
    }
    fconfigure $fd -encoding utf-8 -blocking 0
    fileevent $fd readable [list carddav::on_output $fd $id]
}

# vdirsyncer has written something, or ended
proc carddav::on_output {fd id} {
    variable output
    variable errors
    variable step
    append output [read $fd]
    if {![eof $fd]} {
        return
    }
    # Blocking again, so that close reports the exit status
    fconfigure $fd -blocking 1
    set failed [catch {close $fd}]
    # The account was removed meanwhile: write nothing for it, that would
    # bring it back as an empty account, and drop the copy just made
    if {$id ni [accounts::ids]} {
        accounts::forget_contacts $id
        finish $id
        return
    }
    if {$failed} {
        set errors($id) [string trim $output]
        if {$errors($id) eq ""} {
            set errors($id) [mc "vdirsyncer ended with an error."]
        }
        finish $id
    } elseif {$step eq "discover"} {
        run $id sync [list sync --force-delete $id </dev/null]
    } else {
        unset -nocomplain errors($id)
        # Remember for which address the copy is
        accounts::put $id carddav_synced_url [accounts::get $id carddav_url]
        settings::save
        finish $id
    }
}

# One account is done (with or without success)
proc carddav::finish {id} {
    variable last
    variable running
    set last($id) [clock seconds]
    set running ""
    next
}

# Status line after the last account. A sync on its own timer only reports
# errors, and does not cover an error that is already shown.
proc carddav::show_result {} {
    variable errors
    variable by_hand
    set names {}
    foreach id [accounts::ids] {
        if {[info exists errors($id)]} {
            lappend names [accounts::get $id name]
        }
    }
    if {[llength $names] > 0} {
        if {$by_hand || $mainwindow::status_kind ne "error"} {
            mainwindow::status [mc "Syncing contacts failed: %s (click for details)" \
                [join $names ", "]] error carddav::show_errors
        }
    } elseif {$by_hand} {
        mainwindow::status [mc "Contacts synced at %s" \
            [clock format [clock seconds] -format %H:%M]]
    }
}

# Click on the error: the messages of vdirsyncer, untranslated
proc carddav::show_errors {} {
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
        -message [mc "Syncing contacts failed."] -detail [string trim $detail]
}
