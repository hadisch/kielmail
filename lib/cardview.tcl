# KielMail - right column: a conversation as cards (DESIGN.md, sections 4-7)
#
# One text widget (.right.t, created in mainwindow.tcl). Every mail is a
# card: a range of text with the tag "card" (background, margins). Each
# card is in the text twice, as one short line and in full; the tag
# option -elide hides one of the two:
#   short<i>   collapsed: sender, beginning of the text, date
#   full<i>    expanded: header, text
# The mails come from threads.tcl (files, oldest first), their content
# from message.tcl.
#
# Usage:
#   cardview::show <conversation> <id> <folder>   ;# "" = nothing selected

namespace eval cardview {
    variable files {}          ;# files of the shown conversation, oldest first
    variable subject ""        ;# subject of the conversation (title)
    variable key ""            ;# uid of its first mail ("" = nothing shown)
    variable expanded          ;# expanded(<uid>) = 1 if the card is open
    array set expanded {}
    variable cache             ;# cache(<file>) = {header body}, mshow runs once
    array set cache {}
    variable width 0           ;# width the cards were drawn for
}

# Show a conversation (dict from threads::load). Called again for the same
# conversation after it was reloaded (marked as read, new mail): then the
# open and closed cards and the scroll position stay as they were.
proc cardview::show {conversation id folder} {
    variable files
    variable key
    variable expanded
    variable cache
    variable subject
    set t .right.t

    if {$conversation eq ""} {
        set files {}
        set key ""
        render
        return
    }
    set new_files [dict get $conversation files]
    set new_key [threads::uid [lindex $new_files 0]]
    set same [expr {$new_key eq $key}]
    set position [lindex [$t yview] 0]
    if {!$same} {
        # Another conversation: open the unread mails and the newest one
        array unset expanded
        array unset cache
        set unread [unread_files $conversation]
        foreach file $new_files {
            set expanded([threads::uid $file]) [expr {$file in $unread}]
        }
        set expanded([threads::uid [lindex $new_files end]]) 1
    }
    set files $new_files
    set key $new_key
    # Same title as in the list: subject of the first mail without "Re:"
    set subject [dict get $conversation subject]
    render
    # Same conversation: where it was; another one: from the top (title,
    # then the closed cards, one line each, then the open ones)
    $t yview moveto [expr {$same ? $position : 0}]
    # DESIGN.md, section 4: unread mails count as read once they are shown
    mark_read $conversation $id $folder
}

# The unread mails of a conversation in the shown folder (flag "S" missing)
proc cardview::unread_files {conversation} {
    set result {}
    foreach file [dict get $conversation here] {
        if {![regexp {:2,[A-Za-z]*S} [file tail $file]]} {
            lappend result $file
        }
    }
    return $result
}

# Mark the unread mails as read: mails in new/ first go to cur/ (minc,
# like every Maildir program), then mflag -S. Then the list and the
# counters are loaded again; the server learns it with the next fetch.
proc cardview::mark_read {conversation id folder} {
    set unread [unread_files $conversation]
    if {[llength $unread] == 0} {
        return
    }
    set dir [folders::path $id $folder]
    if {[catch {
        # minc prints the new names of the mails it moved
        set moved [exec -ignorestderr minc $dir]
        set new_name {}
        foreach file [split $moved \n] {
            dict set new_name [threads::uid $file] $file
        }
        set list {}
        foreach file $unread {
            set uid [threads::uid $file]
            lappend list [expr {[dict exists $new_name $uid] ? [dict get $new_name $uid] : $file}]
        }
        exec -ignorestderr mflag -S << [join $list \n]
    } err]} {
        mainwindow::status [mc "The mails could not be marked as read."] error
        return
    }
    # After the current event, so that this card view is drawn first
    after idle [list convlist::show $id $folder]
    after idle foldertree::fill
}

# --- Drawing ---------------------------------------------------------------------------

proc cardview::render {} {
    variable files
    variable subject
    variable width
    set t .right.t
    $t configure -state normal
    $t delete 1.0 end
    set width [winfo width $t]
    if {[llength $files] == 0} {
        $t insert end [mc "Select a conversation to read it."] placeholder
        $t configure -state disabled
        return
    }
    # Subject of the conversation as title
    set title $subject
    if {[string trim $title] eq ""} {
        set title [mc "(no subject)"]
    }
    $t insert end $title\n title
    foreach file $files {
        draw_card $t $file
    }
    $t configure -state disabled
}

# Header and text of a mail, from the cache or with message.tcl
proc cardview::content {file} {
    variable cache
    if {![info exists cache($file)]} {
        set cache($file) [dict create header [message::header $file] \
            body [message::body $file]]
    }
    return $cache($file)
}

