#!/usr/bin/env tclsh
# KielMail - test of lib/gpg.tcl (checking signatures).
# Runs without a window. Uses throw-away keys in temporary folders, only
# addresses at example.org, and never touches the real GnuPG keys.
# Usage: tclsh tests/gpgtest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set home [file join [pwd] gt[pid]]
file mkdir $home
set env(HOME) $home
foreach module {settings i18n keyring accounts syscheck toolconf mime reply send message gpg} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
syscheck::run
if {![syscheck::have gpg]} {
    puts "gpg ist nicht installiert, Test übersprungen"
    file delete -force $home
    exit 0
}

set failed 0
# Compare a result with the expected value and print the outcome
proc expect {what result expected} {
    if {$result eq $expected} {
        puts "ok      $what"
    } else {
        puts "FEHLER  $what:\n  bekommen: \"$result\"\n  erwartet: \"$expected\""
        incr ::failed
    }
}

# Fingerprint of the first secret key in the current GnuPG folder
proc first_fingerprint {} {
    set output [exec gpg --batch --with-colons --list-secret-keys 2>/dev/null]
    return [lindex [split [lsearch -inline -regexp [split $output \n] {^fpr}] :] 9]
}

# A key in its own GnuPG folder. Returns the folder.
proc make_key {name address} {
    set dir [file join $::home $name]
    file mkdir $dir
    file attributes $dir -permissions 0700
    set ::env(GNUPGHOME) $dir
    exec gpg --batch --quiet --passphrase "" --quick-generate-key \
        "$name <$address>" ed25519 sign never 2>/dev/null
    return $dir
}
set alice [make_key alice alice@example.org]
# Alice can also receive encrypted mail
set alice_fpr [first_fingerprint]
exec gpg --batch --quiet --passphrase "" --quick-add-key $alice_fpr cv25519 encrypt never 2>/dev/null
set bob   [make_key bob bob@example.org]
set carol [make_key carol carol@example.org]
# Alice knows Bob's key, but has not confirmed it; Carol's she does not have
set ::env(GNUPGHOME) $bob
set public [exec gpg --batch --armor --export bob@example.org 2>/dev/null]
set ::env(GNUPGHOME) $alice
exec gpg --batch --quiet --import << $public 2>/dev/null

# Sign the part with the key in this folder; returns the armored signature
proc sign {dir part} {
    set ::env(GNUPGHOME) $dir
    set in [file join $::home in]
    set fd [open $in wb]
    puts -nonewline $fd $part
    close $fd
    set out [file join $::home out]
    file delete $out
    exec gpg --batch --armor --detach-sign --output $out $in 2>/dev/null
    set fd [open $out rb]
    set sig [read $fd]
    close $fd
    set ::env(GNUPGHOME) $::alice
    return $sig
}

# The text of a signed mail. part: with LF. after: added behind the signature.
proc mail {from part signature {after ""} {sig_head ""}} {
    if {$sig_head eq ""} {
        set sig_head "Content-Type: application/pgp-signature; name=\"signature.asc\""
    }
    append text "From: $from\nTo: d@example.org\nSubject: Test\n"
    append text "MIME-Version: 1.0\nContent-Type: multipart/signed; micalg=pgp-sha512;\n"
    append text " protocol=\"application/pgp-signature\"; boundary=\"GRENZE\"\n\n"
    append text "Vorspann\n--GRENZE\n$part\n--GRENZE\n$sig_head\n\n$signature\n$after--GRENZE--\n"
    return $text
}
proc write {text {name m}} {
    set file [file join $::home $name]
    set fd [open $file wb]
    puts -nonewline $fd $text
    close $fd
    return $file
}
proc state {text} {
    return [dict get [gpg::verify [write $text]] state]
}

# Line ends and spaces at the end of a line as in real mails
set part "Content-Type: text/plain; charset=UTF-8\n\nHallo Welt  \n-- \nAlice"
set canonical [string map {\n \r\n} $part]
set good [sign $alice $canonical]

