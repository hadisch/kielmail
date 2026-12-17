# KielMail - send a mail from a compose window (DESIGN.md, section 8)
#
#   msmtp -C ~/.config/kielmail/msmtprc -a <id> -t --remove-bcc-headers=on
#
# -t: msmtp takes the recipients from To, Cc and Bcc of the mail and
# removes the Bcc line before sending. msmtp only sends; the copy in the
# sent folder is written by KielMail itself, mbsync uploads it with the
# next fetch. If msmtp fails, the mail goes into the drafts folder
# (DESIGN.md, section 8).
#
# Usage:
#   send::start <w>     ;# called by the button "Send" of the window w
#   send::finish_all    ;# when quitting: msmtp gets the rest of the mail

namespace eval send {
    variable output            ;# output(<w>) = what msmtp wrote so far
    array set output {}
    variable counter 0         ;# for unique file names in the sent folder
    variable pending           ;# pending(<w>) = {id mail fields encrypt} while sending
    array set pending {}
    variable running           ;# running(<channel>) = 1 while msmtp runs
    array set running {}
}

# --- Checking the recipients ------------------------------------------------------------

# Split "Jürgen <j@x.de>, "Müller, Anna" <a@x.de>" at the commas, but not
# at commas inside quotes or (comments). A backslash protects the next
# character there. This matters for replies: the text comes from a
# foreign mail and must not smuggle in an extra recipient.
# Returns the single entries, trimmed.
proc send::split_addresses {text} {
    set result {}
    set current ""
    set quoted 0               ;# 1 = inside "…"
    set depth 0                ;# how many ( … ) are open
    set escaped 0              ;# 1 = the character before was a backslash
    foreach char [split $text ""] {
        # A protected character is plain text, whatever it is
        if {$escaped} {
            append current $char
            set escaped 0
            continue
        }
        if {$char eq "\\" && ($quoted || $depth > 0)} {
            append current $char
            set escaped 1
            continue
        }
        if {$char eq "\"" && $depth == 0} {
            set quoted [expr {!$quoted}]
        } elseif {$char eq "(" && !$quoted} {
            incr depth
        } elseif {$char eq ")" && !$quoted && $depth > 0} {
            incr depth -1
        }
        if {($char eq "," || $char eq ";") && !$quoted && $depth == 0} {
            lappend result [string trim $current]
            set current ""
        } else {
            append current $char
        }
    }
    lappend result [string trim $current]
    # Empty entries (e.g. a comma at the end) are left out
    return [lsearch -all -inline -not -exact $result ""]
}

# The address of an entry: the part in <…>, otherwise the whole entry
proc send::address_of {entry} {
    if {[regexp {<([^<>]*)>\s*$} $entry -> address]} {
        return [string trim $address]
    }
    return [string trim $entry]
}

# Entries that are not valid addresses (empty list = all fine)
proc send::bad_addresses {fields} {
    set bad {}
    foreach key {to cc bcc} {
        foreach entry [split_addresses [dict get $fields $key]] {
            if {![accounts::valid_address [address_of $entry]]} {
                lappend bad $entry
            }
        }
    }
    return $bad
}

# --- Sending ------------------------------------------------------------------------------