# One card: the short line and the full card, one of them hidden
proc cardview::draw_card {t file} {
    variable expanded
    set uid [threads::uid $file]
    set content [content $file]
    set header [dict get $content header]
    set body [dict get $content body]
    set card [list card card$uid]

    # Room for the short line: width without padding and card margins
    set room [expr {[winfo width $t] - 2 * [$t cget -padx] - 2 * [margin] - 8}]
    set name [threads::person [dict get $header from] 0]
    if {[own [dict get $header from]]} {
        set name [mc "me"]               ;# as in the list
    }
    set date [convlist::date [dict get $header date]]

    # --- Short line: sender, beginning of the text, date on the right
    set short [concat $card short$uid head]
    set first [first_text $body]
    set name_width [font measure boldfont "$name  "]
    set date_width [font measure TkDefaultFont $date]
    set first [convlist::fit $first TkDefaultFont [expr {$room - $name_width - $date_width - 16}]]
    $t insert end $name [concat $short name] "  " $short $first [concat $short muted] \
        "\t" $short $date [concat $short muted] \n $short

    # --- Full card: header, text
    set full [concat $card full$uid]
    $t insert end [convlist::fit [dict get $header from] boldfont [expr {$room - $date_width - 16}]] \
        [concat $full head name] "\t" [concat $full head] \
        [long_date [dict get $header date]] [concat $full head muted] \n [concat $full head]
    if {[dict get $header to] ne ""} {
        $t insert end [mc "To: %s" [dict get $header to]] [concat $full meta] \n [concat $full meta]
    }
    if {[dict get $header cc] ne ""} {
        $t insert end [mc "Cc: %s" [dict get $header cc]] [concat $full meta] \n [concat $full meta]
    }
    $t insert end \n [concat $full meta]
    if {[string trim $body] eq ""} {
        # E.g. an encrypted mail (GnuPG follows in a later step)
        $t insert end [mc "This message has no text that can be shown."] [concat $full muted body] \n [concat $full body]
    }
    foreach entry [message::lines $body] {
        lassign $entry kind level line
        # Quote level 5 has the colour of level 1, and so on (section 7)
        switch $kind {
            quote   { set colour q[expr {($level - 1) % 4 + 1}] }
            sig     { set colour sig }
            default { set colour "" }
        }
        $t insert end $line [concat $full body $colour] \n [concat $full body]
    }
    # Space at the end of the card, then a gap in the colour of the background
    $t insert end \n [concat $full body] \n gap

    # Show one of the two
    set open [expr {[info exists expanded($uid)] && $expanded($uid)}]
    $t tag configure short$uid -elide $open
    $t tag configure full$uid -elide [expr {!$open}]
}

# 1 if the sender is one of our own addresses (any account)
proc cardview::own {from} {
    # The address between < >, or the whole text if there are none
    if {![regexp {<([^>]+)>} $from -> address]} {
        set address [string trim $from]
    }
    foreach id [accounts::ids] {
        if {[string equal -nocase $address [accounts::get $id address]]} {
            return 1
        }
    }
    return 0
}

# Space between card edge and text, in pixels
proc cardview::margin {} {
    return 14
}

# First line of text of a mail for the short line, without quotes
proc cardview::first_text {body} {
    foreach line [split $body \n] {
        set line [string trim $line]
        if {$line eq "--"} {
            break
        }
        if {$line ne "" && [string index $line 0] ne ">"} {
            return $line
        }
    }
    return ""
}

# Date in the header of a card, e.g. "Fr, 20.11.2026 09:30"
proc cardview::long_date {time} {
    return [clock format $time -format [mc "%a, %Y-%m-%d %H:%M"] \
        -locale [msgcat::mclocale]]
}

# Colours and layout; called again after a switch of the mode
proc cardview::colours {} {
    set t .right.t
    set m [margin]
    $t configure -background [theme::color canvas]
    # Right edge for the date (tab stop) inside the card
    set right [expr {[winfo width $t] - 2 * [$t cget -padx] - 2 * $m - 8}]
    if {$right < 100} {
        set right 100                    ;# window not shown yet
    }
    $t tag configure title -font boldfont -spacing3 10 -lmargin1 4
    # The margins inside a card get the colour of the card
    $t tag configure card -background [theme::color field] \
        -lmargin1 $m -lmargin2 $m -rmargin $m \
        -lmargincolor [theme::color field] -rmargincolor [theme::color field]
    $t tag configure head -font TkDefaultFont -spacing1 10 -spacing3 6 \
        -tabs [list $right right]
    $t tag configure name -font boldfont
    $t tag configure meta -font TkDefaultFont -foreground [theme::color muted]
    $t tag configure muted -foreground [theme::color muted]
    $t tag configure body -font mailfont
    foreach tag {q1 q2 q3 q4 sig} {
        $t tag configure $tag -foreground [theme::color $tag]
    }
    $t tag configure gap -font TkDefaultFont -spacing1 2
    $t tag configure placeholder -foreground [theme::color muted] -font TkDefaultFont
    # Colours of quotes and signature win over the other tags
    foreach tag {muted q1 q2 q3 q4 sig} {
        $t tag raise $tag
    }
}

# Width changed: draw again (short lines, date on the right)
proc cardview::resized {} {
    variable width
    if {[winfo width .right.t] != $width} {
        set position [lindex [.right.t yview] 0]
        colours
        render
        .right.t yview moveto $position
    }
}

# --- Mouse --------------------------------------------------------------------------------------

# Click on the head of a card or on a short line: open or close the card.
# Clicks into the text do nothing, so that text can be selected and copied.
proc cardview::click {x y} {
    variable expanded
    set t .right.t
    focus $t
    set index [$t index @$x,$y]
    set tags [$t tag names $index]
    if {"head" ni $tags} {
        return
    }
    foreach tag $tags {
        if {[regexp {^card(.+)$} $tag -> uid]} {
            # A mail added after a reload is closed unless opened before
            set open [expr {[info exists expanded($uid)] && $expanded($uid)}]
            set expanded($uid) [expr {!$open}]
            $t tag configure short$uid -elide $expanded($uid)
            $t tag configure full$uid -elide [expr {!$expanded($uid)}]
            return
        }
    }
}

# Space: scroll down one page (DESIGN.md, section 15)
proc cardview::page_down {} {
    .right.t yview scroll 1 pages
}