set file [write [mail "Alice <alice@example.org>" $part $good]]
expect "erkannt als signiert" [gpg::is_signed $file] 1
set result [gpg::verify $file]
expect "gültig" [dict get $result state] good
expect "Fingerabdruck" [string length [dict get $result fingerprint]] 40
expect "mit CRLF in der Datei" [state [string map {\n \r\n} [mail "Alice <alice@example.org>" $part $good]]] good
expect "Groß/Klein der Adresse" [state [mail "Alice <ALICE@example.org>" $part $good]] good
expect "Signatur in Base64" [state [mail "alice@example.org" $part \
    [binary encode base64 $good] "" \
    "Content-Type: application/pgp-signature\nContent-Transfer-Encoding: base64"]] good

expect "Text verändert" [state [mail "alice@example.org" [string map {Welt Geld} $part] $good]] bad
expect "Leerzeichen am Zeilenende entfernt" [state [mail "alice@example.org" [string map {"Welt  " Welt} $part] $good]] bad
expect "fremder Absender" [state [mail "Mallory <mallory@example.org>" $part $good]] unconfirmed
expect "zwei Absender" [state [mail "alice@example.org, b@example.org" $part $good]] unconfirmed
expect "Schlüssel nicht bestätigt" [state [mail "bob@example.org" $part [sign $bob $canonical]]] unconfirmed
expect "Schlüssel fehlt" [state [mail "carol@example.org" $part [sign $carol $canonical]]] nokey

# A third, unsigned part must never appear under a valid signature
expect "dritter, unsignierter Teil" [state [mail "alice@example.org" $part $good \
    "--GRENZE\nContent-Type: text/plain\n\nUeberweise Geld!\n"]] bad
set after_end "[mail alice@example.org $part $good]--GRENZE\nContent-Type: text/plain\n\nNachgeschoben\n--GRENZE--\n"
expect "Teil hinter dem Ende" [state $after_end] bad
expect "zweiter Teil ist keine Signatur" [state [mail "alice@example.org" $part $good "" "Content-Type: text/plain"]] bad
expect "Müll als Signatur" [state [mail "alice@example.org" $part "kaputt"]] bad

set plain [write "From: a@example.org\nContent-Type: text/plain\n\nText\n"]
expect "normale Mail ist nicht signiert" [gpg::is_signed $plain] 0
set smime [write "From: a@example.org\nContent-Type: multipart/signed; protocol=\"application/pkcs7-signature\"; boundary=x\n\n--x--\n"]
expect "S/MIME wird nicht geprüft" [gpg::is_signed $smime] 0

# --- Only a confirmed address counts, not the whole key ---
# Alice confirms Mia's key. Afterwards Mia writes the address of someone
# else into it, and Alice gets the new version of the key.
proc give_alice {dir address} {
    set ::env(GNUPGHOME) $dir
    set public [exec gpg --batch --armor --export $address 2>/dev/null]
    set ::env(GNUPGHOME) $::alice
    exec gpg --batch --quiet --import << $public 2>/dev/null
}
set mia [make_key mia mia@example.org]
set mia_fpr [first_fingerprint]
give_alice $mia mia@example.org
exec gpg --batch --quiet --yes --quick-lsign-key $mia_fpr 2>/dev/null
set by_mia [sign $mia $canonical]
expect "bestätigter Kontakt" [state [mail "mia@example.org" $part $by_mia]] good
set env(GNUPGHOME) $mia
foreach uid {"Bank <bank@example.org>" "Mia neu <mia@example.org>"} {
    exec gpg --batch --quiet --passphrase "" --quick-add-uid $mia_fpr $uid 2>/dev/null
}
give_alice $mia mia@example.org
set by_mia [sign $mia $canonical]
set result [gpg::verify [write [mail "Bank <bank@example.org>" $part $by_mia]]]
expect "fremde Adresse selbst eingetragen" [dict get $result state] unconfirmed
expect "  Grund" [dict get $result reason] \
    "Der Schlüssel ist bestätigt, aber nicht für die Adresse des Absenders."