proc send::start {w} {
    set fields [compose::fields $w]
    if {[string trim "[dict get $fields to][dict get $fields cc][dict get $fields bcc]"] eq ""} {
        tk_messageBox -parent $w -icon warning -title [mc "Send"] \
            -message [mc "Please enter at least one recipient."]
        focus $w.h.to
        return
    }
    set bad [bad_addresses $fields]
    if {[llength $bad] > 0} {
        tk_messageBox -parent $w -icon warning -title [mc "Send"] \
            -message [mc "These addresses are not valid:"] -detail [join $bad \n]
        return
    }
    if {[string trim [dict get $fields subject]] eq ""} {
        set reply [tk_messageBox -parent $w -icon question -type yesno \
            -title [mc "Send"] -message [mc "Send the message without a subject?"]]
        if {$reply ne "yes"} {
            focus $w.h.subject
            return
        }
    }
    # Attachments that could start a program: ask, default "no"
    set risky [compose::risky_attachments $w]
    if {[llength $risky] > 0} {
        set reply [tk_messageBox -parent $w -icon warning -type yesno -default no \
            -title [mc "Send"] \
            -message [mc "These attachments could start a program. Send them anyway?"] \
            -detail [join $risky \n]]
        if {$reply ne "yes"} {
            return
        }
    }
    # Too large and not agreed to yet (forwarded mail, draft, template)
    if {![compose::size_confirmed $w [dict get $fields attachments] [mc "Send"] \
        [mc "The attachments are larger than %d MB. Send them anyway?" [attach::limit_mb]]]} {
        return
    }
    # Encrypted: are all the keys there? Asks if one is not confirmed
    set plan ""
    if {[compose::wants_encrypting $w]} {
        set plan [encryption_plan $w $fields]
        if {$plan eq ""} {
            return
        }
    }
    # Build the mail (lib/outgoing.tcl); errors come translated
    if {[catch {outgoing::build $fields} mail]} {
        tk_messageBox -parent $w -icon error -title [mc "Send"] -message $mail
        return
    }
    set id [dict get $fields id]
    # Remember the draft now: the window may be closed while sending
    variable draft_of
    set draft_of($w) [compose::draft $w]
    # The same for the recipients: they are remembered once the mail is out
    variable recipients
    set recipients($w) [dict create to [dict get $fields to] cc [dict get $fields cc]]
    # And the mail as it is now, not yet signed or encrypted: if sending
    # fails, exactly this goes into the drafts, with its attachments.
    # (Copies of forwarded attachments are deleted when the window closes.)
    variable pending
    set pending($w) [list $id $mail $fields [compose::wants_encrypting $w]]

    # The window waits, the program goes on
    busy $w 1
    if {$plan ne ""} {
        mainwindow::status [mc "Encrypting the mail …"]
        lassign [outgoing::split_entity $mail] outer entity
        set sign_key [expr {[compose::wants_signing $w] ? [accounts::get $id gpg_key] : ""}]
        gpg::encrypt [string map {\n \r\n} $entity] [dict get $plan recipients] \
            [dict get $plan hidden] $sign_key [list send::encrypted $w $id $outer]
        return
    }
    if {[compose::wants_signing $w]} {
        mainwindow::status [mc "Signing the mail …"]
        lassign [outgoing::split_entity $mail] outer entity
        gpg::sign [string map {\n \r\n} $entity] [accounts::get $id gpg_key] \
            [list send::signed $w $id $outer $entity]
        return
    }
    transmit $w $id $mail
}

# gpg has signed the mail (or not). If the window was closed in the
# meantime, the mail was discarded: then nothing is sent.
proc send::signed {w id outer entity result} {
    if {![winfo exists $w]} {
        forget $w
        return
    }
    if {![dict get $result ok]} {
        forget $w
        busy $w 0
        mainwindow::status ""
        tk_messageBox -parent $w -icon error -title [mc "Send"] \
            -message [mc "The mail could not be signed."] -detail [dict get $result error]
        return
    }
    transmit $w $id [outgoing::wrap_signed $outer $entity \
        [dict get $result signature] [dict get $result micalg]]
}

# gpg has encrypted the mail (or not). As with signing: if the window was
# closed in the meantime, nothing is sent.
proc send::encrypted {w id outer result} {
    if {![winfo exists $w]} {
        forget $w
        return
    }
    if {![dict get $result ok]} {
        forget $w
        busy $w 0
        mainwindow::status ""
        tk_messageBox -parent $w -icon error -title [mc "Send"] \
            -message [mc "The mail could not be encrypted."] -detail [dict get $result error]
        return
    }
    transmit $w $id [outgoing::wrap_encrypted $outer [dict get $result data]]
}

# The plain addresses in a field
proc send::addresses_in {text} {
    return [lmap entry [split_addresses $text] {address_of $entry}]
}

