#!/usr/bin/env tclsh
# KielMail - test of lib/links.tcl (finding links, mailto:).
# Runs without a window. Opens nothing.
# Usage: tclsh tests/linkstest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set home [file join [pwd] linkstest-home-[pid]]
file mkdir $home
set env(HOME) $home
foreach module {settings i18n accounts links} {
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
# Only the addresses found in a line
proc urls {line} {
    return [lmap hit [links::find $line] {lindex $hit 2}]
}

expect "einfacher Link" [urls "Siehe https://example.org/a?b=1&c=2#d hier"] {https://example.org/a?b=1&c=2#d}
expect "Position" [links::find "x http://a.de y"] {{2 13 http://a.de}}
expect "Großschreibung" [urls "HTTPS://EXAMPLE.ORG"] HTTPS://EXAMPLE.ORG
expect "zwei Links" [urls "http://a.de und https://b.de"] {http://a.de https://b.de}
expect "Punkt am Satzende" [urls "Geh auf https://example.org."] https://example.org
expect "Komma" [urls "https://a.de, https://b.de"] {https://a.de https://b.de}
expect "Klammer außen" [urls "(siehe https://a.de/x)"] https://a.de/x
expect "Klammer im Link bleibt" [urls "https://a.de/x_(y)"] {https://a.de/x_(y)}
expect "spitze Klammern" [urls "<https://a.de/x>"] https://a.de/x
expect "Anführungszeichen" [urls {"https://a.de/x"}] https://a.de/x
expect "Backslash beendet den Link" [urls {https://a.de\@b.de}] https://a.de

foreach bad {
    javascript:alert(1) file:///etc/passwd ftp://a.de data:text/html,x
    xhttp://a.de http:// https://?x tel:123 mailto:kaputt
} {
    expect "kein Link: $bad" [urls $bad] {}
}

expect "mailto" [links::mailto mailto:a@example.org] {to a@example.org subject {}}
expect "mailto im Text" [urls "an mailto:a@example.org."] mailto:a@example.org
expect "mailto mit Betreff" [dict get [links::mailto "mailto:a@example.org?subject=Gr%C3%BC%C3%9Fe%20aus%20Kiel"] subject] "Grüße aus Kiel"
expect "mehrere Adressen" [dict get [links::mailto mailto:a@example.org,b@example.org] to] "a@example.org, b@example.org"
set hostile [links::mailto "mailto:a@example.org?bcc=boese@example.org&cc=c@example.org&body=x&attach=/etc/passwd&subject=Hi"]
expect "bcc, cc, body, attach werden ignoriert" $hostile {to a@example.org subject Hi}
expect "Zeilenumbruch im Betreff" [dict get [links::mailto "mailto:a@example.org?subject=A%0D%0ABcc:%20b@example.org"] subject] "A Bcc: b@example.org"
expect "versteckte Adresse in der Adresse" [links::mailto "mailto:a@example.org%0ABcc:b@example.org"] ""
expect "Befehl bleibt Text" [dict get [links::mailto {mailto:a@example.org?subject=[exit 3]$HOME}] subject] {[exit 3]$HOME}

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
