# KielMail - right column: a conversation as cards (DESIGN.md, sections 4-7)
#
# One text widget (.right.t, created in mainwindow.tcl). Every mail is a
# card: a range of text with the tag "card" (background, margins). Each
# card is in the text twice, as one short line and in full; the tag
# option -elide hides one of the two:
#   short<i>   collapsed: sender, beginning of the text, date
#   full<i>    expanded: header, text
# Long quotes inside a card can be hidden the same way (qblock<k>).
#
# -elide: of several tags with -elide the newest one decides. So a shown
# part gets "" (not set) instead of 0; otherwise an opened quote would
# stay visible inside a closed card. See cardview::hide.
# The mails come from threads.tcl (files, oldest first), their content
# from message.tcl.
#
# Usage:
#   cardview::show <conversation> <id> <folder>   ;# "" = nothing selected

# Menu "View" (DESIGN.md section 4): "Always show quotes" is remembered,
# "Show all headers" starts switched off. Shared with the check marks.
set ::view(quotes) [expr {[settings::get general show_quotes 0] eq "1"}]
set ::view(headers) 0

namespace eval cardview {
    variable files {}          ;# files of the shown conversation, oldest first
    variable subject ""        ;# subject of the conversation (title)
    variable key ""            ;# uid of its first mail ("" = nothing shown)
    variable note ""           ;# text instead of a conversation (see show_note)
    variable link              ;# link(<k>) = address of the link with tag link<k>
    array set link {}
    variable pressed ""        ;# {k x y} of a mouse press on a link
    variable hovered ""        ;# k of the link under the mouse pointer
    variable last_open 0       ;# time of the last opened link (milliseconds)
    variable verdict           ;# verdict(<uid>) = result of gpg::verify
    array set verdict {}
    variable badge             ;# badge(<k>) = {file tags} of the badge gpg<k>
    array set badge {}
    variable checks {}         ;# badges still to be checked
    variable check_round 0     ;# counts the drawings; an old check stops
    variable hovered_badge ""  ;# k of the badge under the mouse pointer
    # Decrypted mails, only in memory and only while the conversation is shown
    variable decrypted         ;# decrypted(<uid>) = dict plain, body, attachments
    array set decrypted {}
    variable decrypting        ;# decrypting(<uid>) = 1 while gpg is running
    array set decrypting {}
    variable decrypt_error     ;# decrypt_error(<uid>) = why it failed
    array set decrypt_error {}
    variable decrypt_round 0   ;# a result from an earlier conversation is dropped
    variable decrypt_file      ;# decrypt_file(<k>) = mail of the link decrypt<k>
    array set decrypt_file {}
    variable opening           ;# opening(<uid>) = 1 while reply/forward decrypts
    array set opening {}
    variable expanded          ;# expanded(<uid>) = 1 if the card is open
    array set expanded {}
    variable cache             ;# cache(<file>) = {header body}, mshow runs once
    array set cache {}
    variable width 0           ;# width the cards were drawn for
    variable quote_open        ;# quote_open(<uid>/<n>) = 1 if quote n is shown
    array set quote_open {}
    variable quote_key         ;# quote_key(<k>) = "<uid>/<n>" of tag qblock<k>
    array set quote_key {}
    variable count 0           ;# counter for tag and widget names
    variable min_quote 4       ;# quote blocks from this length are hidden
    variable browser_file      ;# browser_file(<k>) = mail of the link browser<k>
    array set browser_file {}
    variable attachment        ;# attachment(<k>) = {mail part name} of badge att<k>
    array set attachment {}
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
    variable note ""
    set t .right.t

