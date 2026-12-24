#!/usr/bin/env tclsh
# KielMail - test of lib/reply.tcl (recipients, subject, thread, quote).
# Runs without a window. Uses a temporary home folder and only addresses
# at example.org, and sends nothing.
# Usage: tclsh tests/replytest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and mails go there
set home [file join [pwd] replytest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime message outgoing send reply} {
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

# Two own accounts
foreach {name address} {Privat ich@example.org Verein verein@example.org} {
    set id [accounts::create $name]
    accounts::put $id address $address
}
syscheck::run                  ;# which tools are installed
toolconf::write_mblaze         ;# filter for HTML mails, as in the program
set privat [lindex [accounts::ids] 0]
set verein [lindex [accounts::ids] 1]

# Write a test mail into the folder of an account. The text is written
# unchanged, spaces at the end of lines stay.
set number 0
proc mail {id text} {
    incr ::number
    set folder [file join [accounts::maildir $id] INBOX cur]
    file mkdir $folder
    set path [file join $folder $::number.test:2,S]
    set fd [open $path w]
    fconfigure $fd -encoding utf-8 -translation lf
    puts -nonewline $fd $text
    close $fd
    return $path
}

set date "Date: Fri, 20 Nov 2026 09:30:00 +0100\n"

# --- Normal mail with Reply-To, encoded names, signature ---
set m [mail $verein "From: =?UTF-8?Q?J=C3=BCrgen_M=C3=BCller?= <j@example.org>
To: \"Schmidt, Anna\" <anna@example.org>,
 ICH@example.org, Bob <bob@example.org>
Cc: =?UTF-8?Q?M=C3=BCller=2C_Eva?= <eva@example.org>, j@example.org
Reply-To: Liste <liste@example.org>
Subject: =?UTF-8?Q?AW=3A_Pr=C3=BCfung?=
Message-ID: <neu@example.org>
References: <r1@example.org>
 <r2@example.org>
${date}Content-Type: text/plain; charset=utf-8

Hallo Ich,

> alte Zeile
>> ganz alt
Zeile mit Leerzeichen am Ende\x20

--\x20
Jürgen
"]
set f [reply::fields $m 0]
expect "account of the folder" [dict get $f id] $verein
expect "reply: Reply-To"       [dict get $f to] "Liste <liste@example.org>"
expect "reply: no Cc"          [dict get $f cc] ""
expect "subject AW: replaced"  [dict get $f subject] "Re: Prüfung"
expect "In-Reply-To"           [dict get $f in_reply_to] "<neu@example.org>"
expect "References"            [dict get $f references] "<r1@example.org> <r2@example.org> <neu@example.org>"
expect "intro and quote" [dict get $f body] "Am 20.11.2026 um 09:30 schrieb Jürgen Müller:\n> Hallo Ich,\n>\n>> alte Zeile\n>>> ganz alt\n> Zeile mit Leerzeichen am Ende \n"

set f [reply::fields $m 1]
expect "reply all: To" [dict get $f to] "Liste <liste@example.org>"
expect "reply all: Cc without own, with comma names" [dict get $f cc] \
    "\"Schmidt, Anna\" <anna@example.org>, Bob <bob@example.org>, \"Müller, Eva\" <eva@example.org>, j@example.org"
expect "the Cc passes the check before sending" \
    [send::bad_addresses [dict create to [dict get $f to] cc [dict get $f cc] bcc ""]] {}

# --- Attacks: names must never become recipients ---
set m [mail $privat "From: =?UTF-8?Q?boese=40evil.example=2C_Anna?= <anna@example.org>
To: \"x\\\", boese2@evil.example, \\\"y\" <ich@example.org>, (a, boese3@evil.example) <bob@example.org>
Subject: Test
${date}
Text
"]
set f [reply::fields $m 1]
# The real addresses of all entries: exactly these two, nothing else
set real {}
foreach entry [send::split_addresses "[dict get $f to], [dict get $f cc]"] {
    lappend real [send::address_of $entry]
}
expect "no address from an encoded name, quotes, comments" $real \
    {anna@example.org bob@example.org}

# A "%" in the name is only text
set m [mail $privat "From: \"100%s %d\" <p@example.org>\nTo: ich@example.org\nSubject: x\n${date}\nText\n"]
expect "percent in the name" [lindex [split [dict get [reply::fields $m 0] body] \n] 0] \
    "Am 20.11.2026 um 09:30 schrieb 100%s %d:"

# --- Our own mail ---
set m [mail $privat "From: Ich <ich@example.org>\nTo: Anna <anna@example.org>, verein@example.org\nCc: bob@example.org\nSubject: Re: Plan\nMessage-ID: <e@example.org>\nIn-Reply-To: <v@example.org>\n${date}\nText\n"]
set f [reply::fields $m 0]
expect "own mail: to its recipients" [dict get $f to] "Anna <anna@example.org>, verein@example.org"
expect "own mail: subject not doubled" [dict get $f subject] "Re: Plan"
expect "References from In-Reply-To" [dict get $f references] "<v@example.org> <e@example.org>"
set f [reply::fields $m 1]
expect "own mail, all: To" [dict get $f to] "Anna <anna@example.org>"
expect "own mail, all: Cc" [dict get $f cc] "bob@example.org"
set m [mail $privat "From: ich@example.org\nTo: ich@example.org\nSubject: Notiz\n${date}\nText\n"]
expect "mail to ourselves" [dict get [reply::fields $m 1] to] "ich@example.org"

# --- Subjects ---
foreach {input result} {
    "Hallo"              "Re: Hallo"
    "Re: Hallo"          "Re: Hallo"
    "RE: AW: re: Hallo"  "Re: Hallo"
    "Re[2]: Hallo"       "Re: Hallo"
    "Fwd: Hallo"         "Re: Fwd: Hallo"
    "Area: Hallo"        "Re: Area: Hallo"
    ""                   "Re:"
} {
    expect "subject \"$input\"" [reply::subject $input] $result
}

# --- Signature: the last separator counts, "--" alone is none ---
expect "last separator" [reply::without_signature "a\n-- \nb\n\n-- \nc"] "a\n-- \nb"
expect "-- without space" [reply::without_signature "a\n--\nb"] "a\n--\nb"

# --- HTML-only mail: the text version is quoted ---
set m [mail $privat "From: h@example.org\nTo: ich@example.org\nSubject: H\n${date}Content-Type: text/html; charset=utf-8\n\n<html><body><p>Gr&uuml;&szlig;e</p></body></html>\n"]
if {[syscheck::have w3m]} {
    expect "HTML as text" [lindex [split [dict get [reply::fields $m 0] body] \n] 1] "> Grüße"
}

# --- Text with an HTML version, and a text file: only the text is quoted ---
# (mshow numbers the parts differently in its list and in the text)
set m [mail $privat "From: h@example.org\nTo: ich@example.org\nSubject: H\n${date}MIME-Version: 1.0
Content-Type: multipart/mixed; boundary=M

--M
Content-Type: multipart/alternative; boundary=A

--A
Content-Type: text/plain

Hallo
--A
Content-Type: text/html

<p>Hallo</p>
--A--
--M
Content-Type: text/plain; name=\"a.txt\"
Content-Disposition: attachment; filename=\"a.txt\"

ANHANG
--M--
"]
expect "attachment is not quoted" [message::own_text $m] "Hallo"

# --- Names in To/Cc when sending: the quote must not be encoded ---
set encoded {=?UTF-8?B?TcO8bGxlciwgRXZh?= <eva@example.org>}
expect "name with umlaut and comma" \
    [outgoing::encode_recipients {"Müller, Eva" <eva@example.org>}] $encoded
expect "ASCII entries stay" \
    [outgoing::encode_recipients {"Komma, Bob" <bob@example.org>, p@example.org}] \
    {"Komma, Bob" <bob@example.org>, p@example.org}
set ::version test
set built [outgoing::build [dict create id $privat to {"Müller, Eva" <eva@example.org>} \
    cc "" bcc "" subject Test body Text attachments {}]]
expect "mmime leaves the encoded name alone" [string match "*To: $encoded*" $built] 1

# Clean up and report
file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