# One confirmed entry with the address is enough, whatever the order
expect "  eigene Adresse weiter gültig" [state [mail "mia@example.org" $part $by_mia]] good
foreach key [gpg::public_keys] {
    if {[dict get $key fingerprint] eq $mia_fpr} {
        expect "  beim Verschlüsseln" [list [dict get $key addresses mia@example.org] \
            [dict get $key addresses bank@example.org]] {1 0}
    }
}

# Rare answers of gpg, without having to build such keys
set fpr ABCDABCDABCDABCDABCDABCDABCDABCDABCDABCD
proc st {args} { return [lmap line $args {string cat "\[GNUPG:\] " $line}] }
set valid "VALIDSIG $fpr 2026-01-01 1 0 4 0 22 10 00 $fpr"
expect "widerrufen" [dict get [gpg::evaluate [st "REVKEYSIG 1 x" $valid] a@example.org {a@example.org 1}] state] bad
expect "abgelaufen" [dict get [gpg::evaluate [st "EXPKEYSIG 1 x" $valid TRUST_ULTIMATE] a@example.org {a@example.org 1}] state] unconfirmed
expect "keine Antwort" [dict get [gpg::evaluate {} a@example.org {a@example.org 1}] state] bad
expect "GOODSIG ohne VALIDSIG" [dict get [gpg::evaluate [st "GOODSIG 1 x" TRUST_ULTIMATE] a@example.org {a@example.org 1}] state] bad

# --- Several signatures in one mail ---
# Each one is judged alone. Otherwise the confirmed key of one signature
# and the address of another would together look like a valid signature.
proc dearmor {signature} {
    set in [file join $::home armored]
    set fd [open $in wb]
    puts -nonewline $fd $signature
    close $fd
    set out [file join $::home binary]
    file delete $out
    exec gpg --batch --output $out --dearmor $in 2>/dev/null
    set fd [open $out rb]
    set bytes [read $fd]
    close $fd
    return $bytes
}
# The signatures one after the other in one part, as base64
proc several {args} {
    set bytes ""
    foreach signature $args {
        append bytes [dearmor $signature]
    }
    return [binary encode base64 -maxlen 76 $bytes]
}
set base64_head "Content-Type: application/pgp-signature\nContent-Transfer-Encoding: base64"
proc state_several {from args} {
    return [state [mail $from $::part [several {*}$args] "" $::base64_head]]
}
set by_bob [sign $bob $canonical]
set by_carol [sign $carol $canonical]
set other [sign $alice "Content-Type: text/plain\r\n\r\nEtwas anderes"]
expect "Alice + unbestätigter Bob, From: Bob" [state_several bob@example.org $good $by_bob] unconfirmed
expect "Bob + Alice, From: Bob" [state_several bob@example.org $by_bob $good] unconfirmed
expect "Alice + Bob, From: Alice" [state_several alice@example.org $good $by_bob] good
expect "Bob + Alice, From: Alice" [state_several alice@example.org $by_bob $good] good
expect "Alice + fehlender Schlüssel, From: Alice" [state_several alice@example.org $by_carol $good] good
expect "Alice + fehlender Schlüssel, From: Carol" [state_several carol@example.org $good $by_carol] unconfirmed
expect "eine Signatur passt nicht zum Text" [state_several alice@example.org $good $other] bad
expect "  andere Reihenfolge" [state_several alice@example.org $other $good] bad
# The fingerprint shown belongs to the signature that counts
set result [gpg::verify [write [mail alice@example.org $part [several $good $by_bob] "" $base64_head]]]
expect "Fingerabdruck der gültigen Signatur" [dict get $result fingerprint] $alice_fpr
# Status lines of two signatures without NEWSIG between them: never "good"
set fpr2 1234123412341234123412341234123412341234
expect "zwei Signaturen ohne Trennung" [dict get [gpg::evaluate [st \
    "GOODSIG 1 a" $valid TRUST_ULTIMATE "GOODSIG 2 b" "VALIDSIG $fpr2 2026-01-01 1 0 4 0 22 10 00 $fpr2" TRUST_UNDEFINED] \
    b@example.org {b@example.org 1}] state] bad

