# KielMail - mail accounts (DESIGN.md, sections 12 and 13)
#
# Every account is a section "[account <id>]" in the settings file.
# The id is formed once from the account name and never changes
# (e.g. "Privat Schönberg" -> "privat-schoenberg").
# The signature and the own header lines are text files of their own,
# the password is in the keyring.
#
# Usage:
#   accounts::ids                   ;# ids of all accounts
#   accounts::create <name>         ;# new account, returns its id
#   accounts::get <id> <key>        ;# value or its default
#   accounts::put <id> <key> <value>
#   accounts::check <id>            ;# list of problems ("" = all fine)
#   accounts::delete_data <id> <delete-mail>  ;# files of a removed account
#   accounts::forget_passwords <addresses>    ;# those no account needs any more
#   accounts::signature <id> / accounts::set_signature <id> <text>
#   accounts::headers <id> / accounts::set_headers <id> <text>
#   accounts::check_headers <text>  ;# list of problems ("" = all fine)
#   accounts::header_lines <id>     ;# valid own header lines {name value ...}
#   accounts::maildir <id>          ;# folder with the mails of the account
#   accounts::aliases <id>          ;# other sender addresses (valid ones only)
#   accounts::addresses <id>        ;# main address, then the other addresses
#   accounts::check_aliases <text>  ;# list of problems ("" = all fine)
#   accounts::is_own_address <a>    ;# 1 if an account has this address
#
# Changes are written with settings::save; toolconf::write_all then
# creates the configuration files for mbsync and msmtp anew.

namespace eval accounts {
    # All keys of an account with their default values
    variable defaults {
        name            ""
        sender_name     ""
        address         ""
        aliases         ""
        provider        ""
        fetch_minutes   15
        imap_server     ""
        imap_port       993
        imap_security   ssl
        imap_user       ""
        smtp_server     ""
        smtp_port       465
        smtp_security   ssl
        smtp_user       ""
        folder_sent     ""
        folder_drafts   ""
        folder_templates ""
        folder_trash    ""
        folder_archive  ""
        folder_spam     ""
        gpg_key         ""
        gpg_sign        0
        carddav_url     ""
        carddav_user    ""
        carddav_minutes 60
        addresses_collected 0
        carddav_synced_url ""
    }
    # Folders below the home directory
    variable maildir_root   [file join $::env(HOME) .local share kielmail mail]
    variable signature_dir  [file join $::env(HOME) .config kielmail signatures]
    variable headers_dir    [file join $::env(HOME) .config kielmail headers]
    # Header lines that KielMail sets itself; they cannot be own header
    # lines (in lower case, compared without regard to case). Everything
    # starting with "content-" is refused as well (DESIGN.md, section 13).
    variable reserved_headers {
        from to cc bcc subject date message-id in-reply-to references
        user-agent mime-version x-kielmail-sign
    }
    # Local copy of the CardDAV address books and the state of vdirsyncer
    variable contacts_root  [file join $::env(HOME) .local share kielmail kontakte]
    variable carddav_status [file join $::env(HOME) .local share kielmail vdirsyncer]
}

# Ids of all accounts, in the order of the settings file
proc accounts::ids {} {
    set ids {}
    foreach section [settings::sections] {
        if {[string match "account *" $section]} {
            lappend ids [string range $section 8 end]   ;# text after "account "
        }
    }
    return $ids
}

# Value of a key; the default if the account does not have it yet
proc accounts::get {id key} {
    variable defaults
    return [settings::get "account $id" $key [dict get $defaults $key]]
}

proc accounts::put {id key value} {
    settings::put "account $id" $key $value
}

# Form an id from the account name: lower case, umlauts written out,
# only a-z, 0-9 and "-". Unique: "privat", "privat-2", ...
proc accounts::make_id {name} {
    set id [string tolower $name]
    set id [string map {ä ae ö oe ü ue ß ss} $id]
    regsub -all {[^a-z0-9]+} $id - id          ;# everything else becomes "-"
    set id [string trim $id -]
    if {$id eq ""} {
        set id account                         ;# name without usable letters
    }
    set unique $id
    set n 2
    while {$unique in [ids]} {
        set unique $id-$n
        incr n
    }
    return $unique
}

