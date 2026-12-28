#!/usr/bin/env tclsh
# KielMail - test of the switch "Encrypt" in the compose window: while a
# mail is being sent it is locked, and no text may get into the drafts
# without encryption. Needs a display (e.g. Xvfb). Uses a temporary home
# folder and a stand-in for msmtp; sends nothing.
# Usage: tclsh tests/composelocktest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set version test                 ;# for the line User-Agent
set home [file join [pwd] composelocktest-home-[pid]]
file mkdir [file join $home bin]
set env(HOME) $home
set env(PATH) "[file join $home bin]:$env(PATH)"
package require Tk 8.6

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n theme syscheck keys tooltip keyring accounts toolconf mime folders threads message mailops attach outgoing reply forward drafts templates exteditor contacts completion editfind editmenu compose send gpg cardview folderops} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
theme::init [file join $root images]
theme::apply light
font create mailfont -family Courier -size 11

# Replace the parts of the program that this test does not need
namespace eval fetch { proc busy {id} { return 0 } }
namespace eval mainwindow { proc status {args} {} }
namespace eval foldertree { proc fill {} {} }
namespace eval convlist {
    variable id ""
    variable folder ""
}
proc mailops::sync_soon {id} {}
# Every question gets the answer in ::answer; a command can run meanwhile
proc tk_messageBox {args} {
    lappend ::messages [dict get $args -message]
    uplevel #0 $::while_asking
    return $::answer
}
set messages {}
set answer yes
set while_asking ""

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
proc bgerror {text} { expect "kein Hintergrundfehler" $text "" }

# msmtp waits a second, then reports an error: the mail goes to the drafts
set fd [open [file join $home bin msmtp] w]
puts $fd "#!/bin/sh\ncat >/dev/null\nsleep 1\necho 'msmtp: cannot connect'\nexit 69"
close $fd
file attributes [file join $home bin msmtp] -permissions 0755
syscheck::run
toolconf::write_mblaze         ;# settings of mblaze, as in the program

# Two accounts, with and without a key
set id [accounts::create Privat]
accounts::put $id address ich@example.org
accounts::put $id gpg_key 0123456789ABCDEF0123456789ABCDEF01234567
set other [accounts::create Ohne]
accounts::put $other address ohne@example.org
foreach account [list $id $other] {
    foreach folder {INBOX Drafts Templates Sent} {
        folderops::make_maildir [folders::path $account $folder]
    }
}
proc files {folder} {
    return [glob -nocomplain -directory [file join [folders::path $::id $folder] cur] *]
}
proc clean {} { file delete {*}[files Drafts] {*}[files Templates] }
proc locked {w} {
    return [lmap b {tb.encrypt tb.sign h.from} {$w.$b instate disabled}]
}
proc wait {ms} {
    after $ms {set ::go 1}
    vwait ::go
}
set values {to du@example.org subject Test body "Geheimer Text"}

# --- While sending ---
set w [compose::open_window $id [dict merge $values \
    [list attachments [list [file normalize [info script]]]]]]
update
expect "vorher frei" [locked $w] {0 0 0}
send::start $w
expect "beim Senden gesperrt" [locked $w] {1 1 1}
$w.tb.encrypt invoke                     ;# a click on a locked button
expect "  Klick wirkt nicht" $compose::data($w,encrypt) 0
# What is typed now would not be sent, and be lost with the window (VM8)
proc typing_possible {w} {
    set before [compose::fields $w]
    foreach field {text h.to h.cc h.subject} {
        focus -force $w.$field
        update
        event generate $w.$field <Key-x>
        update
    }
    return [expr {[compose::fields $w] ne $before}]
}
expect "  Tippen wirkt nicht" [typing_possible $w] 0
expect "  Anhang entfernen und Blindkopie gesperrt" \
    [lmap b [list $w.h.att.x1 $w.h.showbcc] {$b instate disabled}] {1 1}
wait 1500
expect "  Meldung" [lindex $messages end] "Senden fehlgeschlagen. Die Mail liegt in den Entwürfen."
expect "danach wieder frei" [locked $w] {0 0 0}
expect "  Entwurf ist der Stand beim Senden" [compose::is_changed $w] 0
expect "  Tippen geht wieder" [typing_possible $w] 1
expect "  Anhang entfernen auch" [$w.h.att.x1 instate disabled] 0
expect "  Entwurf ohne Verschlüsseln" [llength [files Drafts]] 1
compose::discard $w
clean

# Without a key Sign and Encrypt stay locked after sending
set w [compose::open_window $other $values]
send::busy $w 1
send::busy $w 0
expect "Konto ohne Schlüssel" [locked $w] {1 1 0}
compose::discard $w

