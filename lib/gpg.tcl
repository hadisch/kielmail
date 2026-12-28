# KielMail - GnuPG (DESIGN.md, section 4, "GnuPG beim Lesen")
#
# Check signatures of PGP/MIME mails (RFC 3156), decrypt, sign and encrypt:
#   gpg --status-fd 1 --verify <signature> -
#   gpg --status-fd 2 --decrypt <encrypted part>
#   gpg --status-fd 2 --armor --detach-sign --local-user <key>
#   gpg --status-fd 2 --armor --encrypt --recipient <key> ...
# The result is read from the status lines, which are meant for programs.
#
# Decrypted text stays in memory. It only ever travels through pipes
# (mime::feed), never through a file; "exec ... << text" is not used for it,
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
#   gpg::is_smime <file>            ;# 1 for an S/MIME block KielMail cannot read
#   gpg::decrypt <file> <command>   ;# in the background; then calls
#       <command> <dict>: ok, plain (bytes), error, signature (dict or "")
#   gpg::sign <data> <key> <command> ;# in the background; then calls
#       <command> <dict>: ok, signature, micalg, error
#   gpg::find_keys <addresses>      ;# whose public keys are there?
#   gpg::encrypt <data> <recipients> <hidden> <sign key> <command>
#       ;# in the background; then calls <command> <dict>: ok, data, error

