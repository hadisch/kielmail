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
#   mime::send_input <channel> <bytes>  ;# only the writing, in the background
#   mime::stop_input <channel>          ;# before closing the channel
#   mime::finish_input <channel>        ;# write the rest now and wait for it
#
# mime::feed only uses pipes. "exec ... << text" would first write the text
# to a temporary file, and a mail that is to be encrypted must never be there.

namespace eval mime {
    variable failed 0          ;# 1 if the last mime::feed ended with an error
    variable feeds             ;# state of running programs, by channel
    array set feeds {}
}

# Run a program, give it the bytes on standard input and return what it
# writes. The window stays usable meanwhile (vwait).
#
# The state of each call is kept in mime::feeds(<channel>,...), so
# that a second call during the vwait does not disturb the first one.
proc mime::feed {command data} {
    variable failed
    variable feeds
    set fd [open |[concat $command [list 2>/dev/null]] r+]
    set feeds($fd,output) ""       ;# what the program wrote so far
    set feeds($fd,done) 0          ;# 1 when the program has finished
    # Write when the pipe takes bytes, read when the program answers
    send_input $fd $data
    chan event $fd readable [list mime::feed_read $fd]
    # Wait until the program has closed its output
    vwait mime::feeds($fd,done)
    # The program may have ended early, without reading everything
    stop_input $fd
    set output $feeds($fd,output)
    array unset feeds $fd,*
    # close reports an exit code other than 0 as an error
    fconfigure $fd -blocking 1
    set failed [catch {close $fd}]
    return $output
}

# Write the bytes to the standard input of a program, piece by piece in
# the background, then close its input. Returns at once. The caller reads
# what the program writes (chan event readable) and, when the program has
# ended, calls stop_input before it closes the channel.
#
# Why in pieces: a program that already answers while it reads stops when
# nobody takes its answer. With one large "puts" both would then wait for
# each other for ever.
#
# Why the event loop: on a non-blocking channel Tcl keeps bytes the pipe
# cannot take yet and writes them only from the event loop. Without it,
# they never arrive (KielMail froze for HTML parts over 64 KB).
proc mime::send_input {fd data} {
    variable feeds
    fconfigure $fd -translation binary -blocking 0 -buffering none
    set feeds($fd,data) $data      ;# the bytes for the program
    set feeds($fd,position) 0      ;# how many of them are written
    chan event $fd writable [list mime::feed_write $fd]
}

# Stop writing and forget the bytes (also when everything is written)
proc mime::stop_input {fd} {
    variable feeds
    # An error here only means that the input is closed already
    catch {chan event $fd writable {}}
    unset -nocomplain feeds($fd,data) feeds($fd,position)
}

# Write all that is left at once and wait until the program has taken it.
# Only for quitting: afterwards there is no event loop any more.
proc mime::finish_input {fd} {
    variable feeds
    if {![info exists feeds($fd,data)]} {
        return                     ;# everything is written already
    }
    set rest [string range $feeds($fd,data) $feeds($fd,position) end]
    stop_input $fd
    # The program may have ended meanwhile
    catch {
        fconfigure $fd -blocking 1
        puts -nonewline $fd $rest
        chan close $fd write
    }
}

# Called by the event loop when the program can take more bytes
proc mime::feed_write {fd} {
    variable feeds
    # Tcl still holds bytes of the last piece: wait until they are out
    if {[chan pending output $fd] > 0} {
        return
    }
    set position $feeds($fd,position)
    if {$position >= [string length $feeds($fd,data)]} {
        # Everything written: close the input, the program sees its end
        stop_input $fd
        catch {chan close $fd write}
        return
    }
    # The next piece of 4096 bytes
    set piece [string range $feeds($fd,data) $position $position+4095]
    incr feeds($fd,position) 4096
    # The program may end early without reading everything. That is no
    # error here: its exit code or its messages say what happened.
    if {[catch {puts -nonewline $fd $piece}]} {
        stop_input $fd
    }
}

# Called by the event loop when the program has written something
proc mime::feed_read {fd} {
    variable feeds
    append feeds($fd,output) [read $fd]
    if {[eof $fd]} {
        # The program has closed its output: the call is over
        chan event $fd readable {}
        set feeds($fd,done) 1
    }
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