# Create a new account with the given name. Returns its id.
proc accounts::create {name} {
    set id [make_id $name]
    put $id name $name
    return $id
}

# Delete the files of an account that was removed from the settings:
# signature, own header lines, contacts. With delete_mail = 1 also the
# local mails. The server stays untouched.
proc accounts::delete_data {id delete_mail} {
    variable maildir_root
    forget_contacts $id                      ;# only the local copy
    file delete [signature_file $id]
    file delete [headers_file $id]
    if {$delete_mail && [regexp {^[a-z0-9-]+$} $id]} {
        # The id is checked above, so this can only ever delete
        # a folder inside the mail folder of KielMail
        file delete -force [file join $maildir_root $id]
    }
}

# Delete the passwords of these addresses from the keyring, but only those
# that no account needs any more: several accounts can have one address.
proc accounts::forget_passwords {addresses} {
    set needed {}
    foreach id [ids] {
        set address [get $id address]
        lappend needed $address                  ;# mail password
        if {[get $id carddav_url] ne ""} {
            lappend needed carddav:$address      ;# CardDAV password
        }
    }
    foreach address [lsort -unique $addresses] {
        foreach key [list $address carddav:$address] {
            if {$address ne "" && $key ni $needed} {
                keyring::delete $key
            }
        }
    }
}

# Folder with the local copy of the address books of this account
proc accounts::contacts_dir {id} {
    variable contacts_root
    return [file join $contacts_root $id]
}

# Delete the local copy of the address books and the state of vdirsyncer.
# The address book on the server is not touched.
proc accounts::forget_contacts {id} {
    variable carddav_status
    # The id is checked, so this stays inside the folders of KielMail
    if {![regexp {^[a-z0-9-]+$} $id]} {
        return
    }
    file delete -force [contacts_dir $id]
    file delete -force [file join $carddav_status $id]
    file delete -force [file join $carddav_status $id.collections]
}

# User for CardDAV: the one entered, otherwise the user of the mail account
proc accounts::carddav_user {id} {
    set user [get $id carddav_user]
    return [expr {$user ne "" ? $user : [get $id imap_user]}]
}

