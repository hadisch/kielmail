# KielMail - prepare a reply to a mail (DESIGN.md, section 8)
#
# Builds the fields for the compose window from an existing mail:
# account, recipients, subject, In-Reply-To, References and the quote.
# This file has no window; it only works on text.
#
# Security: everything in a mail is foreign data. The addresses are NOT
# read with maddr, because maddr decodes names first and splits them
# afterwards: a name like "=?UTF-8?Q?x=40evil.example=2C?=" would become a
# hidden extra recipient. So the raw header is split first, and only the
# name of each entry is decoded.
#
# Usage:
#   reply::fields <file> <all>    ;# dict for compose::open_window
#                                 ;# all = 1: "Reply all"
#   reply::start <file> <all>     ;# open the window for this mail
#   reply::conversation <all>     ;# the same for the shown conversation

namespace eval reply {}

# --- Reading the header -------------------------------------------------------------------

# A header line exactly as it is in the mail ("" if it is missing).
# mhdr joins folded lines; several lines of the same name become one text.
proc reply::raw_header {file name} {
    if {[catch {exec -ignorestderr mhdr -h $name $file} text]} {
        return ""
    }
    return [string map {\n ", "} $text]
}

# Decode a text with =?UTF-8?…?= parts. mhdr reads a small mail from its
# standard input, so the decoding stays with the tool (RFC 2047).
proc reply::decode {text} {
    set text [string map {\r " " \n " "} $text]    ;# must stay one header line
    if {[catch {exec -ignorestderr mhdr -d -h x /dev/stdin << "X: $text\n\n"} decoded]} {
        return $text
    }
    return $decoded
}