# --- "Encrypt" switched on while a draft is being built ---
# Building runs the event loop (mime::feed); here with a click in between
rename outgoing::build outgoing::build_real
proc outgoing::build {fields} {
    set mail [outgoing::build_real $fields]
    uplevel #0 $::while_building
    return $mail
}
foreach {what command folder} {
    "Entwurf speichern"  {compose::save_draft $w}    Drafts
    "Automatisch"        {compose::autosave $w}      Drafts
    "Vorlage speichern"  {compose::save_template $w} Templates
} {
    foreach {how click count} {
        "ohne Klick"        {}                      1
        "mit Verschlüsseln" {$w.tb.encrypt invoke}  0
        "Fenster zu"        {compose::discard $w}   0
    } {
        set w [compose::open_window $id $values]
        $w.text insert 1.0 "Neu "
        set while_building $click
        eval $command
        set while_building ""
        expect "$what, $how" [llength [files $folder]] $count
        if {[winfo exists $w]} {
            compose::discard $w
        }
        clean
    }
}

# --- Saving while the window is being saved already ---
# In real life: a second click while a large attachment is encoded
# click: run while the first mail is being built, but only once
proc during {command click} {
    set ::while_building "set ::while_building {}; $click"
    uplevel #0 $command
    set ::while_building ""
    update
}
foreach {what command click folder} {
    "Doppelklick auf Entwurf speichern" {compose::save_draft $w} {compose::save_draft $w} Drafts
    "Entwurf speichern während der Automatik" {compose::autosave $w} {compose::save_draft $w} Drafts
    "Automatik während Entwurf speichern" {compose::save_draft $w} {compose::autosave $w} Drafts
    "Doppelklick auf Vorlage speichern" {compose::save_template $w} {compose::save_template $w} Templates
} {
    set w [compose::open_window $id $values]
    $w.text insert 1.0 "Neu "
    during $command $click
    expect "$what: eine Mail" [llength [files $folder]] 1
    if {$folder eq "Drafts"} {
        expect "  sie gehört zum Fenster" [drafts::find [compose::draft $w]] [files Drafts]
        expect "  gilt als bewusst gespeichert" $compose::data($w,auto) 0
    }
    compose::discard $w
    clean
}
# Typed while saving: the second click means the text as it is now
set w [compose::open_window $id $values]
during {compose::save_draft $w} {$w.text insert 1.0 "Noch neuer "; compose::save_draft $w}
expect "Dazwischen getippt: auch gespeichert" \
    [message::body [lindex [files Drafts] 0]] "Noch neuer Geheimer Text"
compose::discard $w
clean
# "Save as draft" when closing, while the automatic save is at work
rename compose::ask_close compose::ask_close_real
proc compose::ask_close {w} { return save }
set w [compose::open_window $id $values]
$w.text insert 1.0 "Neu "
during {compose::autosave $w} {compose::close_window $w}
expect "Schließen während der Automatik: ein Entwurf" [llength [files Drafts]] 1
expect "  Fenster ist zu" [winfo exists $w] 0
catch {compose::discard $w}
clean

# --- An error in the automatic save (VN1) ---
set windows [list [compose::open_window $id $values] [compose::open_window $id $values]]
foreach w $windows {
    $w.text insert 1.0 "Neu "
}
rename drafts::read_file drafts::read_file_real
proc drafts::read_file {reference} { error "keine Rechte" }
set compose::data([lindex $windows 0],draft) [list $id Drafts unlesbar]
after cancel $compose::timer
compose::autosave_all
expect "Fehler beim Sichern: das andere Fenster wird gesichert" [llength [files Drafts]] 1
expect "  die Automatik läuft weiter" [expr {$compose::timer ne ""}] 1
rename drafts::read_file ""
rename drafts::read_file_real drafts::read_file
foreach w $windows {
    compose::discard $w
}
clean

# --- Two windows ask when closing: every answer is for its window (VH2) ---
rename compose::ask_close ""
rename compose::ask_close_real compose::ask_close
set first [compose::open_window $id $values]
set second [compose::open_window $id $values]
$first.text insert 1.0 "Eins "
$second.text insert 1.0 "Zwei "
update
after 300 {
    compose::close_window $second
}
after 600 {
    set questions [lmap w [list $first $second] {winfo exists $w.ask}]
    $first.ask.f.discard invoke
}
# If nothing else ends the questions
set guard [after 3000 {set compose::answer cancel}]
compose::close_window $first
after cancel $guard
update
expect "Nur eine Frage ist offen" $questions {1 0}
expect "  Verwerfen gilt nur für das erste Fenster" \
    [lmap w [list $first $second] {winfo exists $w}] {0 1}
catch {compose::discard $second}

# --- Question "Really send without encryption?" for a reply ---
# The automatic save while the question is open must not save anything
set w [compose::open_window $id [dict merge $values {encrypt 1}]]
$w.text insert 1.0 "Neu "
set while_asking {compose::autosave $w}
set answer no
$w.tb.encrypt invoke
expect "Rückfrage offen: kein Entwurf" [files Drafts] {}
expect "  Nein: bleibt an" $compose::data($w,encrypt) 1
set answer yes
$w.tb.encrypt invoke
expect "  Ja: aus" $compose::data($w,encrypt) 0
expect "  immer noch kein Entwurf" [files Drafts] {}
compose::discard $w

