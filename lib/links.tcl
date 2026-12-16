# KielMail - links in the text of a mail (DESIGN.md, section 4)
#
# Only http://, https:// and mailto: count as links. Everything in a mail
# is foreign data, so:
#   - a link is opened only on a click, never by itself
#   - the address goes to xdg-open as one single argument, without a shell
#   - mailto: fills only "To" and "Subject". Other parts such as bcc, body
#     or attach are ignored: a link must not add hidden recipients or text.
#
# Usage:
#   links::find <line>      ;# list of {first last url}, last = behind the link
#   links::mailto <url>     ;# dict with to and subject, "" if not usable
#   links::follow <url>     ;# open the link

namespace eval links {}

# All links of a line of text
proc links::find {line} {
    set result {}
    # \m: at the beginning of a word. A link ends at a space, quote, angle
    # bracket, backslash or control character.
    set pattern {(?i)\m(?:https?://|mailto:)[^\s<>"\\[:cntrl:]]+}
    foreach pair [regexp -all -inline -indices $pattern $line] {
        lassign $pair first last
        set url [trim [string range $line $first $last]]
        if {[usable $url]} {
            lappend result [list $first [expr {$first + [string length $url]}] $url]
        }
    }
    return $result
}

# Punctuation at the end belongs to the sentence, not to the link. A closing
# bracket only stays if the link also has the opening one.
proc links::trim {url} {
    while {$url ne ""} {
        set last [string index $url end]
        if {[string first $last ".,;:!?'’”»*_"] >= 0} {
            set url [string range $url 0 end-1]
            continue
        }
        # Which opening bracket belongs to this closing one?
        set pairs [dict create ")" "(" "\]" "\[" "\}" "\{"]
        if {[dict exists $pairs $last]} {
            set opening [dict get $pairs $last]
            if {[count $url $opening] < [count $url $last]} {
                set url [string range $url 0 end-1]
                continue
            }
        }
        break
    }
    return $url
}

# How often a character is in a text
proc links::count {text char} {
    return [expr {[llength [split $text $char]] - 1}]
}

# 1 if the text is a link that can be opened
proc links::usable {url} {
    if {[regexp -nocase {^mailto:} $url]} {
        return [expr {[mailto $url] ne ""}]
    }
    return [regexp -nocase {^https?://[[:alnum:]\[][^/?#]*} $url]
}

# Decode %XX (UTF-8). Worked out byte by byte, never with "subst".
proc links::decode {text} {
    set bytes [encoding convertto utf-8 $text]
    set out ""
    set length [string length $bytes]
    for {set i 0} {$i < $length} {incr i} {
        set char [string index $bytes $i]
        set hex [string range $bytes $i+1 $i+2]
        if {$char eq "%" && [regexp {^[0-9A-Fa-f]{2}$} $hex]} {
            append out [binary format H2 $hex]
            incr i 2
        } else {
            append out $char
        }
    }
    return [encoding convertfrom utf-8 $out]
}

# The parts of a mailto: link that KielMail uses. Returns a dict with to
# and subject, or "" if it has no valid address.
proc links::mailto {url} {
    set rest [string range $url 7 end]   ;# text after "mailto:"
    set mark [string first ? $rest]
    set query ""
    if {$mark >= 0} {
        set query [string range $rest $mark+1 end]
        set rest [string range $rest 0 $mark-1]
    }
    # Only plain, valid addresses
    set addresses {}
    foreach part [split [decode $rest] ,] {
        set part [string trim $part]
        if {![accounts::valid_address $part]} {
            return ""
        }
        lappend addresses $part
    }
    if {[llength $addresses] == 0} {
        return ""
    }
    # Of the other parts only the first subject, on one line
    set subject ""
    foreach pair [split $query &] {
        set mark [string first = $pair]
        if {$mark > 0 && [string equal -nocase [string range $pair 0 $mark-1] subject]} {
            set subject [decode [string range $pair $mark+1 end]]
            regsub -all {[[:cntrl:]]+} $subject " " subject
            set subject [string range [string trim $subject] 0 199]
            break
        }
    }
    return [dict create to [join $addresses ", "] subject $subject]
}

# Open a link: web addresses in the browser, mailto: in a compose window
proc links::follow {url} {
    if {[regexp -nocase {^mailto:} $url]} {
        set fields [mailto $url]
        if {$fields eq ""} {
            return
        }
        set id [account]
        if {$id ne ""} {
            compose::open_window $id $fields
        }
        return
    }
    if {![usable $url]} {
        return
    }
    if {![syscheck::have xdg-open]} {
        mainwindow::status [mc "No program for opening links (xdg-open) is installed."] error links::show_missing
        return
    }
    # One argument, no shell; "&": KielMail does not wait for the browser
    if {[catch {exec xdg-open $url >/dev/null 2>/dev/null &} err]} {
        mainwindow::status [mc "The link could not be opened: %s" $err]
    }
}

# The account a new mail from a link is written with: the shown one,
# otherwise the first. "" (with a note) if there is no account yet.
proc links::account {} {
    set id $convlist::id
    if {$id eq ""} {
        set id [lindex [accounts::ids] 0]
    }
    if {$id eq ""} {
        tk_messageBox -parent . -icon info -title "KielMail" \
            -message [mc "Please set up an account first (Accounts -> Edit accounts)."]
    }
    return $id
}

# Click on the message about the missing program
proc links::show_missing {} {
    tk_messageBox -parent . -icon info -title "KielMail" \
        -message [mc "No program for opening links (xdg-open) is installed."]
}
