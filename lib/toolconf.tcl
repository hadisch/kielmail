# KielMail - configuration files for mbsync and msmtp (DESIGN.md, section 12)
#
# KielMail writes its own files and never touches the user's ~/.mbsyncrc
# or msmtp configuration. The files are created completely anew after
# every change of the accounts; nothing is read back from them.
# They contain no passwords: mbsync and msmtp fetch them from the keyring.
#
# Usage:
#   toolconf::write_all     ;# returns a list of problems ("" = all fine)
#
# The tools are then called with:
#   mbsync -c ~/.config/kielmail/mbsyncrc <id>
#   msmtp -C ~/.config/kielmail/msmtprc -a <id>

namespace eval toolconf {
    variable dir [file join $::env(HOME) .config kielmail]
}

proc toolconf::mbsyncrc {} {
    variable dir
    return [file join $dir mbsyncrc]
}

proc toolconf::msmtprc {} {
    variable dir
    return [file join $dir msmtprc]
}

# Write both files for all accounts. Accounts with invalid values are
# left out (their values could break the files). Returns a list of
# problems, one translated line per account and problem.
proc toolconf::write_all {} {
    set header "# Generated automatically by KielMail. Do not edit by hand:\n"
    append header "# all changes are overwritten. Use Accounts -> Edit accounts.\n"
    set mbsync $header
    set msmtp $header
    append msmtp [msmtp_defaults]

    set problems {}
    foreach id [accounts::ids] {
        set errors [accounts::check $id]
        if {[llength $errors] > 0} {
            foreach e $errors {
                lappend problems [mc "Account \"%s\": %s" [accounts::get $id name] $e]
            }
            continue                     ;# leave this account out
        }
        append mbsync [mbsync_account $id]
        append msmtp  [msmtp_account $id]
        # mbsync needs the folder of the account to exist
        file mkdir [accounts::maildir $id]
    }

    write_file [mbsyncrc] $mbsync
    write_file [msmtprc] $msmtp
    return $problems
}

# Settings for all accounts in msmtprc. "timeout": give up after
# 30 seconds without an answer from the server, instead of waiting forever.
proc toolconf::msmtp_defaults {} {
    return "\ndefaults\nauth on\ntls on\ntls_trust_file system\ntimeout 30\n"
}

# Part of mbsyncrc for one account.
# key: entry in the keyring with the password (normally the address);
# maildir: local folder. Both differ for "Check connection" (accountdialog.tcl).
proc toolconf::mbsync_account {id {key ""} {maildir ""}} {
    set address [accounts::get $id address]
    if {$key eq ""} {
        set key $address
    }
    if {$maildir eq ""} {
        set maildir [accounts::maildir $id]
    }
    # SSL/TLS = IMAPS (port 993), STARTTLS = plain connection, then TLS
    set tls [expr {[accounts::get $id imap_security] eq "ssl" ? "IMAPS" : "STARTTLS"}]

    append s "\n# --- [accounts::get $id name] ---\n"
    append s "IMAPAccount $id\n"
    append s "Host [accounts::get $id imap_server]\n"
    append s "Port [accounts::get $id imap_port]\n"
    append s "User \"[accounts::get $id imap_user]\"\n"
    append s "PassCmd \"[keyring::lookup_command $key]\"\n"
    append s "TLSType $tls\n"
    append s "\n"
    append s "IMAPStore $id-remote\n"
    append s "Account $id\n"
    append s "\n"
    append s "MaildirStore $id-local\n"
    append s "Path \"$maildir/\"\n"
    append s "Inbox \"$maildir/INBOX\"\n"
    append s "SubFolders Verbatim\n"
    append s "\n"
    append s "Channel $id\n"
    append s "Far :$id-remote:\n"
    append s "Near :$id-local:\n"
    append s "Patterns *\n"
    # Folders created or deleted on one side (e.g. archive years,
    # section 16) are also created or deleted on the other side
    append s "Create Both\n"
    # Folders deleted on one side are deleted on the other side, too.
    # mbsync only deletes empty folders (DESIGN.md, section 18).
    append s "Remove Both\n"
    append s "Expunge Both\n"
    append s "SyncState *\n"
    # Keep the date of arrival when mails are moved
    append s "CopyArrivalDate yes\n"
    return $s
}

# Part of msmtprc for one account (key: see mbsync_account)
proc toolconf::msmtp_account {id {key ""}} {
    set address [accounts::get $id address]
    if {$key eq ""} {
        set key $address
    }
    # SSL/TLS: encrypted from the start; STARTTLS: switch to TLS later
    set starttls [expr {[accounts::get $id smtp_security] eq "ssl" ? "off" : "on"}]

    append s "\n# --- [accounts::get $id name] ---\n"
    append s "account $id\n"
    append s "host [accounts::get $id smtp_server]\n"
    append s "port [accounts::get $id smtp_port]\n"
    append s "tls_starttls $starttls\n"
    append s "from $address\n"
    append s "user \"[accounts::get $id smtp_user]\"\n"
    append s "passwordeval \"[keyring::lookup_command $key]\"\n"
    return $s
}

# Write a file that only the user may read (permissions 0600).
# First into a temporary file, then renamed: never half-written.
proc toolconf::write_file {path content} {
    file mkdir [file dirname $path]
    set tmp $path.tmp
    set fd [open $tmp {WRONLY CREAT TRUNC} 0600]
    fconfigure $fd -encoding utf-8
    puts -nonewline $fd $content
    close $fd
    file rename -force $tmp $path
}
