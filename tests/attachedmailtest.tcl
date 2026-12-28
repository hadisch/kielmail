#!/usr/bin/env tclsh
# KielMail - test of attached mails (.eml): they must
# arrive byte for byte.
# Runs without a window. Uses a temporary home folder with a throw-away key
# and only addresses at example.org. Sends nothing.
# Usage: tclsh tests/attachedmailtest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set version test                 ;# for the line User-Agent
set home [file join [pwd] am[pid]]          ;# short: gpg needs short paths
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders threads message mailops attach outgoing reply forward drafts templates send gpg cardview folderops} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
syscheck::run
namespace eval fetch { proc busy {id} { return 0 } }
proc drafts::refresh {id folder {sync 1}} {}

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
proc write {name bytes} {
    set fd [open $::home/$name wb]
    puts -nonewline $fd $bytes
    close $fd
    return $::home/$name
}
proc bytes {file} {
    set fd [open $file rb]
    set data [read $fd]
    close $fd
    return $data
}

set id [accounts::create Test]
accounts::put $id address ich@example.org
foreach folder {INBOX Drafts Templates Sent} {
    folderops::make_maildir [folders::path $id $folder]
}
toolconf::write_mblaze
proc fields {body args} {
    return [dict merge [dict create id $::id to "" cc "" bcc "" subject x body $body \
        attachments {} in_reply_to "" references ""] $args]
}
# Attachments of a mail that a new window would get: list {name bytes ...}
proc taken_over {file} {
    lassign [forward::copy_attachments $file] folder files failed
    set result {}
    foreach f $files {
        lappend result [file tail $f] [bytes $f]
    }
    return $result
}

# Attached mails as other programs save them: the text without encoding,
# in UTF-8 and in ISO-8859-1
set head "From: fremd@example.org\nTo: x@example.org\nSubject: innen\nMIME-Version: 1.0\n"
set utf8 "${head}Content-Type: text/plain; charset=utf-8\nContent-Transfer-Encoding: 8bit\n\nFremder Text 5 \xe2\x82\xac\n"
set latin "${head}Content-Type: text/plain; charset=iso-8859-1\nContent-Transfer-Encoding: 8bit\n\nFremder Text Gr\xfc\xdfe\n"

# --- The bytes survive: draft, sent folder, opening again (VH3) ---
foreach {what content} [list UTF-8 $utf8 ISO-8859-1 $latin] {
    set path [write mail.eml $content]
    set r [drafts::store [fields "Eigener Text" attachments [list $path]] ""]
    set file [lindex [drafts::find $r] 0]
    expect "$what: im Entwurf unverändert" [taken_over $file] [list mail.eml $content]
    send::save_copy $id Sent [outgoing::build [fields "Eigener Text" attachments [list $path]]]
    set sent [lindex [glob [folders::path $id Sent]/cur/*] 0]
    expect "  in Gesendet auch" [taken_over $sent] [list mail.eml $content]
    file delete $file $sent
}

# --- A signed mail with an attached mail ---
if {[syscheck::have gpg]} {
    set env(GNUPGHOME) $home/g
    file mkdir $home/g
    file attributes $home/g -permissions 0700
    exec gpg --batch --quiet --passphrase "" --quick-generate-key "Ich <ich@example.org>" ed25519 sign never 2>/dev/null
    regexp -line {^fpr:+([0-9A-F]+):} [exec gpg --batch --with-colons --list-secret-keys 2>/dev/null] -> key
    foreach {what content} [list UTF-8 $utf8 ISO-8859-1 $latin CRLF [string map {\n \r\n} $utf8]] {
        set path [write mail.eml $content]
        set paths [list $path]
        lassign [outgoing::split_entity [outgoing::build [fields "Eigener Text" attachments $paths]]] outer entity
        gpg::sign [string map {\n \r\n} $entity] $key {set ::signed}
        vwait ::signed
        set mail [outgoing::wrap_signed $outer $entity [dict get $signed signature] [dict get $signed micalg]]
        send::save_copy $id Sent $mail
        set sent [lindex [glob [folders::path $id Sent]/cur/*] 0]
        expect "$what: Signatur gültig" [dict get [gpg::verify $sent] state] good
        # On its way every line ends with exactly one CR LF
        regsub -all {\r*\n} [bytes $sent] \r\n travelled
        expect "  auch nach dem Versand" [dict get [gpg::verify [write unterwegs $travelled]] state] good
        file delete $sent
    }
    catch {exec gpgconf --kill all}
}

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
