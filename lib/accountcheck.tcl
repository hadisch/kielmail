# KielMail - "Check connection" and "Send test mail to me" in the dialog
# "Edit accounts" (DESIGN.md, section 13). Part of the namespace accdlg.
#
# Check connection:
# - IMAP: "mbsync --list" with a temporary configuration. This checks
#   server, encryption and login, and returns the list of folders for
#   the tab "Folders".
# - SMTP: "msmtp --serverinfo" checks server and encryption. It does NOT
#   check the login (tested: it succeeds even with a wrong password).
#   That is what "Send test mail to me" is for.
#
# The password typed in the dialog is not saved yet. For the check it is
# put into the keyring under a temporary entry "check:<address>", which
# is removed right afterwards. So it never ends up in a file.

namespace eval accdlg {
    variable busy 0            ;# 1 while a check is running
    variable folders           ;# folders(<id>) = folder list from the server
    array set folders {}

    # Folder names that suggest a role, in lower case. Compared with the
    # last part of the folder name ("INBOX.Sent" -> "sent").
    variable folder_names {
        folder_sent    {sent "sent items" "sent messages" "sent mail"
                        gesendet "gesendete elemente" "gesendete objekte"}
        folder_drafts  {drafts draft entwürfe}
        folder_trash   {trash papierkorb "deleted items" "deleted messages"
                        gelöscht "gelöschte elemente" bin}
        folder_archive {archive archives archiv}
        folder_spam    {spam junk "junk e-mail" junk-e-mail junkmail}
    }
}

# --- Check connection ------------------------------------------------------------------

proc accdlg::check_connection {} {
    variable w
    variable folders
    set id [check_prepare]
    if {$id eq ""} {
        return
    }
    set address [accounts::get $id address]
    set key check:$address
    set dir [check_dir]

    busy_on [mc "Checking the connection …"]

    # IMAP: list of folders; a local folder in the temporary directory
    toolconf::write_file $dir/mbsyncrc \
        [toolconf::mbsync_account $id $key $dir/mail]
    file mkdir $dir/mail
    lassign [run_tool [list mbsync -c $dir/mbsyncrc --list $id]] imap_status imap_output

    # SMTP: server and encryption
    toolconf::write_file $dir/msmtprc \
        "[toolconf::msmtp_defaults][toolconf::msmtp_account $id $key]"
    lassign [run_tool [list msmtp -C $dir/msmtprc -a $id --serverinfo]] smtp_status smtp_output

    check_cleanup $key $dir
    busy_off

    # Result: one line per protocol, details of the tools only on errors
    set lines {}
    set details {}
    if {$imap_status == 0} {
        set list {}
        foreach line [split $imap_output \n] {
            if {[string trim $line] ne ""} {
                lappend list [string trim $line]
            }
        }
        set folders($id) $list
        if {$id eq $::accdlg::current} {
            fill_folder_lists $id        ;# still the account shown
        }
        lappend lines [mc "IMAP: login successful, %d folders found." [llength $list]]
    } else {
        lappend lines [mc "IMAP: the connection failed."]
        lappend details "IMAP (mbsync):\n[string trim $imap_output]"
        # Hint from the provider list, e.g. for GMX and WEB.DE
        set provider [accounts::get $id provider]
        if {[providers::get $provider imap_switch] eq "yes"} {
            lappend details [mc "With %s, IMAP must first be switched on in the settings of the mailbox." \
                [providers::get $provider name]]
        }
    }
    if {$smtp_status == 0} {
        lappend lines [mc "SMTP: server reachable, encryption works."]
        # A note, not a result: in the normal (not bold) text below
        lappend details [mc "The SMTP login can only be checked with a test mail."]
    } else {
        lappend lines [mc "SMTP: the connection failed."]
        lappend details "SMTP (msmtp):\n[string trim $smtp_output]"
    }
    set ok [expr {$imap_status == 0 && $smtp_status == 0}]
    tk_messageBox -parent $w -icon [expr {$ok ? "info" : "warning"}] \
        -title [mc "Check connection"] -message [join $lines \n] \
        -detail [join $details \n\n]
    if {$imap_status == 0} {
        $w.f.nb select $w.f.nb.folders   ;# show the suggested folders
    }
}

# --- Send test mail ----------------------------------------------------------------------

proc accdlg::send_test_mail {} {
    variable w
    set id [check_prepare]
    if {$id eq ""} {
        return
    }
    set address [accounts::get $id address]
    set key check:$address
    set dir [check_dir]

    busy_on [mc "Sending the test mail …"]
    toolconf::write_file $dir/msmtprc \
        "[toolconf::msmtp_defaults][toolconf::msmtp_account $id $key]"
    # "--": everything after it is a recipient, never an option
    lassign [run_tool [list msmtp -C $dir/msmtprc -a $id -- $address] \
        [test_mail $id]] status output
    check_cleanup $key $dir
    busy_off

    if {$status == 0} {
        tk_messageBox -parent $w -icon info -title [mc "Send test mail to me"] \
            -message [mc "The test mail has been sent to %s. It should arrive in a moment." $address]
    } else {
        tk_messageBox -parent $w -icon warning -title [mc "Send test mail to me"] \
            -message [mc "The test mail could not be sent."] \
            -detail [string trim $output]
    }
}

