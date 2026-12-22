#!/usr/bin/env tclsh
# KielMail - test of lib/bugreport.tcl (Help -> Report a bug).
# Runs without a window and with small fake programs: nothing is opened
# and nothing is sent.
# Usage: tclsh tests/bugreporttest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder; its bin/ is the only PATH
set home [file join [pwd] bugreporttest-home-[pid]]
set bin [file join $home bin]
file mkdir $bin
set env(HOME) $home
set env(PATH) $bin
set env(XDG_RUNTIME_DIR) $home

foreach module {settings i18n mailto links bugreport} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
set version 1.2.3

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

# Write a file into the temporary home folder
proc put {name text} {
    set fd [open [file join $::home $name] w]
    fconfigure $fd -encoding utf-8
    puts $fd $text
    close $fd
    return [file join $::home $name]
}

# A fake program that prints the text for --version
proc fake_tool {name text} {
    set file [put bin/$name "#!/bin/sh\nwhile read -r line; do echo \"\$line\"; done <<'END'\n$text\nEND"]
    file attributes $file -permissions 0755
    auto_reset                           ;# forget what auto_execok has found
}

# Versions: the number from the first line, nothing else
fake_tool mbsync "isync 1.5.1"
fake_tool msmtp "msmtp Version 1.8.28\nUser configuration file name: $home/.msmtprc"
fake_tool gpg "gpg (GnuPG) 2.4.7\nlibgcrypt 1.11.0\nHome: $home/.gnupg"
expect "mbsync" [bugreport::tool_version mbsync] 1.5.1
expect "msmtp" [bugreport::tool_version msmtp] 1.8.28
expect "gpg" [bugreport::tool_version gpg] 2.4.7
expect "fehlendes Programm" [bugreport::tool_version gibtsnicht] "nicht installiert"
fake_tool kaputt "keine Nummer"
expect "keine Version erkannt" [bugreport::tool_version kaputt] "unbekannt"

# Distribution: with and without quotes, first file missing, no file at all
set quoted [put os1 "NAME=\"Debian\"\nPRETTY_NAME=\"Debian GNU/Linux 13 (trixie)\"\nID=debian"]
set plain [put os2 "PRETTY_NAME=Artix\nID=artix"]
set code [put os3 {PRETTY_NAME="[exit 5] $home"}]
expect "Distribution" [bugreport::distribution [list $quoted]] "Debian GNU/Linux 13 (trixie)"
expect "ohne Anführungszeichen" [bugreport::distribution [list $plain]] Artix
expect "zweite Datei" [bugreport::distribution [list $home/fehlt $plain]] Artix
expect "Inhalt wird nicht ausgeführt" [bugreport::distribution [list $code]] {[exit 5] $home}
expect "keine Datei" [bugreport::distribution {}] "$tcl_platform(os) $tcl_platform(osVersion)"

# The whole text: six lines, no path of the user
set info [bugreport::system_info]
expect "Zeilen" [llength [split $info \n]] 6
expect "erste Zeile" [lindex [split $info \n] 0] "KielMail: 1.2.3"
expect "kein Pfad" [string first $home $info] -1

# Address of the GitHub page: everything encoded, one single argument
expect "GitHub-Adresse" [bugreport::github_url "Tcl/Tk: 8.6\nä & b=c"] \
    "https://github.com/hadisch/kielmail/issues/new?template=bug_report.yml&system=Tcl/Tk%3A%208.6%0A%C3%A4%20%26%20b%3Dc"
# Mail: the right recipient, the text contains the information
set fields [bugreport::mail_fields $info]
expect "Empfänger" [dict get $fields to] info@kielmail.org
expect "Betreff" [dict get $fields subject] "Fehlerbericht zu KielMail 1.2.3"
expect "Text" [dict get $fields body] "\n\nSysteminfos:\n$info\n"

file delete -force $home
if {$failed > 0} {
    puts "$failed Tests fehlgeschlagen."
    exit 1
}
puts "Alle Tests bestanden."
