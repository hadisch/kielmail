# KielMail - middle column: list of conversations (DESIGN.md, section 17)
#
# A text widget (.mid.t, created in mainwindow.tcl) with three lines per
# conversation:
#   1. ● people (count)                          date
#   2. subject
#   3. beginning of the text (grey)
# Conversation number i (counted from 0) is on the lines 3*i+1 to 3*i+3.
# The data comes from threads.tcl.
#
# Usage:
#   convlist::show <id> <folder>   ;# show a folder ("" "" = nothing)
#   convlist::start_search <id> <text> / end_search   ;# search results
#   convlist::marked_conversations / clear_marks      ;# several selected
#   convlist::next_conv / prev_conv / next_unread / open_conv   ;# keys

namespace eval convlist {
    variable id ""             ;# account of the shown folder
    variable folder ""         ;# shown folder
    variable conversations {}  ;# all conversations of the folder (threads::load)
    variable shown 0           ;# how many of them are in the list
    variable page 200          ;# conversations per "page" (DESIGN.md, section 17)
    variable selected -1       ;# number of the selected conversation, -1 = none
    variable previews          ;# previews(<file>) = text, so mshow runs once
    array set previews {}
    variable width 0           ;# width the list was drawn for
    variable pending ""        ;# "after" id of a planned folder change
    variable pending_cards ""  ;# "after" id of a planned card view update
    variable query ""          ;# text of the running search, "" = no search
    variable search_row ""     ;# row of the left column when the search began
    variable outdated 1        ;# 1 = the list must be loaded again, even if
                               ;# the same folder is selected (folder_selected)
    variable search_error ""   ;# message if the search failed
    variable marked            ;# conversations of a multiple selection:
    set marked [dict create]   ;#   dict key -> 1 (see convlist::key)
    variable anchor -1         ;# number of the last clicked conversation
}

# --- Folder ------------------------------------------------------------------------------

# Selection in the left column changed. Called "after idle", so that
# several changes at once (e.g. when the tree is rebuilt) load only once.
proc convlist::folder_selected {} {
    variable pending
    variable query
    variable search_row
    variable outdated
    set pending ""
    set row [lindex [.left.tv selection] 0]
    # An action has just loaded the list and then drawn the left column anew
    # (foldertree::fill 0): nothing to do, if the same folder is selected
    set same [expr {$query ne "" ? $row eq $search_row
        : $row eq "f:$convlist::id:$convlist::folder"}]
    if {$same && !$outdated} {
        return
    }
    # The tree was only rebuilt (e.g. after a fetch): the search goes on
    if {$query ne "" && $row eq $search_row} {
        show $convlist::id $convlist::folder
        return
    }
    # Only real folders: "f:<account>:<folder>" with a subfolder cur
    if {[regexp {^f:([^:]+):(.*)$} $row -> id folder]
            && [file isdirectory [file join [folders::path $id $folder] cur]]} {
        show $id $folder
    } else {
        show "" ""
    }
}

# Plan folder_selected (bound to <<TreeviewSelect>> in mainwindow.tcl)
proc convlist::plan_folder_selected {} {
    variable pending
    after cancel $pending
    set pending [after idle convlist::folder_selected]
}

# Load and show a folder. If it is the folder already shown (e.g. after
# a fetch), the selected conversation stays selected.
proc convlist::show {new_id new_folder} {
    variable id
    variable folder
    variable conversations
    variable shown
    variable page
    variable selected
    variable previews
    variable query
    variable search_error
    variable marked
    variable anchor

    # Another folder was chosen: that ends a search
    if {$query ne "" && ($new_id ne $id || $new_folder ne $folder)} {
        clear_search
    }

    # Remember the selected conversation by its first mail. Its uid,
    # not the file name: marking it as read renames the file.
    set keep ""
    if {$new_id eq $id && $new_folder eq $folder && $selected >= 0} {
        set keep [threads::uid [lindex [dict get [lindex $conversations $selected] files] 0]]
    } elseif {$new_id ne $id || $new_folder ne $folder} {
        set shown 0
        array unset previews             ;# other folder: start a new cache
        set marked [dict create]         ;# a selection belongs to one list
        set anchor -1
    }
    set id $new_id
    set folder $new_folder
    set selected -1
    variable outdated 0                  ;# loaded now
    if {$id eq ""} {
        set conversations {}
        set shown 0
        render
        return
    }

    # Loading a big folder takes a moment: watch cursor
    . configure -cursor watch
    update idletasks
    if {$query eq ""} {
        set conversations [threads::load $id $folder]
    } elseif {[catch {search::find $id $query} conversations]} {
        # The message goes into the empty list (see render)
        set search_error [mc "The search failed: %s" $conversations]
        set conversations {}
    } else {
        set search_error ""
    }
    if {$query ne ""} {
        show_bar
    }
    . configure -cursor ""

    # At least one page; as many as before when the folder stays the same
    if {$shown < $page} {
        set shown $page
    }
    # A multiple selection stays, without conversations that are gone
    set still [dict create]
    foreach c $conversations {
        if {[dict exists $marked [key $c]]} {
            dict set still [key $c] 1
        }
    }
    set marked $still
    # Find the conversation selected before
    if {$keep ne ""} {
        set i 0
        foreach c $conversations {
            if {$keep eq [threads::uid [lindex [dict get $c files] 0]]} {
                set selected $i
                break
            }
            incr i
        }
    }
    render
}

