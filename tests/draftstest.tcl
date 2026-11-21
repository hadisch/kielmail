#!/usr/bin/env tclsh
# KielMail - test of lib/drafts.tcl (save, replace, delete).
# Runs without a window. Uses a temporary home folder and only addresses
# at example.org. Sends nothing and does not talk to a server.
# Usage: tclsh tests/draftstest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and mails go there
set home [file join [pwd] draftstest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders message mailops attach outgoing send folderops drafts} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
set ::version test

# Replace the parts of the program that need the window or the network
set ::fetch_busy 0
namespace eval fetch {
    proc busy {id} { return $::fetch_busy }
}
proc drafts::refresh {id} {}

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

# Two accounts with a drafts folder, one without
foreach {name address folders} {
    Privat ich@example.org {INBOX Drafts}
    Verein verein@example.org {INBOX Drafts}
    Leer leer@example.org {INBOX}
} {
    set id [accounts::create $name]
    accounts::put $id address $address
    foreach folder $folders {
        folderops::make_maildir [folders::path $id $folder]
    }
}
lassign [accounts::ids] privat verein leer
syscheck::run                  ;# which tools are installed
toolconf::write_mblaze         ;# settings of mblaze, as in the program

# Fields of a compose window
proc fields {id body args} {
    return [dict merge [dict create id $id to "" cc "" bcc "" subject "" \
        body $body attachments {} in_reply_to "" references ""] $args]
}

# All files in the drafts folder of an account
proc files {id} {
    set dir [folders::path $id Drafts]
    return [concat [glob -nocomplain -types f -directory $dir/cur *] \
        [glob -nocomplain -types f -directory $dir/new *]]
}

# --- Save: all fields are in the mail ---
set r [drafts::store [fields $privat "Hallo Jürgen\n\n-- \nDieter" \
    to {"Müller, Eva" <eva@example.org>} cc c@example.org bcc geheim@example.org \
    subject "Prüfung" in_reply_to <a@example.org> \
    references "<z@example.org> <a@example.org>"] ""]
set file [lindex [files $privat] 0]
expect "one file"         [llength [files $privat]] 1
expect "flags D and S"    [string match *:2,DS $file] 1
expect "in cur/"          [file tail [file dirname $file]] cur
expect "reference finds it" [drafts::find $r] [list $file]
set header [message::header $file]
expect "To"               [dict get $header to] {Müller, Eva <eva@example.org>}
expect "Cc"               [dict get $header cc] c@example.org
expect "Subject"          [dict get $header subject] "Prüfung"
expect "Bcc stays"        [string trim [exec mhdr -h bcc $file]] geheim@example.org
expect "In-Reply-To"      [string trim [exec mhdr -h in-reply-to $file]] <a@example.org>
expect "References"       [string trim [exec mhdr -h references $file]] "<z@example.org> <a@example.org>"
expect "text"             [message::body $file] "Hallo Jürgen\n\n-- \nDieter"

# --- Save again after mbsync renamed the file ---
set renamed [string map {:2,DS ,U=7:2,DS} $file]
file rename $file $renamed
expect "found after rename" [drafts::find $r] [list $renamed]
set r [drafts::store [fields $privat "Zweite Fassung" to a@example.org] $r]
expect "replaced, one file" [llength [files $privat]] 1
expect "new text"         [message::body [lindex [files $privat] 0]] "Zweite Fassung"

# --- A similar name is another mail ---
lassign $r rid rfolder rbase
set other [file join [folders::path $privat Drafts] cur "${rbase}1:2,DS"]
close [open $other w]
expect "similar name not found" [llength [drafts::find $r]] 1
file delete $other

# --- Without recipients and subject ---
set empty [drafts::store [fields $privat "Nur Text"] $r]
expect "draft without recipients" [llength [drafts::find $empty]] 1
set r $empty

# --- Failures keep the old draft ---
expect "no drafts folder" [catch {drafts::store [fields $leer Text] ""} err] 1
expect "its message"      $err "Dieses Konto hat keinen Entwürfe-Ordner."
expect "attachment missing" [catch {drafts::store [fields $privat Neu \
    attachments [list $home/fehlt.pdf]] $r}] 1
expect "old draft still there" [message::body [lindex [drafts::find $r] 0]] "Nur Text"

# --- With an attachment ---
set path [file join $home plan.txt]
set fd [open $path w]
puts -nonewline $fd "Inhalt"
close $fd
set r [drafts::store [fields $privat Text attachments [list $path]] $r]
set parts [message::attachments [lindex [drafts::find $r] 0]]
expect "attachment in the draft" [dict get [lindex $parts 0] name] plan.txt

# --- Other account in "From": moves to its folder ---
set r [drafts::store [fields $verein "Vom Verein"] $r]
expect "gone from the old account" [llength [files $privat]] 0
expect "in the new account" [llength [files $verein]] 1

# --- Delete waits for a running fetch ---
set ::fetch_busy 1
drafts::remove $r
expect "still there during a fetch" [llength [files $verein]] 1
set ::fetch_busy 0
after 700 {set ::done 1}
vwait ::done
expect "deleted after the fetch" [llength [files $verein]] 0

# Clean up and report
file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
