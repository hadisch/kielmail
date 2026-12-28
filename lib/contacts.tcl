# KielMail - collected addresses (DESIGN.md, section 14)
#
# A plain text file with one entry per line, most recently used first:
#   ~/.local/share/kielmail/adressen.txt
#   Name <address>
#
# Only recipients in To and Cc are collected, when a mail is sent. Senders
# of incoming mails are not (otherwise every newsletter would land here).
# Once per account the sent folder is read after the first fetch.
#
# Everything from a mail is foreign data: entries are checked and cleaned
# by reply::parse_entry and stay on one line.
#
# The CardDAV address book comes from khard (the local copy made by
# vdirsyncer). Addresses found there are not collected a second time. So
# that they can still be sorted by use, a second file holds the addresses
# last written to:  ~/.local/share/kielmail/zuletzt.txt
#
# Usage:
#   contacts::search <text>      ;# address book first, then collected
#   contacts::forget_book        ;# the address book has changed
#   contacts::all                ;# all entries, most recently used first
#   contacts::remember <fields>  ;# dict with the keys to and cc
#   contacts::collect_once <id>  ;# read the sent folder, once per account

namespace eval contacts {
    variable file [file join $::env(HOME) .local share kielmail adressen.txt]
    variable recent_file [file join $::env(HOME) .local share kielmail zuletzt.txt]
    variable book_entries {}   ;# entries of the address book (read once)
    variable book_loaded 0     ;# 1 once they have been read
}

# --- Address book (khard) ------------------------------------------------------------

# All addresses of the address book as entries. khard is asked for all of
# them, and the search happens here: the typed text never becomes an
# argument of a command. The result is kept until the next sync, because
# reading many vCards takes a moment.
proc contacts::book {} {
    variable book_entries
    variable book_loaded
    if {$book_loaded} {
        return $book_entries
    }
    set found {}
    if {[syscheck::have khard] && [file exists [toolconf::khard_conf]]} {
        # --skip-unparsable: one broken vCard must not hide all the others
        # 2>/dev/null: its notes about such a vCard are of no use here
        if {![catch {exec khard --skip-unparsable \
                -c [toolconf::khard_conf] email --parsable 2>/dev/null} text]} {
            foreach line [split $text \n] {
                # address, name, type; the first line has no tabs
                lassign [split $line \t] address name
                if {[accounts::valid_address $address]} {
                    lappend found [reply::entry $name $address]
                }
            }
        }
    }
    set book_entries [reply::unique $found]
    set book_loaded 1
    return $book_entries
}

# The address book has changed: read it again next time
proc contacts::forget_book {} {
    variable book_loaded 0
}

# --- Search --------------------------------------------------------------------------

# The entries that contain the text (literally, without regard to case):
# first the address book, then the collected ones, each most recently
# used first (DESIGN.md, section 14).
proc contacts::search {term} {
    set book [book]
    set collected [all]
    # Place of every address in the order of use
    set place [dict create]
    foreach address [concat [recent] [addresses_of $collected]] {
        if {![dict exists $place $address]} {
            dict set place $address [dict size $place]
        }
    }
    # Address book: used ones in the order of use, then the others
    set used {}
    set unused {}
    foreach entry [containing $book $term] {
        set address [string tolower [send::address_of $entry]]
        if {[dict exists $place $address]} {
            lappend used [list [dict get $place $address] $entry]
        } else {
            lappend unused $entry
        }
    }
    set sorted [lmap pair [lsort -integer -index 0 $used] {lindex $pair 1}]
    # An address in both lists counts as address book
    set others [reply::unique [containing $collected $term] $book]
    return [concat $sorted $unused $others]
}

# The entries that contain a text
proc contacts::containing {entries term} {
    set term [string tolower $term]
    return [lmap entry $entries {
        if {[string first $term [string tolower $entry]] < 0} {
            continue
        }
        set entry
    }]
}

# --- Order of use --------------------------------------------------------------------

# The addresses of some entries, in lower case
proc contacts::addresses_of {entries} {
    return [lmap entry $entries {string tolower [send::address_of $entry]}]
}

# The addresses last written to, most recent first
proc contacts::recent {} {
    variable recent_file
    if {![file exists $recent_file]} {
        return {}
    }
    set fd [open $recent_file r]
    fconfigure $fd -encoding utf-8
    set text [read $fd]
    close $fd
    return [lmap line [split $text \n] {
        set line [string trim $line]
        if {![accounts::valid_address $line]} {
            continue
        }
        string tolower $line
    }]
}

