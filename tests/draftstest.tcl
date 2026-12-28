#!/usr/bin/env tclsh
# KielMail - test of lib/drafts.tcl (save, replace, delete).
# Runs without a window. Uses a temporary home folder and only addresses
# at example.org. Sends nothing and does not talk to a server.
# Usage: tclsh tests/draftstest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and mails go there
set home [file join [pwd] draftstest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders message mailops threads gpg cardview attach outgoing reply forward send folderops drafts} {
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

# --- Save: all fields are in the mail ---
set r [drafts::store [fields $privat "Hallo Jürgen\n\n-- \nDieter" \
    to {"Müller, Eva" <eva@example.org>} cc c@example.org bcc geheim@example.org \
    subject "Prüfung" in_reply_to <a@example.org> \
    references "<z@example.org> <a@example.org>"] ""]
set file [lindex [files $privat] 0]
expect "one file"         [llength [files $privat]] 1
expect "flags D and S"    [string match *:2,DS $file] 1
expect "in cur/"          [file tail [file dirname $file]] cur
expect "reference finds it" [drafts::find $r] [list $file]
set header [message::header $file]
expect "To"               [dict get $header to] {Müller, Eva <eva@example.org>}
expect "Cc"               [dict get $header cc] c@example.org
expect "Subject"          [dict get $header subject] "Prüfung"
expect "Bcc stays"        [string trim [exec mhdr -h bcc $file]] geheim@example.org
expect "In-Reply-To"      [string trim [exec mhdr -h in-reply-to $file]] <a@example.org>
expect "References"       [string trim [exec mhdr -h references $file]] "<z@example.org> <a@example.org>"
expect "text"             [message::body $file] "Hallo Jürgen\n\n-- \nDieter"

# --- Save again after mbsync renamed the file ---
set renamed [string map {:2,DS ,U=7:2,DS} $file]
file rename $file $renamed
expect "found after rename" [drafts::find $r] [list $renamed]
set r [drafts::store [fields $privat "Zweite Fassung" to a@example.org] $r]
expect "replaced, one file" [llength [files $privat]] 1
expect "new text"         [message::body [lindex [files $privat] 0]] "Zweite Fassung"

# --- A similar name is another mail ---
lassign $r rid rfolder rbase
set other [file join [folders::path $privat Drafts] cur "${rbase}1:2,DS"]
close [open $other w]
expect "similar name not found" [llength [drafts::find $r]] 1
file delete $other

# --- Without recipients and subject ---
set empty [drafts::store [fields $privat "Nur Text"] $r]
expect "draft without recipients" [llength [drafts::find $empty]] 1
set r $empty

# --- Failures keep the old draft ---
expect "no drafts folder" [catch {drafts::store [fields $leer Text] ""} err] 1
expect "its message"      $err "Dieses Konto hat keinen Entwürfe-Ordner."
expect "attachment missing" [catch {drafts::store [fields $privat Neu \
    attachments [list $home/fehlt.pdf]] $r}] 1
expect "old draft still there" [message::body [lindex [drafts::find $r] 0]] "Nur Text"

# --- With an attachment ---
set path [file join $home plan.txt]
set fd [open $path w]
puts -nonewline $fd "Inhalt"
close $fd
set r [drafts::store [fields $privat Text attachments [list $path]] $r]
set parts [message::attachments [lindex [drafts::find $r] 0]]
expect "attachment in the draft" [dict get [lindex $parts 0] name] plan.txt

# --- Other account in "From": moves to its folder ---
set r [drafts::store [fields $verein "Vom Verein"] $r]
expect "gone from the old account" [llength [files $privat]] 0
expect "in the new account" [llength [files $verein]] 1

# --- Delete waits for a running fetch ---
set ::fetch_busy 1
drafts::remove $r
expect "still there during a fetch" [llength [files $verein]] 1
set ::fetch_busy 0
after 700 {set ::done 1}
vwait ::done
expect "deleted after the fetch" [llength [files $verein]] 0

# --- Open again: every field comes back as it was saved ---
set body "\n\nHallo Jürgen 😀,\n\n> Zitat\n\n-- \nDieter\nKiel"
set values [fields $privat $body \
    to {"Müller, Eva" <eva@example.org>, Hans} cc c@example.org bcc geheim@example.org \
    subject "Prüfung" in_reply_to <a@example.org> \
    references "<z@example.org> <a@example.org>" attachments [list $path]]
set r [drafts::store $values ""]
set file [lindex [drafts::find $r] 0]
set back [drafts::fields $file $privat Drafts]
foreach key {to cc bcc subject in_reply_to references body} {
    expect "back: $key" [dict get $back $key] [dict get $values $key]
}
expect "reference of the file" [dict get $back draft] $r
expect "reference after rename" [drafts::reference $privat Drafts \
    /x/cur/[lindex $r 2],U=9:2,DS] $r
expect "has no HTML" [message::has_html $file] 0

# Saved a second time from what came back: nothing changes
set r2 [drafts::store [dict merge $back [dict create attachments [list $path]]] $r]
set again [drafts::fields [lindex [drafts::find $r2] 0] $privat Drafts]
foreach key {to cc bcc subject in_reply_to references body} {
    expect "second round: $key" [dict get $again $key] [dict get $values $key]
}
drafts::remove_now $r2

# A foreign draft with an HTML part is recognized
set m [file join [folders::path $privat Drafts] cur web:2,DS]
set fd [open $m w]
puts -nonewline $fd "From: i@example.org\nSubject: x\nContent-Type: text/html; charset=utf-8\n\n<p>Hallo</p>\n"
close $fd
expect "has HTML" [message::has_html $m] 1
expect "reference of a foreign name" [lindex [drafts::reference $privat Drafts /x/cur/123.M4,S=9:2,DS] 2] 123.M4
file delete $m

# --- Text attachments are not part of the text ---
set m [file join [folders::path $privat Drafts] cur teile:2,S]
set fd [open $m w]
fconfigure $fd -encoding utf-8 -translation lf
puts -nonewline $fd "From: a@example.org
Subject: x
MIME-Version: 1.0
Content-Type: multipart/mixed; boundary=\"G\"

--G
Content-Type: text/plain; charset=utf-8

Erster Teil
--- 3: text/plain size=6 name=\"falsch.txt\" ---
bleibt
--G
Content-Type: text/plain; name=\"plan.txt\"
Content-Disposition: attachment; filename=\"plan.txt\"

INHALT DES ANHANGS
--G
Content-Type: text/plain; charset=utf-8

Zweiter Teil
--G--
"
close $fd
expect "only the written text" [message::own_text $m] \
    "Erster Teil\n--- 3: text/plain size=6 name=\"falsch.txt\" ---\nbleibt\nZweiter Teil"
expect "reply does not quote it" [string match "*INHALT*" [dict get [reply::fields $m 0] body]] 0
file delete $m

# --- Automatic save stays local; bring back an older version ---
set ::refreshed {}
set r [drafts::store [fields $privat "Bewusst gespeichert"] ""]
set bytes [drafts::read_file $r]
set auto [drafts::store [fields $privat "Automatisch"] $r 0]
expect "local: no fetch planned" $::refreshed 0
expect "one file after the automatic save" [llength [files $privat]] 1
set back [drafts::restore $r $bytes]
drafts::remove_now $auto
expect "old version is back" [message::body [lindex [drafts::find $back] 0]] "Bewusst gespeichert"
expect "bytes unchanged" [expr {[drafts::read_file $back] eq $bytes}] 1
expect "one file after restoring" [llength [files $privat]] 1
expect "missing draft reads empty" [drafts::read_file [list $privat Drafts gibtsnicht]] ""
drafts::remove_now $back

# --- The line breaks of format=flowed never change the text ---
# The text comes back from the saved mail as it was written
proc round {text {account ""}} {
    set r [drafts::store [fields $::privat $text] ""]
    set file [lindex [drafts::find $r] 0]
    set result [dict get [drafts::fields $file $::privat Drafts] body]
    # What the lines look like for a program that does not know flowed
    set ::raw [split [exec mshow -O $file 1] \n]
    drafts::remove_now $r
    return $result
}
set word "Wort "
set long [string repeat $word 14]        ;# 70 characters, the break comes next
foreach {what text} [list \
    "Zeichen > am Umbruch"       "${long}ab > cd und noch mehr Text dahinter" \
    "mehrere > am Umbruch"       "${long}> > >> cd und noch mehr Text dahinter" \
    "-- am Umbruch"              "${long}a -- cd und noch mehr Text dahinter, der lang ist" \
    "-- am Zeilenanfang"         "-- [string repeat x 90] Ende" \
    "doppelte Leerzeichen"       "${long}ab  cd und noch mehr Text dahinter" \
    "From am Umbruch"            "${long}From hier an geht es noch weiter im Text" \
    "eingerückt und lang"        "    ${long}${long}Ende" \
    "nur > und kein guter Platz" "[string repeat x 80] >[string repeat y 80]" \
] {
    expect "Umbruch: $what" [round $text] $text
    expect "  kein Zitat, keine Signatur daraus" \
        [lsearch -all -inline -regexp $raw {^(>|-- $)}] {}
}

# --- Unfinished recipients with umlauts ---
foreach typed [list \
    {Jörg, "Müller, Eva" <eva@example.org>, Bärbel} \
    {"Müller, Eva", "Groß, Änne" <aenne@example.org>} \
    {Jörg <jörg@example>, "Müller, Eva" <eva@example.org>} \
    "[string repeat {Übergröße } 12]Ende, Hans <hans@example.org>" \
] {
    set text $typed
    foreach round {1 2 3} {
        set r [drafts::store [fields $privat Text to $text cc $text] ""]
        set back [drafts::fields [lindex [drafts::find $r] 0] $privat Drafts]
        set text [dict get $back to]
        drafts::remove_now $r
    }
    expect "Empfänger nach drei Runden: [string range $typed 0 30]" $text $typed
    expect "  Kopie auch" [dict get $back cc] $typed
}

# --- Indented lines stay, however often the draft is saved and opened ---
set text "  eingerückt\n From Haus aus\n\n> Zitat\n>   Tabelle  im Zitat\n>> tief\n>>     tiefer\n\n-- \nDieter\n   Kiel\n From Nord"
set back $text
foreach round {1 2 3 4} {
    set back [round $back]
}
expect "Einrückungen nach vier Runden" $back $text
# In the mail that is sent, a quote looks as RFC 3676 wants it
expect "gesendetes Zitat bekommt kein Leerzeichen dazu" [outgoing::flowed ">  a"] ">  a"

# --- Opening a draft or template of another program: nothing gets lost silently ---
source -encoding utf-8 [file join $root lib templates.tcl]
namespace eval convlist { variable id "" }
set convlist::id $privat
namespace eval compose {
    proc window_of_draft {reference} { return "" }
    proc open_window {id values} { incr ::opened; return . }
}
proc tk_messageBox {args} {
    lappend ::messages [dict get $args -message]
    append ::details [expr {[dict exists $args -detail] ? [dict get $args -detail] : ""}]
    return ok
}
# A mail as another program would write it, in the drafts folder
proc foreign {name type body} {
    set file [folders::path $::privat Drafts]/cur/$name:2,DS
    set fd [open $file w]
    puts -nonewline $fd "From: ich@example.org\nTo: eva@example.org\nSubject: x\nMIME-Version: 1.0\nContent-Type: $type\n\n$body"
    close $fd
    return $file
}
set image "Content-Type: image/png\nContent-ID: <bild@x>\nContent-Disposition: inline\nContent-Transfer-Encoding: base64\n\niVBORw0KGgo=\n"
set related [foreign bild {multipart/related; boundary="b"} \
    "--b\nContent-Type: text/html\n\n<p>Hallo <img src=\"cid:bild@x\"></p>\n--b\n${image}--b--\n"]
set calendar [foreign termin {multipart/mixed; boundary="b"} \
    "--b\nContent-Type: text/plain\n\nHallo\n--b\nContent-Type: text/calendar\n\nBEGIN:VCALENDAR\n--b\n[string map {inline {attachment; filename="logo.png"}} $image]--b--\n"]
set alternative [foreign beides {multipart/alternative; boundary="b"} \
    "--b\nContent-Type: text/plain\n\nHallo\n--b\nContent-Type: text/html\n\n<p>Hallo</p>\n--b--\n"]
foreach {what file lost} [list "Bild im Text" $related image/png \
        "Termin ohne Namen" $calendar text/calendar "Text und HTML" $alternative ""] {
    foreach open {drafts::open_file templates::open_file} {
        set messages {}
        set details ""
        set opened 0
        $open $file
        expect "$open, $what: geöffnet" $opened 1
        expect "  Hinweis auf fehlende Teile" \
            [list [lsearch -glob $messages "*keinen Dateinamen*"] $details] \
            [expr {$lost eq "" ? {-1 {}} : [list 0 $lost]}]
    }
}

# --- S/MIME: refused like GnuPG, saving would destroy the content ---
foreach {what type refused} {
    "verschlüsselt"   {application/pkcs7-mime; smime-type=enveloped-data; name="smime.p7m"} 1
    "alte Schreibweise" {application/x-pkcs7-mime; name="smime.p7m"} 1
    "gewöhnliche Mail"  {text/plain} 0
} {
    set file [foreign smime $type "MIAGCSqGSIb3DQEHA6CAMIACAQAxggF\n"]
    foreach open {drafts::open_file templates::open_file} {
        set messages {}
        set opened 0
        $open $file
        expect "S/MIME, $what, $open: abgelehnt mit Meldung" \
            [list [expr {!$opened}] [llength $messages]] [list $refused $refused]
    }
}

# --- Attachments with special names ---
file mkdir $home/a>b
set paths {}
foreach name {a>b/plan.pdf a>b/x>y.pdf .profile {mit leer.txt}} {
    set fd [open $home/$name w]
    puts -nonewline $fd "Inhalt $name"
    close $fd
    lappend paths $home/$name
}
# An attached mail with 8-bit text (more in attachedmailtest.tcl)
set fd [open $home/post.eml wb]
puts -nonewline $fd "From: a@example.org\nSubject: innen\n\nInhalt post.eml"
close $fd
lappend paths $home/post.eml
set text "Anhänge"
foreach round {1 2 3} {
    set r [drafts::store [fields $privat $text attachments $paths] ""]
    set file [lindex [drafts::find $r] 0]
    lassign [forward::copy_attachments $file 1] folder paths bad
    drafts::remove_now $r
}
expect "Namen der Anhänge" [lmap p $paths {file tail $p}] {plan.pdf x_y.pdf .profile {mit leer.txt} post.eml}
expect "  Inhalt" [lmap p $paths {
    set fd [open $p]; set c [read $fd]; close $fd; regsub {^From.*\n\n} $c "" c; set c
}] {{Inhalt a>b/plan.pdf} {Inhalt a>b/x>y.pdf} {Inhalt .profile} {Inhalt mit leer.txt} {Inhalt post.eml}}
expect "  nichts bleibt liegen" [glob -nocomplain -directory $attach::dir link*] {}
expect "fremde Namen: Punkt weg" [lmap n {.profile ..x ../.y . .. ...} {attach::safe_name $n}] \
    {profile x y Anhang Anhang Anhang}
expect "eigene Namen: nur ein Punkt bleibt" [lmap n {.profile ..x ../.y . .. ...} {attach::safe_name $n 1}] \
    {.profile .x .y Anhang Anhang Anhang}

# --- The star of a draft stays ---
set r [drafts::store [fields $privat Text] ""]
set file [lindex [drafts::find $r] 0]
file rename $file [string map {:2,DS ,U=4:2,DFS} $file]
set r2 [drafts::store [fields $privat "Text neu"] $r]
expect "Stern bleibt beim Speichern" [string match *:2,DFS [drafts::find $r2]] 1
set back [drafts::restore $r Bytes $r2]
expect "  und beim Verwerfen der Automatik" [string match *:2,DFS [drafts::find $back]] 1
drafts::remove_now $r2
drafts::remove_now $back

# Clean up and report
file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
