# KielMail - ttk theme based on "clam" with a light and a dark palette.
# See DESIGN.md: one palette for everything (mail text, quotes, icons, GUI).
#
# Usage:
#   source -encoding utf-8 theme.tcl
#   theme::init <image-dir>       ;# once, after Tk is loaded
#   theme::apply light|dark       ;# any time, switches everything
#   theme::register_text .t ?key? ;# text widgets that follow the palette
#                                 ;# (key = background colour, default field)
#   theme::on_change {my_proc}    ;# extra code to run after a switch
#
# Images are referenced by name: img::<name>, e.g. img::inbox.
# On a switch only the image *content* is reloaded, so widgets keep
# their image names and update automatically.

namespace eval theme {
    variable dir ""            ;# directory with the PNG files
    variable mode light        ;# current mode: light or dark
    variable texts {}          ;# registered text widgets: {widget key ...}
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
    # button  flat buttons (filled, no 3D frame)
    # error   error messages (status line)
    # good, warn  badges of a signature (DESIGN.md, section 19)
    # q1..q4  quote levels 1 to 4, sig  signature (DESIGN.md, section 7)
    variable palette
    array set palette {
        light,bg      #EBEDEF
        light,panel   #C7CCD1
        light,field   #F9FAFA
        light,button  #DDE0E3
        light,fg      #1E2124
        light,muted   #6E7378
        light,border  #C7CCD1
        light,accent  #1F5FA8
        light,selbg   #D1E1EF
        light,selfg   #1E2124
        light,hover   #D1D5D9
        light,pressed #BCC2C8
        light,disfg   #A3A8AD
        light,trough  #EBEDEF
        light,thumb   #C3C8CD
        light,canvas  #EBEDEF
        light,error   #B03A3A
        light,good    #2E7D4F
        light,warn    #B07A12
        light,q1      #1F5FA8
        light,q2      #2E7D4F
        light,q3      #A0522D
        light,q4      #7A3E9D
        light,sig     #8A8A8A

        dark,bg       #2C3035
        dark,panel    #1E2124
        dark,field    #343D46
        dark,button   #3F4A55
        dark,fg       #DCDDDC
        dark,muted    #9C9EA0
        dark,border   #3C4044
        dark,accent   #6FA7DC
        dark,selbg    #3F4A55
        dark,selfg    #DCDDDC
        dark,hover    #46525E
        dark,pressed  #4C5966
        dark,disfg    #6A6F75
        dark,trough   #2C3035
        dark,thumb    #4A5058
        dark,canvas   #2C3035
        dark,error    #EC8A8A
        dark,good     #7CC79A
        dark,warn     #E8C060
        dark,q1       #7FB2E8
        dark,q2       #7CC79A
        dark,q3       #E0A070
        dark,q4       #C39BE0
        dark,sig      #999999
    }
}

