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
# Usage:
#   contacts::all                ;# all entries, most recently used first
#   contacts::remember <fields>  ;# dict with the keys to and cc
#   contacts::collect_once <id>  ;# read the sent folder, once per account

namespace eval contacts {
    variable file [file join $::env(HOME) .local share kielmail adressen.txt]
}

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
    if {[llength $new] > 0} {
        save [merge $new [all]]
    }
}

# Once per account, after a successful fetch: collect the recipients of
# the sent folder. Without a sent folder it is tried again next time.
proc contacts::collect_once {id} {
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
        save [merge [all] [reply::unique $found]]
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