# After archive or delete: load again and select the conversation now
# at the same place, i.e. the next one below; at the end of the list
# the one above (DESIGN.md, section 17)
proc convlist::reload_select {index} {
    variable id
    variable folder
    variable shown
    variable conversations
    show $id $folder
    set count [expr {min($shown, [llength $conversations])}]
    if {$count == 0} {
        return
    }
    if {$index >= $count} {
        set index [expr {$count - 1}]
    }
    select $index
}

# After an action in the search results: load again and select the next
# conversation. An archived or moved conversation can still be a hit and
# stay at its place; then the one below it is next (at the end: above it).
# old_ids: Message-IDs of the mails before the action (convops::message_ids).
# Not the file names: moving changes them, and another copy of the same
# mail (e.g. in "Sent") has another name.
proc convlist::reload_next {index old_ids} {
    variable id
    variable folder
    variable shown
    variable conversations
    show $id $folder
    set count [expr {min($shown, [llength $conversations])}]
    if {$count == 0} {
        return
    }
    if {$index >= $count} {
        set index [expr {$count - 1}]
    }
    # Is the conversation at this place still the same one?
    set same 0
    foreach message_id [convops::message_ids [dict get [lindex $conversations $index] files]] {
        if {$message_id in $old_ids} {
            set same 1
            break
        }
    }
    if {$same && $index + 1 < $count} {
        incr index
    } elseif {$same && $index > 0} {
        incr index -1
    }
    select $index
}

# --- Search (DESIGN.md, section 20) -------------------------------------------------

# Show the results of a search instead of the folder. No conversation is
# selected: selecting one would mark it as read.
proc convlist::start_search {new_id text} {
    variable id
    variable folder
    variable query
    variable selected
    variable shown
    variable search_row
    set search_row [lindex [.left.tv selection] 0]
    # An account row is selected: no folder, only the account
    if {$id ne $new_id} {
        set id $new_id
        set folder ""
    }
    set query $text
    set selected -1
    set shown 0
    variable marked [dict create]
    variable anchor -1
    pack .mid.bar -side top -fill x -before .mid.sb
    show $id $folder
    focus .mid.t
}

# The text in the bar: what was searched for and, if not all conversations
# are in the list, how many there are
proc convlist::show_bar {} {
    variable query
    set text [mc "Search: %s" $query]
    if {$search::total > $search::limit} {
        append text \n [mc "Newest %d of %d" $search::limit $search::total]
    }
    .mid.bar.l configure -text $text
}

# Forget the search and hide its bar. Does not load anything.
proc convlist::clear_search {} {
    variable query
    variable search_error
    set query ""
    set search_error ""
    variable marked [dict create]
    variable anchor -1
    pack forget .mid.bar
    .tb.search delete 0 end
}

# End the search: back to the folder selected in the left column
proc convlist::end_search {} {
    variable query
    variable shown
    if {$query eq ""} {
        return
    }
    clear_search
    set shown 0
    variable outdated 1                  ;# the list still shows the hits
    folder_selected
    focus .mid.t
}

