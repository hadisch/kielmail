# KielMail - GnuPG (DESIGN.md, section 4, "GnuPG beim Lesen")
#
# Check the signature of a PGP/MIME mail (RFC 3156) and decrypt mails:
#   gpg --status-fd 1 --verify <signature> -
#   gpg --status-fd 2 --decrypt <encrypted part>
# The result is read from the status lines, which are meant for programs.
#
# Decrypted text stays in memory. It only ever travels through pipes
# (gpg::feed), never through a file; "exec ... << text" is not used for it,
# because Tcl would write that text to a temporary file first. The
# passphrase is asked for by gpg-agent, KielMail never sees it.
#
# Everything in a mail is foreign data. A signature only says something
# about the signed part, so the mail must have exactly two parts: the
# signed one and the signature. With anything else no text could be shown
# under a "valid" badge that was not signed.
#
# gpg never goes to the network here: --disable-dirmngr.
#
# Usage:
#   gpg::is_signed <file>   ;# 1 for a PGP/MIME signed mail
#   gpg::verify <file>      ;# dict with state, reason, fingerprint
#                           ;# state: good, unconfirmed, bad or nokey
#   gpg::is_encrypted <file>        ;# 1 for a PGP/MIME encrypted mail
#   gpg::decrypt <file> <command>   ;# in the background; then calls
#       <command> <dict>: ok, plain (bytes), error, signature (dict or "")
#   gpg::feed <command> <bytes>     ;# run a program on bytes, through pipes

namespace eval gpg {
    variable jobs              ;# jobs(<n>,...) = state of a running decryption
    array set jobs {}
    variable counter 0
}

# Run a program, give it the bytes on standard input and return what it
# writes. Only pipes: nothing is written to a file on the way.
proc gpg::feed {command data} {
    set fd [open |[concat $command [list 2>/dev/null]] r+]
    fconfigure $fd -translation binary
    # The program may end early without reading everything
    catch {
        puts -nonewline $fd $data
        flush $fd
    }
    chan close $fd write
    set output [read $fd]
    catch {close $fd}                    ;# the exit status does not matter
    return $output
}

# --- Reading the mail ------------------------------------------------------------------