# Check the keys before anything is built (DESIGN.md, section 8). Returns a
# dict with recipients and hidden (fingerprints), "" = do not send.
proc send::encryption_plan {w fields} {
    set id [dict get $fields id]
    set own [accounts::get $id gpg_key]
    # The own key: without it the copy in "Sent" could not be read
    if {$own eq "" || ![gpg::can_encrypt $own]} {
        tk_messageBox -parent $w -icon warning -title [mc "Send"] \
            -message [mc "The GnuPG key of this account cannot encrypt. Please choose another one under Accounts -> Edit accounts."]
        return ""
    }
    set visible [concat [addresses_in [dict get $fields to]] [addresses_in [dict get $fields cc]]]
    set blind [addresses_in [dict get $fields bcc]]
    set found [gpg::find_keys [concat $visible $blind]]
    if {[llength [dict get $found missing]] > 0} {
        tk_messageBox -parent $w -icon warning -title [mc "Send"] \
            -message [mc "The mail was not sent. There is no public key for:"] \
            -detail [join [lsort -unique [dict get $found missing]] \n]
        return ""
    }
    # Keys nobody has confirmed: ask, the default is "no"
    set keys [dict get $found keys]
    set doubtful {}
    dict for {address entry} $keys {
        lassign $entry fingerprint confirmed
        if {!$confirmed} {
            lappend doubtful "$address\n[gpg::pretty $fingerprint]"
        }
    }
    if {[llength $doubtful] > 0} {
        set reply [tk_messageBox -parent $w -icon warning -type yesno -default no \
            -title [mc "Send"] \
            -message [mc "These keys have not been confirmed. Only encrypt to them if you know that they are genuine. Send anyway?"] \
            -detail [join $doubtful \n\n]]
        if {$reply ne "yes"} {
            return ""
        }
    }
    # The own key always, so that "Sent" stays readable
    set recipients [list $own]
    foreach address $visible {
        set key [lindex [dict get $keys $address] 0]
        if {$key ni $recipients} {
            lappend recipients $key
        }
    }
    set hidden {}
    foreach address $blind {
        set key [lindex [dict get $keys $address] 0]
        if {$key ni $recipients && $key ni $hidden} {
            lappend hidden $key
        }
    }
    return [dict create recipients $recipients hidden $hidden]
}

# Forget what was noted for a mail that is not sent
proc send::forget {w} {
    variable draft_of
    variable recipients
    variable pending
    unset -nocomplain draft_of($w) recipients($w) pending($w)
}

# Give the finished mail to msmtp, in the background
proc send::transmit {w id mail} {
    set cmd [list msmtp -C [toolconf::msmtprc] -a $id -t --remove-bcc-headers=on]
    if {[catch {open |[concat $cmd [list 2>@1]] r+} fd]} {
        busy $w 0
        failed $w $fd
        return
    }
    variable output
    variable running
    set output($w) ""
    set running($fd) 1
    # In the background: the window stays usable during a long upload. And
    # if msmtp ends before it has read everything (no network), that is
    # no error here; on_output sees its exit code and its message.
    mime::send_input $fd $mail
    fileevent $fd readable [list send::on_output $fd $w $id $mail]
}

# KielMail is quitting: hand over what msmtp has not got yet. Otherwise it
# would take the early end for the end of the mail and could send only a
# part of it. This waits until msmtp has read everything.
proc send::finish_all {} {
    variable running
    foreach fd [array names running] {
        mime::finish_input $fd
    }
}

# msmtp wrote something, or ended
proc send::on_output {fd w id mail} {
    variable output
    variable running
    append output($w) [read $fd]
    if {![eof $fd]} {
        return
    }
    mime::stop_input $fd                 ;# msmtp may end before reading everything
    unset -nocomplain running($fd)
    # Blocking again, so that close reports the exit status of msmtp
    fconfigure $fd -blocking 1
    set failed [catch {close $fd}]
    set text [string trim $output($w)]
    unset output($w)
    if {$failed} {
        set text [expr {$text eq "" ? [mc "msmtp ended with an error."] : $text}]
        if {[winfo exists $w]} {
            busy $w 0
        }
        # Also when the window was closed while sending
        failed $w $text
        return
    }
    # Sent: the copy is kept even if the window was closed meanwhile
    sent $w $id $mail
}

