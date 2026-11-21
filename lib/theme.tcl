# KielMail - ttk theme based on "clam" with a light and a dark palette.
# See DESIGN.md: one palette for everything (mail text, quotes, icons, GUI).
#
# Usage:
#   source -encoding utf-8 theme.tcl
#   theme::init <image-dir>       ;# once, after Tk is loaded
#   theme::apply light|dark       ;# any time, switches everything
#   theme::register_text .t       ;# text widgets that follow the palette
#   theme::on_change {my_proc}    ;# extra code to run after a switch
#
# Images are referenced by name: img::<name>, e.g. img::inbox.
# On a switch only the image *content* is reloaded, so widgets keep
# their image names and update automatically.

namespace eval theme {
    variable dir ""            ;# directory with the PNG files
    variable mode light        ;# current mode: light or dark
    variable texts {}          ;# registered text widgets
    variable callbacks {}      ;# scripts to run after a switch
    variable c                 ;# current colours (array)
    array set c {}

    # --- Palettes ---------------------------------------------------------
    # bg      window background        panel  toolbar / header areas
    # field   entries, lists, text     fg     normal text
    # muted   secondary text           border lines and frames
    # accent  focus, active elements   selbg  selection background
    # selfg   selection text           hover  mouse over buttons
    # pressed button pressed           disfg  disabled text
    # canvas  background behind the cards in the conversation view
    # error   error messages (status line)
    # good, warn  badges of a signature (DESIGN.md, section 19)
    # q1..q4  quote levels 1 to 4, sig  signature (DESIGN.md, section 7)
    variable palette
    array set palette {
        light,bg      #F3F1EC
        light,panel   #ECE9E2
        light,field   #FBFAF7
        light,fg      #1E1E1E
        light,muted   #6B6B6B
        light,border  #D4D0C6
        light,accent  #1F5FA8
        light,selbg   #D6E2F0
        light,selfg   #1E1E1E
        light,hover   #E3DFD6
        light,pressed #D7D2C7
        light,disfg   #A8A49A
        light,trough  #E6E3DB
        light,thumb   #CFCABF
        light,canvas  #EEEBE4
        light,error   #B03A3A
        light,good    #2E7D4F
        light,warn    #B07A12
        light,q1      #1F5FA8
        light,q2      #2E7D4F
        light,q3      #A0522D
        light,q4      #7A3E9D
        light,sig     #8A8A8A

        dark,bg       #2A2A2A
        dark,panel    #303030
        dark,field    #242424
        dark,fg       #E4E4E4
        dark,muted    #9A9A9A
        dark,border   #454545
        dark,accent   #7FB2E8
        dark,selbg    #34465E
        dark,selfg    #E4E4E4
        dark,hover    #3A3A3A
        dark,pressed  #444444
        dark,disfg    #6A6A6A
        dark,trough   #2E2E2E
        dark,thumb    #4A4A4A
        dark,canvas   #1B1B1B
        dark,error    #EC8A8A
        dark,good     #7CC79A
        dark,warn     #E8C060
        dark,q1       #7FB2E8
        dark,q2       #7CC79A
        dark,q3       #E0A070
        dark,q4       #C39BE0
        dark,sig      #8C8C8C
    }
}

# Load all PNG files once as empty photos; content follows the mode.
proc theme::init {imagedir} {
    variable dir $imagedir
    foreach f [glob -nocomplain -directory $dir *-light.png] {
        set name [string range [file tail $f] 0 end-10]  ;# strip "-light.png"
        image create photo img::$name
    }
    # The switch: a checkbutton whose indicator is an image
    ttk::style theme use clam
    ttk::style element create Switch.indicator image \
        [list img::switch-off selected img::switch-on] -sticky {}
    ttk::style layout Switch.TCheckbutton {
        Checkbutton.padding -sticky nswe -children {
            Switch.indicator -side left -sticky {}
        }
    }
}

# Return a colour of the current palette, e.g. [theme::color accent]
proc theme::color {key} {
    variable c
    return $c($key)
}

proc theme::register_text {w} {
    variable texts
    variable c
    lappend texts $w
    if {[array size c] > 0} { _colour_text $w }   ;# else: done by apply
}

proc theme::on_change {script} {
    variable callbacks
    lappend callbacks $script
}

