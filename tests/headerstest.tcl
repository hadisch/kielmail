#!/usr/bin/env tclsh
# KielMail - test of the own header lines of an account (DESIGN.md, section 13).
# Runs without a window. Uses a temporary home folder and only addresses
# at example.org. Sends nothing and does not talk to a server.
# Usage: tclsh tests/headerstest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and header files go there
set home [file join [pwd] headerstest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders message threads gpg cardview attach outgoing reply send} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] en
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

set key "X-PGP-Key: https://keys.openpgp.org/vks/v1/by-fingerprint/5D8F42B08A967DDA3E348A74F37A627F44DE7A38"

# --- Check of the text in the dialog ---
expect "valid line"           [accounts::check_headers $key] {}
expect "blank lines skipped"  [accounts::check_headers "\n$key\n\n  \nOpenPGP: url=x\n"] {}
expect "no colon"             [llength [accounts::check_headers "X-Foo bar"]] 1
expect "space in name"        [llength [accounts::check_headers "X Foo: bar"]] 1
expect "empty value"          [llength [accounts::check_headers "X-Foo:   "]] 1
expect "reserved From"        [llength [accounts::check_headers "from: a@b.de"]] 1
expect "reserved Content-*"   [llength [accounts::check_headers "Content-Type: text/html"]] 1
expect "reserved Message-ID"  [llength [accounts::check_headers "MESSAGE-ID: <x@y>"]] 1
expect "line number"          [string match "Header line 3:*" \
    [lindex [accounts::check_headers "X-A: 1\n\nBcc: x@y.de"] 0]] 1
expect "too long"             [llength [accounts::check_headers "X-A: [string repeat a 900]"]] 1

# --- Save and load ---
set id [accounts::create Privat]
accounts::put $id address ich@example.org
accounts::put $id sender_name "Dieter"
expect "no file yet"          [accounts::headers $id] ""
# A wrong line (by hand in the file) is left out when building the mail
accounts::set_headers $id "$key\nOrganization: Kieler Fördeverein\nSubject: kaputt\n"
expect "text kept"            [accounts::headers $id] "$key\nOrganization: Kieler Fördeverein\nSubject: kaputt\n"
expect "valid lines only"     [accounts::header_lines $id] \
    [list X-PGP-Key [string range $key 11 end] Organization "Kieler Fördeverein"]

# --- In the mail ---
set mail [outgoing::build [dict create id $id to "a@example.org" cc "" bcc "" \
    subject "Test" body "Hallo"]]
set head [string range $mail 0 [string first \n\n $mail]]
# mmime folds long header lines (RFC 5322); unfold them for the checks
regsub -all {\n[ \t]+} $head " " head
expect "key in mail"          [string match "*\n$key\n*" $head] 1
expect "umlaut encoded"       [regexp {(?n)^Organization: =\?UTF-8\?B\?[^\n]+\?=$} $head] 1
expect "reserved not doubled" [regexp -all {(?n)^Subject:} $head] 1

# Empty text removes the file
accounts::set_headers $id "\n  \n"
expect "file removed"         [file exists [accounts::headers_file $id]] 0
# Removing the account deletes the file
accounts::set_headers $id $key
accounts::delete_data $id 0
expect "removed with account" [file exists [accounts::headers_file $id]] 0

file delete -force $home
puts [expr {$failed ? "\n$failed Fehler" : "\nAlle Tests bestanden"}]
exit [expr {$failed > 0}]
