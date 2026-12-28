#!/usr/bin/env tclsh
# KielMail - test of saving in the dialog "Edit accounts": no password, mail
# or setting may get lost or end up in the wrong account.
# Needs a display (e.g. Xvfb). Uses a temporary home folder and a stand-in
# for secret-tool, so the real keyring is not touched. Talks to no server.
# Usage: tclsh tests/accountdialogtest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set home [file join [pwd] accountdialogtest-home-[pid]]
file mkdir [file join $home bin] [file join $home ring]
set env(HOME) $home
set env(PATH) "[file join $home bin]:$env(PATH)"
package require Tk 8.6

# Stand-in for secret-tool: every password is a file in ring/. The name of
# the entry is the last argument. With a file "ring-locked", storing the
# entry named in it fails. With "ring-absent" no keyring is running, with
# "ring-hang" it is locked and waits for the user.
set fd [open [file join $home bin secret-tool] w]
puts $fd {#!/bin/sh
for key; do :; done
f="$HOME/ring/$key"
[ -e "$HOME/ring-hang" ] && { echo $$ >"$HOME/hanging"; exec sleep 30; }
[ -e "$HOME/ring-absent" ] && { echo "Cannot autolaunch D-Bus" >&2; exit 1; }
case $1 in
store)  if [ "$(cat "$HOME/ring-locked" 2>/dev/null)" = "$key" ]; then
            cat >/dev/null; echo "locked" >&2; exit 1
        fi
        cat >"$f" ;;
lookup) [ -f "$f" ] && cat "$f" ;;
clear)  rm -f "$f" ;;
esac}
close $fd
file attributes [file join $home bin secret-tool] -permissions 0755

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n theme syscheck tooltip keyring accounts toolconf providers mime accountdialog accountcheck folders folderops} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
theme::init [file join $root images]
theme::apply light
font create mailfont -family Courier -size 11
providers::load [file join $root data providers.conf]
syscheck::run

# Replace the parts of the program that this test does not need
set fetch_busy 0
namespace eval fetch {
    variable running ""
    proc busy {id} { return $::fetch_busy }
}
namespace eval mainwindow { proc status {args} {} }
namespace eval foldertree { proc fill {} {} }
namespace eval convlist { proc plan_folder_selected {} {} }
namespace eval carddav { proc sync_changed {} {} }
# Messages are collected, every question gets the answer in ::answer
proc tk_messageBox {args} {
    lappend ::messages [dict get $args -message]
    return $::answer
}
set messages {}
set answer ok
# The two small dialogs: name of the new account, "delete the mails too"
set ask_name_real [list proc accdlg::ask_name {} [info body accdlg::ask_name]]   ;# used at the end
proc accdlg::ask_name {} { return $::new_name }
proc accdlg::ask_remove {name} { return $::delete_mail }
# The question about a changed server: "same", "other" or "" (cancelled)
rename accdlg::ask_mailbox accdlg::ask_mailbox_real
proc accdlg::ask_mailbox {name folder {is_new 0}} {
    lappend ::asked $name
    set ::asked_new $is_new
    return $::mailbox
}
set asked {}
set asked_new ""
set mailbox same

set version test                         ;# kielmail.tcl sets it, settings::save writes it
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

# --- Helpers ---------------------------------------------------------------------