# Click in the left column. Another folder ends the search by itself
# (selection changes); the row already selected does not report anything.
# After a click on a folder the keyboard focus goes to the list, so that
# the single keys (j, k, ?, ...) work there (DESIGN.md, section 15).
proc convlist::tree_clicked {x y} {
    variable query
    variable search_row
    set row [.left.tv identify item $x $y]
    # Empty space below the folders: nothing to do
    if {$row eq ""} {
        return
    }
    # The small triangle only opens or closes the row, the focus stays
    if {[string match *indicator [.left.tv identify element $x $y]]} {
        return
    }
    focus .mid.t                         ;# the tree took the focus on the click
    if {$query ne "" && $row eq $search_row} {
        end_search
    }
}

# Click on "Show older conversations": the next page
proc convlist::more {} {
    variable shown
    variable page
    incr shown $page
    render
}

# --- Drawing -----------------------------------------------------------------------------------

# Draw the whole list anew (also after a change of the width)
proc convlist::render {} {
    variable id
    variable conversations
    variable shown
    variable selected
    variable width
    variable query
    variable search_error
    set t .mid.t
    $t configure -state normal
    $t delete 1.0 end

    if {$id eq ""} {
        $t insert end [mc "The conversations of the selected folder will appear here."] placeholder
    } elseif {[llength $conversations] == 0 && $query ne ""} {
        set note [expr {$search_error ne "" ? $search_error : [mc "No mails found."]}]
        $t insert end $note placeholder
    } elseif {[llength $conversations] == 0} {
        $t insert end [mc "This folder is empty."] placeholder
    } else {
        # Room for the text: width of the widget without padding and indent
        set width [winfo width $t]
        set room [expr {$width - 2 * [$t cget -padx] - [indent] - 8}]
        set count [expr {min($shown, [llength $conversations])}]
        for {set i 0} {$i < $count} {incr i} {
            draw_entry $t $i [lindex $conversations $i] $room
        }
        # More conversations than shown: link to the next page
        if {$count < [llength $conversations]} {
            $t insert end [mc "Show older conversations"] more
        }
        highlight
    }
    $t configure -state disabled
    update_cards
}

# Show the selected conversation in the right column (cardview.tcl).
# "after idle": when j/k are pressed quickly, only the last one is drawn.
proc convlist::update_cards {} {
    variable pending_cards
    after cancel $pending_cards
    set pending_cards [after idle convlist::show_cards]
}

proc convlist::show_cards {} {
    variable id
    variable folder
    variable conversations
    variable selected
    variable marked
    # Several selected: only their number, so nothing counts as read
    set number [dict size $marked]
    if {$number > 0} {
        cardview::show_note [expr {$number == 1 ? [mc "1 conversation selected"]
            : [mc "%d conversations selected" $number]}]
    } elseif {$selected >= 0 && $selected < [llength $conversations]} {
        cardview::show [lindex $conversations $selected] $id $folder
    } else {
        cardview::show "" "" ""
    }
}

# Indent of the lines: as wide as the dot of unread conversations
proc convlist::indent {} {
    return [font measure boldfont "● "]
}

# One conversation: three lines, all with the tag "c<number>"
proc convlist::draw_entry {t i c room} {
    variable id
    set unread [dict get $c unread]
    set font [expr {$unread ? "boldfont" : "TkDefaultFont"}]
    set weight [expr {$unread ? "unread" : "read"}]

    # Line 1: dot, people (count), date on the right
    set people [join [dict get $c people] ", "]
    if {[dict get $c count] > 1} {
        set people [mc "%s (%d)" $people [dict get $c count]]
    }
    set date [date [dict get $c newest]]
    set people_room [expr {$room - [font measure $font $date] - 16}]
    if {$unread} {
        $t insert end "● " [list c$i line1 dot]
    }
    $t insert end [fit $people $font $people_room] [list c$i line1 $weight] \
        "\t" [list c$i line1] $date [list c$i line1 date $weight] \n [list c$i line1]

    # Line 2: subject; on the right the icons for star, attachment,
    # signature and encryption (images img::star, ..., DESIGN.md section 17)
    set subject [dict get $c subject]
    if {[string trim $subject] eq ""} {
        set subject [mc "(no subject)"]
    }
    set icons {}
    foreach {key image} {flagged star attach attach signed signed encrypted encrypted} {
        if {[dict get $c $key]} {
            lappend icons img::$image
        }
    }
    set icons_width 0
    foreach image $icons {
        incr icons_width [image width $image]
    }
    set line [expr {3 * $i + 2}]
    $t insert end [fit $subject $font [expr {$room - $icons_width - 8}]] \
        [list c$i line2 indent $weight] "\t" [list c$i line2 indent]
    foreach image $icons {
        $t image create end -image $image -align center
    }
    $t insert end \n [list c$i line2 indent]
    # The images get the tags of the line as well (click, selection)
    $t tag add c$i $line.0 $line.end
    $t tag add line2 $line.0 $line.end

    # Line 3: beginning of the newest mail. Search results also show,
    # small and on the right, the folders of the hits.
    set where ""
    set text_room $room
    if {[dict exists $c found]} {
        set where [fit [search::folder_titles $id [dict get $c found]] smallfont [expr {$room / 2}]]
        set text_room [expr {$room - [font measure smallfont $where] - 12}]
    }
    $t insert end [fit [preview [dict get $c last]] TkDefaultFont $text_room] \
        [list c$i line3 indent preview]
    if {$where ne ""} {
        $t insert end "\t" [list c$i line3 indent] $where [list c$i line3 indent found]
    }
    $t insert end \n [list c$i line3 indent]

    # Read conversations have no dot: indent line 1 instead
    if {!$unread} {
        $t tag add indent "[expr {3 * $i + 1}].0" "[expr {3 * $i + 1}].end"
    }
}