# --- Decrypting ---

# Encrypt for Alice. options: e.g. --sign. Returns armored text.
proc encrypt {text {options {}}} {
    set in [file join $::home in]
    set fd [open $in wb]
    puts -nonewline $fd $text
    close $fd
    set out [file join $::home out]
    file delete $out
    exec gpg --batch --armor --trust-model always {*}$options \
        --recipient alice@example.org --encrypt --output $out $in 2>/dev/null
    set fd [open $out rb]
    set data [read $fd]
    close $fd
    return $data
}
# An encrypted mail. after: added behind the encrypted part.
proc encrypted_mail {from data {after ""}} {
    append text "From: $from\nTo: alice@example.org\nSubject: Geheim\nMIME-Version: 1.0\n"
    append text "Content-Type: multipart/encrypted;\n protocol=\"application/pgp-encrypted\"; boundary=\"E\"\n\n"
    append text "--E\nContent-Type: application/pgp-encrypted\n\nVersion: 1\n"
    append text "--E\nContent-Type: application/octet-stream; name=\"encrypted.asc\"\n\n$data\n$after--E--\n"
    return $text
}
# Decrypt and wait for the result
proc decrypt {text} {
    set file [write $text]
    gpg::decrypt $file {set ::answer}
    after 20000 {set ::answer timeout}
    vwait ::answer
    foreach id [after info] {
        after cancel $id
    }
    return $::answer
}
proc signature_state {result} {
    set signature [dict get $result signature]
    return [expr {$signature eq "" ? "keine" : [dict get $signature state]}]
}

set inner "Content-Type: text/plain; charset=UTF-8\nContent-Transfer-Encoding: 8bit\n\nGeheimer Text mit Umlaut: Grüße\n"
set inner_bytes [encoding convertto utf-8 $inner]
set file [write [encrypted_mail "Alice <alice@example.org>" [encrypt $inner_bytes]]]
expect "erkannt als verschlüsselt" [gpg::is_encrypted $file] 1
expect "signierte Mail ist nicht verschlüsselt" [gpg::is_encrypted [write [mail alice@example.org $part $good]]] 0
set result [decrypt [encrypted_mail "Alice <alice@example.org>" [encrypt $inner_bytes]]]
expect "entschlüsselt" [dict get $result ok] 1
expect "Text mit Umlaut" [message::plain_body [dict get $result plain]] "Geheimer Text mit Umlaut: Grüße"
expect "ohne Signatur" [signature_state $result] keine

set with_file "Content-Type: multipart/mixed; boundary=\"I\"\n\n--I\nContent-Type: text/plain\n\nText\n--I\nContent-Type: application/pdf; name=\"plan.pdf\"\nContent-Disposition: attachment; filename=\"plan.pdf\"\nContent-Transfer-Encoding: base64\n\nSGFsbG8gUERG\n--I--\n"
set result [decrypt [encrypted_mail alice@example.org [encrypt $with_file]]]
set attachments [message::plain_attachments [dict get $result plain]]
expect "Anhang erkannt" [dict get [lindex $attachments 0] name] plan.pdf
expect "Anhang entschlüsselt" [mime::feed [list mshow -O - [dict get [lindex $attachments 0] part]] [dict get $result plain]] "Hallo PDF"

