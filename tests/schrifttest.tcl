#!/usr/bin/env wish
# KielMail - font and colour test
# Shows a sample mail in the mail body font, with coloured quote
# levels and a grey signature, in light and dark mode.
# The text is editable: colours are updated while typing, just like
# in the future composer window.
# Usage: wish tests/schrifttest.tcl

package require Tk

# --- Pick the font: first available family from the list ---------------
set wanted {"Courier Prime" "IBM Plex Mono"}
set family ""
foreach f $wanted {
    if {$f in [font families]} {          ;# installed on this system?
        set family $f
        break
    }
}
# Nothing found: fall back to Tk's standard fixed-width font
if {$family eq ""} {
    set family [font actual TkFixedFont -family]
}
font create mailfont -family $family -size 12

# --- Colours for light and dark mode (see DESIGN.md, section 7) --------
array set colours {
    light,bg   #FBFAF7
    light,fg   #1E1E1E
    light,q1   #1F5FA8
    light,q2   #2E7D4F
    light,q3   #A0522D
    light,q4   #7A3E9D
    light,sig  #8A8A8A
    dark,bg    #242424
    dark,fg    #E4E4E4
    dark,q1    #7FB2E8
    dark,q2    #7CC79A
    dark,q3    #E0A070
    dark,q4    #C39BE0
    dark,sig   #8C8C8C
}
set mode light

# Apply the colours of the current mode to the text widget and its tags
proc apply_colours {} {
    global colours mode
    .t configure -background $colours($mode,bg) \
                 -foreground $colours($mode,fg) \
                 -insertbackground $colours($mode,fg)
    foreach tag {q1 q2 q3 q4 sig} {
        .t tag configure $tag -foreground $colours($mode,$tag)
    }
}

# Switch between light and dark mode
proc toggle_mode {} {
    global mode
    if {$mode eq "light"} { set mode dark } else { set mode light }
    apply_colours
}

# Apply the font size chosen in the spinbox
proc apply_size {} {
    font configure mailfont -size $::size
}

# --- Colouring of quotes and signature ----------------------------------
# Returns the quote level of a line: number of leading ">",
# spaces between them do not count (">>" and "> >" are both level 2).
proc quote_level {line} {
    set level 0
    foreach ch [split $line ""] {
        if {$ch eq ">"} {
            incr level                    ;# one more quote level
        } elseif {$ch ne " "} {
            break                         ;# first real character: stop
        }
    }
    return $level
}

# Recolour the whole text. Simple on purpose: mails are small enough.
proc recolour {} {
    # Remove all old colour tags
    foreach tag {q1 q2 q3 q4 sig} {
        .t tag remove $tag 1.0 end
    }
    set last [lindex [split [.t index end-1c] .] 0]   ;# number of lines
    set in_sig 0
    for {set n 1} {$n <= $last} {incr n} {
        set line [.t get $n.0 "$n.0 lineend"]
        # Signature starts with a line that is exactly "-- " (RFC 3676)
        if {$line eq "-- "} {
            set in_sig 1
        }
        if {$in_sig} {
            .t tag add sig $n.0 "$n.0 lineend"
            continue
        }
        set level [quote_level $line]
        if {$level > 0} {
            # Four colours, repeating from level 5 on
            set tag q[expr {($level - 1) % 4 + 1}]
            .t tag add $tag $n.0 "$n.0 lineend"
        }
    }
}

# Called whenever the text changes (typing, pasting, deleting)
proc on_modified {} {
    if {[.t edit modified]} {
        recolour
        .t edit modified 0                ;# reset flag for the next change
    }
}

# --- Toolbar ---------------------------------------------------------------
ttk::frame .bar -padding 6
ttk::label .bar.name -text "Schrift: $family"
ttk::label .bar.sl -text "Größe:"
set size 12
ttk::spinbox .bar.size -from 9 -to 18 -width 4 \
    -textvariable size -command apply_size
ttk::button .bar.mode -text "Hell / Dunkel" -command toggle_mode
pack .bar.name -side left
pack .bar.mode .bar.size .bar.sl -side right -padx 4
pack .bar -fill x

# --- Text widget with the sample mail ----------------------------------------
text .t -font mailfont -wrap word -padx 16 -pady 12 \
    -width 72 -height 26 -borderwidth 0 -highlightthickness 0 -undo 1
pack .t -fill both -expand 1

.t insert end {Moin Jens,

danke, ich schaue mir das morgen an.

> Nur der Platz auf dem Backup-Laufwerk wird knapp:
>
> Dateisystem   Größe  Benutzt  Verf.  Verw%
> /dev/sdb1      1,8T     1,6T   190G    90%
>
>> Kannst du bis Freitag nachsehen, ob sich alte
>> Sicherungen löschen lassen?
>>
>>> Die Platte auf pve2 ist zu 90 % voll.
> > > > Wann kommt eigentlich die neue Platte?
>>>>> Ebene 5 hat wieder die Farbe von Ebene 1.

Gruß
Dieter
}
# Signature separator built in code: editors like to strip the
# trailing space, which would break signature detection.
.t insert end "-- \n"
.t insert end {SV Marianne · Technik
Kiel / Schönberg

Umlaute und Sonderzeichen: äöü ÄÖÜ ß € „Anführungszeichen“ – Gedankenstrich
Verwechslungsgefahr: 0O 1lI| rn m}

apply_colours
recolour
.t edit modified 0
bind .t <<Modified>> on_modified