# 1 if the outer type of the mail is multipart/signed with a PGP signature
proc gpg::is_signed {file} {
    if {[catch {exec -ignorestderr mhdr -h content-type $file} type]
            || ![regexp -nocase {^\s*multipart/signed\s*;} $type]} {
        return 0
    }
    if {[catch {exec -ignorestderr mhdr -h content-type -p protocol $file} protocol]} {
        return 0
    }
    return [string equal -nocase [string trim $protocol {" }] application/pgp-signature]
}

# 1 if the outer type of the mail is multipart/encrypted with PGP
proc gpg::is_encrypted {file} {
    if {[catch {exec -ignorestderr mhdr -h content-type $file} type]
            || ![regexp -nocase {^\s*multipart/encrypted\s*;} $type]} {
        return 0
    }
    if {[catch {exec -ignorestderr mhdr -h content-type -p protocol $file} protocol]} {
        return 0
    }
    return [string equal -nocase [string trim $protocol {" }] application/pgp-encrypted]
}

# All bytes of a file, unchanged
proc gpg::read_file {file} {
    set fd [open $file rb]
    set raw [read $fd]
    close $fd
    return $raw
}

# The boundary of a mail given as bytes
proc gpg::boundary_of {raw} {
    set boundary [string trim [feed [list mhdr -h content-type -p boundary -] $raw] " \"\r\n"]
    if {$boundary eq ""} {
        error "no boundary"
    }
    return $boundary
}

# The lines of the two parts of a mail: list {lines1 lines2}.
# Raises an error if it does not have exactly two parts.
proc gpg::two_parts {raw} {
    set boundary [boundary_of $raw]
    set lines [split $raw \n]

    # The body starts after the first empty line
    set start -1
    set i 0
    foreach line $lines {
        if {[string trimright $line \r] eq ""} {
            set start [expr {$i + 1}]
            break
        }
        incr i
    }
    if {$start < 0} {
        error "no body"
    }

    # All boundary lines. Exactly: open, open, close.
    set found {}
    for {set i $start} {$i < [llength $lines]} {incr i} {
        set line [string trimright [lindex $lines $i] " \t\r"]
        if {$line eq "--$boundary"} {
            lappend found [list $i open]
        } elseif {$line eq "--$boundary--"} {
            lappend found [list $i close]
        }
    }
    if {[lmap entry $found {lindex $entry 1}] ne {open open close}} {
        error "not exactly two parts"
    }
    lassign [lmap entry $found {lindex $entry 0}] first second third
    return [list [lrange $lines $first+1 $second-1] [lrange $lines $second+1 $third-1]]
}

# A signed mail given as bytes: list {signed_bytes signature_bytes}
proc gpg::signed_parts {raw} {
    lassign [two_parts $raw] part1 part2
    # The signed part in canonical form: every line ends with CRLF, the
    # line break before the next boundary does not belong to it.
    # Spaces at the end of a line stay: they are part of the signed text.
    set signed {}
    foreach line $part1 {
        lappend signed [string trimright $line \r]
    }
    return [list [join $signed \r\n] [typed_body $part2 application/pgp-signature]]
}

# The decoded body of a part, which must have this Content-Type
proc gpg::typed_body {lines type} {
    set headers [part_headers $lines]
    if {![dict exists $headers content-type]
            || ![string match -nocase "$type*" [string trim [dict get $headers content-type]]]} {
        error "part is not $type"
    }
    set i [lsearch -regexp $lines {^\r?$}]
    if {$i < 0} {
        error "part without body"
    }
    set body [join [lmap line [lrange $lines $i+1 end] {string trimright $line \r}] \n]
    set encoding ""
    if {[dict exists $headers content-transfer-encoding]} {
        set encoding [string tolower [string trim [dict get $headers content-transfer-encoding]]]
    }
    switch -- $encoding {
        "" - 7bit - 8bit { return $body }
        base64           { return [binary decode base64 $body] }
    }
    error "unknown encoding"
}

# The header lines of a part as a dict (names in lower case)
proc gpg::part_headers {lines} {
    set headers [dict create]
    set name ""
    foreach line $lines {
        set line [string trimright $line \r]
        if {$line eq ""} {
            break
        }
        if {[regexp {^[ \t]} $line]} {
            # A folded line continues the header before it
            if {$name ne ""} {
                dict append headers $name " [string trim $line]"
            }
        } elseif {[regexp {^([^:]+):\s*(.*)$} $line -> key value]} {
            set name [string tolower $key]
            dict set headers $name $value
        }
    }
    return $headers
}

# --- Checking --------------------------------------------------------------------------

# Run gpg on the two parts; returns its status lines. The exit status does
# not matter, the status lines say everything. Only the signature goes into
# a temporary file; the signed text, which may have been decrypted, goes
# through a pipe.
proc gpg::run_verify {signed signature} {
    # file tempfile: a new file only the user can read
    set out [file tempfile sig_file kielmail-gpg]
    fconfigure $out -translation binary
    puts -nonewline $out $signature
    close $out
    set output [feed [list gpg --batch --no-tty --status-fd 1 --disable-dirmngr \
        --no-auto-key-retrieve --verify $sig_file -] $signed]
    file delete $sig_file
    return [split $output \n]
}

# The result from the status lines (no window, no program: easy to test).
#   from  the sender's address ("" if there is not exactly one)
#   keys  the addresses in the key that signed
proc gpg::evaluate {status from keys} {
    set words [dict create]              ;# keyword -> its arguments
    foreach line $status {
        if {[regexp {^\[GNUPG:\] (\S+) ?(.*)$} $line -> word rest]} {
            dict set words $word $rest
        }
    }
    set fingerprint ""
    if {[dict exists $words VALIDSIG]} {
        # The last field is the fingerprint of the primary key
        set fingerprint [lindex [dict get $words VALIDSIG] end]
    }
    set result [dict create state bad reason "" fingerprint $fingerprint]

    if {[dict exists $words BADSIG]} {
        dict set result reason [mc "The mail was changed after it was signed."]
        return $result
    }
    if {[dict exists $words REVKEYSIG]} {
        dict set result reason [mc "The key that signed this mail has been revoked."]
        return $result
    }
    if {[dict exists $words NO_PUBKEY]} {
        dict set result state nokey
        dict set result reason [mc "The public key of the sender is not available."]
        return $result
    }
    if {[dict exists $words ERRSIG] || $fingerprint eq ""} {
        dict set result reason [mc "The signature could not be checked."]
        return $result
    }
    # From here on the signature itself is correct
    dict set result state unconfirmed
    if {[dict exists $words EXPKEYSIG] || [dict exists $words EXPSIG]} {
        dict set result reason [mc "The key or the signature has expired."]
        return $result
    }
    if {![dict exists $words GOODSIG]} {
        dict set result state bad
        dict set result reason [mc "The signature could not be checked."]
        return $result
    }
    if {$from eq "" || [string tolower $from] ni $keys} {
        dict set result reason [mc "The key does not contain the address of the sender."]
        return $result
    }
    if {![dict exists $words TRUST_FULLY] && ![dict exists $words TRUST_ULTIMATE]} {
        dict set result reason [mc "The key has not been confirmed."]
        return $result
    }
    dict set result state good
    dict set result reason [mc "The key is confirmed and belongs to the sender."]
    return $result
}

# The addresses in a key, in lower case; revoked or expired ones do not count
proc gpg::key_addresses {fingerprint} {
    if {![regexp {^[0-9A-Fa-f]{40,64}$} $fingerprint]} {
        return {}
    }
    if {[catch {exec gpg --batch --no-tty --disable-dirmngr --with-colons \
            --list-keys $fingerprint 2>/dev/null} output]} {
        return {}
    }
    set result {}
    foreach line [split $output \n] {
        set fields [split $line :]
        if {[lindex $fields 0] ne "uid" || [lindex $fields 1] in {r e}} {
            continue
        }
        # "\x3a" stands for a colon in this format
        set uid [string map {\\x3a :} [lindex $fields 9]]
        if {[regexp {<([^<>]+)>\s*$} $uid -> address]} {
            lappend result [string tolower $address]
        } elseif {[accounts::valid_address $uid]} {
            lappend result [string tolower $uid]
        }
    }
    return $result
}

# The one address in "From", "" if there is not exactly one
proc gpg::from_address {file} {
    set entries [reply::addresses $file from]
    if {[llength $entries] != 1} {
        return ""
    }
    return [send::address_of [lindex $entries 0]]
}

# Check the signature of a mail
proc gpg::verify {file} {
    return [verify_bytes [read_file $file] $file]
}

# The same for a mail given as bytes. file: the mail with the "From" line.
proc gpg::verify_bytes {raw file} {
    if {[catch {signed_parts $raw} both]} {
        return [dict create state bad fingerprint "" \
            reason [mc "The mail is not built like a signed mail. Parts of it may not be signed."]]
    }
    lassign $both signed signature
    return [judge [run_verify $signed $signature] $file]
}

# The result from status lines, with the addresses of the key that signed
proc gpg::judge {status file} {
    # First without addresses, to learn which key signed
    set result [evaluate $status "" {}]
    set fingerprint [dict get $result fingerprint]
    if {$fingerprint ne ""} {
        set result [evaluate $status [from_address $file] [key_addresses $fingerprint]]
    }
    return $result
}

# --- Decrypting ------------------------------------------------------------------------

# Start decrypting. gpg runs in the background, because the window of
# pinentry may stay open for a long time. Only the encrypted part goes into
# a temporary file; the plain text comes back through a pipe.
#
# Which window asks for the passphrase: gpg tells pinentry the terminal on
# its standard input, and pinentry may then ask there, behind KielMail.
# So gpg first gets no terminal (</dev/null). Only if pinentry cannot open a
# window, the same is tried again with the terminal (use_tty = 1).
proc gpg::decrypt {file done {use_tty 0}} {
    variable jobs
    variable counter
    if {[catch {
        lassign [two_parts [read_file $file]] part1 part2
        typed_body $part1 application/pgp-encrypted
        set data [typed_body $part2 application/octet-stream]
        set out [file tempfile data_file kielmail-gpg]
        fconfigure $out -translation binary
        puts -nonewline $out $data
        close $out
    }]} {
        after idle [list {*}$done [dict create ok 0 plain "" signature "" \
            error [mc "The mail is not built like an encrypted mail."]]]
        return
    }
    set n [incr counter]
    # Standard output: the plain text. Standard error: the status lines.
    lassign [chan pipe] err_read err_write
    set input [expr {$use_tty ? {} : {</dev/null}}]
    set command [list gpg --batch --no-tty --status-fd 2 --disable-dirmngr \
        --no-auto-key-retrieve --decrypt $data_file {*}$input 2>@ $err_write]
    if {[catch {open |$command r} fd]} {
        close $err_read
        close $err_write
        file delete $data_file
        after idle [list {*}$done [dict create ok 0 plain "" signature "" \
            error [mc "The mail could not be decrypted."]]]
        return
    }
    close $err_write                     ;# gpg has its own copy now
    set jobs($n,done) $done
    set jobs($n,file) $file
    set jobs($n,use_tty) $use_tty
    set jobs($n,temp) $data_file
    set jobs($n,plain) ""
    set jobs($n,status) ""
    set jobs($n,open) 2                  ;# two pipes still open
    fconfigure $fd -translation binary -blocking 0
    fconfigure $err_read -translation binary -blocking 0
    fileevent $fd readable [list gpg::on_read $n plain $fd]
    fileevent $err_read readable [list gpg::on_read $n status $err_read]
}

# One of the two pipes has something, or has ended
proc gpg::on_read {n which fd} {
    variable jobs
    append jobs($n,$which) [read $fd]
    if {![eof $fd]} {
        return
    }
    fileevent $fd readable {}
    # Blocking again, so that close waits for gpg
    fconfigure $fd -blocking 1
    catch {close $fd}                    ;# the status lines say what happened
    if {[incr jobs($n,open) -1] == 0} {
        finished $n
    }
}

# gpg has ended
proc gpg::finished {n} {
    variable jobs
    set done $jobs($n,done)
    set file $jobs($n,file)
    set plain $jobs($n,plain)
    set use_tty $jobs($n,use_tty)
    set status [split [encoding convertfrom utf-8 $jobs($n,status)] \n]
    file delete $jobs($n,temp)
    array unset jobs $n,*
    # pinentry found no window: try again in the terminal, if there is one
    if {!$use_tty && [no_window $status] && [has_terminal]} {
        mainwindow::status [mc "GnuPG asks for the passphrase in the terminal KielMail was started from."]
        decrypt $file $done 1
        return
    }
    {*}$done [decrypt_result $status $plain $file]
}

# 1 if the status lines say that pinentry had neither window nor terminal
# (error ENOTTY: the low 16 bits are 0x8066)
proc gpg::no_window {status} {
    foreach line $status {
        if {[regexp {^\[GNUPG:\] ERROR \S+ ([0-9]+)} $line -> code]
                && ($code & 0xFFFF) == 0x8066} {
            return 1
        }
    }
    return 0
}

# 1 if KielMail was started from a terminal. Only terminals have "-mode".
proc gpg::has_terminal {} {
    return [expr {![catch {chan configure stdin -mode}]}]
}

# The result of a decryption. The text only counts if gpg says that all of
# it was decrypted correctly; otherwise it may be cut off or changed.
proc gpg::decrypt_result {status plain file} {
    set words {}
    foreach line $status {
        if {[regexp {^\[GNUPG:\] (\S+)} $line -> word]} {
            lappend words $word
        }
    }
    if {"DECRYPTION_OKAY" ni $words || "DECRYPTION_FAILED" in $words
            || "BADMDC" in $words || $plain eq ""} {
        return [dict create ok 0 plain "" signature "" error [failure $status $words]]
    }
    # Signed and encrypted in one step ...
    set signature ""
    set combined 0
    foreach word {GOODSIG BADSIG ERRSIG EXPSIG EXPKEYSIG REVKEYSIG} {
        if {$word in $words} {
            set combined 1
        }
    }
    if {$combined} {
        set signature [judge $status $file]
    } elseif {[plain_is_signed $plain]} {
        # ... or a signed mail inside the encrypted one
        set signature [verify_bytes $plain $file]
    }
    return [dict create ok 1 plain $plain signature $signature error ""]
}

# 1 if the decrypted text is itself a PGP/MIME signed mail
proc gpg::plain_is_signed {plain} {
    set type [feed [list mhdr -h content-type -] $plain]
    if {![regexp -nocase {^\s*multipart/signed\s*;} $type]} {
        return 0
    }
    set protocol [feed [list mhdr -h content-type -p protocol -] $plain]
    return [string equal -nocase [string trim $protocol " \"\r\n"] application/pgp-signature]
}

# Why decrypting failed, in words
proc gpg::failure {status words} {
    foreach line $status {
        # [GNUPG:] ERROR <where> <code>; the low 16 bits are the error
        if {[regexp {^\[GNUPG:\] ERROR \S+ ([0-9]+)} $line -> code]} {
            switch -- [expr {$code & 0xFFFF}] {
                99 { return [mc "Decrypting was cancelled."] }
                11 { return [mc "The passphrase was wrong."] }
                32870 { return [mc "GnuPG could not ask for the passphrase. Please set up a graphical pinentry program."] }
            }
        }
    }
    if {"NO_SECKEY" in $words} {
        return [mc "You do not have the secret key for this mail."]
    }
    return [mc "The mail could not be decrypted. It may be damaged."]
}

# A fingerprint in groups of four, as GnuPG programs show it
proc gpg::pretty {fingerprint} {
    regsub -all {.{4}} [string toupper $fingerprint] {& } text
    return [string trim $text]
}