# Write the order of use, each address once
proc contacts::save_recent {addresses} {
    variable recent_file
    set seen [dict create]
    foreach address $addresses {
        dict set seen $address 1
    }
    set text ""
    foreach address [dict keys $seen] {
        append text $address \n
    }
    toolconf::write_file $recent_file $text
}

# --- Collected addresses --------------------------------------------------------------

# All entries of the file. Lines that are no valid entry are skipped,
# because the file can also be edited by hand.
proc contacts::all {} {
    variable file
    if {![file exists $file]} {
        return {}
    }
    set fd [open $file r]
    fconfigure $fd -encoding utf-8
    set text [read $fd]
    close $fd
    set result {}
    foreach line [split $text \n] {
        set entry [reply::parse_entry [string trim $line]]
        if {$entry ne ""} {
            lappend result $entry
        }
    }
    return $result
}

# Write all entries (permissions 0600, never half-written)
proc contacts::save {entries} {
    variable file
    set text ""
    foreach entry $entries {
        append text $entry \n
    }
    toolconf::write_file $file $text
}

# The first list comes first, each address once. An entry without a name
# takes the name from the second list, so a name is not lost when someone
# later types only the address.
proc contacts::merge {first second} {
    set named [dict create]
    foreach entry $second {
        if {[string first < $entry] >= 0} {
            set key [string tolower [send::address_of $entry]]
            if {![dict exists $named $key]} {
                dict set named $key $entry
            }
        }
    }
    set result {}
    foreach entry $first {
        set key [string tolower [send::address_of $entry]]
        if {[string first < $entry] < 0 && [dict exists $named $key]} {
            set entry [dict get $named $key]
        }
        lappend result $entry
    }
    return [reply::unique [concat $result $second]]
}

# The valid entries of some header texts. The same text is looked at
# only once: decoding a name starts a program, and in a big sent folder
# the same recipients come up again and again.
proc contacts::entries_of {texts} {
    set result {}
    set seen [dict create]
    foreach text $texts {
        foreach raw [send::split_addresses $text] {
            if {[dict exists $seen $raw]} {
                continue
            }
            dict set seen $raw 1
            set entry [reply::parse_entry $raw]
            if {$entry ne ""} {
                lappend result $entry
            }
        }
    }
    return $result
}

# A mail was sent: its recipients in To and Cc move to the top of the
# list. Bcc stays out on purpose.
proc contacts::remember {fields} {
    set new [entries_of [list [dict get $fields to] [dict get $fields cc]]]
    if {[llength $new] == 0} {
        return
    }
    save_recent [concat [addresses_of $new] [recent]]
    # Whoever is in the address book is not collected as well
    set outside [reply::unique $new [book]]
    if {[llength $outside] > 0} {
        save [merge $outside [all]]
    }
}

# Once per account, after a successful fetch: collect the recipients of
# the sent folder. Without a sent folder it is tried again next time.
proc contacts::collect_once {id} {
    # Removed during the fetch: a value written now would bring it back
    if {$id ni [accounts::ids]} {
        return
    }
    if {[accounts::get $id addresses_collected] eq "1"} {
        return
    }
    set standard [folders::standard $id]
    if {![dict exists $standard sent]} {
        return
    }
    # Collecting must never disturb the fetch
    if {[catch {
        set found [entries_of [sent_headers $id [dict get $standard sent]]]
        # Addresses used in KielMail so far stay in front
        save [merge [all] [reply::unique $found [book]]]
        save_recent [concat [recent] [addresses_of $found]]
    }]} {
        return
    }
    accounts::put $id addresses_collected 1
    settings::save
}

# The To and Cc lines of all mails of a folder, newest mail first.
# mhdr reads the list of files on its standard input.
proc contacts::sent_headers {id folder} {
    set pairs {}
    foreach file [mailops::files_of $id $folder] {
        lappend pairs [list [file mtime $file] $file]
    }
    if {[llength $pairs] == 0} {
        return {}
    }
    set files [lmap pair [lsort -integer -decreasing -index 0 $pairs] {lindex $pair 1}]
    if {[catch {exec -ignorestderr mhdr -M -h to:cc << [join $files \n]} text]} {
        # Exit status 1 only means: no mail has such a header
        if {[lindex $::errorCode 0] eq "CHILDSTATUS" && [lindex $::errorCode 2] == 1} {
            return {}
        }
        error $text
    }
    return [split $text \n]
}
