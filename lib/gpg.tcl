# KielMail - GnuPG (DESIGN.md, section 4, "GnuPG beim Lesen")
#
# This step: check the signature of a PGP/MIME mail (RFC 3156).
#   gpg --status-fd 1 --verify <signature> <signed part>
# The result is read from the status lines, which are meant for programs.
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

namespace eval gpg {}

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

# The two parts of a signed mail: list {signed_bytes signature_bytes}.
# Raises an error if the mail is not built exactly as it has to be.
proc gpg::parts {file} {
    if {[catch {exec -ignorestderr mhdr -h content-type -p boundary $file} boundary]} {
        error "no boundary"
    }
    set boundary [string trim $boundary {" }]
    if {$boundary eq ""} {
        error "no boundary"
    }
    # Bytes, unchanged: a signature covers every single one of them
    set fd [open $file rb]
    set raw [read $fd]
    close $fd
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

    # The signed part in canonical form: every line ends with CRLF, the
    # line break before the next boundary does not belong to it.
    # Spaces at the end of a line stay: they are part of the signed text.
    set signed {}
    foreach line [lrange $lines $first+1 $second-1] {
        lappend signed [string trimright $line \r]
    }
    return [list [join $signed \r\n] \
        [signature_part [lrange $lines $second+1 $third-1]]]
}

# The bytes of the signature from the lines of the second part
proc gpg::signature_part {lines} {
    set headers [dict create]
    set name ""
    set i 0
    foreach line $lines {
        set line [string trimright $line \r]
        incr i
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
    if {![dict exists $headers content-type]
            || ![regexp -nocase {^application/pgp-signature\M} [dict get $headers content-type]]} {
        error "second part is no signature"
    }
    set body [join [lmap line [lrange $lines $i end] {string trimright $line \r}] \n]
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

# --- Checking --------------------------------------------------------------------------

# Run gpg on the two parts; returns its status lines. The exit status does
# not matter, the status lines say everything.
proc gpg::run_verify {signed signature} {
    # file tempfile: a new file only the user can read
    set out1 [file tempfile data_file kielmail-gpg]
    set out2 [file tempfile sig_file kielmail-gpg]
    fconfigure $out1 -translation binary
    fconfigure $out2 -translation binary
    puts -nonewline $out1 $signed
    puts -nonewline $out2 $signature
    close $out1
    close $out2
    catch {
        exec gpg --batch --no-tty --status-fd 1 --disable-dirmngr \
            --no-auto-key-retrieve --verify $sig_file $data_file 2>/dev/null
    } output
    file delete $data_file $sig_file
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
    if {[catch {parts $file} both]} {
        return [dict create state bad fingerprint "" \
            reason [mc "The mail is not built like a signed mail. Parts of it may not be signed."]]
    }
    lassign $both signed signature
    set status [run_verify $signed $signature]
    # First without addresses, to learn which key signed
    set result [evaluate $status "" {}]
    set fingerprint [dict get $result fingerprint]
    if {$fingerprint ne ""} {
        set result [evaluate $status [from_address $file] [key_addresses $fingerprint]]
    }
    return $result
}

# A fingerprint in groups of four, as GnuPG programs show it
proc gpg::pretty {fingerprint} {
    regsub -all {.{4}} [string toupper $fingerprint] {& } text
    return [string trim $text]
}
