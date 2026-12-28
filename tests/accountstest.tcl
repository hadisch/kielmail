#!/usr/bin/env tclsh
# KielMail - test of accounts, keyring and generated configuration files.
# Runs without a window. Uses a temporary home folder, so the real
# settings are not touched, and only the test address test@example.org.
# Needs a running and unlocked keyring (Secret Service).
# Usage: tclsh tests/accountstest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings, signatures and configs go there
set home [file join [pwd] accountstest-home-[pid]]
file mkdir $home
set env(HOME) $home

source -encoding utf-8 [file join $root lib settings.tcl]
source -encoding utf-8 [file join $root lib i18n.tcl]
i18n::init [file join $root msgs] en
# toolconf.tcl asks which programs are installed
source -encoding utf-8 [file join $root lib syscheck.tcl]
syscheck::run
source -encoding utf-8 [file join $root lib keyring.tcl]
source -encoding utf-8 [file join $root lib accounts.tcl]
source -encoding utf-8 [file join $root lib toolconf.tcl]
source -encoding utf-8 [file join $root lib providers.tcl]

set version test                         ;# kielmail.tcl sets it, settings::save writes it
set failed 0
# Compare a result with the expected value and print the outcome
proc expect {what result expected} {
    if {$result eq $expected} {
        puts "ok      $what"
    } else {
        puts "FEHLER  $what: got \"$result\", expected \"$expected\""
        incr ::failed
    }
}

# --- Provider list ---
providers::load [file join $root data providers.conf]
expect "providers in file" [providers::ids] {united-domains posteo mailbox.org gmx web.de freenet ionos strato mail.de disroot murena}
expect "posteo by domain"     [providers::for_address dieter@posteo.at] posteo
expect "domain in capitals"   [providers::for_address Dieter@GMX.DE] gmx
expect "own domain unknown"   [providers::for_address dieter@zavb.de] ""
expect "incomplete address"   [providers::for_address dieter@] ""
expect "server of web.de"     [providers::get web.de smtp_server] smtp.web.de
expect "freenet by domain"    [providers::for_address dieter@freenet.de] freenet
expect "murena by e.email"    [providers::for_address dieter@e.email] murena
# Every provider must pass the same checks as an account
foreach p [providers::ids] {
    expect "$p: valid servers" [expr {[accounts::valid_host [providers::get $p imap_server]]
        && [accounts::valid_host [providers::get $p smtp_server]]
        && [accounts::valid_port [providers::get $p imap_port]]
        && [accounts::valid_port [providers::get $p smtp_port]]
        && [providers::get $p imap_security] in {ssl starttls}
        && [providers::get $p smtp_security] in {ssl starttls}}] 1
}

# --- Ids from account names ---
expect "id from name"       [accounts::make_id "Privat Schönberg"] privat-schoenberg
expect "id special chars"   [accounts::make_id "  Verein (SV) – Kasse!"] verein-sv-kasse
expect "id without letters" [accounts::make_id "!!!"] account

# --- Create an account ---
set id [accounts::create "Test Konto"]
expect "created id" $id test-konto
expect "second id is unique" [accounts::make_id "Test Konto"] test-konto-2
expect "default port" [accounts::get $id imap_port] 993
foreach {key value} {
    address test@example.org  sender_name "Test User"
    imap_server imap.example.org  imap_user test-0001
    smtp_server smtp.example.org  smtp_user test-0001  smtp_port 587
    smtp_security starttls
} {
    accounts::put $id $key $value
}
expect "check of valid account" [accounts::check $id] {}

# --- Checks against values that could break the config files ---
accounts::put $id imap_user "bad\"user"
expect "quote in user name" [llength [accounts::check $id]] 1
accounts::put $id imap_user test-0001
accounts::put $id address "test@example.org\"; rm -rf ~"
expect "shell characters in address" [accounts::valid_address [accounts::get $id address]] 0
accounts::put $id address test@example.org

# --- Signature keeps spaces at line ends ---
set sig "Test User\nLine with space at end \n"
accounts::set_signature $id $sig
expect "signature unchanged" [accounts::signature $id] $sig

# --- Settings file round trip ---
settings::save
settings::load
expect "account after reload" [accounts::ids] $id
expect "value after reload" [accounts::get $id smtp_port] 587

# --- Keyring ---
set pw "Te st \$pw\"\[x\]"           ;# spaces and special characters
set err [keyring::store test@example.org $pw]
if {$err ne ""} {
    puts "FEHLER  keyring: $err"
    puts "        (is a keyring running and unlocked?)"
    incr failed
} else {
    expect "password from keyring" [keyring::lookup test@example.org] $pw
}

# --- Generated configuration files ---
expect "no problems" [toolconf::write_all] {}
expect "mbsyncrc only for user" [file attributes [toolconf::mbsyncrc] -permissions] 00600
set fd [open [toolconf::mbsyncrc]]; set mbsync [read $fd]; close $fd
set fd [open [toolconf::msmtprc]];  set msmtp  [read $fd]; close $fd
expect "mbsync PassCmd" [regexp {PassCmd "secret-tool lookup service kielmail account test@example.org"} $mbsync] 1
expect "msmtp STARTTLS" [regexp {tls_starttls on} $msmtp] 1
expect "no password in files" [string first $pw "$mbsync$msmtp"] -1
# msmtp itself must accept the file (syntax check, no connection). It asks
# the keyring for the password, so without a usable keyring this is skipped.
if {$err eq ""} {
    expect "msmtp reads its file" [catch {exec msmtp -C [toolconf::msmtprc] -a $id -P </dev/null}] 0
    accounts::put $id smtp_user {FIRMA\dieter}
    toolconf::write_all
    expect "msmtp takes the backslash" [regexp -line {^user *= *FIRMA\\dieter$} \
        [exec msmtp -C [toolconf::msmtprc] -a $id -P </dev/null]] 1
} else {
    puts "skip    msmtp reads its file (keyring not available)"
}
puts "\n--- mbsyncrc ---\n$mbsync\n--- msmtprc ---\n$msmtp"

# --- Remove the account ---
settings::remove_section "account $id"
accounts::delete_data $id 1
accounts::forget_passwords test@example.org
expect "account removed" [accounts::ids] {}
expect "password removed" [keyring::lookup test@example.org] ""
expect "signature removed" [file exists [accounts::signature_file $id]] 0
expect "mail folder removed" [file exists [accounts::maildir $id]] 0

file delete -force $home
puts [expr {$failed ? "\n$failed Fehler" : "\nAlle Tests bestanden"}]
exit [expr {$failed > 0}]
