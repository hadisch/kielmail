#!/usr/bin/env tclsh
# KielMail - test of lib/message.tcl and lib/threads.tcl: header lines of
# foreign mails that pretend to be something else (forged sender).
# Runs without a window. Uses a temporary home folder and only addresses
# at example.org and example.net. Sends nothing.
# Usage: tclsh tests/messagetest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and mails go there
set home [file join [pwd] messagetest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders message threads mailops reply send folderops cardview} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de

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

set id [accounts::create Test]
accounts::put $id address ich@example.org
foreach folder {INBOX Sent} {
    folderops::make_maildir [folders::path $id $folder]
}
syscheck::run                  ;# which tools are installed
toolconf::write_mblaze         ;# own addresses for mscan

# Write a mail with these header lines into the inbox (always the only
# one there); returns its path
proc mail {headers} {
    set dir [file join [folders::path $::id INBOX] cur]
    file delete {*}[glob -nocomplain -directory $dir *]
    set file [file join $dir 1700000001.1.host:2,S]
    set fd [open $file wb]
    puts -nonewline $fd "$headers\nDate: Thu, 17 Dec 2026 10:00:00 +0100\nMessage-ID: <1@example.net>\n\nText\n"
    close $fd
    return $file
}
proc field {file name} {
    return [dict get [message::header $file] $name]
}
# The names the list shows for the only conversation in the inbox
proc people {} {
    return [dict get [lindex [threads::load $::id INBOX] 0] people]
}

# --- An encoded line break (=0A, =0D) must not start a new header line ---
set file [mail "Subject: =?UTF-8?Q?Hallo=0AFrom:_Bank_<bank@example.net>=0ATo:_x@example.net=0ACc:_y@example.net?=\nFrom: Real <real@example.net>\nTo: ich@example.org"]
expect "Absender echt" [field $file from] "Real <real@example.net>"
expect "Empfänger echt" [field $file to] ich@example.org
expect "keine Kopie" [field $file cc] ""
expect "Betreff in einer Zeile" [field $file subject] \
    "Hallo From: Bank <bank@example.net> To: x@example.net Cc: y@example.net"
expect "alle Kopfzeilen: eine From-Zeile" \
    [regexp -all -line {^From:} [message::all_headers $file]] 1
expect "Liste: Absender echt" [people] Real
set file [mail "Subject: =?UTF-8?B?[binary encode base64 "Hallo\rFrom: bank@example.net"]?=\nFrom: real@example.net"]
expect "auch mit =0D und Base64" [field $file from] real@example.net
set file [mail "Subject: Hallo\rFrom: bank@example.net\nFrom: real@example.net"]
expect "rohes CR" [field $file from] real@example.net
set file [mail "From: =?UTF-8?Q?Bank=0A=0D=07?= <real@example.net>"]
expect "Steuerzeichen im Namen" [field $file from] "Bank <real@example.net>"

# --- Only the real address decides whether a mail is our own ---
foreach {what from} {
    "kodiert" "=?UTF-8?Q?ich_=3Cich@example.org=3E?= <fremd@example.net>"
    "in Anführungszeichen" "\"ich <ich@example.org>\" <fremd@example.net>"
    "im Kommentar" "fremd@example.net (ich <ich@example.org>)"
    "zwei Absender" "ich@example.org, fremd@example.net"
} {
    set file [mail "From: $from\nTo: ich@example.org"]
    expect "eigene Adresse im Namen, $what" [cardview::own [message::header $file]] 0
}
# mscan writes "TO:" for own mails; a foreign name may start like that
foreach from {{"TO:Max" <fremd@example.net>} {TO:Max <fremd@example.net>} {=?UTF-8?Q?TO:Max?= <fremd@example.net>}} {
    set file [mail "From: $from\nTo: ich@example.org"]
    # Without quotes mscan drops the "TO:" itself
    expect "Liste: Name $from" [expr {[people] in {TO:Max Max}}] 1
    expect "  Karte" [message::sender_label [field $file senders]] TO:Max
}