# Preview of a mail, from the cache or with mshow
proc convlist::preview {file} {
    variable previews
    if {![info exists previews($file)]} {
        set previews($file) [threads::preview $file]
    }
    return $previews($file)
}

# Shorten a text with "…" so that it fits into the given width (pixels)
proc convlist::fit {text font room} {
    if {[font measure $font $text] <= $room} {
        return $text
    }
    # Find the longest beginning that fits (halving the range each time)
    set low 0
    set high [string length $text]
    while {$low < $high} {
        set middle [expr {($low + $high + 1) / 2}]
        if {[font measure $font "[string range $text 0 $middle-1]…"] <= $room} {
            set low $middle
        } else {
            set high [expr {$middle - 1}]
        }
    }
    return "[string trimright [string range $text 0 $low-1]]…"
}

# Date as in DESIGN.md, section 17: today the time, yesterday "yesterday",
# in the current week the day of the week, otherwise the date
proc convlist::date {time} {
    set now [clock seconds]
    set today [clock scan [clock format $now -format %Y-%m-%d] -format %Y-%m-%d]
    # Monday of this week (%u: 1 = Monday ... 7 = Sunday)
    set monday [clock add $today [expr {1 - [clock format $now -format %u]}] days]
    set locale [msgcat::mclocale]
    if {$time >= $today} {
        return [clock format $time -format %H:%M]
    } elseif {$time >= [clock add $today -1 day]} {
        return [mc "yesterday"]
    } elseif {$time >= $monday} {
        return [clock format $time -format %a -locale $locale]
    }
    # The order of day, month and year depends on the language
    return [clock format $time -format [mc "%Y-%m-%d"]]
}

# Colours and layout of the tags; called again after a switch of the mode
proc convlist::colours {} {
    set t .mid.t
    set indent [indent]
    # Right edge for the date (tab stop), see render
    set right [expr {[winfo width $t] - 2 * [$t cget -padx] - 8}]
    # Before the window is shown it has no width yet; the next <Configure>
    # sets the right value
    if {$right < 100} {
        set right 100
    }
    $t tag configure line1 -spacing1 8 -tabs [list $right right]
    $t tag configure line2 -tabs [list $right right]
    $t tag configure line3 -spacing3 8 -tabs [list $right right]
    $t tag configure found -font smallfont -foreground [theme::color muted]
    $t tag configure indent -lmargin1 $indent
    $t tag configure unread -font boldfont
    $t tag configure read -font TkDefaultFont
    $t tag configure dot -foreground [theme::color accent] -font boldfont
    $t tag configure date -foreground [theme::color muted]
    $t tag configure preview -foreground [theme::color muted]
    $t tag configure more -foreground [theme::color accent] -underline 1 \
        -lmargin1 $indent -spacing1 8 -spacing3 8
    # Notes may be longer than the column: they wrap (the list itself does not)
    $t tag configure placeholder -foreground [theme::color muted] -wrap word
    $t tag configure selected -background [theme::color selbg] \
        -foreground [theme::color selfg]
    # The selection is drawn below the other tags, so that the grey of
    # the preview and the dot stay visible
    $t tag lower selected
}

