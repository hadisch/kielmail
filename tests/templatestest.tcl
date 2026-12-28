#!/usr/bin/env tclsh
# KielMail - test of lib/templates.tcl (saving templates).
# Runs without a window. Uses a temporary home folder and only addresses
# at example.org. Sends nothing and does not talk to a server.
# Usage: tclsh tests/templatestest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and mails go there
set home [file join [pwd] templatestest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders message threads gpg cardview attach outgoing reply send folderops drafts templates} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
set ::version test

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

# One account with a templates folder, one without
foreach {name address folders} {
    Privat ich@example.org {INBOX Drafts Vorlagen}
    Leer leer@example.org {INBOX Drafts}
} {
    set id [accounts::create $name]
    accounts::put $id address $address
    foreach folder $folders {
        folderops::make_maildir [folders::path $id $folder]
    }
}
lassign [accounts::ids] privat leer
accounts::set_signature $privat "Dieter\nKiel"
syscheck::run                  ;# which tools are installed
toolconf::write_mblaze         ;# settings of mblaze, as in the program

# Fields of a compose window
proc fields {id body args} {
    return [dict merge [dict create id $id to "" cc "" bcc "" subject "" \
        body $body attachments {} in_reply_to "" references ""] $args]
}

# All files of a folder of the account
proc files {id folder} {
    return [glob -nocomplain -types f -directory [folders::path $id $folder]/cur *]
}

expect "has the folder"    [templates::has_folder $privat] 1
expect "has no folder"     [templates::has_folder $leer] 0

# --- All fields, own signature removed, no conversation ---
set path [file join $home plan.txt]
set fd [open $path w]
puts -nonewline $fd "Inhalt"
close $fd
expect "folder" [templates::store [fields $privat "Bestellung Müller\n\n-- \nDieter\nKiel" \
    to {"Müller, Eva" <eva@example.org>} cc c@example.org bcc geheim@example.org \
    subject "Munitionsbestellung" in_reply_to <a@example.org> \
    references "<z@example.org> <a@example.org>" attachments [list $path]]] Vorlagen
set file [lindex [files $privat Vorlagen] 0]
set header [message::header $file]
expect "one file"       [llength [files $privat Vorlagen]] 1
expect "flag S, no D"   [string match *:2,S $file] 1
expect "To"             [dict get $header to] {Müller, Eva <eva@example.org>}
expect "Cc"             [dict get $header cc] c@example.org
expect "Bcc"            [string trim [exec mhdr -h bcc $file]] geheim@example.org
expect "Subject"        [dict get $header subject] Munitionsbestellung
expect "no In-Reply-To" [catch {exec mhdr -h in-reply-to $file}] 1
expect "no References"  [catch {exec mhdr -h references $file}] 1
expect "text without signature" [message::own_text $file] "Bestellung Müller"
expect "attachment" [dict get [lindex [message::attachments $file] 0] name] plan.txt

# --- Saving again makes a second template ---
templates::store [fields $privat "Zweite Vorlage"]
expect "second template" [llength [files $privat Vorlagen]] 2

# --- Signature rules ---
expect "own signature" [templates::without_signature $privat "a\n\n-- \nDieter\nKiel"] "a\n"
expect "other signature stays" [templates::without_signature $privat "a\n\n-- \nVorstand"] \
    "a\n\n-- \nVorstand"
expect "changed signature stays" [templates::without_signature $privat "a\n-- \nDieter\nHamburg"] \
    "a\n-- \nDieter\nHamburg"
expect "signature in the middle" [templates::without_signature $privat "a\n-- \nDieter\nKiel\n\n> Zitat"] \
    "a\n\n> Zitat"
expect "own signature that begins like the account's stays (VM6)" \
    [templates::without_signature $privat "a\n\n-- \nDieter\nKieler Yachtclub"] \
    "a\n\n-- \nDieter\nKieler Yachtclub"
expect "  the right one before it is found" \
    [templates::without_signature $privat "a\n-- \nDieter\nKiel\n\n-- \nDieter\nKieler Yachtclub"] \
    "a\n\n-- \nDieter\nKieler Yachtclub"
expect "account without signature" [templates::without_signature $leer "a\n-- \nDieter"] "a\n-- \nDieter"

# --- Failures ---
expect "no templates folder" [catch {templates::store [fields $leer Text]} err] 1
expect "its message" $err "Dieses Konto hat keinen Vorlagen-Ordner."
set before [llength [files $privat Vorlagen]]
expect "missing attachment" [catch {templates::store [fields $privat Text \
    attachments [list $home/fehlt.pdf]]}] 1
expect "nothing written" [llength [files $privat Vorlagen]] $before

# --- New mail from a template ---
set f [templates::fields $file $privat]
expect "new: To"       [dict get $f to] {"Müller, Eva" <eva@example.org>}
expect "new: Cc"       [dict get $f cc] c@example.org
expect "new: Bcc"      [dict get $f bcc] geheim@example.org
expect "new: Subject"  [dict get $f subject] Munitionsbestellung
expect "new: text"     [dict get $f body] "Bestellung Müller"
expect "new: no thread" [dict exists $f in_reply_to] 0
expect "new: not a draft" [dict exists $f draft] 0
expect "new: adds the signature" [dict exists $f own_signature] 0

# A template with its own signature keeps it, no second one is added
foreach old [files $privat Vorlagen] { file delete $old }
templates::store [fields $privat "Text\n\n-- \nVorstand"]
set own [lindex [files $privat Vorlagen] 0]
set f [templates::fields $own $privat]
expect "own signature kept" [dict get $f body] "Text\n\n-- \nVorstand"
expect "own signature noticed" [dict exists $f own_signature] 1

# Reading does not change the template
set fd [open $own rb]; set before_bytes [read $fd]; close $fd
templates::fields $own $privat
set fd [open $own rb]; set after_bytes [read $fd]; close $fd
expect "template unchanged" [expr {$before_bytes eq $after_bytes}] 1

# Clean up and report
file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
