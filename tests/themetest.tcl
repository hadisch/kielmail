#!/usr/bin/env wish
# KielMail - prototype of the main window to test theme.tcl.
# Not the real program: no mail access, just the look.
# Usage: wish tests/themetest.tcl

package require Tk
# Repository root: one level above tests/
set root [file dirname [file dirname [file normalize [info script]]]]
source -encoding utf-8 [file join $root lib theme.tcl]
theme::init [file join $root images]

wm title . "KielMail – Theme-Test"
wm geometry . 1180x680

# --- fonts --------------------------------------------------------------------
font create listfont   {*}[font actual TkDefaultFont]
font create listbold   {*}[font actual TkDefaultFont] -weight bold
font create smallfont  {*}[font actual TkDefaultFont] \
    -size [expr {[font actual TkDefaultFont -size] - 1}]
set mono "Courier Prime"
if {$mono ni [font families]} { set mono [font actual TkFixedFont -family] }
font create mailfont -family $mono -size 12

# --- light / dark ---------------------------------------------------------------
set dark 0                                   ;# 0 = light, 1 = dark
proc set_mode {} {
    theme::apply [expr {$::dark ? "dark" : "light"}]
}
proc toggle_mode {} {
    set ::dark [expr {!$::dark}]
    set_mode
}
bind all <Control-d> toggle_mode

# --- menu bar -------------------------------------------------------------------
menu .mb
. configure -menu .mb
foreach {m label} {file Datei edit Bearbeiten view Ansicht msg Nachricht acc Konten help Hilfe} {
    menu .mb.$m -tearoff 0
    .mb add cascade -label $label -menu .mb.$m
}
.mb.file add command -label "Neue Nachricht" -accelerator Strg+N
.mb.file add command -label "Mails abrufen" -accelerator F5
.mb.file add separator
.mb.file add command -label "Beenden" -accelerator Strg+Q -command exit
.mb.view add checkbutton -label "Hell / Dunkel" -accelerator Strg+D \
    -variable dark -command set_mode
.mb.view add checkbutton -label "Zitate immer anzeigen"
.mb.view add command -label "Quelltext anzeigen" -accelerator Strg+U
.mb.msg add command -label "Antworten" -accelerator Strg+R
.mb.msg add command -label "Archivieren" -accelerator a
.mb.acc add command -label "Konten bearbeiten …" -command accounts_dialog
.mb.help add command -label "Über KielMail"

# --- toolbar --------------------------------------------------------------------
ttk::frame .tb -style Toolbar.TFrame -padding {8 5}
ttk::label .tb.logo -image img::kielmail-logo-28 -style Toolbar.TLabel
ttk::button .tb.compose -text "Verfassen" -image img::compose -compound left \
    -style Toolbutton
ttk::separator .tb.s1 -orient vertical
ttk::label .tb.sicon -image img::search -style Toolbar.TLabel
ttk::entry .tb.search -width 24
ttk::separator .tb.s2 -orient vertical
ttk::button .tb.reply    -image img::reply    -style Toolbutton
ttk::button .tb.replyall -image img::replyall -style Toolbutton
ttk::button .tb.forward  -image img::forward  -style Toolbutton
ttk::button .tb.archive  -image img::tb-archive -style Toolbutton
ttk::button .tb.trash    -image img::tb-trash   -style Toolbutton
ttk::label .tb.sun  -image img::sun  -style Toolbar.TLabel
ttk::checkbutton .tb.switch -style Switch.TCheckbutton \
    -variable dark -command set_mode -takefocus 1
ttk::label .tb.moon -image img::moon -style Toolbar.TLabel

pack .tb.logo .tb.compose -side left -padx {0 8}
pack .tb.s1 -side left -fill y -padx 6
pack .tb.sicon .tb.search -side left -padx {0 4}
pack .tb.s2 -side left -fill y -padx 8
pack .tb.reply .tb.replyall .tb.forward -side left
pack .tb.moon .tb.switch .tb.sun -side right -padx 2
pack .tb.trash .tb.archive -side right -padx {0 16}
pack .tb -fill x
ttk::separator .tbline -orient horizontal
pack .tbline -fill x

# --- three columns ----------------------------------------------------------------
ttk::panedwindow .pw -orient horizontal
pack .pw -fill both -expand 1