# Width of the column changed: draw again (truncation, date on the right)
proc convlist::resized {} {
    variable width
    if {[winfo width .mid.t] != $width} {
        colours
        render
    }
}

# --- Selection --------------------------------------------------------------------------------------

# Mark the selected conversation (or several) and keep it visible
proc convlist::highlight {} {
    variable selected
    set t .mid.t
    $t tag remove selected 1.0 end
    foreach i [marked_numbers] {
        set first [expr {3 * $i + 1}]
        $t tag add selected $first.0 [expr {$first + 3}].0
    }
    if {$selected < 0} {
        return
    }
    set first [expr {3 * $selected + 1}]
    $t tag add selected $first.0 [expr {$first + 3}].0
    # Show all three lines (DESIGN.md, section 17: "see")
    $t see [expr {$first + 2}].0
    $t see $first.0
}

# Select conversation number i (if it is in the list)
proc convlist::select {i} {
    variable selected
    variable shown
    variable conversations
    variable marked
    variable anchor
    set count [expr {min($shown, [llength $conversations])}]
    if {$i < 0 || $i >= $count} {
        return
    }
    set marked [dict create]             ;# one conversation again
    set anchor $i
    set selected $i
    highlight
    update_cards
}

# --- Multiple selection (DESIGN.md, section 17) ---------------------------------------

# A conversation stays the same when its mails are marked as read: its key
# is the uid of its first mail (as for the selection in convlist::show)
proc convlist::key {c} {
    return [threads::uid [lindex [dict get $c files] 0]]
}

# Take the conversations with these mails out of the multiple selection
proc convlist::unmark {files} {
    variable conversations
    variable marked
    set uids [dict create]
    foreach file $files {
        dict set uids [threads::uid $file] 1
    }
    foreach c $conversations {
        if {![dict exists $marked [key $c]]} {
            continue
        }
        foreach file [dict get $c here] {
            if {[dict exists $uids [threads::uid $file]]} {
                dict unset marked [key $c]
                break
            }
        }
    }
}

# The numbers of the conversations in the multiple selection, in the list
proc convlist::marked_numbers {} {
    variable conversations
    variable marked
    variable shown
    set result {}
    if {[dict size $marked] == 0} {
        return $result
    }
    set i 0
    foreach c [lrange $conversations 0 [expr {$shown - 1}]] {
        if {[dict exists $marked [key $c]]} {
            lappend result $i
        }
        incr i
    }
    return $result
}

# The conversations of the multiple selection (for convops.tcl)
proc convlist::marked_conversations {} {
    variable conversations
    return [lmap i [marked_numbers] {lindex $conversations $i}]
}

# Number of the conversation at this place of the list, -1 = none
proc convlist::number_at {x y} {
    set t .mid.t
    foreach tag [$t tag names [$t index @$x,$y]] {
        if {[regexp {^c([0-9]+)$} $tag -> i]} {
            return $i
        }
    }
    return -1
}

# Show the new multiple selection. A single selection has ended with it.
proc convlist::marks_changed {} {
    variable selected -1
    highlight
    update_cards
}

# Ctrl+click: take one conversation into the selection or out of it.
# The conversation selected so far is the first one of the selection.
proc convlist::toggle_mark {x y} {
    variable conversations
    variable marked
    variable selected
    variable anchor
    focus .mid.t
    set i [number_at $x $y]
    if {$i < 0} {
        return
    }
    if {[dict size $marked] == 0 && $selected >= 0} {
        dict set marked [key [lindex $conversations $selected]] 1
    }
    set k [key [lindex $conversations $i]]
    if {[dict exists $marked $k]} {
        dict unset marked $k
    } else {
        dict set marked $k 1
    }
    set anchor $i
    marks_changed
}

# Shift+click: everything between the last clicked conversation and this one
proc convlist::range_mark {x y} {
    variable conversations
    variable marked
    variable anchor
    focus .mid.t
    set i [number_at $x $y]
    if {$i < 0} {
        return
    }
    if {$anchor < 0} {
        set anchor $i
    }
    set marked [dict create]
    foreach c [lrange $conversations [expr {min($anchor, $i)}] [expr {max($anchor, $i)}]] {
        dict set marked [key $c] 1
    }
    marks_changed
}

