# KielMail - dialog "About KielMail" (DESIGN.md, section 11)
#
# Shows the logo, the version, a link to the website, the authors, the
# copyright and the license.
# All colours come from the theme, so the dialog follows light and dark.
#
# Usage:
#   about::show

namespace eval about {
    # Website of the project, opened by a click on the link
    variable website https://kielmail.org/
}

# Open the dialog; if it is open already, bring it to the front
proc about::show {} {
    variable website
    set d .about
    if {[winfo exists $d]} {
        raise $d
        focus $d.f.close
        return
    }
    # Above the window it was called from (also a compose window)
    set parent .
    if {[focus] ne ""} {
        set parent [winfo toplevel [focus]]
    }
    # Large bold font for the name of the program, created only once
    if {"aboutfont" ni [font names]} {
        set size [font actual TkDefaultFont -size]
        font create aboutfont {*}[font actual TkDefaultFont] -weight bold \
            -size [expr {$size * 2}]
    }
    # Underlined font for the link, like the links in a mail
    if {"aboutlinkfont" ni [font names]} {
        font create aboutlinkfont {*}[font actual TkDefaultFont] -underline 1
    }

    toplevel $d -background [theme::color bg]
    wm withdraw $d
    wm title $d [mc "About KielMail"]
    wm transient $d $parent
    wm resizable $d 0 0
    ttk::frame $d.f -padding {20 15}
    pack $d.f -fill both -expand 1
    set f $d.f

    # --- Logo, name and version ---
    # The image follows the mode by itself (theme.tcl)
    ttk::label $f.logo -image img::kielmail-logo-64
    ttk::label $f.name -text "KielMail" -font aboutfont
    ttk::label $f.version -style Muted.TLabel -text [mc "Version %s" $::version]
    pack $f.logo -pady {10 10}
    pack $f.name -pady 5
    pack $f.version -pady 3
    # Link to the website. links::follow opens it in the browser and says
    # in the status bar if xdg-open is missing.
    ttk::label $f.website -style Accent.TLabel -font aboutlinkfont \
        -cursor hand2 -text $website
    bind $f.website <ButtonRelease-1> [list links::follow $website]
    pack $f.website -pady 3
    ttk::separator $f.sep1 -orient horizontal
    pack $f.sep1 -fill x -pady 10

    # --- Authors ---
    ttk::label $f.authors -text [mc "Authors:"] -font boldfont
    ttk::label $f.author1 -text "Hans-Dieter Schlabritz"
    ttk::label $f.mail -style Accent.TLabel -text "<hadisch@zavb.de>"
    ttk::label $f.author2 -text "Claude (Anthropic)"
    pack $f.authors -pady 3
    pack $f.author1 -pady 1
    pack $f.mail
    pack $f.author2 -pady 3
    ttk::separator $f.sep2 -orient horizontal
    pack $f.sep2 -fill x -pady 10

    # --- Copyright: always the current year ---
    set year [clock format [clock seconds] -format %Y]
    ttk::label $f.copyright -text [mc "Copyright © %s %s" $year "Hans-Dieter Schlabritz"]
    pack $f.copyright -pady 3
    ttk::separator $f.sep3 -orient horizontal
    pack $f.sep3 -fill x -pady 10

    # --- License ---
    ttk::label $f.license -text [mc "License:"] -font boldfont
    ttk::label $f.gpl -text [mc "GNU GENERAL PUBLIC LICENSE"] -font boldfont
    ttk::label $f.gplversion -style Muted.TLabel -text [mc "Version 2, June 1991"]
    pack $f.license -pady 5
    pack $f.gpl -pady 2
    pack $f.gplversion -pady 5

    # --- Button ---
    ttk::button $f.close -text [mc "Close"] -width 15 -command [list destroy $d]
    pack $f.close -pady {15 5}

    bind $d <Return> [list destroy $d]
    bind $d <Escape> [list destroy $d]

    # Same width as in the template; the height follows the content
    update idletasks
    wm geometry $d 500x[winfo reqheight $d]
    ::tk::PlaceWindow $d widget $parent
    wm deiconify $d
    focus $f.close
}
