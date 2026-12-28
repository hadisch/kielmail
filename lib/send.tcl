# KielMail - send a mail from a compose window (DESIGN.md, section 8)
#
#   msmtp -C ~/.config/kielmail/msmtprc -a <id> --from=<address> -t \
#       --remove-bcc-headers=on
#
# --from: the envelope sender is the address chosen in "From", also if it
# is an alias. Otherwise the check of the sender (SPF, DMARC) could fail at
# the recipient if the alias has another domain.
# -t: msmtp takes the recipients from To, Cc and Bcc of the mail and
# removes the Bcc line before sending. msmtp only sends; the copy in the
# sent folder is written by KielMail itself, mbsync uploads it with the
# next fetch. If msmtp fails, the mail goes into the drafts folder
# (DESIGN.md, section 8).
#
# Usage:
#   send::start <w>     ;# called by the button "Send" of the window w
#   send::active        ;# the windows whose mail is being sent right now
#   send::ask_quit      ;# when quitting meanwhile: wait or cancel?

namespace eval send {
    variable output            ;# output(<w>) = what msmtp wrote so far
    array set output {}
    variable counter 0         ;# for unique file names in the sent folder
    variable pending           ;# pending(<w>) = {id mail fields encrypt job} while sending
    array set pending {}
    variable job 0             ;# number of the last mail; tells an old result of gpg
    variable process           ;# process(<w>) = {channel mail} while msmtp runs
    array set process {}
    variable check_ms 10000    ;# how often to check that msmtp gets on
    variable max_checks 12     ;# so many checks without progress: 2 minutes
    variable watcher           ;# watcher(<w>) = "after" id of the next check
    array set watcher {}
    variable quit_answer ""    ;# answer in the question when quitting
    variable quit_waiting 0    ;# 1 = quit as soon as everything is sent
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
    # Encrypted: are all the keys there? Asks if one is not confirmed.
    # The two switches are read once, here: this is what the user sent.
    set plan ""
    set encrypt [compose::wants_encrypting $w]
    set sign [compose::wants_signing $w]
    if {$encrypt} {
        set plan [encryption_plan $w $fields]
        if {$plan eq ""} {
            return
        }
    }
    # From here on the window waits, the program goes on. Building takes a
    # moment with large attachments; a second click must not send twice.
    busy $w 1
    # Build the mail (lib/outgoing.tcl); errors come translated
    set problem [catch {outgoing::build $fields} mail]
    if {![winfo exists $w]} {
        return                           ;# closed meanwhile: discarded
    }
    if {$problem} {
        busy $w 0
        mainwindow::status ""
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
    variable job
    incr job
    set pending($w) [list $id $mail $fields $encrypt $job]

    if {$plan ne ""} {
        mainwindow::status [mc "Encrypting the mail …"]
        lassign [outgoing::split_entity $mail] outer entity
        set sign_key [expr {$sign ? [accounts::get $id gpg_key] : ""}]
        gpg::encrypt [string map {\n \r\n} $entity] [dict get $plan recipients] \
            [dict get $plan hidden] $sign_key [list send::encrypted $w $job $id $outer]
        return
    }
    if {$sign} {
        mainwindow::status [mc "Signing the mail …"]
        lassign [outgoing::split_entity $mail] outer entity
        gpg::sign [string map {\n \r\n} $entity] [accounts::get $id gpg_key] \
            [list send::signed $w $job $id $outer $entity]
        return
    }
    transmit $w $id $mail
}

# 1 if this mail is still to be sent. Not if sending was cancelled while
# gpg was busy, and not if the window was closed: then it was discarded.
proc send::still_wanted {w number} {
    variable pending
    if {![info exists pending($w)] || [lindex $pending($w) 4] != $number} {
        return 0
    }
    if {![winfo exists $w]} {
        forget $w
        return 0
    }
    return 1
}

# gpg has signed the mail (or not)
proc send::signed {w number id outer entity result} {
    if {![still_wanted $w $number]} {
        return
    }
    if {![dict get $result ok]} {
        forget $w
        busy $w 0
        mainwindow::status ""
        ended 0
        tk_messageBox -parent $w -icon error -title [mc "Send"] \
            -message [mc "The mail could not be signed."] -detail [dict get $result error]
        return
    }
    transmit $w $id [outgoing::wrap_signed $outer $entity \
        [dict get $result signature] [dict get $result micalg]]
}

# gpg has encrypted the mail (or not)
proc send::encrypted {w number id outer result} {
    if {![still_wanted $w $number]} {
        return
    }
    if {![dict get $result ok]} {
        forget $w
        busy $w 0
        mainwindow::status ""
        ended 0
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
    variable pending
    set from [outgoing::sender_address $id [lindex $pending($w) 2]]
    set cmd [list msmtp -C [toolconf::msmtprc] -a $id --from=$from -t --remove-bcc-headers=on]
    if {[catch {open |[concat $cmd [list 2>@1]] r+} fd]} {
        busy $w 0
        failed $w $fd
        return
    }
    variable output
    variable process
    set output($w) ""
    set process($w) [list $fd $mail]
    # In the background: the window stays usable during a long upload. And
    # if msmtp ends before it has read everything (no network), that is
    # no error here; on_output sees its exit code and its message.
    mime::send_input $fd $mail
    fileevent $fd readable [list send::on_output $fd $w $id $mail]
    watch $w "" 0
}

# --- Time limit (DESIGN.md, section 8) ---

# Check again and again whether msmtp gets on: does it take more of the
# mail, or write something? msmtp itself gives up after 30 seconds if the
# server does not answer ("timeout" in msmtprc). But it waits for ever for
# the password, e.g. while the keyring is locked.
#   before  the state at the last check
#   count   how many checks in a row found nothing new
# Checks are counted, not the time: after the computer has slept for an
# hour, the mail still gets its two minutes.
proc send::watch {w before count} {
    variable process
    variable output
    variable watcher
    variable check_ms
    variable max_checks
    set now [list [mime::written [lindex $process($w) 0]] [string length $output($w)]]
    set count [expr {$now eq $before ? $count + 1 : 0}]
    if {$count >= $max_checks} {
        timed_out $w
        return
    }
    set watcher($w) [after $check_ms [list send::watch $w $now $count]]
}

# msmtp has ended or was stopped: no more checks
proc send::unwatch {w} {
    variable watcher
    if {[info exists watcher($w)]} {
        after cancel $watcher($w)
        unset watcher($w)
    }
}

# No progress for too long: stop msmtp. The mail goes into the drafts, as
# after any other error.
proc send::timed_out {w} {
    variable pending
    variable process
    variable output
    variable check_ms
    variable max_checks
    set mail [lindex $process($w) 1]
    set said [string trim $output($w)]   ;# what msmtp has written, if anything
    if {[catch {stop $w} result]} {
        watch $w "" 0                    ;# could not be stopped: go on waiting
        return
    }
    if {$result eq "sent"} {
        sent $w [lindex $pending($w) 0] $mail
        return
    }
    set text [mc "Nothing has happened for %d minutes, so sending was stopped. Perhaps the keyring is locked. If sending was nearly finished, the mail may still arrive." \
        [expr {$check_ms * $max_checks / 60000}]]
    if {$said ne ""} {
        append text "\n\n" $said
    }
    if {[winfo exists $w]} {
        busy $w 0
    }
    failed $w $text
}

# Stop the msmtp of this window. Returns "sent" if it had just finished:
# then the mail is out. Otherwise "stopped". Raises an error if msmtp
# cannot be stopped.
proc send::stop {w} {
    variable process
    variable output
    set fd [lindex $process($w) 0]
    # KILL: msmtp must not go on and take the part it has for a whole
    # mail. It has no files or settings that could be damaged.
    exec kill -KILL {*}[pid $fd] 2>@1
    unwatch $w
    mime::stop_input $fd
    fileevent $fd readable {}
    unset process($w)
    unset -nocomplain output($w)
    # close waits for msmtp and reports how it ended. No error: it had
    # finished before we stopped it, so the mail is out.
    fconfigure $fd -blocking 1
    return [expr {[catch {close $fd}] ? "stopped" : "sent"}]
}

# msmtp wrote something, or ended
proc send::on_output {fd w id mail} {
    variable output
    variable process
    append output($w) [read $fd]
    if {![eof $fd]} {
        return
    }
    mime::stop_input $fd                 ;# msmtp may end before reading everything
    unwatch $w
    unset -nocomplain process($w)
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
    ended 1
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
    mainwindow::status [mc "The mail could not be sent."] error
    set parent [expr {[winfo exists $w] ? $w : "."}]
    set message [mc "The mail could not be sent."]
    if {[info exists pending($w)]} {
        lassign [keep_as_draft $w] result problem
        switch $result {
            saved     { set message [mc "Sending failed. The mail is in the drafts."] }
            encrypted { set message [mc "Sending failed. The mail was not saved as a draft, because it is to be encrypted."] }
            error     { set message [mc "Sending failed. The mail could not be saved as a draft either: %s" $problem] }
        }
    }
    forget $w
    ended 0
    tk_messageBox -parent $parent -icon error -title [mc "Send"] \
        -message $message -detail $text
}

# Put the mail of window w into the drafts, as it was when "Send" was
# clicked. It replaces the window's draft. Returns a list of two: saved,
# encrypted (nothing saved, see DESIGN.md) or error, and the error text.
proc send::keep_as_draft {w} {
    variable pending
    variable draft_of
    lassign $pending($w) id mail fields encrypt
    if {$encrypt} {
        return [list encrypted ""]
    }
    set old [expr {[info exists draft_of($w)] ? $draft_of($w) : ""}]
    if {[catch {drafts::store_mail $id [drafts::remember_sign $mail $fields] $old} reference]} {
        # The old draft stays: store_mail deletes it only after success
        return [list error $reference]
    }
    if {[winfo exists $w]} {
        compose::draft_stored $w $reference $fields
    }
    return [list saved ""]
}

# --- Quitting while a mail is being sent (DESIGN.md, section 8) -----------------

# The windows whose mail is on its way: msmtp runs, or gpg still works for
# it. If the window was closed while gpg works, the mail was discarded.
proc send::active {} {
    variable pending
    variable process
    set result {}
    foreach w [lsort -dictionary [array names pending]] {
        if {[info exists process($w)] || [winfo exists $w]} {
            lappend result $w
        }
    }
    return $result
}

# A mail is out (ok = 1) or could not be sent (ok = 0). Goes on with
# quitting if that waits for it; after an error KielMail stays open.
proc send::ended {ok} {
    variable quit_answer
    variable quit_waiting
    if {$ok && [llength [active]] > 0} {
        return                           ;# another one is still on its way
    }
    if {[winfo exists .sendquit]} {
        # The question is open and no longer needed
        destroy .sendquit
        set quit_answer [expr {$ok ? "sent" : "failed"}]
    } elseif {$quit_waiting && $ok} {
        after idle action::quit
    }
    set quit_waiting 0
}

# Ask whether to wait or to cancel. Returns 1 if KielMail can quit now
# (cancelled, or sent in the meantime), 0 if it must stay open. After
# "Wait" it quits by itself once the mail is out (send::ended).
proc send::ask_quit {} {
    variable quit_answer
    variable quit_waiting
    variable pending
    set d .sendquit
    if {[winfo exists $d]} {
        raise $d                         ;# already asking
        return 0
    }
    set quit_waiting 0
    set quit_answer ""
    set note [mc "\"Cancel sending\" puts the mail into the drafts. If it was nearly finished, it may still arrive."]
    foreach w [active] {
        if {[lindex $pending($w) 3]} {
            append note "\n\n" [mc "A mail to be encrypted is not saved as a draft."]
            break
        }
    }
    toplevel $d -background [theme::color bg]
    wm withdraw $d
    wm title $d [mc "Quit KielMail"]
    wm protocol $d WM_DELETE_WINDOW {set ::send::quit_answer wait}
    ttk::frame $d.f -padding 14
    pack $d.f -fill both -expand 1
    ttk::label $d.f.l -font boldfont -wraplength 460 -justify left \
        -text [mc "A mail is still being sent. Wait until it is sent, or cancel sending?"]
    ttk::label $d.f.note -wraplength 460 -justify left -text $note
    ttk::button $d.f.wait -text [mc "Wait, then quit"] \
        -command {set ::send::quit_answer wait}
    ttk::button $d.f.cancel -text [mc "Cancel sending"] \
        -command {set ::send::quit_answer cancel}
    grid $d.f.l - - -sticky w
    grid $d.f.note - - -sticky w -pady {8 14}
    grid x $d.f.wait $d.f.cancel -sticky e -padx {6 0}
    grid columnconfigure $d.f 0 -weight 1
    # Enter presses the button that has the focus; "Wait" at the start
    bind $d <Return> {catch {[focus] invoke}}
    bind $d <Escape> {set ::send::quit_answer wait}
    # In the middle of the screen: the main window may be in the tray
    ::tk::PlaceWindow $d
    raise $d
    focus $d.f.wait
    catch {grab $d}                      ;# fails if it is not visible yet
    # Wait here for a button, or until the mail is out (send::ended)
    if {$quit_answer eq ""} {
        vwait ::send::quit_answer
    }
    destroy $d
    switch $quit_answer {
        sent   { return 1 }
        failed { return 0 }
        cancel { return [cancel_all] }
    }
    # "Wait": perhaps it was sent at the same moment
    if {[llength [active]] == 0} {
        return 1
    }
    set quit_waiting 1
    mainwindow::status [mc "KielMail quits as soon as the mail is sent."]
    return 0
}

# Cancel everything that is being sent. Returns 1 if no mail got lost.
proc send::cancel_all {} {
    set fine 1
    foreach w [active] {
        if {![cancel $w]} {
            set fine 0
        }
    }
    return $fine
}

# Cancel one mail: stop msmtp and put the mail into the drafts. Returns 0
# if that failed; the user has seen why, and KielMail stays open.
proc send::cancel {w} {
    variable pending
    variable process
    if {[info exists process($w)]} {
        set mail [lindex $process($w) 1]
        if {[catch {stop $w} result]} {
            tk_messageBox -parent . -icon error -title [mc "Cancel sending"] \
                -message [mc "Sending could not be cancelled."] -detail $result
            return 0
        }
        if {$result eq "sent"} {
            sent $w [lindex $pending($w) 0] $mail
            return 1
        }
    }
    if {[winfo exists $w]} {
        busy $w 0
    }
    lassign [keep_as_draft $w] result problem
    forget $w
    if {$result eq "error"} {
        tk_messageBox -parent . -icon error -title [mc "Cancel sending"] \
            -message [mc "Sending was cancelled, but the mail could not be saved as a draft: %s" $problem]
        return 0
    }
    if {$result eq "saved"} {
        mainwindow::status [mc "Sending was cancelled. The mail is in the drafts."]
    } else {
        mainwindow::status [mc "Sending was cancelled."]
    }
    return 1
}

# While msmtp runs: watch cursor, buttons, text and fields locked.
# Sign, Encrypt and From as well: they belong to the mail that is on its
# way. Encrypt switched on now would come too late, and a failed mail
# would go into the drafts without encryption.
proc send::busy {w on} {
    set state [expr {$on ? "disabled" : "!disabled"}]
    foreach b [list $w.tb.send $w.tb.attach $w.tb.draft $w.tb.template $w.tb.external \
            $w.tb.sign $w.tb.encrypt $w.h.from] {
        $b state $state
    }
    compose::lock_fields $w $on
    if {!$on} {
        compose::lock_without_key $w     ;# no key: Sign and Encrypt stay locked
    }
    $w configure -cursor [expr {$on ? "watch" : ""}]
    if {$on} {
        mainwindow::status [mc "Sending the mail …"]
    }
}