# Switch everything to the given mode
proc theme::apply {newmode} {
    variable mode $newmode
    variable palette
    variable c
    variable dir
    variable texts
    variable callbacks

    # Copy the palette of this mode into c(...)
    foreach key [array names palette $mode,*] {
        set c([lindex [split $key ,] 1]) $palette($key)
    }

    # Reload image contents (names stay the same)
    # File names end in -light.png / -dark.png, i.e. the mode name
    set suffix $mode
    foreach img [image names] {
        if {[string match img::* $img]} {
            set name [string range $img 5 end]
            set f [file join $dir $name-$suffix.png]
            if {[file exists $f]} {
                $img blank
                $img configure -file $f
            }
        }
    }

    _style_ttk
    _style_classic
    foreach w $texts {
        if {[winfo exists $w]} { _colour_text $w }
    }
    foreach script $callbacks { uplevel #0 $script }
}

# --- ttk widgets -----------------------------------------------------------
proc theme::_style_ttk {} {
    variable c
    ttk::style theme use clam

    # Defaults for all ttk widgets
    ttk::style configure . \
        -background $c(bg) -foreground $c(fg) \
        -bordercolor $c(border) -lightcolor $c(bg) -darkcolor $c(bg) \
        -troughcolor $c(trough) -arrowcolor $c(muted) \
        -fieldbackground $c(field) -insertcolor $c(fg) \
        -selectbackground $c(selbg) -selectforeground $c(selfg) \
        -focuscolor $c(accent)
    ttk::style map . -foreground [list disabled $c(disfg)]

    # Buttons: flat, border only as a thin line
    ttk::style configure TButton -padding {10 3} -relief raised \
        -background $c(field) -lightcolor $c(field) -darkcolor $c(field)
    ttk::style map TButton \
        -background [list pressed $c(pressed) active $c(hover)] \
        -lightcolor [list pressed $c(pressed) active $c(hover)] \
        -darkcolor  [list pressed $c(pressed) active $c(hover)] \
        -bordercolor [list focus $c(accent)]

    # Toolbar buttons: no frame until the mouse is over them
    ttk::style configure Toolbutton -padding {6 3} -relief flat \
        -background $c(panel)
    ttk::style map Toolbutton \
        -background [list pressed $c(pressed) active $c(hover) selected $c(hover)] \
        -relief [list pressed flat active flat]

    # Frames used as toolbar
    ttk::style configure Toolbar.TFrame -background $c(panel)
    ttk::style configure Toolbar.TLabel -background $c(panel)

    # The switch sits on the toolbar
    ttk::style configure Switch.TCheckbutton -background $c(panel) -padding 2
    ttk::style map Switch.TCheckbutton -background [list active $c(panel)]

    # Entries
    ttk::style configure TEntry -padding {5 3} \
        -lightcolor $c(field) -darkcolor $c(field)
    # Disabled fields get the window background, so one can see
    # at once that nothing can be typed into them
    ttk::style map TEntry \
        -fieldbackground [list disabled $c(bg)] \
        -lightcolor  [list disabled $c(bg) focus $c(accent)] \
        -darkcolor   [list disabled $c(bg)] \
        -bordercolor [list focus $c(accent)]
    ttk::style map TSpinbox \
        -fieldbackground [list disabled $c(bg)] \
        -lightcolor  [list disabled $c(bg)] \
        -darkcolor   [list disabled $c(bg)]
    ttk::style configure TCombobox -padding {5 3} -arrowcolor $c(muted) \
        -background $c(field) -lightcolor $c(field) -darkcolor $c(field)
    # clam draws a focused read-only combobox in the selection colours
    # (white text); we keep the field colours, so the text stays readable
    ttk::style map TCombobox \
        -fieldbackground [list disabled $c(bg) readonly $c(field)] \
        -foreground [list disabled $c(disfg) {readonly focus} $c(fg)] \
        -bordercolor [list focus $c(accent)]

    # Checkbuttons and radiobuttons
    ttk::style configure TCheckbutton -indicatorsize 14 -indicatorbackground $c(field) \
        -indicatorforeground $c(accent) -upperbordercolor $c(border) \
        -lowerbordercolor $c(border)
    ttk::style map TCheckbutton -background [list active $c(bg)] \
        -indicatorbackground [list pressed $c(hover)]
    ttk::style configure TRadiobutton -indicatorsize 14 -indicatorbackground $c(field) \
        -indicatorforeground $c(accent) -upperbordercolor $c(border) \
        -lowerbordercolor $c(border)
    ttk::style map TRadiobutton -background [list active $c(bg)]

    # Notebook (tabs)
    ttk::style configure TNotebook -background $c(bg) -bordercolor $c(border) \
        -lightcolor $c(bg) -darkcolor $c(bg)
    ttk::style configure TNotebook.Tab -padding {10 3} \
        -background $c(bg) -lightcolor $c(bg) -bordercolor $c(border)
    ttk::style map TNotebook.Tab \
        -background [list selected $c(field) active $c(hover)] \
        -lightcolor [list selected $c(field)]

    # Treeview (folder list)
    set rowh [expr {[font metrics TkDefaultFont -linespace] + 8}]
    ttk::style configure Treeview -background $c(field) \
        -fieldbackground $c(field) -foreground $c(fg) \
        -bordercolor $c(field) -lightcolor $c(field) -darkcolor $c(field) \
        -rowheight $rowh -indent 14
    ttk::style map Treeview \
        -background [list selected $c(selbg)] \
        -foreground [list selected $c(selfg)]
    ttk::style configure Treeview.Heading -background $c(panel) \
        -lightcolor $c(panel) -darkcolor $c(panel) -relief flat

    # Scrollbars: slim, no arrows
    ttk::style layout Vertical.TScrollbar {
        Vertical.Scrollbar.trough -sticky ns -children {
            Vertical.Scrollbar.thumb -expand true -sticky nswe
        }
    }
    ttk::style layout Horizontal.TScrollbar {
        Horizontal.Scrollbar.trough -sticky we -children {
            Horizontal.Scrollbar.thumb -expand true -sticky nswe
        }
    }
    foreach s {Vertical.TScrollbar Horizontal.TScrollbar} {
        ttk::style configure $s -troughcolor $c(field) -background $c(thumb) \
            -bordercolor $c(field) -lightcolor $c(thumb) -darkcolor $c(thumb) \
            -arrowsize 8 -gripcount 0
        ttk::style map $s -background [list active $c(muted)] \
            -lightcolor [list active $c(muted)] -darkcolor [list active $c(muted)]
    }

    # Panedwindow: thin divider
    ttk::style configure TPanedwindow -background $c(border)
    ttk::style configure Sash -sashthickness 4 -gripcount 0 \
        -background $c(border) -lightcolor $c(border) -darkcolor $c(border)

    # Separator, labelframe
    ttk::style configure TSeparator -background $c(border)
    ttk::style configure TLabelframe -bordercolor $c(border) \
        -lightcolor $c(bg) -darkcolor $c(bg)
    ttk::style configure Muted.TLabel -foreground $c(muted)
    ttk::style configure Accent.TLabel -foreground $c(accent)
}

# --- classic Tk widgets (menus, toplevels, option database) ----------------
proc theme::_style_classic {} {
    variable c
    # Defaults for widgets created later
    option add *Menu.background         $c(field)  widgetDefault
    option add *Menu.foreground         $c(fg)     widgetDefault
    option add *Menu.activeBackground   $c(selbg)  widgetDefault
    option add *Menu.activeForeground   $c(selfg)  widgetDefault
    option add *Menu.relief             flat       widgetDefault
    option add *Menu.borderWidth        1          widgetDefault
    option add *Menu.activeBorderWidth  0          widgetDefault
    option add *Menu.selectColor        $c(accent) widgetDefault
    option add *Menu.disabledForeground $c(disfg)  widgetDefault
    option add *TCombobox*Listbox.background       $c(field) widgetDefault
    option add *TCombobox*Listbox.foreground       $c(fg)    widgetDefault
    option add *TCombobox*Listbox.selectBackground $c(selbg) widgetDefault
    option add *TCombobox*Listbox.selectForeground $c(selfg) widgetDefault
    # Existing widgets: walk the widget tree
    _walk .
}

proc theme::_walk {w} {
    variable c
    switch -- [winfo class $w] {
        Menu {
            $w configure -background $c(field) -foreground $c(fg) \
                -activebackground $c(selbg) -activeforeground $c(selfg) \
                -selectcolor $c(accent) -relief flat -borderwidth 1 \
                -activeborderwidth 0 -disabledforeground $c(disfg)
        }
        default {
            # Toplevel windows, including ".": its class depends on how
            # the program was started (e.g. "Tk" with wish, "Tclsh" with tclsh)
            if {[winfo toplevel $w] eq $w} {
                $w configure -background $c(bg)
            }
        }
    }
    foreach child [winfo children $w] { _walk $child }
}

# --- text widgets ------------------------------------------------------------
proc theme::_colour_text {w} {
    variable c
    $w configure -background $c(field) -foreground $c(fg) \
        -insertbackground $c(fg) -selectbackground $c(selbg) \
        -selectforeground $c(selfg) -inactiveselectbackground $c(selbg) \
        -highlightthickness 0 -borderwidth 0
}