# Sent: copy into the sent folder, close the window
proc send::sent {w id mail} {
    set standard [folders::standard $id]
    if {[dict exists $standard sent]} {
        if {[catch {save_copy $id [dict get $standard sent] $mail} err]} {
            tk_messageBox -parent . -icon warning -title "KielMail" \
                -message [mc "The mail was sent, but the copy in the sent folder could not be saved: %s" $err]
        }
    } else {
        mainwindow::status [mc "The mail was sent. This account has no sent folder, so no copy was kept."]
    }
    if {[winfo exists $w]} {
        compose::discard $w
    }
    variable pending
    unset -nocomplain pending($w)
    # The mail is out, so its draft is no longer needed
    variable draft_of
    if {[info exists draft_of($w)]} {
        if {$draft_of($w) ne ""} {
            drafts::remove $draft_of($w)
        }
        unset draft_of($w)
    }
    mainwindow::status [mc "The mail was sent."]
    # Collected addresses (lib/contacts.tcl). A problem there is only a
    # note: the mail itself is out.
    variable recipients
    if {[info exists recipients($w)]} {
        if {[catch {contacts::remember $recipients($w)}]} {
            mainwindow::status [mc "The mail was sent, but its recipients could not be remembered."]
        }
        unset recipients($w)
    }
    # The copy goes to the server with the next fetch, 5 seconds from now
    foldertree::fill
    if {$convlist::id eq $id} {
        convlist::show $convlist::id $convlist::folder
    }
    mailops::sync_soon $id
}

# The copy of a sent mail: a new file in cur/ of the sent folder, already
# marked as read (flag S). Maildir name: time.process_counter.host:2,S
proc send::save_copy {id folder mail} {
    variable counter
    incr counter
    set dir [folders::path $id $folder]
    folderops::make_maildir $dir
    write_mail $dir "[clock seconds].[pid]_$counter.[info hostname]:2,S" $mail
}

# Write a mail into cur/ of a Maildir folder.
# First into tmp/, then moved: never a half-written mail in cur/
proc send::write_mail {dir name mail} {
    set tmp [file join $dir tmp $name]
    set fd [open $tmp {WRONLY CREAT TRUNC} 0600]
    fconfigure $fd -translation binary
    puts -nonewline $fd $mail
    close $fd
    file rename $tmp [file join $dir cur $name]
}

# Sending failed (DESIGN.md, section 8): the mail goes unchanged into the
# drafts folder and replaces the window's draft. The window, if still
# open, stays open and now has this draft, so "Send" can simply be tried
# again. A mail to be encrypted is never saved as a draft. The message of
# msmtp is shown untranslated (section 10). No outbox, no second try.
proc send::failed {w text} {
    variable pending
    variable draft_of
    mainwindow::status [mc "The mail could not be sent."] error
    set parent [expr {[winfo exists $w] ? $w : "."}]
    set message [mc "The mail could not be sent."]
    if {[info exists pending($w)]} {
        lassign $pending($w) id mail fields encrypt
        set old [expr {[info exists draft_of($w)] ? $draft_of($w) : ""}]
        if {$encrypt} {
            set message [mc "Sending failed. The mail was not saved as a draft, because it is to be encrypted."]
        } elseif {[catch {drafts::store_mail $id $mail $old} reference]} {
            # The old draft stays: store_mail deletes it only after success
            set message [mc "Sending failed. The mail could not be saved as a draft either: %s" $reference]
        } else {
            if {[winfo exists $w]} {
                compose::draft_stored $w $reference $fields
            }
            set message [mc "Sending failed. The mail is in the drafts."]
        }
    }
    forget $w
    tk_messageBox -parent $parent -icon error -title [mc "Send"] \
        -message $message -detail $text
}

# While msmtp runs: watch cursor, buttons disabled, a note in the title
proc send::busy {w on} {
    set state [expr {$on ? "disabled" : "!disabled"}]
    foreach b [list $w.tb.send $w.tb.attach $w.tb.draft $w.tb.template $w.tb.external] {
        $b state $state
    }
    $w configure -cursor [expr {$on ? "watch" : ""}]
    if {$on} {
        mainwindow::status [mc "Sending the mail …"]
    }
}