namespace eval gpg {
    variable jobs              ;# jobs(<n>,...) = state of a running decryption
    array set jobs {}
    variable counter 0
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

# 1 if the whole mail is one S/MIME block (encrypted, or signed in such a
# way that the text is inside). KielMail cannot read it (DESIGN.md, section 4).
proc gpg::is_smime {file} {
    return [expr {![catch {exec -ignorestderr mhdr -h content-type $file} type]
        && [regexp -nocase {^\s*application/(x-)?pkcs7-mime\s*(;|$)} $type]}]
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
    set boundary [string trim [mime::feed [list mhdr -h content-type -p boundary -] $raw] " \"\r\n"]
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
    set output [mime::feed [list gpg --batch --no-tty --status-fd 1 --disable-dirmngr \
        --no-auto-key-retrieve --verify $sig_file -] $signed]
    file delete $sig_file
    return [split $output \n]
}

# The status lines of each signature, as a list of lists. gpg writes
# NEWSIG before every signature; what comes before the first one (e.g.
# about the decryption) says nothing about a signature.
proc gpg::split_signatures {status} {
    set result {}
    set lines {}
    set started 0                        ;# 1 after the first NEWSIG
    foreach line $status {
        if {[regexp {^\[GNUPG:\] NEWSIG( |$)} $line]} {
            if {$started} {
                lappend result $lines
            }
            set started 1
            set lines {}
        } else {
            lappend lines $line
        }
    }
    # Without any NEWSIG: all lines together (evaluate refuses a mixture)
    lappend result $lines
    return $result
}

# The result for ONE signature from its status lines (no window, no
# program: easy to test).
#   from  the sender's address ("" if there is not exactly one)
#   keys  the addresses in the key that signed (dict address -> confirmed)
proc gpg::evaluate {status from keys} {
    set words [dict create]              ;# keyword -> its arguments
    set verdicts 0                       ;# gpg writes one of these per signature
    foreach line $status {
        if {[regexp {^\[GNUPG:\] (\S+) ?(.*)$} $line -> word rest]} {
            dict set words $word $rest
            if {$word in {GOODSIG BADSIG ERRSIG EXPSIG EXPKEYSIG REVKEYSIG}} {
                incr verdicts
            }
        }
    }
    if {$verdicts > 1} {
        # Lines of several signatures: which one is confirmed is not clear
        return [dict create state bad fingerprint "" \
            reason [mc "The signature could not be checked."]]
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
    set from [string tolower $from]
    if {$from eq "" || ![dict exists $keys $from]} {
        dict set result reason [mc "The key does not contain the address of the sender."]
        return $result
    }
    if {![dict exists $words TRUST_FULLY] && ![dict exists $words TRUST_ULTIMATE]} {
        dict set result reason [mc "The key has not been confirmed."]
        return $result
    }
    # TRUST_... is about the best entry in the key. The owner of a key can
    # add any address to it later, so the one of the sender must count.
    if {![dict get $keys $from]} {
        dict set result reason [mc "The key is confirmed, but not for the address of the sender."]
        return $result
    }
    dict set result state good
    dict set result reason [mc "The key is confirmed and belongs to the sender."]
    return $result
}

# Take the address from a "uid" line of gpg (split into fields) into a
# dict: address in lower case -> 1 if this entry of the key is confirmed.
# Revoked and expired entries do not count.
proc gpg::add_address {name fields} {
    upvar 1 $name addresses
    if {[lindex $fields 1] in {r e}} {
        return
    }
    # "\x3a" stands for a colon in this format
    set uid [string map {\\x3a :} [lindex $fields 9]]
    if {![regexp {<([^<>]+)>\s*$} $uid -> address]} {
        if {![accounts::valid_address $uid]} {
            return
        }
        set address $uid                 ;# only an address, without a name
    }
    set address [string tolower $address]
    # f = fully, u = ultimately trusted. The same address can be there
    # twice: one confirmed entry is enough.
    set confirmed [expr {[lindex $fields 1] in {f u}}]
    if {![dict exists $addresses $address] || $confirmed} {
        dict set addresses $address $confirmed
    }
}

# The addresses in a key, as a dict: see add_address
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
        if {[lindex $fields 0] eq "uid"} {
            add_address result $fields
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

# The result from status lines, with the addresses of the key that signed.
# A mail can have several signatures. Each is judged alone, so that the
# confirmed key of one never vouches for the address in another one. Then:
#   one of them is bad                 -> bad
#   one of them alone is fully valid   -> good
#   otherwise: unconfirmed before nokey
proc gpg::judge {status file} {
    set from [from_address $file]
    set results [dict create]            ;# state -> first result with it
    foreach lines [split_signatures $status] {
        # First without addresses, to learn which key signed
        set result [evaluate $lines "" {}]
        set fingerprint [dict get $result fingerprint]
        if {$fingerprint ne ""} {
            set result [evaluate $lines $from [key_addresses $fingerprint]]
        }
        if {![dict exists $results [dict get $result state]]} {
            dict set results [dict get $result state] $result
        }
    }
    foreach state {bad good unconfirmed nokey} {
        if {[dict exists $results $state]} {
            return [dict get $results $state]
        }
    }
}

# --- Decrypting ------------------------------------------------------------------------

# --- Running gpg in the background ------------------------------------------------------

# gpg runs in the background, because the window of pinentry may stay open
# for a long time.
#
# Which window asks for the passphrase: gpg tells pinentry the terminal on
# its standard input, and pinentry may then ask there, behind KielMail.
# So gpg first gets no terminal. Only if pinentry cannot open a window, the
# same is tried again and gpg is told the terminal (--ttyname).
#   arguments  options and command for gpg
#   input      bytes for its standard input, "" = nothing
#   done       called with: output (bytes), status lines
proc gpg::ask {arguments input done {tty ""}} {
    job $arguments $input [list gpg::answered $arguments $input $done $tty] $tty
}

# gpg has ended: try again in the terminal, or hand on the result
proc gpg::answered {arguments input done tty output status} {
    if {$tty eq "" && [no_window $status]} {
        set terminal [terminal]
        if {$terminal ne ""} {
            mainwindow::status [mc "GnuPG asks for the passphrase in the terminal KielMail was started from."]
            ask $arguments $input $done $terminal
            return
        }
    }
    {*}$done $output $status
}

# Start one run of gpg. Standard output and the status lines come back
# through two pipes; nothing goes through a file.
proc gpg::job {arguments input done tty} {
    variable jobs
    variable counter
    set n [incr counter]
    lassign [chan pipe] err_read err_write
    set command [list gpg --batch --no-tty --status-fd 2 --disable-dirmngr \
        --no-auto-key-retrieve]
    if {$tty ne ""} {
        lappend command --ttyname $tty
    }
    lappend command {*}$arguments
    if {$input eq ""} {
        lappend command </dev/null
    }
    lappend command 2>@ $err_write
    if {[catch {open |$command [expr {$input eq "" ? "r" : "r+"}]} fd]} {
        close $err_read
        close $err_write
        after idle [list {*}$done "" {}]
        return
    }
    close $err_write                     ;# gpg has its own copy now
    set jobs($n,done) $done
    set jobs($n,output) ""
    set jobs($n,status) ""
    set jobs($n,open) 2                  ;# two pipes still open
    fconfigure $fd -translation binary -blocking 0
    fconfigure $err_read -translation binary -blocking 0
    fileevent $err_read readable [list gpg::on_read $n status $err_read]
    fileevent $fd readable [list gpg::on_read $n output $fd]
    # In the background: when encrypting, gpg already writes while it
    # still reads, so KielMail has to read and write in turns
    if {$input ne ""} {
        mime::send_input $fd $input
    }
}

# One of the two pipes has something, or has ended
proc gpg::on_read {n which fd} {
    variable jobs
    append jobs($n,$which) [read $fd]
    if {![eof $fd]} {
        return
    }
    fileevent $fd readable {}
    mime::stop_input $fd                 ;# gpg may end before reading everything
    # Blocking again, so that close waits for gpg
    fconfigure $fd -blocking 1
    catch {close $fd}                    ;# the status lines say what happened
    if {[incr jobs($n,open) -1] > 0} {
        return
    }
    set done $jobs($n,done)
    set output $jobs($n,output)
    set status [split [encoding convertfrom utf-8 $jobs($n,status)] \n]
    array unset jobs $n,*
    {*}$done $output $status
}

# 1 if the status lines say that pinentry had neither window nor terminal
# (error ENOTTY: the low 16 bits are 0x8066)
proc gpg::no_window {status} {
    foreach line $status {
        if {[regexp {^\[GNUPG:\] (?:ERROR|FAILURE) \S+ ([0-9]+)} $line -> code]
                && ($code & 0xFFFF) == 0x8066} {
            return 1
        }
    }
    return 0
}

# The terminal KielMail was started from, "" if there is none
proc gpg::terminal {} {
    if {[catch {exec tty <@ stdin} name] || ![string match /dev/* $name]} {
        return ""
    }
    return $name
}

# --- Decrypting ------------------------------------------------------------------------

# Start decrypting. Only the encrypted part goes into a temporary file;
# the plain text comes back through a pipe.
proc gpg::decrypt {file done} {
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
    ask [list --decrypt $data_file] "" [list gpg::decrypted $file $data_file $done]
}

# gpg has decrypted (or not)
proc gpg::decrypted {file data_file done plain status} {
    file delete $data_file
    {*}$done [decrypt_result $status $plain $file]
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
        return [dict create ok 0 plain "" signature "" error [failure $status $words [mc "The mail could not be decrypted. It may be damaged."]]]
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
    set type [mime::feed [list mhdr -h content-type -] $plain]
    if {![regexp -nocase {^\s*multipart/signed\s*;} $type]} {
        return 0
    }
    set protocol [mime::feed [list mhdr -h content-type -p protocol -] $plain]
    return [string equal -nocase [string trim $protocol " \"\r\n"] application/pgp-signature]
}

# Why gpg failed, in words. fallback: the text if nothing better is known.
proc gpg::failure {status words fallback} {
    foreach line $status {
        # ERROR or FAILURE <where> <code>; the low 16 bits are the error
        if {[regexp {^\[GNUPG:\] (?:ERROR|FAILURE) \S+ ([0-9]+)} $line -> code]} {
            switch -- [expr {$code & 0xFFFF}] {
                99 { return [mc "The passphrase prompt was cancelled."] }
                11 { return [mc "The passphrase was wrong."] }
                32870 { return [mc "GnuPG could not ask for the passphrase. Please set up a graphical pinentry program."] }
            }
        }
    }
    if {"INV_SGNR" in $words || "NO_SGNR" in $words} {
        return [mc "The GnuPG key of this account cannot be used for signing."]
    }
    if {"NO_SECKEY" in $words} {
        return [mc "You do not have the secret key for this mail."]
    }
    return $fallback
}

# --- Signing ---------------------------------------------------------------------------

# Sign in the background. data: the part to sign, with CRLF line ends.
# done is called with a dict: ok, signature, micalg, error.
proc gpg::sign {data key done} {
    if {![regexp {^[0-9A-Fa-f]{40,64}$} $key]} {
        after idle [list {*}$done [dict create ok 0 signature "" micalg "" \
            error [mc "The GnuPG key of this account cannot be used for signing."]]]
        return
    }
    ask [list --armor --detach-sign --local-user $key] $data [list gpg::signed $done]
}

# gpg has signed (or not)
proc gpg::signed {done output status} {
    set words {}
    set micalg ""
    foreach line $status {
        if {[regexp {^\[GNUPG:\] (\S+)} $line -> word]} {
            lappend words $word
        }
        # SIG_CREATED <type> <key algorithm> <hash algorithm> ...
        if {[regexp {^\[GNUPG:\] SIG_CREATED D \d+ (\d+) } $line -> hash]} {
            set names {2 sha1 8 sha256 9 sha384 10 sha512 11 sha224}
            if {[dict exists $names $hash]} {
                set micalg pgp-[dict get $names $hash]
            }
        }
    }
    if {$micalg eq "" || ![string match "-----BEGIN PGP SIGNATURE-----*" $output]} {
        {*}$done [dict create ok 0 signature "" micalg "" \
            error [failure $status $words [mc "The mail could not be signed."]]]
        return
    }
    {*}$done [dict create ok 1 signature $output micalg $micalg error ""]
}

# --- Encrypting ------------------------------------------------------------------------

# All public keys as a list of dicts: fingerprint, created, usable (can
# encrypt, is not revoked or expired), addresses (dict address -> confirmed).
# gpg lists all of them and the search happens here, so that no address
# from a mail ever becomes an argument of gpg.
proc gpg::public_keys {} {
    if {[catch {exec gpg --batch --no-tty --disable-dirmngr --with-colons \
            --list-keys 2>/dev/null} output]} {
        return {}
    }
    set keys {}
    set key ""
    foreach line [split $output \n] {
        set f [split $line :]
        switch -- [lindex $f 0] {
            pub {
                if {$key ne ""} {
                    lappend keys $key
                }
                # Capital E: the key as a whole can encrypt
                set usable [expr {[lindex $f 1] ni {r e d i n}
                    && [string first E [lindex $f 11]] >= 0}]
                set key [dict create fingerprint "" created [lindex $f 5] \
                    usable $usable addresses [dict create]]
            }
            fpr {
                if {$key ne "" && [dict get $key fingerprint] eq ""} {
                    dict set key fingerprint [lindex $f 9]
                }
            }
            uid {
                if {$key ne ""} {
                    set addresses [dict get $key addresses]
                    add_address addresses $f
                    dict set key addresses $addresses
                }
            }
        }
    }
    if {$key ne ""} {
        lappend keys $key
    }
    return $keys
}

# Which keys belong to these addresses. Returns a dict:
#   missing   addresses without a usable key
#   keys      dict address -> {fingerprint confirmed}
# With several keys for an address: a confirmed one first, then the newest.
proc gpg::find_keys {addresses} {
    set all [public_keys]
    set missing {}
    set found [dict create]
    foreach address $addresses {
        set wanted [string tolower $address]
        set best ""
        foreach key $all {
            if {![dict get $key usable] || ![dict exists $key addresses $wanted]} {
                continue
            }
            set rank [list [dict get $key addresses $wanted] [dict get $key created]]
            if {$best eq "" || [lindex $rank 0] > [lindex $best 0]
                    || ([lindex $rank 0] == [lindex $best 0]
                        && [lindex $rank 1] > [lindex $best 1])} {
                set best [concat $rank [list [dict get $key fingerprint]]]
            }
        }
        if {$best eq ""} {
            lappend missing $address
        } else {
            dict set found $address [list [lindex $best 2] [lindex $best 0]]
        }
    }
    return [dict create missing $missing keys $found]
}

# 1 if the key with this fingerprint can be used to encrypt
proc gpg::can_encrypt {fingerprint} {
    foreach key [public_keys] {
        if {[string equal -nocase [dict get $key fingerprint] $fingerprint]} {
            return [dict get $key usable]
        }
    }
    return 0
}

# Encrypt in the background. data: with CRLF line ends.
#   recipients  fingerprints, visible in the mail
#   hidden      fingerprints of blind copies: not visible in the mail
#   sign_key    fingerprint to sign with as well, "" = do not sign
# The keys were looked at before (and asked about), hence "always".
proc gpg::encrypt {data recipients hidden sign_key done} {
    set arguments [list --armor --trust-model always --encrypt]
    if {$sign_key ne ""} {
        lappend arguments --sign --local-user $sign_key
    }
    foreach key $recipients {
        lappend arguments --recipient $key
    }
    foreach key $hidden {
        lappend arguments --hidden-recipient $key
    }
    ask $arguments $data [list gpg::encrypted [expr {$sign_key ne ""}] $done]
}

# gpg has encrypted (or not)
proc gpg::encrypted {signing done output status} {
    set words {}
    foreach line $status {
        if {[regexp {^\[GNUPG:\] (\S+)} $line -> word]} {
            lappend words $word
        }
    }
    if {"END_ENCRYPTION" ni $words || ($signing && "SIG_CREATED" ni $words)
            || ![string match "-----BEGIN PGP MESSAGE-----*" $output]} {
        {*}$done [dict create ok 0 data "" \
            error [failure $status $words [mc "The mail could not be encrypted."]]]
        return
    }
    {*}$done [dict create ok 1 data $output error ""]
}

# A fingerprint in groups of four, as GnuPG programs show it
proc gpg::pretty {fingerprint} {
    regsub -all {.{4}} [string toupper $fingerprint] {& } text
    return [string trim $text]
}