# Start again: these accounts are saved, each with one local mail.
# accounts: {name address password name address password ...}
proc setup {accounts} {
    catch {destroy .accounts}
    file delete -force $::home/.config $::home/.local $::home/ring $::home/ring-locked
    file mkdir $::home/ring
    set settings::data [dict create]
    set ::messages {}
    set ::asked {}
    set ::answer ok
    set ::fetch_busy 0
    foreach {name address password} $accounts {
        set id [accounts::create $name]
        foreach {key value} [list address $address imap_server imap.example.org \
                smtp_server smtp.example.org imap_user $address smtp_user $address] {
            accounts::put $id $key $value
        }
        keyring::store $address $password
        folderops::make_maildir [folders::path $id INBOX]
        close [open [folders::path $id INBOX]/cur/mail:2,S w]
    }
    settings::save
    toolconf::write_all
    accdlg::show
    update
}
# Select an account in the dialog and type values into its form
proc edit {id args} {
    .accounts.f.left.tv selection set $id
    update
    foreach {key value} $args {
        set accdlg::form($key) $value
    }
}
proc add {name args} {
    set ::new_name $name
    accdlg::add
    update
    foreach {key value} $args {
        set accdlg::form($key) $value
    }
}
proc remove {id {delete_mail 0}} {
    edit $id
    set ::delete_mail $delete_mail
    accdlg::remove
    update
}
# The whole keyring as a list {entry password ...}
proc ring {} {
    set result {}
    foreach file [lsort [glob -nocomplain -directory $::home/ring *]] {
        lappend result [file tail $file] [keyring::lookup [file tail $file]]
    }
    return $result
}
proc has_mail {id} { return [file exists [folders::path $id INBOX]/cur/mail:2,S] }
# Ids and addresses in the settings file itself, not in memory
proc on_disk {} {
    set result {}
    dict for {section keys} [settings::parse_file $settings::file] {
        if {[string match "account *" $section]} {
            lappend result [string range $section 8 end] [dict get $keys address]
        }
    }
    return $result
}
set server {imap_server imap.example.org smtp_server smtp.example.org}

# --- Passwords (KH1) -----------------------------------------------------------------
# Removed and created again with the same address
setup {Alt a@example.org alt}
remove alt
add Neu address a@example.org password neu {*}$server
accdlg::save
expect "neu angelegt mit gleicher Adresse: Passwort da" [ring] {a@example.org neu}
expect "  gespeichert" [on_disk] {neu a@example.org}

# Two accounts with the same address, one is removed
setup {Eins a@example.org geheim Zwei a@example.org geheim}
remove eins
accdlg::save
expect "gleiche Adresse, eins entfernt: Passwort bleibt" [ring] {a@example.org geheim}

# Two accounts with the same address, the new password typed in the first
setup {Eins a@example.org geheim Zwei a@example.org geheim}
edit eins password neu
accdlg::save
expect "gleiche Adresse, neues Passwort gilt" [ring] {a@example.org neu}

# A gets the address of B, B a new one
setup {Eins a@example.org pw-a Zwei b@example.org pw-b}
edit eins address b@example.org
edit zwei address c@example.org
accdlg::save
expect "Adresse weitergegeben" [ring] {b@example.org pw-a c@example.org pw-b}

# Both swap their addresses, and storing the second one fails: everything
# as before, and it works when tried again
setup {Eins a@example.org pw-a Zwei b@example.org pw-b}
edit eins address b@example.org
edit zwei address a@example.org
set fd [open $home/ring-locked w]
puts $fd a@example.org
close $fd
accdlg::save
expect "Schlüsselbund streikt: Meldung" [llength $messages] 1
expect "  Passwörter unverändert" [ring] {a@example.org pw-a b@example.org pw-b}
expect "  Datei unverändert" [on_disk] {eins a@example.org zwei b@example.org}
file delete $home/ring-locked
accdlg::save
expect "  zweiter Versuch tauscht" [ring] {a@example.org pw-b b@example.org pw-a}

# --- Settings that cannot be written (KM1) -------------------------------------------
setup {Eins a@example.org pw-a Zwei b@example.org pw-b}
accounts::set_signature eins Gruß
# A folder in the place of the temporary file: only this file cannot be written
set blocker $settings::file.tmp
remove eins 1
edit zwei address c@example.org
file mkdir $blocker
accdlg::save
file delete $blocker
expect "Speichern scheitert: eine Meldung" [llength $messages] 1
expect "  Passwörter bleiben" [ring] {a@example.org pw-a b@example.org pw-b}
expect "  Mails bleiben" [has_mail eins] 1
expect "  Signatur bleibt" [accounts::signature eins] Gruß
expect "  Dialog bleibt offen" [accdlg::is_open] 1
if {[accdlg::is_open]} {
    accdlg::save
}
expect "  zweiter Versuch: gespeichert" [on_disk] {zwei c@example.org}
expect "  Passwörter" [ring] {c@example.org pw-b}
expect "  Mails des entfernten Kontos weg" [has_mail eins] 0
expect "  die anderen nicht" [has_mail zwei] 1

