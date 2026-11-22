#!/usr/bin/env tclsh
# KielMail - test of the size limit for attachments in lib/attach.tcl.
# Runs without a window, uses a temporary home folder and sends nothing.
# Usage: tclsh tests/attachsizetest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and test files go there
set home [file join [pwd] attachsizetest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n attach} {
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

# Write a test file of the given size in bytes
proc make_file {name bytes} {
    set path [file join $::home $name]
    set fd [open $path wb]
    puts -nonewline $fd [string repeat x $bytes]
    close $fd
    return $path
}

set mb [expr {1024 * 1024}]

# Which texts count as a limit
foreach {text wanted} {7 1 100 1 "" 0 0 0 07 0 -1 0 1.5 0 abc 0 1234567 0} {
    expect "Grenze \"$text\"" [attach::valid_limit $text] $wanted
}

# Without a limit nothing is too large
expect "ohne Grenze" [attach::limit_mb] 0
expect "ohne Grenze nie zu groß" [attach::over_limit [expr {100 * $mb}]] 0

# A value edited by hand that makes no sense means "no check"
settings::put general attachment_limit "viel"
expect "unsinnige Grenze" [attach::limit_mb] 0

# Exactly at the limit is allowed, one byte more is not
settings::put general attachment_limit 7
expect "genau an der Grenze" [attach::over_limit [expr {7 * $mb}]] 0
expect "ein Byte darüber" [attach::over_limit [expr {7 * $mb + 1}]] 1

# The sum counts, and a missing file counts as 0
set a [make_file a.bin 600000]
set b [make_file b.bin 600000]
expect "Summe" [attach::total_size [list $a $b]] 1200000
expect "fehlende Datei" [attach::total_size [list $a [file join $home fehlt.bin]]] 600000
settings::put general attachment_limit 1
expect "einzeln unter der Grenze" [attach::over_limit [attach::total_size [list $a]]] 0
expect "zusammen über der Grenze" [attach::over_limit [attach::total_size [list $a $b]]] 1

# Rounded up, so that the text never shows the limit itself
expect "aufrunden" [attach::rounded_mb [expr {7 * $mb + 1}]] 8
expect "glatte MB" [attach::rounded_mb [expr {7 * $mb}]] 7

file delete -force $home
if {$failed > 0} {
    puts "$failed Tests fehlgeschlagen."
    exit 1
}
puts "Alle Tests bestanden."