# Write an entry for the fields "To" and "Cc". Names with special
# characters (e.g. the comma in "Müller, Eva") go in quotes.
proc reply::entry {name address} {
    # Remove outer quotes, inner quotes, backslashes and control characters
    set name [string trim $name " \t\""]
    regsub -all {["\\[:cntrl:]]} $name "" name
    set name [string trim $name]
    if {$name eq ""} {
        return $address
    }
    if {[regexp {^[[:alnum:] .-]+$} $name]} {
        return "$name <$address>"
    }
    return "\"$name\" <$address>"
}

# All valid addresses of a header as entries "Name <address>"
proc reply::addresses {file header} {
    set result {}
    foreach raw [send::split_addresses [raw_header $file $header]] {
        set parsed [parse_entry $raw]
        if {$parsed ne ""} {
            lappend result $parsed
        }
    }
    return $result
}

# One raw entry of a header as "Name <address>"; "" if it has no valid
# address. Only the name is decoded, after the header has been split.
proc reply::parse_entry {raw} {
    # Old form "a@x.de (Name)": the comment is not part of the address
    regsub {\s*\([^()]*\)\s*$} $raw "" raw
    set address [send::address_of $raw]
    # Skips e.g. "undisclosed-recipients:"
    if {![accounts::valid_address $address]} {
        return ""
    }
    set name ""
    regexp {^(.*)<[^<>]*>\s*$} $raw -> name
    # mhdr is only needed for encoded names
    if {[string first "=?" $name] >= 0} {
        set name [decode $name]
    }
    return [entry $name $address]
}

# --- Recipients ---------------------------------------------------------------------------

# 1 if the entry is an address of one of our accounts, also one of the
# other addresses
proc reply::is_own {entry} {
    return [accounts::is_own_address [send::address_of $entry]]
}

# The sender address for a reply or a forward of this mail (DESIGN.md,
# section 8): the first address of account id found in To, then in Cc,
# then in Delivered-To. Capital letters do not matter. Returns the
# address as written in the account; "" if there is none (= main address).
proc reply::sender {file id} {
    set own [accounts::addresses $id]
    foreach header {to cc delivered-to} {
        foreach entry [addresses $file $header] {
            set address [send::address_of $entry]
            foreach candidate $own {
                if {[string equal -nocase $address $candidate]} {
                    return $candidate
                }
            }
        }
    }
    return ""
}

# Entries without our own addresses
proc reply::without_own {entries} {
    set result {}
    foreach entry $entries {
        if {![is_own $entry]} {
            lappend result $entry
        }
    }
    return $result
}

# Entries without duplicates and without those in the list "known".
# Capital letters do not make an address different.
proc reply::unique {entries {known {}}} {
    set seen {}
    foreach entry $known {
        lappend seen [string tolower [send::address_of $entry]]
    }
    set result {}
    foreach entry $entries {
        set address [string tolower [send::address_of $entry]]
        if {$address ni $seen} {
            lappend seen $address
            lappend result $entry
        }
    }
    return $result
}

# Who gets the reply. Returns a dict with the entries of "to" and "cc".
proc reply::recipients {file all} {
    set from [addresses $file from]
    set old_to [addresses $file to]
    set old_cc [addresses $file cc]

    # Our own mail: to the people we wrote to, not to ourselves
    if {[llength $from] > 0 && [is_own [lindex $from 0]]} {
        set to [unique $old_to]
        set cc {}
        if {$all} {
            set others [unique [without_own $old_to]]
            # A mail only to ourselves keeps its recipient
            if {[llength $others] > 0} {
                set to $others
            }
            set cc [unique [without_own $old_cc] $to]
        }
        return [dict create to [join $to ", "] cc [join $cc ", "]]
    }

    # Foreign mail: to Reply-To if there is one, otherwise to the sender
    set to [unique [addresses $file reply-to]]
    if {[llength $to] == 0} {
        set to [unique $from]
    }
    set cc {}
    if {$all} {
        # All other recipients go to "Cc", without ourselves
        set cc [unique [without_own [concat $old_to $old_cc]] $to]
    }
    return [dict create to [join $to ", "] cc [join $cc ", "]]
}

# --- Subject and thread -------------------------------------------------------------------

# "Re: " in front; existing Re:/AW: (also "Re[2]:") are not doubled
proc reply::subject {text} {
    regsub -nocase {^(\s*(re|aw)(\[[0-9]+\])?\s*:)+\s*} $text "" text
    return [string trimright "Re: $text"]
}

# The message ids <…> in a text, as a list
proc reply::message_ids {text} {
    return [regexp -all -inline {<[^<>\s]+>} $text]
}

# In-Reply-To and References, so that the reply joins the conversation.
# Returns a dict with in_reply_to and references.
proc reply::thread_headers {file} {
    set own_id [lindex [message_ids [raw_header $file message-id]] 0]
    set chain [message_ids [raw_header $file references]]
    # Without References, In-Reply-To is the best we know
    if {[llength $chain] == 0} {
        set chain [lrange [message_ids [raw_header $file in-reply-to]] 0 0]
    }
    if {$own_id ne "" && $own_id ni $chain} {
        lappend chain $own_id
    }
    return [dict create in_reply_to $own_id references [join $chain " "]]
}

# --- Quote --------------------------------------------------------------------------------

# Remove the signature: everything from the LAST line that is exactly
# "-- ". The last one, so that as little text as possible gets lost.
proc reply::without_signature {text} {
    set lines [split $text \n]
    set index [lsearch -exact -all $lines "-- "]
    if {[llength $index] > 0} {
        set lines [lrange $lines 0 [lindex $index end]-1]
    }
    set text [join $lines \n]
    regsub {\n+$} $text "" text       ;# empty lines before the signature
    return $text
}

# Quote a text: "> " before normal lines, ">" before lines that are
# already quoted and before empty ones. Nothing else in a line changes,
# spaces at the end stay (DESIGN.md section 7).
proc reply::quote {text} {
    set result {}
    foreach line [split $text \n] {
        if {$line eq "" || [string index $line 0] eq ">"} {
            lappend result ">$line"
        } else {
            lappend result "> $line"
        }
    }
    return [join $result \n]
}

# Line above the quote: "Am 20.11.2026 um 09:30 schrieb Anna:".
# The name goes in as a value of format, so a "%" in it does no harm.
proc reply::intro {time name} {
    set when [clock format $time -format [mc "%Y-%m-%d at %H:%M"]]
    return [mc "On %s, %s wrote:" $when $name]
}

# The name of the sender for the intro line, otherwise the address
proc reply::sender_name {file} {
    set first [lindex [addresses $file from] 0]
    if {[regexp {^"?(.*?)"?\s*<[^<>]*>$} $first -> name] && $name ne ""} {
        return $name
    }
    return $first
}

# --- Result -------------------------------------------------------------------------------

# The account a mail belongs to: the one whose mail folder holds the
# file. Without a match (should not happen) the first account.
proc reply::account_of {file} {
    set path [file normalize $file]
    foreach id [accounts::ids] {
        set folder [file normalize [accounts::maildir $id]]
        if {[string first "$folder/" $path] == 0} {
            return $id
        }
    }
    return [lindex [accounts::ids] 0]
}

# All fields for the compose window. all = 1: "Reply all".
proc reply::fields {file all {plain ""}} {
    set header [message::header $file]
    set fields [recipients $file $all]
    dict set fields id [account_of $file]
    dict set fields from [sender $file [dict get $fields id]]
    dict set fields subject [subject [dict get $header subject]]
    set fields [dict merge $fields [thread_headers $file]]
    set line [intro [dict get $header date] [sender_name $file]]
    set quoted [quote [without_signature [message::own_text $file 0 $plain]]]
    dict set fields body "$line\n$quoted\n"
    dict set fields reply 1           ;# the window puts the cursor below the quote
    # A reply to an encrypted mail is encrypted as well (DESIGN.md, section 8)
    if {$plain ne ""} {
        dict set fields encrypt 1
    }
    return $fields
}

# --- Opening the window -------------------------------------------------------------------

# The mail to reply to: the newest one from someone else. If all mails
# are our own, the newest one (DESIGN.md section 8). files: oldest first.
proc reply::target {files} {
    foreach file [lreverse $files] {
        set from [lindex [addresses $file from] 0]
        if {$from ne "" && ![is_own $from]} {
            return $file
        }
    }
    return [lindex $files end]
}

# Open the compose window with a reply to this mail
proc reply::start {file all} {
    if {$file eq ""} {
        return                        ;# no conversation selected
    }
    # An encrypted mail is decrypted first, if that has not happened yet
    cardview::with_plain $file [list reply::open_with $all]
}

# The window for this mail. plain: its decrypted bytes, "" if not encrypted.
proc reply::open_with {all file plain} {
    set fields [fields $file $all $plain]
    compose::open_window [dict get $fields id] $fields
}

# Menu, toolbar and the keys r and g: reply in the shown conversation
proc reply::conversation {all} {
    start [target $cardview::files] $all
}
