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
    # Script for the text w3m makes of HTML mails (in data/, next to lib/)
    variable unindent [file join [file dirname [file dirname \
        [file normalize [info script]]]] data unindent.awk]
    # mblaze reads its settings from $MBLAZE (default ~/.mblaze). KielMail
    # uses its own directory, so the user's settings stay untouched
    # (DESIGN.md, section 17). Set at once, before the first mblaze call.
    set ::env(MBLAZE) [file join $dir mblaze]
    # The same for notmuch (DESIGN.md, section 20). The other two variables
    # could point notmuch at the user's own index, so they are removed.
    set ::env(NOTMUCH_CONFIG) [file join $dir notmuch]
    unset -nocomplain ::env(NOTMUCH_DATABASE) ::env(NOTMUCH_PROFILE)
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
    write_mblaze
    write_notmuch
    write_vdirsyncer
    write_khard
    return $problems
}

proc toolconf::vdirsyncer_conf {} {
    variable dir
    return [file join $dir vdirsyncer]
}

proc toolconf::khard_conf {} {
    variable dir
    return [file join $dir khard.conf]
}

# A text as JSON string: the values in the vdirsyncer file are JSON
proc toolconf::json {text} {
    return "\"[string map {\\ \\\\ \" \\\"} $text]\""
}

# Configuration of vdirsyncer (DESIGN.md, section 14): one pair per account.
#   a = the server, read_only: KielMail never changes the address book
#   b = the local copy
#   collections "from a": all address books found on the server
# The password is fetched from the keyring by vdirsyncer itself.
proc toolconf::write_vdirsyncer {} {
    set status $accounts::carddav_status
    set s "# Generated automatically by KielMail. Do not edit by hand.\n"
    append s "\[general\]\n"
    append s "status_path = [json $status/]\n"
    foreach id [accounts::ids] {
        if {[accounts::get $id carddav_url] eq "" || ![accounts::carddav_ok $id]} {
            continue
        }
        set key carddav:[accounts::get $id address]
        append s "\n\[pair $id\]\n"
        append s "a = [json ${id}_remote]\n"
        append s "b = [json ${id}_local]\n"
        append s "collections = \[\"from a\"\]\n"
        append s "conflict_resolution = \"a wins\"\n"
        append s "partial_sync = \"revert\"\n"
        append s "\n\[storage ${id}_remote\]\n"
        append s "type = \"carddav\"\n"
        append s "url = [json [accounts::get $id carddav_url]]\n"
        append s "username = [json [accounts::carddav_user $id]]\n"
        append s "password.fetch = \[\"command\", \"secret-tool\", \"lookup\", "
        append s "\"service\", \"kielmail\", \"account\", [json $key]\]\n"
        append s "read_only = true\n"
        append s "\n\[storage ${id}_local\]\n"
        append s "type = \"filesystem\"\n"
        append s "path = [json [accounts::contacts_dir $id]/]\n"
        append s "fileext = \".vcf\"\n"
    }
    write_file [vdirsyncer_conf] $s
}