# 1 if the CardDAV values of an account may go into the configuration
proc accounts::carddav_ok {id} {
    return [expr {[regexp {^https?://[^\s"\\[:cntrl:]]+$} [get $id carddav_url]]
        && [valid_user [carddav_user $id]]
        && [valid_address [get $id address]]}]
}

# 1 if the address sends the password over the network without encryption:
# http://, unless the server is this computer itself
proc accounts::is_plain_http {url} {
    return [expr {[regexp -nocase {^http://} $url]
        && ![regexp -nocase {^http://(localhost|127\.[0-9.]+|\[::1\])(:[0-9]+)?(/|$)} $url]}]
}

# Folder with the mails of this account (Maildir)
proc accounts::maildir {id} {
    variable maildir_root
    return [file join $maildir_root $id]
}

# A free name for the folder of an old mailbox, e.g. "privat.old-2026-12-28".
# With the "." it can never be the id of an account.
proc accounts::old_maildir {id} {
    set base [maildir $id].old-[clock format [clock seconds] -format %Y-%m-%d]
    set dir $base
    set n 2
    while {[file exists $dir]} {
        set dir $base-$n
        incr n
    }
    return $dir
}

# --- Signature ---------------------------------------------------------------------
# Stored without the separator "-- ", KielMail adds it itself (section 13).

proc accounts::signature_file {id} {
    variable signature_dir
    return [file join $signature_dir $id.txt]
}

proc accounts::signature {id} {
    if {[catch {
        set fd [open [signature_file $id] r]
        fconfigure $fd -encoding utf-8
        set text [read $fd]
        close $fd
    }]} {
        return ""                        ;# no signature yet
    }
    return $text
}

# The signature as it stands in a mail, without the separator. Spaces at
# the end of its lines are not sent (outgoing::flowed). They are left out
# here already, otherwise it would not be recognized in a draft.
proc accounts::signature_text {id} {
    set lines {}
    foreach line [split [string trimright [signature $id] \n] \n] {
        # "-- " needs its space, also inside of a signature
        lappend lines [expr {$line eq "-- " ? $line : [string trimright $line " "]}]
    }
    return [string trimright [join $lines \n] \n]
}

# Find the exact signature of the account in the text of a mail, with the
# empty line and the separator before it. Returns {start end}, the places
# of the first and the last character, or "" if it is not there. Only
# whole lines count: another signature may begin in the same way.
proc accounts::find_signature {id text} {
    set signature [signature_text $id]
    if {$signature eq ""} {
        return ""
    }
    # Built as a string: the space in "-- " must stay (DESIGN.md section 7)
    set block "\n-- \n$signature"
    set length [string length $block]
    # From the end of the text to its start: the last one counts
    set start [string last $block $text]
    while {$start >= 0} {
        if {[string index $text $start+$length] in [list "" \n]} {
            return [list $start [expr {$start + $length - 1}]]
        }
        # string last finds matches that start at this place or before
        set start [string last $block $text [expr {$start + $length - 2}]]
    }
    return ""
}

# Save the signature. Spaces at line ends stay as they are (section 7).
proc accounts::set_signature {id text} {
    set f [signature_file $id]
    if {$text eq ""} {
        file delete $f
        return
    }
    toolconf::write_file $f $text        ;# on a full disk the old text stays
}

# --- Own header lines ----------------------------------------------------------------
# One header line per line of the file, "Name: value" (DESIGN.md, section 13).

proc accounts::headers_file {id} {
    variable headers_dir
    return [file join $headers_dir $id.txt]
}

# The text of the file as typed in the dialog, "" if there is none
proc accounts::headers {id} {
    if {[catch {
        set fd [open [headers_file $id] r]
        fconfigure $fd -encoding utf-8
        set text [read $fd]
        close $fd
    }]} {
        return ""                        ;# no own header lines yet
    }
    return $text
}

# Save the text; an empty text (or only blank lines) removes the file
proc accounts::set_headers {id text} {
    set f [headers_file $id]
    if {[string trim $text] eq ""} {
        file delete $f
        return
    }
    toolconf::write_file $f $text        ;# on a full disk the old text stays
}

# Split one line into name and value. Returns {name value} or
# {} if the line is not of the form "Name: value".
proc accounts::split_header {line} {
    # Name: letters, digits and "-"; then ":" and the value
    if {![regexp {^([A-Za-z0-9-]+):(.*)$} $line -> name value]} {
        return {}
    }
    return [list $name [string trim $value]]
}

# Check the text of the dialog. Returns a list of problems, each a
# translated sentence with the line number; empty = all fine.
proc accounts::check_headers {text} {
    variable reserved_headers
    set problems {}
    set number 0
    foreach line [split $text \n] {
        incr number
        set line [string trim $line]
        if {$line eq ""} {
            continue                     ;# blank lines are skipped
        }
        set pair [split_header $line]
        if {$pair eq ""} {
            lappend problems [mc "Header line %d: expected \"Name: value\"; the name may only contain letters, digits and \"-\"." $number]
            continue
        }
        lassign $pair name value
        set lower [string tolower $name]
        if {$lower in $reserved_headers || [string match content-* $lower]} {
            lappend problems [mc "Header line %d: KielMail sets \"%s\" itself." $number $name]
        } elseif {$value eq ""} {
            lappend problems [mc "Header line %d: the value is empty." $number]
        } elseif {[regexp {[[:cntrl:]]} $value]} {
            lappend problems [mc "Header line %d: the value contains control characters." $number]
        } elseif {[string length $line] > 900} {
            # RFC 5322 allows at most 998 characters per line
            lappend problems [mc "Header line %d is too long." $number]
        }
    }
    return $problems
}

# The valid own header lines of an account as a flat list
# {name value name value ...}. Lines that do not pass the check
# (e.g. edited by hand in the file) are left out.
proc accounts::header_lines {id} {
    set result {}
    foreach line [split [headers $id] \n] {
        if {[check_headers $line] eq "" && [string trim $line] ne ""} {
            lappend result {*}[split_header [string trim $line]]
        }
    }
    return $result
}

# --- Checks ------------------------------------------------------------------------
# Values that end up in the configuration files of mbsync and msmtp must
# not contain anything that changes their meaning there: no line breaks,
# no quotes. The address is even part of a shell command (keyring.tcl).

# Domains with umlauts are written as xn--... (DESIGN.md, section 13). The
# ending can have this form, too, e.g. ".xn--p1ai".
proc accounts::valid_address {address} {
    return [regexp {^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.([A-Za-z]{2,}|[Xx][Nn]--[A-Za-z0-9-]*[A-Za-z0-9])$} $address]
}

proc accounts::valid_host {host} {
    return [regexp {^[A-Za-z0-9.-]+$} $host]
}

# No leading zeros: Tcl would take "010" for an octal number
proc accounts::valid_port {port} {
    return [expr {[regexp {^[1-9][0-9]{0,4}$} $port] && $port <= 65535}]
}

# An interval in minutes as a plain number, e.g. 8 for "08" or " 8 ".
# "" if it is no whole number from 1 on.
proc accounts::minutes {text} {
    if {![regexp {^0*([1-9][0-9]{0,5})$} [string trim $text] -> number]} {
        return ""
    }
    return $number
}

# User name: no spaces, quotes or control characters. One backslash is
# allowed between two names, as in DOMAIN\name (Windows servers).
proc accounts::valid_user {user} {
    return [regexp {^[^\s"\\[:cntrl:]]+(\\[^\s"\\[:cntrl:]]+)?$} $user]
}

# --- Other sender addresses (DESIGN.md, section 13) ----------------------------------
#
# Field "Other addresses": addresses separated by commas. Mail goes out
# through the same account; only the From line changes.

# The other addresses of an account: only valid ones, without duplicates
# and without the main address. Capital letters do not make an address
# different. Invalid ones can only come from editing the file by hand.
proc accounts::aliases {id} {
    set seen [list [string tolower [get $id address]]]
    set result {}
    foreach part [split [get $id aliases] ,] {
        set address [string trim $part]
        if {[valid_address $address] && [string tolower $address] ni $seen} {
            lappend result $address
            lappend seen [string tolower $address]
        }
    }
    return $result
}

# All sender addresses of an account: the main address first
proc accounts::addresses {id} {
    return [concat [list [get $id address]] [aliases $id]]
}

# Check the text of the field "Other addresses". Returns a list of
# problems as translated sentences; empty parts are no problem.
proc accounts::check_aliases {text} {
    set problems {}
    foreach part [split $text ,] {
        set address [string trim $part]
        if {$address ne "" && ![valid_address $address]} {
            lappend problems [mc "Other addresses: \"%s\" is not a valid mail address." $address]
        }
    }
    return $problems
}

# 1 if the address is the main or another address of one of our accounts
proc accounts::is_own_address {address} {
    foreach id [ids] {
        foreach own [addresses $id] {
            if {[string equal -nocase $address $own]} {
                return 1
            }
        }
    }
    return 0
}

# Check all values of an account. Returns a list of problems,
# each as a translated sentence; an empty list means all is fine.
proc accounts::check {id} {
    set problems {}
    if {[string trim [get $id name]] eq ""} {
        lappend problems [mc "The account has no name."]
    }
    if {![valid_address [get $id address]]} {
        lappend problems [mc "The mail address is not valid."]
    }
    foreach proto {imap smtp} label {IMAP SMTP} {
        if {![valid_host [get $id ${proto}_server]]} {
            lappend problems [mc "%s: the server name is not valid." $label]
        }
        if {![valid_port [get $id ${proto}_port]]} {
            lappend problems [mc "%s: the port must be a number from 1 to 65535." $label]
        }
        if {[get $id ${proto}_security] ni {ssl starttls}} {
            lappend problems [mc "%s: unknown security setting." $label]
        }
        if {![valid_user [get $id ${proto}_user]]} {
            lappend problems [mc "%s: the user name is empty or contains spaces or quotes." $label]
        }
    }
    return $problems
}