# --- CardDAV (KM5, KN8) ----------------------------------------------------------------
setup {Eins a@example.org alt}
edit eins carddav_url https://dav.example.org/
accdlg::save
expect "CardDAV: Kopie des Mailpassworts" [ring] {a@example.org alt carddav:a@example.org alt}
accdlg::show
edit eins password neu
accdlg::save
expect "  neues Mailpasswort gilt auch dort" [ring] {a@example.org neu carddav:a@example.org neu}
accdlg::show
edit eins carddav_password eigenes
accdlg::save
accdlg::show
edit eins password neuer
accdlg::save
expect "  eigenes Passwort bleibt" [ring] {a@example.org neuer carddav:a@example.org eigenes}
accdlg::show
edit eins carddav_url ""
accdlg::save
expect "  Adresse geleert: Passwort weg" [ring] {a@example.org neuer}

# --- Another server or another mailbox (KM11) ---------------------------------------------
# All folders with mails below the mail folder of KielMail
proc mail_folders {} {
    return [lsort [lmap file [glob -nocomplain $accounts::maildir_root/*/INBOX/cur/mail*] {
        lindex [split $file /] end-3
    }]]
}
set today [clock format [clock seconds] -format %Y-%m-%d]

setup {Eins a@example.org pw}
edit eins sender_name Dieter smtp_server neu.example.org imap_server IMAP.example.org
accdlg::save
expect "gleiches Postfach: keine Frage" $asked {}

setup {Eins a@example.org pw}
edit eins imap_server neu.example.org
set mailbox ""
accdlg::save
expect "neuer Server: Frage" $asked Eins
expect "  Abbrechen: Dialog bleibt offen" [accdlg::is_open] 1
expect "  nichts gespeichert" [dict get [settings::parse_file $settings::file] "account eins" imap_server] imap.example.org
set mailbox same
if {[accdlg::is_open]} {
    accdlg::save
}
expect "  dasselbe Postfach: Mails bleiben" [mail_folders] eins

setup {Eins a@example.org pw Zwei b@example.org pw}
edit eins imap_user anders
set mailbox other
accdlg::save
expect "anderer Benutzer, anderes Postfach: Frage" $asked Eins
expect "  alter Ordner umbenannt, Mails da" [mail_folders] [list eins.old-$today zwei]
expect "  neuer Ordner leer" [glob -nocomplain [accounts::maildir eins]/*] {}
expect "  neuer Ordner ist da" [file isdirectory [accounts::maildir eins]] 1

# The same again on the same day
folderops::make_maildir [folders::path eins INBOX]
close [open [folders::path eins INBOX]/cur/mail:2,S w]
accdlg::show
edit eins imap_user nochmal
accdlg::save
expect "  zweites Mal am selben Tag" [mail_folders] [list eins.old-$today eins.old-$today-2 zwei]

# The settings cannot be written: the folder gets its old name back
setup {Eins a@example.org pw}
edit eins imap_user anders
file mkdir $blocker
accdlg::save
file delete $blocker
expect "  Speichern scheitert: Ordner wie vorher" [mail_folders] eins

# Never fetched, e.g. a typing error in the server: nothing to ask
setup {Eins a@example.org pw}
file delete -force [accounts::maildir eins]
edit eins imap_server neu.example.org
accdlg::save
expect "noch nie abgerufen: keine Frage" $asked {}

# A new account with the name of a removed one, whose mails were kept
foreach {answer_now folders} [list \
        ""    eins \
        same  eins \
        other eins.old-$today] {
    setup {Eins a@example.org pw}
    remove eins
    accdlg::save
    accdlg::show
    add Eins address n@example.org password neu {*}$server
    set mailbox $answer_now
    accdlg::save
    expect "neues Konto, alte Mails, Antwort \"$answer_now\": Frage" [list $asked $asked_new] {Eins 1}
    expect "  Ordner mit den alten Mails" [mail_folders] $folders
    expect "  gespeichert" [on_disk] [expr {$answer_now eq "" ? "" : "eins n@example.org"}]
}
# Without old mails there is nothing to ask
setup {Eins a@example.org pw}
add Neu address n@example.org password neu {*}$server
accdlg::save
expect "neues Konto ohne alte Mails: keine Frage" $asked {}

# --- The keyring does not answer (KM6) or is not running (KM7) ------------------------------
# Is the stand-in for secret-tool still waiting?
proc hanging {} {
    if {[catch {
        set fd [open $::home/hanging]
        set process [gets $fd]
        close $fd
    }]} {
        return "nie gestartet"
    }
    return [file exists /proc/$process]
}
proc touch {name} { close [open $::home/$name w] }
# Write a stand-in for a program
proc tool {name script} {
    set fd [open $::home/bin/$name w]
    puts $fd "#!/bin/sh\n$script"
    close $fd
    file attributes $::home/bin/$name -permissions 0755
}
# Counts while the window is alive
proc tick {} {
    incr ::ticks
    set ::ticking [after 50 tick]
}
foreach {what button} {Speichern save "Verbindung prüfen" check} {
    setup {Privat a@example.org geheim}
    edit privat name Neu
    touch ring-hang
    file delete $home/hanging
    set ticks 0
    tick
    after 1000 {.accounts.f.btn.cancel invoke}
    set start [clock milliseconds]
    .accounts.f.btn.$button invoke
    after cancel $ticking
    expect "$what bei gesperrtem Schlüsselbund: Fenster lebt" [expr {$ticks > 10}] 1
    expect "  Abbrechen beendet das Warten" [expr {[clock milliseconds] - $start < 4000}] 1
    expect "  secret-tool ist beendet" [hanging] 0
    expect "  ohne eine Meldung" $messages {}
    expect "  Dialog bleibt offen und ist frei" \
        [list [winfo exists .accounts] $accdlg::busy [.accounts.f.btn.save instate disabled]] {1 0 0}
    file delete $home/ring-hang
    expect "  nichts gespeichert, Passwort noch da" [list [accounts::get privat name] [ring]] \
        {Privat {a@example.org geheim}}
}
# A program started by secret-tool may go on: it must not hold us up
set real_tool [file join $home bin secret-tool]
file rename $real_tool $real_tool.keep
tool secret-tool {sleep 5}
after 500 keyring::cancel
set start [clock milliseconds]
catch {keyring::lookup a@example.org}
expect "Abbrechen wartet nicht auf Unterprozesse" [expr {[clock milliseconds] - $start < 3000}] 1
file rename -force $real_tool.keep $real_tool
# Without "Cancel" there is a time limit
setup {Privat a@example.org geheim}
touch ring-hang
set keyring::wait_ms 500
after 4000 {.accounts.f.btn.cancel invoke}
accdlg::save
after cancel {.accounts.f.btn.cancel invoke}
expect "Zeitgrenze: Meldung" $messages {{Das Passwort konnte nicht aus dem Schlüsselbund gelesen werden.}}
set keyring::wait_ms 120000
file delete $home/ring-hang
# No keyring at all: say that, and not "no password has been entered"
setup {Privat a@example.org geheim}
touch ring-absent
edit privat name Neu
accdlg::save
expect "Kein Schlüsselbund: eine Meldung dazu" $messages \
    {{Das Passwort konnte nicht aus dem Schlüsselbund gelesen werden.}}
expect "  nichts gespeichert" [accounts::get privat name] Privat
set messages {}
accdlg::check_connection
expect "  bei der Prüfung auch" $messages \
    {{Das Passwort konnte nicht aus dem Schlüsselbund gelesen werden.}}
file delete $home/ring-absent
# An entry that is missing is no error
expect "Kein Eintrag: leer" [keyring::lookup gibtsnicht@example.org] ""

# --- While mbsync works on the account (KM12) -----------------------------------------------
setup {Eins a@example.org pw Zwei b@example.org pw}
remove eins 1
set fetch_busy 1
accdlg::save
expect "Abruf läuft: Mails nicht gelöscht" [has_mail eins] 1
expect "  Meldung" $messages [list "Für dieses Konto werden gerade Mails abgerufen. Bitte gleich noch einmal versuchen."]
expect "  nichts gespeichert" [on_disk] {eins a@example.org zwei b@example.org}
set fetch_busy 0
if {[accdlg::is_open]} {
    accdlg::save
}
expect "  danach gelöscht" [has_mail eins] 0

setup {Eins a@example.org pw}
edit eins imap_user anders
set fetch_busy 1
accdlg::save
expect "Abruf läuft: Ordner nicht umbenannt" [mail_folders] eins
expect "  nichts gespeichert" [dict get [settings::parse_file $settings::file] "account eins" imap_user] a@example.org

setup {Eins a@example.org pw}
remove eins
set fetch_busy 1
accdlg::save
expect "Abruf läuft, Mails behalten: entfernen geht" [on_disk] {}
expect "  Mails sind noch da" [has_mail eins] 1

# --- The dialog works on a copy of its own (KH2) --------------------------------------------
# Something else saves the settings while the dialog has unsaved changes
setup {Eins a@example.org pw Zwei b@example.org pw}
edit eins address neu@example.org
edit zwei                                ;# takes over the form of the first
add Drei address c@example.org password pw {*}$server
edit eins
expect "Dialog offen: Konten im Programm unverändert" \
    [lmap id [accounts::ids] {accounts::get $id address}] {a@example.org b@example.org}
settings::put general mode dark
settings::save
expect "  nichts Ungespeichertes in der Datei" [on_disk] {eins a@example.org zwei b@example.org}
expect "  Liste zeigt die Änderungen" [.accounts.f.left.tv item eins -text] "Eins\nneu@example.org"
accdlg::cancel
expect "Abbrechen: Konten wie vorher" \
    [lmap id [accounts::ids] {accounts::get $id address}] {a@example.org b@example.org}
expect "  fremde Änderung bleibt" [settings::get general mode] dark

# Save: the changes of the dialog and those made meanwhile, both count
setup {Eins a@example.org pw Zwei b@example.org pw}
edit eins sender_name Dieter
settings::put general mode light
accounts::put eins addresses_collected 1 ;# e.g. after the first fetch
remove zwei
accdlg::save
settings::load
expect "Speichern: Änderung im Dialog" [accounts::get eins sender_name] Dieter
expect "  und die von außerhalb" \
    [list [settings::get general mode] [accounts::get eins addresses_collected]] {light 1}
expect "  entferntes Konto weg" [accounts::ids] eins

# "Check connection" uses what is typed in the dialog, not what is saved.
# The stand-in for mbsync keeps the configuration it gets.
foreach {tool script} {
    mbsync {cp "$2" "$HOME/seen"; echo INBOX; echo Sent}
    msmtp  {exit 0}
} {
    set fd [open [file join $home bin $tool] w]
    puts $fd "#!/bin/sh\n$script"
    close $fd
    file attributes [file join $home bin $tool] -permissions 0755
}
setup {Eins a@example.org pw}
add Neu address n@example.org password pw imap_server neu.example.org smtp_server smtp.example.org
accdlg::check_connection
set fd [open $home/seen]
expect "Verbindung prüfen: Werte aus dem Dialog" [regexp {Host neu.example.org} [read $fd]] 1
close $fd
expect "  Ordner vorgeschlagen" $accdlg::form(folder_sent) Sent
expect "  Prüfeintrag wieder weg" [ring] {a@example.org pw}
accdlg::cancel

# --- Errors while checking (KM8), cancel and quit (KM9), notes of mbsync (KN7) ---
proc free {} { return [list $accdlg::busy [.accounts.f.btn.save instate disabled] [grab current .accounts]] }
# The files of the check cannot be written
setup {Eins a@example.org pw}
rename toolconf::write_file write_file_real
proc toolconf::write_file {path content} { error "Kein Platz mehr" }
foreach {what command} {"Verbindung prüfen" accdlg::check_connection Testmail accdlg::send_test_mail} {
    set messages {}
    catch $command
    expect "$what, Platte voll: Meldung" [llength $messages] 1
    expect "  Dialog ist wieder frei" [free] {0 0 {}}
    expect "  Prüfeintrag wieder weg" [ring] {a@example.org pw}
}
rename toolconf::write_file ""
rename write_file_real toolconf::write_file

# mbsync hangs: "Cancel" ends it. Not in the list: the notes of mbsync.
set check $home/.cache/kielmail/check
foreach {what how} {
    "Abbrechen" {.accounts.f.btn.cancel invoke}
    "Beenden"   {accdlg::stop_check}
} {
    tool mbsync {echo $$ >"$HOME/hanging"; exec sleep 30}
    setup {Eins a@example.org pw}
    after 800 $how
    set guard [after 6000 {catch {exec pkill -P [pid] sleep}}]
    set start [clock milliseconds]
    accdlg::check_connection
    after cancel $guard
    expect "$what während der Prüfung: sofort zu Ende" [expr {[clock milliseconds] - $start < 4000}] 1
    expect "  mbsync ist beendet" [hanging] 0
    expect "  Prüfeintrag und Dateien weg" [list [ring] [file exists $check]] {{a@example.org pw} 0}
    expect "  keine Meldung, Dialog frei" [list $messages [free]] {{} {0 0 {}}}
}
tool mbsync {echo "Notice: something is deprecated" >&2; echo INBOX; echo Sent}
setup {Eins a@example.org pw}
accdlg::check_connection
expect "Hinweise von mbsync sind keine Ordner" $accdlg::folders(eins) {INBOX Sent}
tool mbsync {echo "Error: login failed" >&2; exit 1}
set details ""
rename tk_messageBox tk_messageBox_test
proc tk_messageBox {args} { set ::details [dict get $args -detail]; return ok }
accdlg::check_connection
expect "Fehler von mbsync wird gezeigt" [string match "*login failed*" $details] 1
rename tk_messageBox ""
rename tk_messageBox_test tk_messageBox
accdlg::cancel

tool mbsync {echo INBOX; echo Sent}
# --- The GnuPG key is not found at the moment (KM10) ---
set key 0123456789ABCDEF0123456789ABCDEF01234567
setup {Eins a@example.org pw Zwei b@example.org pw}
accdlg::cancel
accounts::put eins gpg_key $key
accounts::put eins gpg_sign 1
settings::save
accdlg::show
edit eins
expect "Schlüssel nicht gefunden: wird gesagt" $accdlg::form(gpg_label) "89ABCDEF01234567 (nicht gefunden)"
edit zwei
expect "  anderes Konto: keiner" $accdlg::form(gpg_label) "(keiner)"
accdlg::save
expect "  Speichern behält ihn" [accounts::get eins gpg_key] $key
accdlg::show
edit eins gpg_label "(keiner)"
accdlg::save
expect "  bewusst abgewählt: weg" [accounts::get eins gpg_key] ""

# --- Intervals (KN1) and ports (KN2) that are no plain numbers ---
foreach {typed stored} {08 8 " 15 " 15 0030 30} {
    setup {Eins a@example.org pw}
    edit eins fetch_minutes $typed carddav_url https://dav.example.org/ carddav_minutes $typed
    accdlg::save
    expect "Intervall \"$typed\"" [list [accounts::get eins fetch_minutes] [accounts::get eins carddav_minutes]] \
        [list $stored $stored]
}
foreach typed {"15 min" "" -5 0 1.5} {
    setup {Eins a@example.org pw}
    edit eins fetch_minutes $typed
    accdlg::save
    expect "Intervall \"$typed\": abgelehnt" [list $messages [winfo exists .accounts]] \
        {{{Bitte das Konto „Eins“ prüfen:}} 1}
    accdlg::cancel
}
setup {Eins a@example.org pw}
edit eins fetch_auto 0 fetch_minutes quatsch
accdlg::save
expect "Nur von Hand abrufen: Zahl ist egal" [accounts::get eins fetch_minutes] 0
setup {Eins a@example.org pw}
edit eins carddav_minutes quatsch
accdlg::save
expect "Ohne CardDAV: Zahl ist egal" [winfo exists .accounts] 0

foreach {port valid} {993 1 010 0 0993 0 65535 1 65536 0 0 0 "" 0 143a 0} {
    expect "Port \"$port\" gültig" [accounts::valid_port $port] $valid
}

# --- The provider is only recognized when the address is complete (KN3) ---
# Type an address key by key, then leave the field
proc type_address {text} {
    set entry .accounts.f.nb.general.address
    focus -force $entry
    $entry delete 0 end
    foreach char [split $text ""] {
        $entry insert end $char
        update
    }
    focus -force .accounts.f.nb.general.name
    update
}
setup {}
add Neu
type_address info@web.design
expect "info@web.design ist nicht WEB.DE" \
    [list $accdlg::form(provider) $accdlg::form(imap_server)] {{} {}}
type_address info@web.de
expect "info@web.de schon" $accdlg::form(provider) web.de
expect "  Benutzer folgt der Adresse" $accdlg::form(imap_user) info@web.de
type_address info@example.org
type_address info@posteo.de
expect "anderer Anbieter: seine Server" $accdlg::form(imap_server) posteo.de
set accdlg::form(imap_server) mein.server.example
type_address info@web.de
expect "eigener Server bleibt" $accdlg::form(imap_server) mein.server.example
accdlg::cancel

# --- Closing the dialog while a small question is open (KN4), Enter (KN5) ---
rename accdlg::ask_name accdlg::ask_name_test
eval $ask_name_real
setup {Eins a@example.org pw}
after 300 {.accounts.f.left.pm.add invoke}
after 700 {accdlg::cancel}
set guard [after 2500 {set accdlg::answer stuck}]
after 1000 {set ::go 1}
vwait ::go
expect "Dialog geschlossen: Frage ist beantwortet" [list $accdlg::answer [winfo exists .accounts.ask]] {cancel 0}
after cancel $guard
set accdlg::answer cancel
accdlg::show
update
after 300 {set accdlg::newname Neu; set accdlg::answer ok}
accdlg::add
expect "  danach legt + ein Konto an" [llength [.accounts.f.left.tv children {}]] 2
foreach {button count} {cancel 2 ok 3} {
    after 300 [list apply {{button} {
        set accdlg::newname Drittes
        focus -force .accounts.ask.f.$button
        update
        event generate .accounts.ask.f.$button <Return>
    }} $button]
    accdlg::add
    expect "Enter auf \"$button\"" [llength [.accounts.f.left.tv children {}]] $count
}
after 300 {
    set accdlg::newname Viertes
    focus -force .accounts.ask.f.e
    update
    event generate .accounts.ask.f.e <Return>
}
accdlg::add
expect "Enter im Eingabefeld legt an" [llength [.accounts.f.left.tv children {}]] 4
accdlg::cancel
# The same rule for the button "Cancel" of every other dialog
toplevel .d
ttk::button .d.cancel -command {lappend pressed cancel}
pack .d.cancel
bind .d <Return> {lappend pressed save}
set pressed {}
update
focus -force .d.cancel
event generate .d.cancel <Return>
destroy .d
expect "Enter auf einem Knopf: nur dieser" $pressed cancel
rename accdlg::ask_name ""
rename accdlg::ask_name_test accdlg::ask_name

# --- A folder emptied on purpose is not filled in again (KN6) ---
setup {Eins a@example.org pw Zwei b@example.org pw}
edit eins
accdlg::check_connection
expect "Prüfung schlägt Gesendet vor" $accdlg::form(folder_sent) Sent
edit eins folder_sent ""
edit zwei
edit eins
expect "Bewusst geleert: bleibt leer" $accdlg::form(folder_sent) ""
expect "  Liste zum Auswählen ist noch da" [.accounts.f.nb.folders.folder_sent cget -values] {INBOX Sent}
accdlg::cancel

# --- CardDAV without encryption (KN13) ---
foreach {url reply questions saved} {
    http://dav.example.org/  no  1 0
    http://dav.example.org/  yes 1 1
    https://dav.example.org/ no  0 1
    http://localhost:5232/   no  0 1
    http://127.0.0.1:5232/a/ no  0 1
} {
    setup {Eins a@example.org pw}
    edit eins carddav_url $url
    set answer $reply
    accdlg::save
    expect "CardDAV $url ($reply): Rückfrage, gespeichert" \
        [list [llength $messages] [expr {[accounts::get eins carddav_url] ne ""}]] [list $questions $saved]
    accdlg::cancel
}
# Not asked again for an address that was saved like this before
setup {Eins a@example.org pw}
accdlg::cancel
accounts::put eins carddav_url http://dav.example.org/
settings::save
accdlg::show
edit eins name Neu
accdlg::save
expect "schon gespeicherte Adresse: keine Rückfrage" $messages {}

# --- Domains with umlauts in the form xn--... ---
foreach address {info@xn--mller-kva.example info@xn--mller-kva.xn--p1ai} {
    setup {}
    add Neu address $address password pw \
        imap_server imap.xn--mller-kva.example smtp_server smtp.xn--mller-kva.example
    set accdlg::form(aliases) [string map {info@ verein@} $address]
    accdlg::save
    expect "Dialog nimmt $address an" [list $messages [on_disk] [ring]] \
        [list {} [list neu $address] [list $address pw]]
    catch {accdlg::cancel}
}

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