# HTML source in the text part, and the real HTML part (DESIGN.md, section 5)
toolconf::write_mblaze         ;# filter for HTML, as in the program
set source "Content-Type: multipart/alternative; boundary=\"I\"\n\n--I\nContent-Type: text/plain; charset=UTF-8\n\n<!DOCTYPE html>\n<html><p>QUELLE</p></html>\n--I\nContent-Type: text/html; charset=UTF-8\n\n<!DOCTYPE html>\n<html><p>Schöne Grüße</p></html>\n--I--\n"
set result [decrypt [encrypted_mail alice@example.org [encrypt [encoding convertto utf-8 $source]]]]
set plain [dict get $result plain]
set shown [expr {[syscheck::have w3m] ? "Schöne Grüße" : ""}]
expect "HTML-Quellcode im Textteil: Karte" [message::plain_body $plain] $shown
expect "  Antwort" [message::own_text "" 0 $plain] $shown

# The same with normal text around the HTML source. Without w3m the text stays.
set text "Guten Tag,\n<table><tr><td>Tarif</td></tr></table>\nTschüss"
set source "Content-Type: multipart/alternative; boundary=\"I\"\n\n--I\nContent-Type: text/plain; charset=UTF-8\n\n$text\n--I\nContent-Type: text/html; charset=UTF-8\n\n<p>Schöne Grüße</p>\n--I--\n"
set result [decrypt [encrypted_mail alice@example.org [encrypt [encoding convertto utf-8 $source]]]]
set plain [dict get $result plain]
set shown [expr {[syscheck::have w3m] ? "Schöne Grüße" : $text}]
expect "HTML-Quellcode mitten im Text: Karte" [message::plain_body $plain] $shown
expect "  Antwort" [message::own_text "" 0 $plain] $shown

set result [decrypt [encrypted_mail "Alice <alice@example.org>" [encrypt $inner_bytes --sign]]]
expect "signiert und verschlüsselt" [signature_state $result] good
set result [decrypt [encrypted_mail "Mallory <mallory@example.org>" [encrypt $inner_bytes --sign]]]
expect "signiert, fremder Absender" [signature_state $result] unconfirmed

# Signed by two keys and encrypted in one step
set ::env(GNUPGHOME) $bob
set bob_secret [exec gpg --batch --armor --export-secret-keys bob@example.org 2>/dev/null]
set both [file join $home beide]
file copy $alice $both
set ::env(GNUPGHOME) $both
exec gpg --batch --quiet --import << $bob_secret 2>/dev/null
set by_both [encrypt $inner_bytes {--sign --local-user alice@example.org --local-user bob@example.org}]
set ::env(GNUPGHOME) $alice
set result [decrypt [encrypted_mail "Bob <bob@example.org>" $by_both]]
expect "zweifach signiert, From: Bob" [signature_state $result] unconfirmed
set result [decrypt [encrypted_mail "Alice <alice@example.org>" $by_both]]
expect "zweifach signiert, From: Alice" [signature_state $result] good

# A signed mail inside the encrypted one
set signed_inner "Content-Type: multipart/signed; protocol=\"application/pgp-signature\"; boundary=\"S\"\n\n--S\n$part\n--S\nContent-Type: application/pgp-signature\n\n$good\n--S--\n"
set result [decrypt [encrypted_mail "Alice <alice@example.org>" [encrypt $signed_inner]]]
expect "innere Signatur gültig" [signature_state $result] good
set forged [string map {Welt Geld} $signed_inner]
set result [decrypt [encrypted_mail "Alice <alice@example.org>" [encrypt $forged]]]
expect "innere Signatur verfälscht" [signature_state $result] bad

# Not for us, damaged, or not built correctly: no text at all
set ::env(GNUPGHOME) $bob
set pub_alice ""
set ::env(GNUPGHOME) $alice
set pub_alice [exec gpg --batch --armor --export alice@example.org 2>/dev/null]
set ::env(GNUPGHOME) $carol
exec gpg --batch --quiet --import << $pub_alice 2>/dev/null
set for_alice [encrypt $inner_bytes]
exec gpg --batch --quiet --passphrase "" --quick-add-key [first_fingerprint] cv25519 encrypt never 2>/dev/null
set result [decrypt [encrypted_mail alice@example.org $for_alice]]
expect "kein geheimer Schlüssel: kein Text" [list [dict get $result ok] [dict get $result plain]] {0 {}}
expect "Grund genannt" [dict get $result error] "Du hast den geheimen Schlüssel für diese Mail nicht."
set ::env(GNUPGHOME) $alice

