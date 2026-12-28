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
    variable tool ""           ;# pipe to mbsync or msmtp while a check runs
    variable check_key ""      ;# entry in the keyring for the running check
    variable stopped 0         ;# 1 = the check was cancelled
}

# --- Check connection ------------------------------------------------------------------

proc accdlg::check_connection {} {
    run_check [mc "Checking the connection …"] accdlg::ask_servers accdlg::show_servers
}

# Ask both servers. Returns what show_servers needs.
proc accdlg::ask_servers {id key dir} {
    # IMAP: list of folders; a local folder in the temporary directory
    toolconf::write_file $dir/mbsyncrc \
        [on_copy toolconf::mbsync_account $id $key $dir/mail]
    file mkdir $dir/mail
    set imap [run_tool [list mbsync -c $dir/mbsyncrc --list $id]]
    if {$::accdlg::stopped} {
        return ""
    }

    # SMTP: server and encryption
    toolconf::write_file $dir/msmtprc \
        "[toolconf::msmtp_defaults][on_copy toolconf::msmtp_account $id $key]"
    set smtp [run_tool [list msmtp -C $dir/msmtprc -a $id --serverinfo]]
    return [list {*}$imap {*}$smtp]
}

# Result: one line per protocol, details of the tools only on errors
proc accdlg::show_servers {id imap_status imap_output imap_messages smtp_status smtp_output smtp_messages} {
    variable w
    variable folders
    set lines {}
    set details {}
    if {$imap_status == 0} {
        # Only the output: notes and warnings of mbsync are no folders
        set list {}
        foreach line [split $imap_output \n] {
            if {[string trim $line] ne ""} {
                lappend list [string trim $line]
            }
        }
        set folders($id) $list
        if {$id eq $::accdlg::current} {
            fill_folder_lists $id 1      ;# still the account shown
        }
        lappend lines [mc "IMAP: login successful, %d folders found." [llength $list]]
    } else {
        lappend lines [mc "IMAP: the connection failed."]
        lappend details "IMAP (mbsync):\n[string trim $imap_output\n$imap_messages]"
        # Hint from the provider list, e.g. for GMX and WEB.DE
        set provider [on_copy accounts::get $id provider]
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
        lappend details "SMTP (msmtp):\n[string trim $smtp_output\n$smtp_messages]"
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
    run_check [mc "Sending the test mail …"] accdlg::give_test_mail accdlg::show_test_mail
}

# Give the test mail to msmtp. Returns what show_test_mail needs.
proc accdlg::give_test_mail {id key dir} {
    toolconf::write_file $dir/msmtprc \
        "[toolconf::msmtp_defaults][on_copy toolconf::msmtp_account $id $key]"
    # "--": everything after it is a recipient, never an option
    return [run_tool [list msmtp -C $dir/msmtprc -a $id -- [on_copy accounts::get $id address]] \
        [test_mail $id]]
}

proc accdlg::show_test_mail {id status output messages} {
    variable w
    set address [on_copy accounts::get $id address]
    if {$status == 0} {
        tk_messageBox -parent $w -icon info -title [mc "Send test mail to me"] \
            -message [mc "The test mail has been sent to %s. It should arrive in a moment." $address]
    } else {
        tk_messageBox -parent $w -icon warning -title [mc "Send test mail to me"] \
            -message [mc "The test mail could not be sent."] \
            -detail [string trim $output\n$messages]
    }
}

# The test mail: plain text, the body in base64 (it may contain umlauts)
proc accdlg::test_mail {id} {
    set address [on_copy accounts::get $id address]
    set body [mc "This is a test mail from KielMail. If you can read it, sending mail works."]
    append mail "From: [mime::address [on_copy accounts::get $id sender_name] $address]\n"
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

# One check from the start to the end. ask does the work, show tells the
# result. Whatever happens in between, the temporary password and files are
# removed, and the dialog can be used again.
proc accdlg::run_check {text ask show} {
    variable w
    variable check_key
    variable stopped 0
    set id [with_keyring accdlg::check_prepare]
    if {$id eq "" || $stopped} {
        check_cleanup
        return
    }
    busy_on $text
    set failed [catch {{*}$ask $id $check_key [check_dir]} result]
    # Stays locked while the temporary entry is removed
    check_cleanup
    busy_off
    if {$stopped} {
        return                           ;# "Cancel": no result to show
    }
    if {$failed} {
        tk_messageBox -parent $w -icon error -title [mc "Check connection"] \
            -message [mc "The check could not be carried out."] -detail $result
        return
    }
    {*}$show $id {*}$result
}

# End a running check: "Cancel", or KielMail is quitting
proc accdlg::stop_check {} {
    variable tool
    variable tool_done
    variable check_key
    variable stopped
    if {$check_key eq ""} {
        return
    }
    set stopped 1
    keyring::cancel
    if {$tool ne ""} {
        catch {exec kill {*}[pid $tool]}
        fileevent $tool readable {}
        fconfigure $tool -blocking 1     ;# close waits until it has ended
        catch {close $tool}
        set tool ""
        set tool_done 1                  ;# run_tool goes on
    }
}

# Before quitting. Returns 0 if KielMail must stay open for a moment: the
# accounts are being saved.
proc accdlg::may_quit {} {
    variable w
    variable busy
    variable check_key
    if {$busy && $check_key eq ""} {
        raise $w
        return 0
    }
    if {$check_key ne ""} {
        stop_check
        set keyring::wait_ms 3000        ;# do not hold up quitting for long
        check_cleanup
    }
    return 1
}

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
    set problems [on_copy accounts::check $id]
    if {[llength $problems] > 0} {
        tk_messageBox -parent $w -icon warning -title [mc "Check connection"] \
            -message [mc "Please check the account \"%s\":" [on_copy accounts::get $id name]] \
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
    variable check_key check:[on_copy accounts::get $id address]
    if {![store_password $check_key $password]} {
        return ""
    }
    return $id
}

proc accdlg::check_path {} {
    return [file join $::env(HOME) .cache kielmail check]
}

# Empty temporary directory for the configuration files of a check
proc accdlg::check_dir {} {
    set dir [check_path]
    file delete -force $dir
    file mkdir $dir
    return $dir
}

# Remove the temporary password and files again
proc accdlg::check_cleanup {} {
    variable check_key
    if {$check_key ne ""} {
        keyring::delete $check_key
        set check_key ""
    }
    catch {file delete -force [check_path]}
}

# Run a tool and wait until it has finished, while the window stays
# usable (the event loop keeps running during vwait).
# input: text for the standard input of the tool ("" = none).
# Returns {status output messages}: status 0 = success; messages is what
# the tool wrote to standard error.
proc accdlg::run_tool {cmd {input ""}} {
    variable tool_done
    variable tool_output
    variable tool_status
    variable tool
    set tool_output ""
    set tool_status 1
    set tool_done 0
    # Messages go into a file: only then they can be told from the output
    set messages [check_path]/messages
    set mode r+
    if {$input eq ""} {
        lappend cmd </dev/null
        set mode r
    }
    if {[catch {open |[concat $cmd [list 2>$messages]] $mode} fd]} {
        return [list 1 "" $fd]           ;# tool could not be started
    }
    set tool $fd
    fconfigure $fd -encoding utf-8
    if {$input ne ""} {
        puts -nonewline $fd $input
        chan close $fd write             ;# end of input
    }
    fconfigure $fd -blocking 0
    fileevent $fd readable [list accdlg::tool_read $fd]
    vwait ::accdlg::tool_done
    set text ""
    catch {
        set fd [open $messages r]
        fconfigure $fd -encoding utf-8
        set text [read $fd]
        close $fd
    }
    return [list $tool_status $tool_output $text]
}

# Called whenever the tool has written something, and at its end
proc accdlg::tool_read {fd} {
    variable tool_done
    variable tool_output
    variable tool_status
    variable tool
    append tool_output [read $fd]
    if {[eof $fd]} {
        set tool ""
        # Blocking again, so that close waits for the tool and reports
        # its exit status as an error if it failed
        fconfigure $fd -blocking 1
        set tool_status [catch {close $fd}]
        set tool_done 1
    }
}

# While a check runs or the keyring is asked: watch cursor, all buttons but
# "Cancel" disabled, a note at the bottom
proc accdlg::busy_on {text} {
    variable w
    variable busy
    variable focus_before
    set busy 1
    $w configure -cursor watch
    foreach b {check test save} {
        $w.f.btn.$b state disabled
    }
    $w.f.btn.status configure -text $text
    # Clicks anywhere else in the dialog are ignored meanwhile: no other
    # account can be selected. Keys would still go to the field with the
    # focus, so "Cancel" gets it.
    set focus_before [focus -lastfor $w]
    focus $w.f.btn.cancel
    grab $w.f.btn
}

proc accdlg::busy_off {} {
    variable w
    variable busy
    variable focus_before
    set busy 0
    if {![winfo exists $w]} {
        return                           ;# saved and closed
    }
    grab release $w.f.btn
    $w configure -cursor {}
    foreach b {check test save} {
        $w.f.btn.$b state !disabled
    }
    $w.f.btn.status configure -text ""
    if {[winfo exists $focus_before]} {
        focus $focus_before
    }
}

# --- Tab "Folders" ------------------------------------------------------------------------

# Put the folders of the server into the lists and suggest an assignment
# for the roles that are still empty (DESIGN.md, section 13)
# suggest = 1: also fill in empty roles. Only right after a check; later an
# empty role may have been emptied on purpose.
proc accdlg::fill_folder_lists {id {suggest 0}} {
    variable w
    variable form
    variable folders
    set list [expr {[info exists folders($id)] ? $folders($id) : {}}]
    # Names that suggest a role: same table as for the left column
    foreach {key names} $::folders::names {
        $w.f.nb.folders.$key configure -values $list
        if {!$suggest || $form($key) ne ""} {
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