# End the multiple selection. Returns 1 if there was one (for Escape).
proc convlist::clear_marks {} {
    variable marked
    if {[dict size $marked] == 0} {
        return 0
    }
    set marked [dict create]
    marks_changed
    return 1
}

# --- Mouse and keys ---------------------------------------------------------------------

# Mouse click: select the conversation under the mouse pointer;
# a click on "Show older conversations" loads the next page
proc convlist::click {x y} {
    set t .mid.t
    focus $t                             ;# for the keys j, k, ...
    set index [$t index @$x,$y]
    if {"more" in [$t tag names $index]} {
        more
        return
    }
    foreach tag [$t tag names $index] {
        if {[regexp {^c([0-9]+)$} $tag -> i]} {
            select $i
            return
        }
    }
}

# Right click: select the conversation under the mouse pointer and show
# the menu with the actions (DESIGN.md, section 17). The labels follow
# the state, e.g. "Mark as unread" for a read conversation.
proc convlist::context_menu {x y rootx rooty} {
    variable conversations
    variable selected
    set t .mid.t
    focus $t
    set index [$t index @$x,$y]
    set found -1
    foreach tag [$t tag names $index] {
        if {[regexp {^c([0-9]+)$} $tag -> i]} {
            set found $i
        }
    }
    if {$found < 0} {
        return                           ;# not on a conversation
    }
    set m .mid.menu
    destroy $m
    menu $m -tearoff 0
    # On a conversation of a multiple selection: the menu is for all of them
    if {$found in [marked_numbers]} {
        set several [marked_conversations]
        set unread 0
        set flagged 0
        foreach one $several {
            set unread [expr {$unread || [dict get $one unread]}]
            set flagged [expr {$flagged || [dict get $one flagged]}]
        }
        action_entries $m $unread $flagged
        tk_popup $m $rootx $rooty
        return
    }
    select $found
    set c [lindex $conversations $selected]
    # In the drafts folder the first entry opens the draft for writing
    set here [dict get $c here]
    if {$convlist::query eq "" && [llength $here] > 0 && [drafts::is_draft [lindex $here end]]} {
        $m add command -label [mc "Edit draft"] -command drafts::open_selected
        $m add separator
    }
    # In the templates folder: a new mail from the template
    if {$convlist::query eq "" && [llength $here] > 0 && [templates::is_template [lindex $here end]]} {
        $m add command -label [mc "Use as new message"] -command templates::open_selected
        $m add separator
    }
    action_entries $m [dict get $c unread] [dict get $c flagged]
    tk_popup $m $rootx $rooty
}

# The actions of the right-click menu. The labels follow the state.
proc convlist::action_entries {m unread flagged} {
    $m add command -label [mc "Archive"] -command convops::archive
    $m add command -label [mc "Delete"]  -command convops::delete
    $m add command -label [mc "Move to …"] -command convops::move
    $m add separator
    $m add command -label [expr {$unread ? [mc "Mark as read"] : [mc "Mark as unread"]}] \
        -command convops::toggle_read
    $m add command -label [expr {$flagged ? [mc "Remove star"] : [mc "Add star"]}] \
        -command convops::toggle_star
}

# j / Down: next conversation (the first one if none is selected)
proc convlist::next_conv {} {
    variable selected
    variable marked
    variable anchor
    # After a multiple selection: on from the last clicked conversation
    select [expr {([dict size $marked] > 0 ? $anchor : $selected) + 1}]
}

# k / Up: previous conversation
proc convlist::prev_conv {} {
    variable selected
    variable marked
    variable anchor
    set from [expr {[dict size $marked] > 0 ? $anchor : $selected}]
    if {$from > 0} {
        select [expr {$from - 1}]
    }
}

# Tab: next unread conversation below the selected one
proc convlist::next_unread {} {
    variable selected
    variable shown
    variable conversations
    set count [expr {min($shown, [llength $conversations])}]
    for {set i [expr {$selected + 1}]} {$i < $count} {incr i} {
        if {[dict get [lindex $conversations $i] unread]} {
            select $i
            return
        }
    }
}

# Enter, double click: on to the card view, where Space scrolls
# (the conversation is shown there already, DESIGN.md section 4)
proc convlist::open_conv {} {
    # In the drafts folder: open the draft for writing (DESIGN.md section 8).
    # In the templates folder: a new mail from the template (section 23).
    if {![drafts::open_selected] && ![templates::open_selected]} {
        focus .right.t
    }
}