# --- Addresses in the name are left out, the real one is kept ---
foreach {from name address} {
    "\"Bank <info@bank.example>\" <betrug@example.net>"          "Bank" betrug@example.net
    "=?UTF-8?Q?Bank_=3Cinfo@bank.example=3E?= <betrug@example.net>" "Bank" betrug@example.net
    "\"info@bank.example\" <betrug@example.net>"                 "" betrug@example.net
    "\"Bank, info@bank.example\" <betrug@example.net>"           "Bank" betrug@example.net
    "\"Bank (info@bank.example) Service\" <betrug@example.net>"  "Bank Service" betrug@example.net
    "=?UTF-8?Q?info=EF=BC=A0bank.example?= <betrug@example.net>" "" betrug@example.net
    "=?UTF-8?Q?Bank=E2=80=AE?= <betrug@example.net>"             "Bank" betrug@example.net
    "betrug@example.net (Bank <info@bank.example>)"              "Bank" betrug@example.net
    "Anna Muster <anna@example.net>"                             "Anna Muster" anna@example.net
    "\"M=C3=BCller, Eva\" <eva@example.net>"                     "M=C3=BCller, Eva" eva@example.net
    "\"Anna \\\"Anni\\\" Muster\" <anna@example.net>"            "Anna \"Anni\" Muster" anna@example.net
    "anna@example.net"                                           "" anna@example.net
    "<anna@example.net>"                                         "" anna@example.net
    "anna@example.net (Anna Muster)"                             "Anna Muster" anna@example.net
} {
    set file [mail "From: $from\nTo: ich@example.org"]
    expect "Name und Adresse: $from" [field $file senders] [list [list $name $address]]
    # The list shows the name, without one the real address
    expect "  Liste" [lindex [people] 0] [expr {$name eq "" ? $address : $name}]
}
set file [mail "From: \"Eins <a@bank.example>\" <eins@example.net>, zwei@example.net"]
expect "zwei Absender" [field $file senders] {{Eins eins@example.net} {{} zwei@example.net}}

# --- Normal mails stay as they were ---
set file [mail "From: ich@example.org\nTo: Anna <anna@example.net>"]
expect "eigene Mail: Karte" [cardview::own [message::header $file]] 1
expect "eigene Mail: Liste" [people] [list [mc "me"]]
set file [mail "From: Ich Selbst <ich@example.org>\nTo: Anna <anna@example.net>"]
expect "eigene Mail mit Namen" [list [cardview::own [message::header $file]] [people]] [list 1 [list [mc "me"]]]
file copy $file [file join [folders::path $id Sent] cur 1700000002.1.host:2,S]
expect "Gesendet: Empfänger" [dict get [lindex [threads::load $id Sent] 0] people] Anna
set file [mail "Subject: =?UTF-8?Q?Gr=C3=BC=C3=9Fe?=\n =?UTF-8?Q?_aus_Kiel?=\nFrom: =?ISO-8859-1?Q?J=FCrgen?= <j@example.net>\nTo: a@example.net,\n\tb@example.net\nCc: c@example.net\nX-Test: =?UTF-8?Q?=C3=A4?="]
expect "Umlaute im Betreff" [field $file subject] "Grüße aus Kiel"
expect "Umlaute im Namen" [field $file from] "Jürgen <j@example.net>"
expect "gefaltete Zeile" [field $file to] "a@example.net, b@example.net"
expect "Kopie" [field $file cc] c@example.net
expect "Datum" [field $file date] [clock scan "2026-12-17 10:00:00 +0100" -format "%Y-%m-%d %H:%M:%S %z"]
expect "alle Kopfzeilen dekodiert" [regexp -line {^X-Test: ä$} [message::all_headers $file]] 1