# Load all PNG files once as empty photos; content follows the mode.
proc theme::init {imagedir} {
    variable dir $imagedir
    foreach f [glob -nocomplain -directory $dir *-light.png] {
        set name [string range [file tail $f] 0 end-10]  ;# strip "-light.png"
        image create photo img::$name
    }
    # Enter presses the button that has the focus, in every window. "break":
    # the window must not also do what Enter means elsewhere in it (e.g. save
    # although the focus is on "Cancel").
    bind TButton <Return> {%W invoke; break}
    bind TButton <KP_Enter> {%W invoke; break}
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

# Register a text widget. Its background is the palette colour <key>:
# "field" for mail text and editors, "bg" for lists like the
# conversation list (DESIGN.md, section 19: three brightness levels).
proc theme::register_text {w {key field}} {
    variable texts
    variable c
    lappend texts $w $key
    if {[array size c] > 0} { _colour_text $w $key }   ;# else: done by apply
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
    foreach {w key} $texts {
        if {[winfo exists $w]} { _colour_text $w $key }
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

    # Buttons: flat and filled, no 3D frame. The border has the
    # button colour, so it is invisible; only keyboard focus shows it.
    ttk::style configure TButton -padding {10 3} -relief flat \
        -background $c(button) -lightcolor $c(button) -darkcolor $c(button) \
        -bordercolor $c(button)
    ttk::style map TButton \
        -background [list disabled $c(button) pressed $c(pressed) active $c(hover)] \
        -lightcolor [list pressed $c(pressed) active $c(hover)] \
        -darkcolor  [list pressed $c(pressed) active $c(hover)] \
        -bordercolor [list focus $c(accent) pressed $c(pressed) active $c(hover)] \
        -relief [list pressed flat]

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
    ttk::style configure TEntry -padding {5 3} -bordercolor $c(border) \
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
    # Inactive tabs have the toolbar colour, the active tab has the
    # colour of the page below and merges with it. No frame lines.
    ttk::style configure TNotebook -background $c(bg) -bordercolor $c(bg) \
        -lightcolor $c(bg) -darkcolor $c(bg) -tabmargins {0 0 0 0}
    ttk::style configure TNotebook.Tab -padding {12 4} \
        -background $c(panel) -lightcolor $c(panel) -darkcolor $c(panel) \
        -bordercolor $c(panel) -foreground $c(muted)
    ttk::style map TNotebook.Tab \
        -background  [list selected $c(bg) active $c(hover)] \
        -lightcolor  [list selected $c(bg) active $c(hover)] \
        -darkcolor   [list selected $c(bg) active $c(hover)] \
        -bordercolor [list selected $c(bg) active $c(hover)] \
        -foreground  [list selected $c(fg)] \
        -padding     [list selected {12 4}] \
        -expand      [list selected {0 0 0 0}]

    # Treeview (folder list)
    set rowh [expr {[font metrics TkDefaultFont -linespace] + 8}]
    # Lists lie on the window background, like the conversation list
    ttk::style configure Treeview -background $c(bg) \
        -fieldbackground $c(bg) -foreground $c(fg) \
        -bordercolor $c(bg) -lightcolor $c(bg) -darkcolor $c(bg) \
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
        ttk::style configure $s -troughcolor $c(trough) -background $c(thumb) \
            -bordercolor $c(trough) -lightcolor $c(thumb) -darkcolor $c(thumb) \
            -arrowsize 8 -gripcount 0
        ttk::style map $s -background [list active $c(muted)] \
            -lightcolor [list active $c(muted)] -darkcolor [list active $c(muted)]
    }

    # Panedwindow: the divider has the window colour, the columns are
    # told apart by their colours, not by lines (DESIGN.md, section 19)
    ttk::style configure TPanedwindow -background $c(bg)
    ttk::style configure Sash -sashthickness 4 -gripcount 0 \
        -background $c(bg) -lightcolor $c(bg) -darkcolor $c(bg)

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
            # Tk shows the menu bar as a clone with "#" in its name.
            # Clones follow their original, so they are left alone here.
            if {[string first "#" $w] >= 0} { return }
            # The menu bar belongs to the frame of the window: panel colour.
            # Drop-down menus get the field colour.
            set menubg $c(field)
            # (a menu is a toplevel itself, so ask the window it lives in;
            # a submenu lives in another menu, which has no -menu option)
            set top [winfo toplevel [winfo parent $w]]
            if {[winfo class $top] ne "Menu" && [$top cget -menu] eq $w} {
                set menubg $c(panel)
            }
            $w configure -background $menubg -foreground $c(fg) \
                -activebackground $c(selbg) -activeforeground $c(selfg) \
                -selectcolor $c(accent) -relief flat -borderwidth 1 \
                -activeborderwidth 0 -disabledforeground $c(disfg)
        }
        TrayIcon {
            # The tray icon (tktray) is a window of its own, but it has
            # no colours to set: its picture is the same in both modes
            return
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
proc theme::_colour_text {w key} {
    variable c
    $w configure -background $c($key) -foreground $c(fg) \
        -insertbackground $c(fg) -selectbackground $c(selbg) \
        -selectforeground $c(selfg) -inactiveselectbackground $c(selbg) \
        -highlightthickness 0 -borderwidth 0
}