# --- "Encrypt" deletes the saved draft: the text is then only in the window ---
set w [compose::open_window $id $values]
$w.text insert 1.0 "Neu "
compose::save_draft $w
expect "Entwurf gespeichert" [llength [files Drafts]] 1
$w.tb.encrypt invoke                     ;# deletes the draft (answer: yes)
expect "  Verschlüsseln: Entwurf gelöscht" [files Drafts] {}
set messages {}
set answer no
expect "  Schließen fragt nach" [compose::close_window $w] 0
expect "  Frage" $messages [list "Diese Mail soll verschlüsselt werden und wird nicht als Entwurf gespeichert. Schließen und den Text verlieren?"]
expect "  Fenster bleibt offen" [winfo exists $w] 1
set answer yes
if {[winfo exists $w]} {
    compose::discard $w
}

# --- A draft remembers "Sign" (DESIGN.md, section 8) ---
clean
# Save, close and open again; returns the state of the switch
proc reopen {w} {
    compose::save_draft $w
    set file [lindex [files Drafts] 0]
    compose::discard $w
    set values [drafts::fields $file $::id Drafts]
    set ::w [compose::open_window $::id $values]
    return $compose::data($::w,sign)
}
foreach {what default chosen} {
    "eingeschaltet trotz Voreinstellung aus" 0 1
    "ausgeschaltet trotz Voreinstellung an"  1 0
} {
    accounts::put $id gpg_sign $default
    set w [compose::open_window $id $values]
    $w.tb.sign invoke
    expect "Signieren $what: zählt als Änderung" [compose::is_changed $w] 1
    expect "  Entwurf merkt es sich" [reopen $w] $chosen
    expect "  geöffnet gilt als unverändert" [compose::is_changed $w] 0
    expect "  auch beim zweiten Mal" [reopen $w] $chosen
    compose::discard $w
    clean
}
# The failed mail in the drafts remembers it as well (gpg_sign is 1)
set w [compose::open_window $id $values]
set compose::data($w,sign) 0
send::start $w
wait 1500
expect "Senden fehlgeschlagen: Entwurf merkt es sich" \
    [dict get [dict merge {sign ?} [drafts::fields [lindex [files Drafts] 0] $id Drafts]] sign] 0
compose::discard $w
clean
# Only drafts: not in the mail that is sent, not in templates
set w [compose::open_window $id $values]
expect "nicht in der gesendeten Mail" \
    [string match -nocase "*x-kielmail*" [outgoing::build [compose::fields $w]]] 0
compose::save_template $w
expect "nicht in Vorlagen" [reply::raw_header [lindex [files Templates] 0] x-kielmail-sign] ""
# A draft without this line (older, or from another program): as set in the account
compose::discard $w
clean
drafts::store_mail $id [outgoing::build [dict merge {cc "" bcc ""} $values [list id $id]]] ""
set w [compose::open_window $id [drafts::fields [lindex [files Drafts] 0] $id Drafts]]
expect "alter Entwurf: wie im Konto eingestellt" $compose::data($w,sign) 1
compose::discard $w

# --- Another account in "From" replaces only the signature of the account ---
accounts::set_signature $other "Ohne Schlüssel"
# Save the text of a window as a draft, open it, choose the other account
proc change_account {id text} {
    set r [drafts::store [dict create id $id to a@example.org cc "" bcc "" subject x \
        body $text attachments {}] ""]
    set w [compose::open_window $id [drafts::fields [lindex [drafts::find $r] 0] $id Drafts]]
    drafts::remove_now $r
    $w.h.from current [lsearch -exact -index 0 [compose::senders] $::other]
    compose::account_changed $w
    set text [$w.text get 1.0 end-1c]
    compose::discard $w
    return $text
}
accounts::set_signature $id "Dieter\nKiel"
expect "Kontowechsel ersetzt die Signatur" [change_account $id "Text\n\n-- \nDieter\nKiel"] \
    "Text\n\n-- \nOhne Schlüssel"
expect "  aber keine eigene, die gleich beginnt (VM6)" \
    [change_account $id "Text\n\n-- \nDieter\nKieler Yachtclub"] \
    "Text\n\n-- \nDieter\nKieler Yachtclub\n-- \nOhne Schlüssel"
# Spaces at the end of its lines are not sent, so the draft lacks them
accounts::set_signature $id "Dieter \nKiel\t\n  Förde  \n"
set w [compose::open_window $id $values]
set text [$w.text get 1.0 end-1c]
compose::discard $w
expect "Signatur mit Leerzeichen am Zeilenende (VN2)" [change_account $id $text] \
    "Geheimer Text\n\n-- \nOhne Schlüssel"
accounts::set_signature $id ""
accounts::set_signature $other ""

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
