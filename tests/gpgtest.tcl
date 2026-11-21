#!/usr/bin/env tclsh
# KielMail - test of lib/gpg.tcl (checking signatures).
# Runs without a window. Uses throw-away keys in temporary folders, only
# addresses at example.org, and never touches the real GnuPG keys.
# Usage: tclsh tests/gpgtest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set home [file join [pwd] gt[pid]]
file mkdir $home
set env(HOME) $home
foreach module {settings i18n keyring accounts syscheck toolconf mime reply send gpg} {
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

# Rare answers of gpg, without having to build such keys
set fpr ABCDABCDABCDABCDABCDABCDABCDABCDABCDABCD
proc st {args} { return [lmap line $args {string cat "\[GNUPG:\] " $line}] }
set valid "VALIDSIG $fpr 2026-01-01 1 0 4 0 22 10 00 $fpr"
expect "widerrufen" [dict get [gpg::evaluate [st "REVKEYSIG 1 x" $valid] a@example.org a@example.org] state] bad
expect "abgelaufen" [dict get [gpg::evaluate [st "EXPKEYSIG 1 x" $valid TRUST_ULTIMATE] a@example.org a@example.org] state] unconfirmed
expect "keine Antwort" [dict get [gpg::evaluate {} a@example.org a@example.org] state] bad
expect "GOODSIG ohne VALIDSIG" [dict get [gpg::evaluate [st "GOODSIG 1 x" TRUST_ULTIMATE] a@example.org a@example.org] state] bad

foreach dir [list $alice $bob $carol] {
    set ::env(GNUPGHOME) $dir
    catch {exec gpgconf --kill all}
}
file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