# Left: folders (ttk::treeview)
ttk::frame .left
ttk::treeview .left.tv -show tree -columns count -selectmode browse
.left.tv column #0 -width 190
.left.tv column count -width 34 -anchor e
ttk::scrollbar .left.sb -orient vertical -command {.left.tv yview}
.left.tv configure -yscrollcommand {.left.sb set}
pack .left.sb -side right -fill y
pack .left.tv -fill both -expand 1

set tv .left.tv
$tv tag configure account -font listbold
$tv tag configure unread  -font listbold
$tv insert {} end -id priv -text "Privat" -open 1 -tags account
foreach {id img text count tags} {
    inbox   inbox   Posteingang 3  unread
    drafts  drafts  Entwürfe    1  {}
    sent    sent    Gesendet    {} {}
    arch    archive Archiv      {} {}
    spam    spam    Spam        12 unread
    trash   trash   Papierkorb  {} {}
    srv     folder  Server-Meldungen 2 unread
    bills   folder  Rechnungen  {} {}
} {
    $tv insert priv end -id $id -text " $text" -image img::$img \
        -values [list $count] -tags $tags
}
$tv item arch -open 1
foreach y {2026 2025 2024} {
    $tv insert arch end -id y$y -text " $y" -image img::year
}
$tv insert {} end -id verein -text "Verein" -open 0 -tags account -values 5
$tv insert verein end -id v_inbox -text " Posteingang" -image img::inbox
$tv selection set inbox
.pw add .left -weight 0

# Middle: list of conversations (text widget, see DESIGN.md section 17)
ttk::frame .mid
text .mid.t -wrap none -width 40 -cursor arrow -padx 0 -pady 0 \
    -font listfont -spacing1 0 -spacing3 0
ttk::scrollbar .mid.sb -orient vertical -command {.mid.t yview}
.mid.t configure -yscrollcommand {.mid.sb set}
pack .mid.sb -side right -fill y
pack .mid.t -fill both -expand 1
theme::register_text .mid.t

proc list_entry {t unread who date subject preview {first 0}} {
    set tag e[incr ::entries]
    set dot [expr {$unread ? "●" : " "}]
    set start [$t index end-1c]
    $t insert end " $dot " [list dot $tag] "$who" [list who $tag] "\t$date\n" [list date $tag]
    $t insert end "   " $tag "$subject\n" [list subj $tag]
    $t insert end "   " $tag "$preview\n" [list prev $tag]
    $t insert end "\n" [list gap $tag]
    if {$unread} { $t tag add bold "$start" "$start lineend" }
    if {$first} { $t tag add selected $start end-1c }
}
set entries 0
list_entry .mid.t 1 "Vorstand SV, Kassenwart, ich  (3)" "10:42" \
    "Jahreshauptversammlung 2027" "Moin Dieter, anbei die Einladung …" 1
list_entry .mid.t 0 "Forgejo" "gestern" \
    "\[kielmail\] 3 neue Commits auf main" "claude-code hat 3 Commits übertragen …"
list_entry .mid.t 1 "Julia, ich  (2)" "Mo." \
    "Fotos vom Wochenende" "Hab sie in Lightroom bearbeitet …"
list_entry .mid.t 0 "pve2 Backup" "15.11." \
    "vzdump backup status: successful" "14 Container gesichert, 00:23:41"
.mid.t configure -state disabled
.pw add .mid -weight 0

# Right: conversation as cards (text widget, see DESIGN.md section 4)
ttk::frame .right
text .right.t -wrap word -padx 14 -pady 12 -font mailfont
ttk::scrollbar .right.sb -orient vertical -command {.right.t yview}
.right.t configure -yscrollcommand {.right.sb set}
pack .right.sb -side right -fill y
pack .right.t -fill both -expand 1
theme::register_text .right.t
set r .right.t
$r insert end "Jahreshauptversammlung 2027\n" title
$r insert end "Kassenwart · Mo. 09:15 · Ich hätte noch eine Frage zum Kassenbericht …\n" collapsed
$r insert end "\n" space
$r insert end "Vorstand SV <vorstand@sv-marianne.de>            heute 10:42\n" [list card head]
$r insert end "An: Dieter · Kopie: Kassenwart\n\n" [list card meta]
$r insert end "Moin Dieter,\n\nanbei die Einladung zur Jahreshauptversammlung am 14. Februar. Bitte prüf noch die Tagesordnung, vor allem Punkt 5.\n\n" card
$r insert end "> Kannst du die Belege mitbringen?\n" [list card q1]
$r insert end ">> Klar, bringe ich mit.\n\n" [list card q2]
$r insert end "Gruß\nDer Vorstand\n" card
$r insert end "-- \n" [list card sig]
$r insert end "SV Marianne · Vorstand\n" [list card sig]
$r configure -state disabled
.pw add .right -weight 1