# --- Own replies without an answer belong to the conversation ---
# mthread -S of mblaze 1.1 left them out (DESIGN.md, section 17)
set sent_cur [file join [folders::path $id Sent] cur]
file delete {*}[glob -nocomplain -directory $sent_cur *]
# Write a mail into the sent folder; returns its path
proc sent_mail {name text} {
    set file [file join $::sent_cur $name]
    set fd [open $file wb]
    puts -nonewline $fd $text
    close $fd
    return $file
}
set original [mail "From: Anna <anna@example.net>\nTo: ich@example.org\nSubject: Hallo"]
set reply1 [sent_mail 1700000003.1.host:2,S "From: ich@example.org\nTo: anna@example.net\nSubject: Re: Hallo\nDate: Thu, 17 Dec 2026 11:00:00 +0100\nMessage-ID: <2@example.org>\nIn-Reply-To: <1@example.net>\nReferences: <1@example.net>\n\nErste Antwort\n"]
set reply2 [sent_mail 1700000004.1.host:2,S "From: ich@example.org\nTo: anna@example.net\nSubject: Re: Hallo\nDate: Thu, 17 Dec 2026 12:00:00 +0100\nMessage-ID: <3@example.org>\nIn-Reply-To: <1@example.net>\nReferences: <1@example.net>\n\nZweite Antwort\n"]
# A sent mail that belongs to no conversation of the inbox
sent_mail 1700000005.1.host:2,S "From: ich@example.org\nTo: bob@example.net\nSubject: Anderes\nDate: Thu, 17 Dec 2026 13:00:00 +0100\nMessage-ID: <4@example.org>\n\nText\n"
set conversations [threads::load $id INBOX]
expect "nur Unterhaltungen mit Mail im Ordner" [llength $conversations] 1
set conversation [lindex $conversations 0]
expect "zwei eigene Antworten dabei" [dict get $conversation files] [list $original $reply1 $reply2]
expect "  Aktionen nur im Ordner" [dict get $conversation here] [list $original]
expect "  Beteiligte" [dict get $conversation people] [list Anna [mc "me"]]
# In the sent folder itself the first mail is missing: the two replies
# are one conversation, the other mail is a second one
set conversations [threads::load $id Sent]
expect "Gesendet-Ordner: zwei Unterhaltungen" [llength $conversations] 2
expect "  ohne erste Mail zusammen" [lsort [lmap c $conversations {dict get $c count}]] {1 2}

# --- A mail to oneself: the same Message-ID in the inbox and in Sent ---
file delete {*}[glob -nocomplain -directory $sent_cur *]
set text "From: ich@example.org\nTo: info@example.org\nSubject: Test\nDate: Tue, 22 Dec 2026 12:00:00 +0100\nMessage-ID: <5@example.org>\n\nText\n"
set copy [sent_mail 1700000006.1.host:2,S $text]
# Just arrived, unread: in new/
set arrived [file join [folders::path $id INBOX] new 1700000007.1.host]
set fd [open $arrived wb]
puts -nonewline $fd $text
close $fd
# The conversation with this subject in a folder, {} if it is missing
proc shown {folder} {
    foreach conversation [threads::load $::id $folder] {
        if {[dict get $conversation subject] eq "Test"} {
            return $conversation
        }
    }
    return {files {} here {} unread {}}
}
expect "Mail an sich selbst im Posteingang" [dict get [shown INBOX] here] [list $arrived]
expect "  ungelesen" [dict get [shown INBOX] unread] 1
expect "  auch in Gesendet" [dict get [shown Sent] here] [list $copy]
# Answered: the mail of the inbox stays the first one
set answer [sent_mail 1700000008.1.host:2,S "From: ich@example.org\nTo: info@example.org\nSubject: Re: Test\nDate: Tue, 22 Dec 2026 13:00:00 +0100\nMessage-ID: <6@example.org>\nIn-Reply-To: <5@example.org>\nReferences: <5@example.org>\n\nAntwort\n"]
expect "  mit eigener Antwort" [dict get [shown INBOX] files] [list $arrived $answer]

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
