#!/usr/bin/env tclsh
# KielMail - test of the signature badges in lib/cardview.tcl: another
# conversation is chosen while a signature is still being checked. The late
# result must not appear at a mail of the new conversation.
# Needs a display (e.g. Xvfb). Uses a temporary home folder; gpg is replaced.
# Usage: tclsh tests/badgetest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set home [file join [pwd] badgetest-home-[pid]]
file mkdir $home
set env(HOME) $home
package require Tk 8.6

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n theme syscheck tooltip keyring accounts toolconf mime folders threads message mailops convops browser attach outgoing reply forward drafts send gpg links mailfind cardview} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
theme::init [file join $root images]
theme::apply light
font create boldfont -weight bold
font create mailfont -family Courier -size 11
syscheck::run
# Replace the parts of the program that this test does not need
namespace eval convlist {
    variable id ""
    proc date {time} { return "heute" }
    proc fit {text font width} { return $text }
}
proc cardview::mark_read {args} {}
frame .right
text .right.t
pack .right.t
pack .right
update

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
proc bgerror {text} { expect "kein Hintergrundfehler" $text "" }

# Two conversations with one signed mail each
file mkdir $home/cur
proc conversation {name} {
    set file $::home/cur/$name:2,S
    set fd [open $file w]
    puts $fd "From: $name@example.org\nSubject: $name\nMIME-Version: 1.0"
    puts $fd "Content-Type: multipart/signed; protocol=\"application/pgp-signature\"; boundary=\"G\"\n"
    puts $fd "--G\nContent-Type: text/plain\n\nHallo\n--G\nContent-Type: application/pgp-signature\n\nx\n--G--"
    close $fd
    return [dict create files [list $file] here [list $file] subject $name]
}
set good [conversation gut]
set bad [conversation falsch]

# The stand-in for gpg: "gut" is valid, "falsch" is not. The first check
# waits like the real one, and in this time ::meanwhile is done.
proc gpg::verify {file} {
    set state [expr {[string match */gut:* $file] ? "good" : "bad"}]
    incr ::calls
    set script $::meanwhile
    set ::meanwhile ""
    after 1 {set ::go 1}
    vwait ::go
    uplevel #0 $script
    return [dict create state $state reason "" fingerprint ""]
}
# Show a conversation, wait for all checks, return the badges on the card
proc badges {conversation meanwhile} {
    set ::meanwhile $meanwhile
    set ::calls 0
    cardview::show "" "" ""
    cardview::show $conversation x INBOX
    after 300 {set ::finished 1}
    vwait ::finished
    set result {}
    foreach {first last} [.right.t tag ranges gpgbadge] {
        lappend result [string trim [.right.t get $first $last]]
    }
    return $result
}

expect "gültig" [badges $good ""] {{Signatur gültig}}
expect "ungültig" [badges $bad ""] {{Signatur ungültig}}
# The new conversation is drawn, but its own check has not started yet
expect "Wechsel während der Prüfung" \
    [badges $good {cardview::show $bad x INBOX}] {{Signatur ungültig}}
expect "  beide geprüft" $calls 2
expect "  spätes Ergebnis nicht gemerkt" [array names cardview::verdict] falsch
expect "umgekehrt" [badges $bad {cardview::show $good x INBOX}] {{Signatur gültig}}
# The new check is finished before the old one: nothing would correct it later
expect "neue Prüfung zuerst fertig" [badges $bad {
    cardview::show $good x INBOX
    after 100 {set go2 1}
    vwait go2
}] {{Signatur gültig}}
expect "nichts mehr ausgewählt" [badges $good {cardview::show "" "" ""}] {}
expect "nur neu gezeichnet" [badges $good {cardview::redraw}] {{Signatur gültig}}

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