# Colours of the list and card tags depend on the mode
proc colour_tags {} {
    set m .mid.t
    $m configure -tabs [list [expr {[winfo reqwidth .mid.t] - 20}] right]
    $m tag configure dot  -foreground [theme::color accent]
    $m tag configure who  -font listfont
    $m tag configure bold -font listbold
    $m tag configure subj -font listfont
    $m tag configure date -font smallfont -foreground [theme::color muted]
    $m tag configure prev -font smallfont -foreground [theme::color muted]
    $m tag configure gap  -font smallfont
    $m tag configure selected -background [theme::color selbg]
    $m tag raise bold

    set r .right.t
    $r configure -background [theme::color canvas]
    $r tag configure title -font listbold -spacing3 8 -lmargin1 4
    $r tag configure collapsed -font smallfont -foreground [theme::color muted] \
        -background [theme::color field] -lmargin1 4 -rmargin 4 \
        -spacing1 6 -spacing3 6
    $r tag configure space -font smallfont
    $r tag configure card -background [theme::color field] \
        -lmargin1 14 -lmargin2 14 -rmargin 14
    $r tag configure head -font listbold -spacing1 10
    $r tag configure meta -font smallfont -foreground [theme::color muted]
    if {$::dark} {
        set q1 #7FB2E8; set q2 #7CC79A; set sig #8C8C8C
    } else {
        set q1 #1F5FA8; set q2 #2E7D4F; set sig #8A8A8A
    }
    $r tag configure q1 -foreground $q1
    $r tag configure q2 -foreground $q2
    $r tag configure sig -foreground $sig
    $r tag raise q1; $r tag raise q2; $r tag raise sig
}
theme::on_change colour_tags

# --- small dialog with more widgets ------------------------------------------------
proc accounts_dialog {} {
    set d .acc
    if {[winfo exists $d]} { raise $d; return }
    toplevel $d
    wm title $d "Konten bearbeiten"
    theme::apply [expr {$::dark ? "dark" : "light"}]   ;# colour the new toplevel
    ttk::frame $d.f -padding 12
    pack $d.f -fill both -expand 1
    ttk::notebook $d.f.nb
    ttk::frame $d.f.nb.srv -padding 12
    foreach tab {Allgemein Server Ordner Signatur GnuPG Kontakte} {
        if {$tab eq "Server"} {
            $d.f.nb add $d.f.nb.srv -text $tab
        } else {
            $d.f.nb add [ttk::frame $d.f.nb.[string tolower $tab]] -text $tab
        }
    }
    $d.f.nb select $d.f.nb.srv
    set s $d.f.nb.srv
    ttk::labelframe $s.imap -text "Empfang (IMAP)" -padding 8
    grid [ttk::label $s.imap.l1 -text "Server"] [ttk::entry $s.imap.e1 -width 28] \
         [ttk::label $s.imap.l2 -text "Port"] [ttk::entry $s.imap.e2 -width 6] -sticky w -padx 4 -pady 3
    grid [ttk::label $s.imap.l3 -text "Sicherheit"] \
         [ttk::combobox $s.imap.c -values {SSL/TLS STARTTLS} -state readonly -width 12] -sticky w -padx 4 -pady 3
    $s.imap.e1 insert 0 "imap.example.org"; $s.imap.e2 insert 0 993; $s.imap.c set SSL/TLS
    pack $s.imap -fill x
    ttk::checkbutton $s.cb -text "Standardmäßig signieren"
    ttk::radiobutton $s.r1 -text "Antwort unter dem Zitat" -variable ::pos -value unten
    ttk::radiobutton $s.r2 -text "Antwort über dem Zitat" -variable ::pos -value oben
    set ::pos unten
    pack $s.cb $s.r1 $s.r2 -anchor w -pady 3
    pack $d.f.nb -fill both -expand 1
    ttk::frame $d.f.btn
    ttk::button $d.f.btn.test -text "Verbindung prüfen"
    ttk::button $d.f.btn.ok -text "Speichern" -command [list destroy $d]
    ttk::button $d.f.btn.cancel -text "Abbrechen" -command [list destroy $d]
    pack $d.f.btn.test -side left
    pack $d.f.btn.ok $d.f.btn.cancel -side right -padx {6 0}
    pack $d.f.btn -fill x -pady {10 0}
}

set_mode