# Configuration of khard: every address book found in the local copy.
# khard refuses a file without address books, so then there is no file.
proc toolconf::write_khard {} {
    set s "# Generated automatically by KielMail. Do not edit by hand.\n"
    append s "\[addressbooks\]\n"
    set count 0
    foreach id [accounts::ids] {
        foreach book [lsort [glob -nocomplain -types d -directory [accounts::contacts_dir $id] *]] {
            # The folder name comes from the server: nothing that could
            # end the quoted value
            if {[regexp {["[:cntrl:]]} $book]} {
                continue
            }
            incr count
            append s "\[\[book$count\]\]\n"
            append s "path = \"$book\"\n"
        }
    }
    if {$count == 0} {
        file delete [khard_conf]
    } else {
        write_file [khard_conf] $s
    }
}

# Directory of the search index: next to the mails, not inside them,
# so that it never shows up as a mail folder
proc toolconf::notmuch_db {} {
    return [file join [file dirname $accounts::maildir_root] notmuch]
}

# Configuration of notmuch (DESIGN.md, section 20). One index for all
# accounts, used only for searching:
#   tags=               no tags on new mails
#   ignore=             state files of mbsync are not mails
#   decrypt=false       encrypted text never lands in the index
#   synchronize_flags   false: notmuch never renames a mail file
proc toolconf::write_notmuch {} {
    # notmuch needs the folder of the mails to exist
    file mkdir $accounts::maildir_root
    set s "# Generated automatically by KielMail. Do not edit by hand.\n"
    append s "\[database\]\n"
    append s "path=[notmuch_db]\n"
    append s "mail_root=$accounts::maildir_root\n"
    append s "\[new\]\n"
    append s "tags=\n"
    append s "ignore=.mbsyncstate;.mbsyncstate.new;.mbsyncstate.journal;.mbsyncstate.lock;.uidvalidity\n"
    append s "\[index\]\n"
    append s "decrypt=false\n"
    append s "\[maildir\]\n"
    append s "synchronize_flags=false\n"
    write_file $::env(NOTMUCH_CONFIG) $s
}

# Files in the mblaze directory (DESIGN.md, section 17):
#   profile  addresses of all accounts, so that mscan knows our own mails
#   filter   HTML parts as text with w3m (only if w3m is installed)
#   unindent.awk  copy of data/unindent.awk, used by the filter
#   seq      empty; mblaze complains if it is missing
proc toolconf::write_mblaze {} {
    variable unindent
    set addresses {}
    foreach id [accounts::ids] {
        set address [accounts::get $id address]
        # Only checked addresses: they end up in a file mblaze reads
        if {[accounts::valid_address $address]} {
            lappend addresses $address
        }
    }
    set profile "# Generated automatically by KielMail. Do not edit by hand.\n"
    # mscan recognizes own mails only by Alternate-Mailboxes (tested),
    # so all addresses go there, the first one also as Local-Mailbox
    if {[llength $addresses] > 0} {
        append profile "Local-Mailbox: [lindex $addresses 0]\n"
        append profile "Alternate-Mailboxes: [join $addresses {, }]\n"
    }
    if {[syscheck::have w3m]} {
        # -dump: print as text; no images or other content from the net.
        # -I: charset of the part, which mshow gives in PIPE_CHARSET
        # (without it, w3m loses e.g. the umlauts of ISO-8859-1 mails).
        # mshow runs the line with sh; in double quotes the value from the
        # mail is only inserted as text, never run as a command.
        set filter "text/html: w3m -dump -T text/html -I \"\${PIPE_CHARSET:-UTF-8}\" -O UTF-8 -cols 400"
        # awk removes the huge gaps of centered text and wide tables. The
        # copy in $MBLAZE is used, so no path has to be quoted for sh.
        append filter " | awk -f \"\$MBLAZE/unindent.awk\"\n"
        set fd [open $unindent r]
        fconfigure $fd -encoding utf-8
        write_file [file join $::env(MBLAZE) unindent.awk] [read $fd]
        close $fd
    } else {
        # Without w3m: show nothing instead of the HTML source
        set filter "text/html: cat >/dev/null\n"
    }
    # format=flowed: mflow joins the lines of a paragraph; with a huge
    # width every paragraph becomes one line, the text widget wraps it.
    # Other text is printed unchanged (DESIGN.md, section 5).
    append filter "text/plain: mflow -w 100000\n"

    write_file [file join $::env(MBLAZE) profile] $profile
    write_file [file join $::env(MBLAZE) filter] $filter
    write_file [file join $::env(MBLAZE) seq] ""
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
    # mbsync wants a backslash (DOMAIN\name) doubled, msmtp does not
    append s "User \"[string map {\\ \\\\} [accounts::get $id imap_user]]\"\n"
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