set armored [encrypt [string repeat "Langer geheimer Text.\n" 200]]
set lines [split $armored \n]
set middle [expr {[llength $lines] / 2}]
set line [lindex $lines $middle]
set flipped [expr {[string index $line 10] eq "A" ? "B" : "A"}]
lset lines $middle [string replace $line 10 10 $flipped]
set result [decrypt [encrypted_mail alice@example.org [join $lines \n]]]
expect "beschädigt: kein Text" [list [dict get $result ok] [dict get $result plain]] {0 {}}
set result [decrypt [encrypted_mail alice@example.org [encrypt $inner_bytes] "--E\nContent-Type: text/plain\n\nUntergeschoben\n"]]
expect "dritter Teil: kein Text" [list [dict get $result ok] [dict get $result plain]] {0 {}}

# --- Finding keys for encrypting ---
set found [gpg::find_keys {alice@example.org ALICE@example.org bob@example.org niemand@example.org}]
expect "fehlende Schlüssel" [dict get $found missing] {bob@example.org niemand@example.org}
expect "bestätigter Schlüssel" [lindex [dict get [dict get $found keys] alice@example.org] 1] 1
expect "Groß/Klein der Adresse" [lindex [dict get [dict get $found keys] ALICE@example.org] 0] $alice_fpr
expect "eigener Schlüssel kann verschlüsseln" [gpg::can_encrypt $alice_fpr] 1
expect "unbekannter Schlüssel nicht" [gpg::can_encrypt ABCDABCDABCDABCDABCDABCDABCDABCDABCDABCD] 0

# --- Large mails (attachments) ---
# gpg already writes while it still reads. KielMail has to read and write
# in turns, otherwise both wait for each other for ever. Random bytes,
# because gpg would compress a repeated text to almost nothing.
set fd [open /dev/urandom rb]
set big "Content-Type: application/octet-stream\r\nContent-Transfer-Encoding: base64\r\n\r\n[binary encode base64 -maxlen 76 -wrapchar \r\n [read $fd 2000000]]\r\n"
close $fd
# Start a command of gpg.tcl and wait for its result. A timer counts
# meanwhile: 0 would mean that the window was frozen.
proc tick {} {
    incr ::ticks
    set ::timer [after 10 tick]
}
proc wait_for {args} {
    set ::ticks 0
    tick
    set guard [after 60000 {set ::answer {ok timeout}}]
    {*}$args {set ::answer}
    vwait ::answer
    after cancel $guard
    after cancel $::timer
    return $::answer
}
set result [wait_for gpg::encrypt $big [list $alice_fpr] {} ""]
expect "große Mail verschlüsselt" [dict get $result ok] 1
expect "  Fenster bleibt bedienbar" [expr {$ticks > 1}] 1
set result [decrypt [encrypted_mail alice@example.org [dict get $result data]]]
expect "  wieder entschlüsselt, vollständig" \
    [expr {[dict get $result plain] eq [string map {\r\n \n} $big] || [dict get $result plain] eq $big}] 1
set result [wait_for gpg::encrypt $big [list $alice_fpr] {} $alice_fpr]
expect "große Mail signiert und verschlüsselt" [dict get $result ok] 1
set result [wait_for gpg::sign $big $alice_fpr]
expect "große Mail signiert" [dict get $result ok] 1
# gpg ends at once, long before it has read everything
set result [wait_for gpg::encrypt $big [list [string repeat 0 40]] {} ""]
expect "unbekannter Schlüssel: Fehler statt Hänger" [dict get $result ok] 0

foreach dir [list $alice $bob $carol $mia $both] {
    set ::env(GNUPGHOME) $dir
    catch {exec gpgconf --kill all}
}
file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