    if {$conversation eq ""} {
        set files {}
        set key ""
        forget_decrypted
        render
        return
    }
    set new_files [dict get $conversation files]
    set new_key [threads::uid [lindex $new_files 0]]
    set same [expr {$new_key eq $key}]
    # The list was only loaded again (e.g. after a fetch) and the mails are
    # the same: nothing to draw, so marked text stays marked
    if {$same && $new_files eq $files} {
        return
    }
    set position [lindex [$t yview] 0]
    # A mail was renamed (e.g. marked as read): the text may be the same
    set old_text [$t get 1.0 end]
    set old_marked [$t tag ranges sel]
    if {!$same} {
        # Another conversation: open the unread mails and the newest one
        array unset expanded
        array unset cache
        array unset quote_open
        # Checked anew when a conversation is chosen: a key may have changed
        variable verdict
        array unset verdict
        forget_decrypted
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
    # Same text as before: the marked part stays marked
    if {$same && [llength $old_marked] > 0 && [$t get 1.0 end] eq $old_text} {
        $t tag add sel {*}$old_marked
    }
    # Same conversation: where it was; another one: from the top (title,
    # then the closed cards, one line each, then the open ones)
    $t yview moveto [expr {$same ? $position : 0}]
    # DESIGN.md, section 4: unread mails count as read once they are shown.
    # Only when the conversation is newly chosen: after a reload (e.g. N
    # made it unread on purpose) it stays as it is.
    if {!$same} {
        mark_read $conversation $id $folder
    }
}

# Several conversations are selected: only a short text, no mail is shown
# and none counts as read. Reply and forward find no mail then.
proc cardview::show_note {text} {
    variable files {}
    variable key ""
    variable note $text
    forget_decrypted
    render
}

# Forget all decrypted text (another conversation is shown). A decryption
# still running will find that its result is no longer wanted.
proc cardview::forget_decrypted {} {
    variable decrypted
    variable decrypting
    variable decrypt_error
    variable decrypt_round
    array unset decrypted
    array unset decrypting
    array unset decrypt_error
    incr decrypt_round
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

# Mark the unread mails as read (mailops::flag). Then the list and the
# counters are loaded again; the server learns it with the next fetch.
proc cardview::mark_read {conversation id folder} {
    set unread [unread_files $conversation]
    if {[llength $unread] == 0} {
        return
    }
    if {[catch {mailops::flag $unread S 1} err]} {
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
    variable count
    variable quote_key
    set t .right.t
    mailfind::reset                      ;# a marked match is gone now
    $t configure -state normal
    $t delete 1.0 end
    # Buttons embedded in the cards (window create) are made anew
    foreach child [winfo children $t] {
        destroy $child
    }
    set count 0
    array unset quote_key
    variable attachment
    array unset attachment
    variable link
    array unset link
    variable pressed ""
    variable hovered ""
    variable badge
    array unset badge
    variable checks {}
    variable decrypt_file
    array unset decrypt_file
    variable check_round
    incr check_round
    variable hovered_badge ""
    tooltip::hide
    set width [winfo width $t]
    if {[llength $files] == 0} {
        variable note
        $t insert end [expr {$note ne "" ? $note : [mc "Select a conversation to read it."]}] placeholder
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
    # The signatures are checked one by one, so the window stays usable
    if {[llength $checks] > 0} {
        after idle [list cardview::check_next $check_round]
    }
}

# Header and text of a mail, from the cache or with message.tcl
proc cardview::content {file} {
    variable cache
    if {![info exists cache($file)]} {
        # as_html: the text part was of no use (message::use_html_part), so
        # the mail is treated like one that has only HTML (DESIGN.md, section 5)
        lassign [message::text $file] body as_html
        set cache($file) [dict create header [message::header $file] \
            body $body attachments [message::attachments $file] \
            html_only [expr {$as_html || [message::html_only $file]}] \
            signed [expr {[syscheck::have gpg] && [gpg::is_signed $file]}] \
            encrypted [gpg::is_encrypted $file]]
    }
    return $cache($file)
}

# One card: the short line and the full card, one of them hidden
proc cardview::draw_card {t file} {
    variable expanded
    set uid [threads::uid $file]
    set content [content $file]
    set encrypted [dict get $content encrypted]
    variable decrypted
    if {$encrypted} {
        # The encrypted parts are no attachments anyone could use
        dict set content attachments {}
        dict set content html_only 0
        if {[info exists decrypted($uid)]} {
            dict set content body [dict get $decrypted($uid) body]
            dict set content attachments [dict get $decrypted($uid) attachments]
        }
    }
    set header [dict get $content header]
    set body [dict get $content body]
    set card [list card card$uid]

    # Room for the short line: width without padding and card margins
    set room [expr {[winfo width $t] - 2 * [$t cget -padx] - 2 * [margin] - 8}]
    set name [message::sender_label [dict get $header senders]]
    if {[own $header]} {
        set name [mc "me"]               ;# as in the list
    }
    set date [convlist::date [dict get $header date]]

    # --- Short line: sender, beginning of the text, date on the right
    set short [concat $card short$uid head]
    set first [first_text $body]
    set date_width [font measure TkDefaultFont $date]
    # A long name is shortened, an address never
    if {![string match *@* $name]} {
        set name [convlist::fit $name boldfont [expr {$room - $date_width - 40}]]
    }
    set name_width [font measure boldfont "$name  "]
    set first [convlist::fit $first TkDefaultFont [expr {$room - $name_width - $date_width - 16}]]
    $t insert end $name [concat $short name] "  " $short $first [concat $short muted] \
        "\t" $short $date [concat $short muted] \n $short

    # --- Full card: header with buttons, To, Cc, attachments, text
    set full [concat $card full$uid]
    set buttons [buttons $t $file]
    set buttons_width 0
    foreach button $buttons {
        incr buttons_width [winfo reqwidth $button]
    }
    set long [long_date [dict get $header date]]
    set from_room [expr {$room - [font measure TkDefaultFont "$long "] - $buttons_width - 16}]
    lassign [sender_lines [dict get $header senders] $from_room] first_line address_lines
    $t insert end $first_line [concat $full head name] "\t" [concat $full head] \
        "$long " [concat $full head muted]
    # Reply, reply all, forward, more: right of the date (DESIGN.md section 4)
    foreach button $buttons {
        $t window create end -window $button -align center
    }
    $t insert end \n [concat $full head]
    set line [expr {[lindex [split [$t index end-2c] .] 0]}]
    $t tag add head $line.0 $line.end
    $t tag add card $line.0 $line.end
    $t tag add card$uid $line.0 $line.end
    $t tag add full$uid $line.0 $line.end
    # Addresses that did not fit: complete, each on a line of its own
    foreach address $address_lines {
        $t insert end $address [concat $full address] \n [concat $full address]
    }
    if {$::view(headers)} {
        # "Show all headers" (h): every header line, decoded
        foreach line [split [message::all_headers $file] \n] {
            $t insert end $line [concat $full meta] \n [concat $full meta]
        }
    } else {
        if {[dict get $header to] ne ""} {
            $t insert end [mc "To: %s" [dict get $header to]] [concat $full meta] \n [concat $full meta]
        }
        if {[dict get $header cc] ne ""} {
            $t insert end [mc "Cc: %s" [dict get $header cc]] [concat $full meta] \n [concat $full meta]
        }
    }
    # Signature (GnuPG): a badge; the result follows (check_next)
    if {[dict get $content signed]} {
        draw_badge $t $file $uid [concat $full meta]
    }
    # Encrypted: a badge, the link "Decrypt", later a signature inside
    if {$encrypted} {
        draw_encrypted $t $file $uid [concat $full meta]
    }
    # Attachments as badges: clip, file name and size
    set attachments [dict get $content attachments]
    if {[llength $attachments] > 0} {
        variable count
        variable attachment
        foreach entry $attachments {
            # Every badge (clip and text) gets the tag att<k>: click, menu
            incr count
            # The cleaned name, as it would be saved (attach::safe_name)
            set name [attach::safe_name [dict get $entry name]]
            set attachment($count) [list $file [dict get $entry part] $name]
            set start [$t index end-1c]
            $t image create end -image img::attach -align center
            $t insert end " $name · [size [dict get $entry size]] " \
                [concat $full meta badge att$count]
            $t tag add att$count $start end-1c
            $t insert end "  " [concat $full meta]
        }
        $t insert end \n [concat $full meta]
        set line [expr {[lindex [split [$t index end-2c] .] 0]}]
        foreach tag [concat $full meta] {
            $t tag add $tag $line.0 $line.end
        }
    }
    $t insert end \n [concat $full meta]
    # Only HTML: note with links to the browser (DESIGN.md, section 5)
    if {[dict get $content html_only] && [syscheck::have xdg-open]} {
        variable count
        variable browser_file
        incr count
        set browser_file($count) $file
        $t insert end [mc "This message is only available as HTML."] [concat $full body muted note] \
            "  " [concat $full body note] \
            [mc "Open in browser"] [concat $full body note quotelink browser$count] \
            " · " [concat $full body note muted] \
            [mc "with images"] [concat $full body note quotelink browserimg$count] \
            \n [concat $full body note] \n [concat $full body]
    }
    if {$encrypted && ![info exists decrypted($uid)]} {
        $t insert end [mc "This message is encrypted."] [concat $full muted body] \n [concat $full body]
    } elseif {[string trim $body] eq ""} {
        $t insert end [mc "This message has no text that can be shown."] [concat $full muted body] \n [concat $full body]
    }
    draw_body $t $uid $full [message::lines $body]
    # Space at the end of the card, then a gap in the colour of the background
    $t insert end \n [concat $full body] \n gap

    # Show one of the two
    set open [expr {[info exists expanded($uid)] && $expanded($uid)}]
    hide short$uid $open
    hide full$uid [expr {!$open}]
}

# Hide (1) or show (0) the text with this tag. Shown = -elide not set,
# so that an outer hidden tag (a closed card) still hides it.
proc cardview::hide {tag hidden} {
    .right.t tag configure $tag -elide [expr {$hidden ? 1 : ""}]
}

# The text of a card. Quote blocks of min_quote lines or more get a line
# "Show quoted text (n lines)" and are hidden (DESIGN.md section 4).
# lines: from message::lines, i.e. {kind level line}
proc cardview::draw_body {t uid full lines} {
    variable count
    variable quote_open
    variable quote_key
    variable min_quote
    set n 0                              ;# number of the quote block in this mail
    set i 0
    set total [llength $lines]
    while {$i < $total} {
        lassign [lindex $lines $i] kind level line
        # Length of the quote block starting here
        set end $i
        while {$end < $total && [lindex $lines $end 0] eq "quote"} {
            incr end
        }
        set block {}
        # "Always show quotes": nothing is hidden
        if {$end - $i >= $min_quote && !$::view(quotes)} {
            incr n
            incr count
            set k $count
            set quote_key($k) $uid/$n
            set block qblock$k
            # Two link lines; one of them is hidden
            $t insert end [mc "Show quoted text (%d lines)" [expr {$end - $i}]] \
                [concat $full body quotelink qshow$k] \n [concat $full body qshow$k]
            $t insert end [mc "Hide quoted text"] \
                [concat $full body quotelink qhide$k] \n [concat $full body qhide$k]
            set open [expr {[info exists quote_open($uid/$n)] && $quote_open($uid/$n)}]
            hide qblock$k [expr {!$open}]
            hide qshow$k $open
            hide qhide$k [expr {!$open}]
        } else {
            set end [expr {$i + 1}]      ;# one normal line (or a short quote line)
        }
        # The lines of the block (or the one normal line)
        for {} {$i < $end} {incr i} {
            lassign [lindex $lines $i] kind level line
            # Quote level 5 has the colour of level 1, and so on (section 7)
            switch $kind {
                quote   { set colour q[expr {($level - 1) % 4 + 1}] }
                sig     { set colour sig }
                default { set colour "" }
            }
            insert_line $t $line [concat $full body $colour $block]
            $t insert end \n [concat $full body $block]
        }
    }
}

# One line of the mail text; its links get the tags link and link<k>
proc cardview::insert_line {t line tags} {
    variable count
    variable link
    set position 0
    foreach hit [links::find $line] {
        lassign $hit first last url
        $t insert end [string range $line $position $first-1] $tags
        incr count
        set link($count) $url
        $t insert end [string range $line $first $last-1] [concat $tags link link$count]
        set position $last
    }
    $t insert end [string range $line $position end] $tags
}

# The four buttons of a card. Returns the list of button widgets.
proc cardview::buttons {t file} {
    variable count
    set result {}
    foreach {image text action} [list \
            reply    [mc "Reply"]     reply \
            replyall [mc "Reply all"] reply_all \
            forward  [mc "Forward"]   forward \
            more     [mc "More"]      more] {
        incr count
        set button $t.b$count
        ttk::button $button -image img::$image -style Card.Toolbutton \
            -takefocus 0 -command [list cardview::button $action $file $button]
        tooltip::add $button $text
        lappend result $button
    }
    return $result
}

# A button of a card was pressed: it always means exactly this mail
proc cardview::button {action file button} {
    switch $action {
        more {
            # The menu below the button
            mail_menu $file [winfo rootx $button] \
                [expr {[winfo rooty $button] + [winfo height $button]}]
        }
        reply     { reply::start $file 0 }
        reply_all { reply::start $file 1 }
        forward   { forward::start $file }
    }
}

# Menu with the actions on one mail: button "More" and right click on the
# head of a card (DESIGN.md section 4). The labels follow the flags in the
# file name (":2,S" read, "F" star).
proc cardview::mail_menu {file x y} {
    set m .right.t.more
    destroy $m
    menu $m -tearoff 0
    set flags ""
    regexp {:2,([A-Za-z]*)$} [file tail $file] -> flags
    # A draft can be opened for writing (DESIGN.md section 8)
    if {[drafts::is_draft $file]} {
        $m add command -label [mc "Edit draft"] -command [list drafts::open_file $file]
        $m add separator
    }
    # A template gives a new mail (DESIGN.md section 23)
    if {[templates::is_template $file]} {
        $m add command -label [mc "Use as new message"] -command [list templates::open_file $file]
        $m add separator
    }
    $m add command -label [mc "Archive"]   -command [list convops::mail archive $file]
    $m add command -label [mc "Delete"]    -command [list convops::mail delete $file]
    $m add command -label [mc "Move to …"] -command [list convops::mail move $file]
    $m add separator
    $m add command -label [expr {[string first S $flags] >= 0 ? [mc "Mark as unread"] : [mc "Mark as read"]}] \
        -command [list convops::mail toggle_read $file]
    $m add command -label [expr {[string first F $flags] >= 0 ? [mc "Remove star"] : [mc "Add star"]}] \
        -command [list convops::mail toggle_star $file]
    $m add separator
    $m add command -label [mc "Show source"] -command [list mailfile::show_source $file]
    # Browser: only with an HTML part and xdg-open (DESIGN.md, section 5)
    set state [expr {[syscheck::have xdg-open] && [browser::html_part $file] ne "" ? "normal" : "disabled"}]
    $m add command -label [mc "Open in browser"] -state $state \
        -command [list browser::open_mail $file 0]
    $m add command -label [mc "Open in browser with images"] -state $state \
        -command [list browser::open_mail $file 1]
    $m add command -label [mc "Save message as …"] -command [list mailfile::save_as $file]
    tk_popup $m $x $y
}

# Right click on the head of a card (or its closed line): the same menu
proc cardview::context_menu {x y rootx rooty} {
    variable files
    variable attachment
    set t .right.t
    if {[llength $files] == 0} {
        return                           ;# no mail shown
    }
    focus $t                             ;# "Copy" works on the focus
    set tags [$t tag names [$t index @$x,$y]]
    # On marked text: copy it, wherever it is
    if {"sel" in $tags} {
        text_menu $rootx $rooty
        return
    }
    # On the badge of an attachment: open or save it
    foreach tag $tags {
        if {[regexp {^att([0-9]+)$} $tag -> k]} {
            lassign $attachment($k) mail part name
            set m .right.t.att
            destroy $m
            menu $m -tearoff 0
            # A decrypted attachment is only saved, never copied for opening
            set state [expr {[attach::is_risky $name] || ![syscheck::have xdg-open]
                || [plain_of $mail] ne "" ? "disabled" : "normal"}]
            $m add command -label [mc "Open"] -state $state \
                -command [list attach::open_part $mail $part $name]
            $m add command -label [mc "Save as …"] \
                -command [list attach::save_part $mail $part $name]
            tk_popup $m $rootx $rooty
            return
        }
    }
    # In the text of a mail: copy and select all
    if {"head" ni $tags} {
        text_menu $rootx $rooty
        return
    }
    foreach tag $tags {
        if {[regexp {^card(.+)$} $tag -> uid]} {
            foreach file $files {
                if {[threads::uid $file] eq $uid} {
                    mail_menu $file $rootx $rooty
                    return
                }
            }
        }
    }
}

# Size of an attachment for people: bytes, KB or MB, whole numbers
proc cardview::size {bytes} {
    if {$bytes < 1024} {
        return [mc "%d bytes" $bytes]
    } elseif {$bytes < 1024 * 1024} {
        return [mc "%d KB" [expr {($bytes + 512) / 1024}]]
    }
    return [mc "%d MB" [expr {($bytes + 512 * 1024) / (1024 * 1024)}]]
}

# The sender in the head of a card (DESIGN.md, section 4). Returns a list
# of two: the text for the first line, and the lines below it. The real
# address is never shortened: if "Name <address>" is wider than room
# (pixels), the first line has only the name and the address goes below.
proc cardview::sender_lines {senders room} {
    set parts {}
    set addresses {}
    foreach sender $senders {
        lassign $sender name address
        lappend parts [expr {$name eq "" ? $address : "$name <$address>"}]
        lappend addresses $address
    }
    set text [join $parts ", "]
    if {[font measure boldfont $text] <= $room} {
        return [list $text {}]
    }
    # Only the names; without any name the word "From:"
    set names [join [lmap sender $senders {
        if {[lindex $sender 0] eq ""} continue
        lindex $sender 0
    }] ", "]
    if {$names eq ""} {
        set names [mc "From:"]
    }
    return [list [convlist::fit $names boldfont $room] $addresses]
}

# 1 if the sender is one of our own addresses (any account).
# header: dict from message::header
proc cardview::own {header} {
    # Never from the text shown: a foreign name could contain our address
    return [accounts::is_own_address [dict get $header address]]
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
    $t tag configure address -font TkDefaultFont
    $t tag configure meta -font TkDefaultFont -foreground [theme::color muted]
    $t tag configure muted -foreground [theme::color muted]
    $t tag configure body -font mailfont
    foreach tag {q1 q2 q3 q4 sig} {
        $t tag configure $tag -foreground [theme::color $tag]
    }
    $t tag configure gap -font TkDefaultFont -spacing1 2
    $t tag configure badge -background [theme::color hover] -foreground [theme::color fg]
    $t tag configure quotelink -font TkDefaultFont -foreground [theme::color accent] -underline 1
    # Buttons on a card: like the toolbar buttons, on the colour of the card
    ttk::style configure Card.Toolbutton -background [theme::color field] -padding 2
    $t tag configure note -font TkDefaultFont -spacing3 4
    $t tag configure placeholder -foreground [theme::color muted] -font TkDefaultFont
    # Links in the mail text (lib/links.tcl)
    $t tag configure link -foreground [theme::color accent] -underline 1
    # Badges of a signature; "Checking" stays in the colour of the line
    $t tag configure gpgbadge -background [theme::color hover]
    $t tag configure gpg_good -foreground [theme::color good]
    $t tag configure gpg_unconfirmed -foreground [theme::color warn]
    $t tag configure gpg_nokey -foreground [theme::color warn]
    $t tag configure gpg_unchecked -foreground [theme::color warn]
    $t tag configure gpg_bad -foreground [theme::color error]
    # A match of Ctrl+F (lib/mailfind.tcl)
    $t tag configure found -background [theme::color selbg] -foreground [theme::color selfg]
    # Colours of quotes and signature win over the other tags
    foreach tag {muted q1 q2 q3 q4 sig badge quotelink link gpgbadge gpg_good gpg_unconfirmed gpg_nokey gpg_unchecked gpg_bad found} {
        $t tag raise $tag
    }
    # Marked text must stay visible on the background of the card
    $t tag raise sel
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
    variable pressed
    set t .right.t
    focus $t
    set index [$t index @$x,$y]
    set tags [$t tag names $index]
    # A link opens when the button is released (cardview::release)
    set pressed ""
    set k [link_number $index]
    if {$k ne ""} {
        set pressed [list $k $x $y]
        tooltip::hide
        return
    }
    # Badge of an attachment: open it
    foreach tag $tags {
        if {[regexp {^att([0-9]+)$} $tag -> k]} {
            variable attachment
            attach::open_part {*}$attachment($k)
            return
        }
    }
    # "Decrypt" on an encrypted mail
    foreach tag $tags {
        if {[regexp {^decrypt([0-9]+)$} $tag -> k]} {
            variable decrypt_file
            start_decrypt $decrypt_file($k)
            return
        }
    }
    # Links "Open in browser" / "with images" of an HTML mail
    foreach tag $tags {
        if {[regexp {^browser(img)?([0-9]+)$} $tag -> img k]} {
            variable browser_file
            browser::open_mail $browser_file($k) [expr {$img ne ""}]
            return
        }
    }
    # "Show quoted text" / "Hide quoted text"
    foreach tag $tags {
        if {[regexp {^q(show|hide)([0-9]+)$} $tag -> what k]} {
            variable quote_open
            variable quote_key
            set open [expr {$what eq "show"}]
            set quote_open($quote_key($k)) $open
            hide qblock$k [expr {!$open}]
            hide qshow$k $open
            hide qhide$k [expr {!$open}]
            return
        }
    }
    if {"head" ni $tags} {
        return
    }
    foreach tag $tags {
        if {[regexp {^card(.+)$} $tag -> uid]} {
            # A mail added after a reload is closed unless opened before
            set open [expr {[info exists expanded($uid)] && $expanded($uid)}]
            set expanded($uid) [expr {!$open}]
            hide short$uid $expanded($uid)
            hide full$uid [expr {!$expanded($uid)}]
            return
        }
    }
}

# Right-click menu for text: "Copy" only if something is marked
proc cardview::text_menu {rootx rooty} {
    set t .right.t
    set m $t.textmenu
    destroy $m
    menu $m -tearoff 0
    set state [expr {[llength [$t tag ranges sel]] > 0 ? "normal" : "disabled"}]
    $m add command -label [mc "Copy"] -state $state -command action::copy
    # A received mail cannot be changed, so "Cut" stays greyed out
    $m add command -label [mc "Cut"] -state disabled
    $m add separator
    $m add command -label [mc "Select all"] -command action::select_all
    tk_popup $m $rootx $rooty
}

# --- Signatures (lib/gpg.tcl) ------------------------------------------------------------

# The line with the badge of a signature. Known result: shown at once,
# otherwise "Checking" and a place in the queue, open cards first.
proc cardview::draw_badge {t file uid tags} {
    variable count
    variable badge
    variable verdict
    variable checks
    variable expanded
    incr count
    set k $count
    set badge($k) [list $file $tags]
    if {[info exists verdict($uid)]} {
        set state [dict get $verdict($uid) state]
        $t insert end " [badge_text $state] " [concat $tags gpgbadge gpg$k gpg_$state]
    } else {
        $t insert end " [mc "Checking signature …"] " [concat $tags gpgbadge gpg$k]
        if {[info exists expanded($uid)] && $expanded($uid)} {
            set checks [linsert $checks 0 $k]
        } else {
            lappend checks $k
        }
    }
    $t insert end \n $tags
}

# The line of an encrypted mail: badge "encrypted", then what can be done
proc cardview::draw_encrypted {t file uid tags} {
    variable count
    variable decrypted
    variable decrypting
    variable decrypt_error
    variable decrypt_file
    variable verdict
    $t insert end " [mc "encrypted"] " [concat $tags gpgbadge]
    if {[info exists decrypted($uid)]} {
        # A signature inside the encrypted mail
        set signature [dict get $decrypted($uid) signature]
        if {$signature ne ""} {
            set verdict($uid) $signature
            $t insert end "  " $tags
            variable badge
            incr count
            set badge($count) [list $file $tags]
            set state [dict get $signature state]
            $t insert end " [badge_text $state] " [concat $tags gpgbadge gpg$count gpg_$state]
        }
    } elseif {[info exists decrypting($uid)]} {
        $t insert end "  [mc "Decrypting …"]" $tags
    } elseif {[syscheck::have gpg]} {
        incr count
        set decrypt_file($count) $file
        $t insert end "  " $tags [mc "Decrypt"] [concat $tags quotelink decrypt$count]
        if {[info exists decrypt_error($uid)]} {
            $t insert end "  $decrypt_error($uid)" [concat $tags gpg_bad]
        }
    }
    $t insert end \n $tags
}

# Click on "Decrypt"
proc cardview::start_decrypt {file} {
    variable decrypting
    variable decrypt_error
    variable decrypt_round
    set uid [threads::uid $file]
    # The mail may have been renamed since it was drawn (marked as read)
    set file [lindex [convops::current_files [list $file]] 0]
    if {$file eq ""} {
        mainwindow::status [mc "This mail is no longer available."] error
        return
    }
    set decrypting($uid) 1
    unset -nocomplain decrypt_error($uid)
    redraw
    gpg::decrypt $file [list cardview::decrypt_done $decrypt_round $uid]
}

# gpg has finished. Is the conversation still the same? Otherwise the
# text is not kept.
proc cardview::decrypt_done {round uid result} {
    variable decrypt_round
    variable decrypted
    variable decrypting
    variable decrypt_error
    if {$round != $decrypt_round} {
        return
    }
    unset -nocomplain decrypting($uid)
    if {[dict get $result ok]} {
        set plain [dict get $result plain]
        set decrypted($uid) [dict create plain $plain \
            body [message::plain_body $plain] \
            attachments [message::plain_attachments $plain] \
            signature [dict get $result signature]]
    } else {
        set decrypt_error($uid) [dict get $result error]
    }
    redraw
}

# Reply and forward need the text of a mail. Calls <command> <file> <plain>:
# plain is "" for a normal mail. An encrypted mail is decrypted first, for
# this one command only; the card stays as it is.
proc cardview::with_plain {file command} {
    variable opening
    # The mail may have been renamed, moved or deleted in the meantime
    set now [lindex [convops::current_files [list $file]] 0]
    if {$now eq ""} {
        mainwindow::status [mc "This mail is no longer available."] error
        return
    }
    if {![gpg::is_encrypted $now]} {
        {*}$command $now ""
        return
    }
    set plain [plain_of $now]
    if {$plain ne ""} {
        {*}$command $now $plain
        return
    }
    if {![syscheck::have gpg]} {
        tk_messageBox -parent . -icon warning -title "KielMail" \
            -message [mc "This mail is encrypted, and GnuPG is not installed."]
        return
    }
    # A second click while the passphrase is being asked for
    set uid [threads::uid $now]
    if {[info exists opening($uid)]} {
        return
    }
    set opening($uid) 1
    mainwindow::status [mc "Decrypting the mail …"]
    gpg::decrypt $now [list cardview::plain_ready $now $uid $command]
}

# The mail for reply or forward has been decrypted (or not)
proc cardview::plain_ready {file uid command result} {
    variable opening
    unset -nocomplain opening($uid)
    if {![dict get $result ok]} {
        mainwindow::status [mc "The mail could not be decrypted: %s" [dict get $result error]]
        return
    }
    mainwindow::status ""
    {*}$command $file [dict get $result plain]
}

# The decrypted bytes of a mail, "" if it is not decrypted
proc cardview::plain_of {file} {
    variable decrypted
    set uid [threads::uid $file]
    if {[info exists decrypted($uid)]} {
        return [dict get $decrypted($uid) plain]
    }
    return ""
}

# The attachments of a mail as they are shown on its card
proc cardview::attachments_of {file} {
    variable decrypted
    set uid [threads::uid $file]
    if {[info exists decrypted($uid)]} {
        return [dict get $decrypted($uid) attachments]
    }
    if {[gpg::is_encrypted $file]} {
        return {}
    }
    return [message::attachments $file]
}

# Text of a badge
proc cardview::badge_text {state} {
    switch -- $state {
        good        { return [mc "Signature valid"] }
        unconfirmed { return [mc "Valid, key not confirmed"] }
        nokey       { return [mc "Key missing"] }
        unchecked   { return [mc "Signature not checked"] }
    }
    return [mc "Signature invalid"]
}

# Check one signature and go on with the next. round: if the cards have
# been drawn anew in the meantime, this chain of checks ends here.
proc cardview::check_next {round} {
    variable check_round
    variable checks
    variable badge
    variable verdict
    if {$round != $check_round || [llength $checks] == 0} {
        return
    }
    set k [lindex $checks 0]
    set checks [lrange $checks 1 end]
    lassign $badge($k) file tags
    set uid [threads::uid $file]
    if {![info exists verdict($uid)]} {
        # Showing an unread mail marks it as read, and that renames it: look
        # up its name now. If it cannot be read, that says nothing about the
        # signature, so the badge must not claim it is invalid.
        set now [lindex [convops::current_files [list $file]] 0]
        if {$now eq "" || [catch {gpg::verify $now} result]} {
            set result [dict create state unchecked fingerprint "" \
                reason [mc "The mail could not be read for the check."]]
        }
        # The window can be used while gpg works. If the cards were drawn
        # anew in this time (another conversation), badge number k is now
        # the one of another mail: this result must not go there. The new
        # drawing has started its own checks.
        if {$round != $check_round} {
            return
        }
        set verdict($uid) $result
    }
    set state [dict get $verdict($uid) state]
    # Replace the text of the badge; marked text elsewhere stays marked
    set t .right.t
    lassign [$t tag ranges gpg$k] first last
    $t configure -state normal
    $t delete $first $last
    $t insert $first " [badge_text $state] " [concat $tags gpgbadge gpg$k gpg_$state]
    $t configure -state disabled
    after 1 [list cardview::check_next $round]
}

# Number of the badge at this place of the text, "" = none
proc cardview::badge_number {index} {
    foreach tag [.right.t tag names $index] {
        if {[regexp {^gpg([0-9]+)$} $tag -> k]} {
            return $k
        }
    }
    return ""
}

# Mouse over a badge: the reason and the fingerprint as a tooltip
proc cardview::badge_motion {x y} {
    variable hovered_badge
    variable badge
    variable verdict
    set t .right.t
    set k [badge_number [$t index @$x,$y]]
    if {$k eq $hovered_badge} {
        return
    }
    set hovered_badge $k
    tooltip::hide
    if {$k eq "" || ![info exists badge($k)]} {
        return
    }
    set uid [threads::uid [lindex $badge($k) 0]]
    if {![info exists verdict($uid)]} {
        return
    }
    set text [dict get $verdict($uid) reason]
    set fingerprint [dict get $verdict($uid) fingerprint]
    if {$fingerprint ne ""} {
        append text \n [mc "Fingerprint: %s" [gpg::pretty $fingerprint]]
    }
    tooltip::schedule $t $text pointer
}

# The mouse left a badge
proc cardview::badge_leave {} {
    variable hovered_badge ""
    tooltip::hide
}

# --- Links (lib/links.tcl) ---------------------------------------------------------------

# Number of the link at this place of the text, "" = none
proc cardview::link_number {index} {
    foreach tag [.right.t tag names $index] {
        if {[regexp {^link([0-9]+)$} $tag -> k]} {
            return $k
        }
    }
    return ""
}

# Mouse button released. The link opens only after a plain click: not
# after dragging to mark text, and not with Shift or Ctrl (state bits 1, 4).
proc cardview::release {x y state} {
    variable pressed
    variable link
    variable last_open
    if {$pressed eq ""} {
        return
    }
    lassign $pressed k start_x start_y
    set pressed ""
    if {abs($x - $start_x) > 3 || abs($y - $start_y) > 3 || ($state & 5)} {
        return
    }
    if {[link_number [.right.t index @$x,$y]] ne $k || ![info exists link($k)]} {
        return
    }
    # The second click of a double click does not open it again
    set now [clock milliseconds]
    if {$now - $last_open < 700} {
        return
    }
    set last_open $now
    links::follow $link($k)
}

# Mouse over a link: hand cursor and the real address as a tooltip
proc cardview::link_motion {x y} {
    variable hovered
    variable link
    set t .right.t
    set k [link_number [$t index @$x,$y]]
    if {$k eq $hovered} {
        return
    }
    set hovered $k
    tooltip::hide
    if {$k ne "" && [info exists link($k)]} {
        $t configure -cursor hand2
        # Very long addresses are cut at the end; the host stays readable
        set text $link($k)
        if {[string length $text] > 120} {
            set text "[string range $text 0 118]…"
        }
        tooltip::schedule $t $text pointer
    } else {
        $t configure -cursor arrow
    }
}

# The mouse left a link
proc cardview::link_leave {} {
    variable hovered ""
    tooltip::hide
    .right.t configure -cursor arrow
}

# --- Find (lib/mailfind.tcl) ------------------------------------------------------------

# 1 if a match at this place does not count:
#   - in the short line of an open card (it is hidden)
#   - in the short line of a closed card, if the card itself has the text:
#     the match in the card comes instead, and opens it
#   - in a hidden link "Show / Hide quoted text"
proc cardview::no_match {index needle} {
    variable expanded
    set t .right.t
    foreach tag [$t tag names $index] {
        if {[regexp {^short(.+)$} $tag -> uid]} {
            if {[info exists expanded($uid)] && $expanded($uid)} {
                return 1
            }
            set ranges [$t tag ranges full$uid]
            return [expr {[llength $ranges] > 0 && [$t search -elide -nocase -exact -- \
                $needle [lindex $ranges 0] [lindex $ranges end]] ne ""}]
        }
        if {[regexp {^q(show|hide)[0-9]+$} $tag] && [$t tag cget $tag -elide] eq "1"} {
            return 1
        }
    }
    return 0
}

# Make the text at this place visible: open its card and its quote
proc cardview::reveal {index} {
    variable expanded
    variable quote_open
    variable quote_key
    set t .right.t
    foreach tag [$t tag names $index] {
        if {[regexp {^full(.+)$} $tag -> uid]} {
            set expanded($uid) 1
            hide short$uid 1
            hide full$uid 0
        } elseif {[regexp {^qblock([0-9]+)$} $tag -> k]} {
            set quote_open($quote_key($k)) 1
            hide qblock$k 0
            hide qshow$k 1
            hide qhide$k 0
        }
    }
}

# --- Menu "View" ----------------------------------------------------------------------

# Larger / smaller text: only the mail text, 8 to 24 points, remembered
proc cardview::zoom {step} {
    set size [expr {[font configure mailfont -size] + $step}]
    if {$size < 8 || $size > 24} {
        return
    }
    font configure mailfont -size $size
    settings::put general mail_font_size $size
    settings::save
}

# Expand (1) or collapse (0) all cards of the conversation
proc cardview::set_all {open} {
    variable files
    variable expanded
    foreach file $files {
        set uid [threads::uid $file]
        set expanded($uid) $open
        hide short$uid $open
        hide full$uid [expr {!$open}]
    }
}

# A check mark of the menu "View" changed: draw again, keep the position
proc cardview::redraw {} {
    set position [lindex [.right.t yview] 0]
    render
    .right.t yview moveto $position
}

# The newest mail of the shown conversation, or "" (for the menus)
proc cardview::newest {} {
    variable files
    return [lindex $files end]
}

# File -> Save attachments …: all attachments of the shown conversation
proc cardview::save_attachments {} {
    variable files
    if {[llength $files] == 0} {
        return
    }
    attach::save_all $files
}

# Menu "View": the newest mail of the shown conversation in the browser
proc cardview::open_browser {images} {
    variable files
    if {[llength $files] == 0} {
        return
    }
    browser::open_mail [lindex $files end] $images
}

# Space: scroll down one page (DESIGN.md, section 15)
proc cardview::page_down {} {
    .right.t yview scroll 1 pages
}