# The test mail: plain text, the body in base64 (it may contain umlauts)
proc accdlg::test_mail {id} {
    set address [accounts::get $id address]
    set body [mc "This is a test mail from KielMail. If you can read it, sending mail works."]
    append mail "From: [mime::address [accounts::get $id sender_name] $address]\n"
    append mail "To: $address\n"
    append mail "Subject: [mime::encode_header [mc "KielMail test mail"]]\n"
    append mail "Date: [mime::date]\n"
    append mail "Message-ID: [mime::message_id $address]\n"
    append mail "MIME-Version: 1.0\n"
    append mail "Content-Type: text/plain; charset=utf-8\n"
    append mail "Content-Transfer-Encoding: base64\n"
    append mail "\n"
    append mail [binary encode base64 -maxlen 76 [encoding convertto utf-8 $body]]\n
    return $mail
}

# --- Common parts ---------------------------------------------------------------------------

# Take the form, check the account and put the password into the keyring
# under the temporary entry. Returns the id, or "" if something is missing.
proc accdlg::check_prepare {} {
    variable w
    variable current
    variable passwords
    if {$current eq ""} {
        return ""
    }
    store_form $current
    set id $current
    set problems [accounts::check $id]
    if {[llength $problems] > 0} {
        tk_messageBox -parent $w -icon warning -title [mc "Check connection"] \
            -message [mc "Please check the account \"%s\":" [accounts::get $id name]] \
            -detail [join $problems \n]
        return ""
    }
    # Password: typed in this dialog, or the one saved before
    set password [expr {[info exists passwords($id)] ? $passwords($id) : ""}]
    if {$password eq ""} {
        set password [old_password $id]
    }
    if {$password eq ""} {
        tk_messageBox -parent $w -icon warning -title [mc "Check connection"] \
            -message [mc "Please enter the password first (tab \"Server\")."]
        return ""
    }
    if {![store_password check:[accounts::get $id address] $password]} {
        return ""
    }
    return $id
}

# Empty temporary directory for the configuration files of a check
proc accdlg::check_dir {} {
    set dir [file join $::env(HOME) .cache kielmail check]
    file delete -force $dir
    file mkdir $dir
    return $dir
}

# Remove the temporary password and files again
proc accdlg::check_cleanup {key dir} {
    keyring::delete $key
    file delete -force $dir
}

# Run a tool and wait until it has finished, while the window stays
# usable (the event loop keeps running during vwait).
# input: text for the standard input of the tool ("" = none).
# Returns {status output}: status 0 = success; output = all messages.
proc accdlg::run_tool {cmd {input ""}} {
    variable tool_done
    variable tool_output
    variable tool_status
    set tool_output ""
    set tool_done 0
    # 2>@1: error messages are collected together with the normal output
    if {$input eq ""} {
        set pipe [concat $cmd [list </dev/null 2>@1]]
        set mode r
    } else {
        set pipe [concat $cmd [list 2>@1]]
        set mode r+
    }
    if {[catch {open |$pipe $mode} fd]} {
        return [list 1 $fd]              ;# tool could not be started
    }
    fconfigure $fd -encoding utf-8
    if {$input ne ""} {
        puts -nonewline $fd $input
        chan close $fd write             ;# end of input
    }
    fconfigure $fd -blocking 0
    fileevent $fd readable [list accdlg::tool_read $fd]
    vwait ::accdlg::tool_done
    return [list $tool_status $tool_output]
}

# Called whenever the tool has written something, and at its end
proc accdlg::tool_read {fd} {
    variable tool_done
    variable tool_output
    variable tool_status
    append tool_output [read $fd]
    if {[eof $fd]} {
        # Blocking again, so that close waits for the tool and reports
        # its exit status as an error if it failed
        fconfigure $fd -blocking 1
        set tool_status [catch {close $fd}]
        set tool_done 1
    }
}

# While a check runs: watch cursor, buttons disabled, a note at the bottom
proc accdlg::busy_on {text} {
    variable w
    variable busy
    set busy 1
    $w configure -cursor watch
    foreach b {check test save cancel} {
        $w.f.btn.$b state disabled
    }
    $w.f.btn.status configure -text $text
    # Clicks anywhere else in the dialog are ignored meanwhile: no other
    # account can be selected and the dialog cannot be closed
    grab $w.f.btn.status
}

proc accdlg::busy_off {} {
    variable w
    variable busy
    set busy 0
    grab release $w.f.btn.status
    $w configure -cursor {}
    foreach b {check test save cancel} {
        $w.f.btn.$b state !disabled
    }
    $w.f.btn.status configure -text ""
}

# --- Tab "Folders" ------------------------------------------------------------------------

# Put the folders of the server into the lists and suggest an assignment
# for the roles that are still empty (DESIGN.md, section 13)
proc accdlg::fill_folder_lists {id} {
    variable w
    variable form
    variable folders
    variable folder_names
    set list [expr {[info exists folders($id)] ? $folders($id) : {}}]
    foreach {key names} $folder_names {
        $w.f.nb.folders.$key configure -values $list
        if {$form($key) ne ""} {
            continue                     ;# already chosen: keep it
        }
        foreach folder $list {
            # Last part of the name; "/" and "." separate the levels
            set last [string tolower [lindex [split $folder /.] end]]
            if {$last in $names} {
                set form($key) $folder
                break
            }
        }
    }
}
