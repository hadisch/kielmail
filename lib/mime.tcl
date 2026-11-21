# KielMail - header lines of outgoing mails (RFC 5322, RFC 2047)
#
# Header lines may only contain ASCII. Texts with other characters
# (umlauts in a subject or a name) are written as "encoded words":
#   Grüße  ->  =?UTF-8?B?R3LDvMOfZQ==?=
#
# Usage:
#   mime::encode_header <text>          ;# for Subject
#   mime::address <name> <address>      ;# for From, To, Cc
#   mime::date                          ;# for Date
#   mime::message_id <address>          ;# for Message-ID
#   mime::feed <command> <bytes>        ;# run a program on bytes
#
# mime::feed only uses pipes. "exec ... << text" would first write the text
# to a temporary file, and a mail that is to be encrypted must never be there.

namespace eval mime {
    variable failed 0          ;# 1 if the last mime::feed ended with an error
}

# Run a program, give it the bytes on standard input and return what it
# writes. Writing and reading take turns in small pieces: a program that
# already answers while it reads would otherwise wait for us for ever.
proc mime::feed {command data} {
    variable failed 0
    set fd [open |[concat $command [list 2>/dev/null]] r+]
    fconfigure $fd -translation binary -blocking 0 -buffering full
    set output ""
    set size [string length $data]
    # The program may end early without reading everything
    catch {
        for {set position 0} {$position < $size} {incr position 4096} {
            puts -nonewline $fd [string range $data $position $position+4095]
            flush $fd
            while {[chan pending output $fd] > 0} {
                append output [read $fd]
                flush $fd
                if {[chan pending output $fd] > 0} {
                    after 1
                }
            }
            append output [read $fd]
        }
    }
    fconfigure $fd -blocking 1
    catch {chan close $fd write}
    append output [read $fd]
    if {[catch {close $fd}]} {
        set failed 1
    }
    return $output
}

# Only printable ASCII characters (and spaces)?
proc mime::is_ascii {text} {
    return [regexp {^[\x20-\x7E]*$} $text]
}

# Encode a header text if it contains non-ASCII characters.
# Long texts are split into several encoded words (max. 75 characters
# each, RFC 2047), separated by spaces.
proc mime::encode_header {text} {
    if {[is_ascii $text]} {
        return $text
    }
    # Split the UTF-8 bytes, not the characters: Tcl 8.6 keeps characters
    # like emojis as two halves internally, and splitting between them
    # would break the character.
    set bytes [encoding convertto utf-8 $text]
    set length [string length $bytes]
    set words {}
    set start 0
    while {$start < $length} {
        # 45 bytes are 60 characters in base64; with "=?UTF-8?B?" and
        # "?=" that makes 72, below the limit of 75
        set end [expr {$start + 45}]
        if {$end >= $length} {
            set end $length
        } else {
            # Do not cut inside a character: bytes of the form 10xxxxxx
            # continue the character before them, so move back
            while {([scan [string index $bytes $end] %c] & 0xC0) == 0x80} {
                incr end -1
            }
        }
        set part [string range $bytes $start [expr {$end - 1}]]
        lappend words "=?UTF-8?B?[binary encode base64 $part]?="
        set start $end
    }
    return [join $words " "]
}

# "Name" <address>, the name encoded if needed
proc mime::address {name address} {
    if {$name eq ""} {
        return $address
    }
    if {[is_ascii $name]} {
        # Quotes and backslashes in the name must be escaped
        set name [string map {\\ \\\\ \" \\\"} $name]
        return "\"$name\" <$address>"
    }
    return "[encode_header $name] <$address>"
}

# Current date in the format of mail headers, e.g.
# "Fri, 20 Nov 2026 14:05:00 +0100" (English names, as required)
proc mime::date {} {
    return [clock format [clock seconds] -format "%a, %d %b %Y %H:%M:%S %z" \
        -locale C]
}

# Unique id of a mail: <time.process.random@domain of the sender>
proc mime::message_id {address} {
    set domain [lindex [split $address @] end]
    set random [expr {int(rand() * 1000000)}]
    return "<[clock milliseconds].[pid].$random@$domain>"
}
