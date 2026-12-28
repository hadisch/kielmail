#!/usr/bin/env tclsh
# KielMail - test of mail domains with umlauts in the form xn--...:
# every place that takes an address must accept them (DESIGN.md, section 13).
# Runs without a window. Uses a temporary home folder and only addresses
# at example.org. Sends nothing and does not talk to a server.
# Usage: tclsh tests/xntest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and mails go there
set home [file join [pwd] xntest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders message mailops threads gpg cardview attach outgoing reply forward send folderops drafts links contacts} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
set ::version test

# Replace the parts of the program that need the window or the network
set ::fetch_busy 0
namespace eval fetch {
    proc busy {id} { return $::fetch_busy }
}
proc drafts::refresh {id folder {sync 1}} { lappend ::refreshed $sync }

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

# The domain, a subdomain, capital letters, and an ending of this form (.рф)
foreach address {
    info@xn--mller-kva.example
    info@mail.xn--mller-kva.example
    Info@XN--MLLER-KVA.example
    info@xn--mller-kva.xn--p1ai
} {
    puts "--- $address"
    expect "gültige Adresse" [accounts::valid_address $address] 1
    # Recipient fields, alone and with a name
    foreach key {to cc bcc} {
        set f [fields $privat Text $key "$address, \"Müller, Eva\" <$address>"]
        expect "Feld $key" [send::bad_addresses $f] {}
        set r [drafts::store $f ""]
        set file [lindex [drafts::find $r] 0]
        expect "  aus dem Entwurf zurück" [dict get [drafts::fields $file $privat Drafts] $key] \
            "$address, \"Müller, Eva\" <$address>"
        drafts::remove_now $r
    }
    # Account: main address and other addresses, server names
    accounts::put $privat address $address
    accounts::put $privat aliases "verein@xn--mller-kva.example, $address"
    foreach {key value} {imap_server imap.xn--mller-kva.example smtp_server smtp.xn--mller-kva.example
            imap_user info smtp_user info} {
        accounts::put $privat $key $value
    }
    expect "Konto ohne Beanstandung" [accounts::check $privat] {}
    expect "weitere Adressen" [accounts::check_aliases [accounts::get $privat aliases]] {}
    expect "  als Absender" [accounts::addresses $privat] [list $address verein@xn--mller-kva.example]
    # A link in a mail, and the collected addresses
    expect "mailto-Link" [links::mailto "mailto:$address?subject=x"] [list to $address subject x]
}
contacts::remember [dict create to "Eva <eva@xn--mller-kva.example>, info@xn--mller-kva.xn--p1ai" cc ""]
expect "gesammelte Adressen" [lsort [contacts::all]] {{Eva <eva@xn--mller-kva.example>} info@xn--mller-kva.xn--p1ai}
# Things that must stay refused
foreach address {info@müller.example info@example.xn-- info@example.xn--a- info@example.c1
        "info@xn--p1ai" {info@example.xn--a;b} {info@example.xn--a b}} {
    expect "abgelehnt: $address" [accounts::valid_address $address] 0
}

# Clean up and report
file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
