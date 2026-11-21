# KielMail - window for writing a mail (DESIGN.md, section 8)
#
# Every new mail has its own window (.compose1, .compose2, ...), several
# can be open. The values of a window are in the array "data", with the
# window name in the key: data(.compose1,to) etc.
#
# The signature lies between the marks "sigstart" and "sigend" of the
# text widget, so that it can be replaced when the account changes.
#
# Usage:
#   compose::open_window <id> ?<fields>?   ;# fields: dict to cc subject body ...
#   compose::fields <w>                     ;# the values for outgoing::build

namespace eval compose {
    variable count 0           ;# for the names of the windows
    variable data              ;# data(<w>,<key>), see above
    array set data {}
    variable last_dir $::env(HOME)       ;# folder of the last file dialog
}

# Open a window. id: account in "From"; fields (optional): dict with
# to, cc, bcc, subject, body, in_reply_to, references.
proc compose::open_window {id {fields {}}} {
    variable count
    variable data
    incr count
    set w .compose$count
    toplevel $w -background [theme::color bg]
    wm geometry $w 780x640
    wm protocol $w WM_DELETE_WINDOW [list compose::close_window $w]

    # Values of the fields; missing ones are empty
    foreach key {to cc bcc subject in_reply_to references} {
        set data($w,$key) [expr {[dict exists $fields $key] ? [dict get $fields $key] : ""}]
    }
    set data($w,id) $id
    # Attachments given by "Forward", and their temporary folder
    set data($w,attachments) [expr {[dict exists $fields attachments]
        ? [dict get $fields attachments] : {}}]
    set data($w,temp_folder) [expr {[dict exists $fields temp_folder]
        ? [dict get $fields temp_folder] : ""}]
    set data($w,show_bcc) [expr {$data($w,bcc) ne ""}]
    set data($w,draft) ""      ;# reference of the saved draft (lib/drafts.tcl)

    toolbar $w
    header $w
    editor $w
    title $w
    show_attachments $w

    # Text: the given one (reply, draft) or an empty line to write in;
    # it always ends with a line break, then comes the signature
    set body [expr {[dict exists $fields body] ? [dict get $fields body] : ""}]
    if {$body eq ""} {
        set body \n
    } elseif {[string index $body end] ne "\n"} {
        append body \n
    }
    # Replies: below the quote (standard) or above it (DESIGN.md section 8)
    set is_reply [dict exists $fields reply]
    set data($w,above) [expr {$is_reply
        && [settings::get general reply_position below] eq "above"}]
    if {$data($w,above)} {
        # Line 1 to write in, then the signature, then the quote
        $w.text insert 1.0 "\n\n\n$body"
        insert_signature $w 2.0
        set cursor 1.0
    } elseif {$is_reply} {
        # The quote, an empty line, the line to write in, an empty line
        # (the first character of the signature block), the signature
        $w.text insert 1.0 "$body\n\n"
        insert_signature $w end
        set cursor "sigstart - 1 lines"
    } elseif {[dict exists $fields draft]} {
        # A saved draft: its signature is already in the text
        set data($w,draft) [dict get $fields draft]
        set body [string range $body 0 end-1]     ;# without the added line break
        $w.text insert 1.0 $body
        adopt_signature $w $body
        set cursor 1.0
    } else {
        $w.text insert 1.0 $body
        insert_signature $w end
        set cursor 1.0
    }
    recolour $w
    $w.text edit modified 0
    $w.text mark set insert $cursor
    $w.text see insert
    # The cursor in "To" when it is empty, otherwise in the text
    focus [expr {$data($w,to) eq "" ? "$w.h.to" : "$w.text"}]
    return $w
}

# --- Parts of the window -----------------------------------------------------------------

# Toolbar: Send, Attach, Save draft (DESIGN.md section 8)
proc compose::toolbar {w} {
    ttk::frame $w.tb -style Toolbar.TFrame -padding {8 5}
    ttk::button $w.tb.send -text [mc "Send"] -image img::sent -compound left \
        -style Toolbutton -command [list send::start $w]
    ttk::button $w.tb.attach -text [mc "Attach"] -image img::attach -compound left \
        -style Toolbutton -command [list compose::add_attachment $w]
    ttk::button $w.tb.draft -text [mc "Save draft"] -image img::drafts -compound left \
        -style Toolbutton -command [list compose::save_draft $w]
    pack $w.tb.send $w.tb.attach $w.tb.draft -side left -padx {0 8}
    pack $w.tb -fill x
    ttk::separator $w.tbline -orient horizontal
    pack $w.tbline -fill x
}

# Header fields: From, To, Cc, (Bcc), Subject, attachments
proc compose::header {w} {
    variable data
    set h $w.h
    ttk::frame $h -padding {10 8}
    pack $h -fill x

    # From: all accounts as "Name <address>"
    ttk::label $h.lfrom -text [mc "From:"]
    ttk::combobox $h.from -state readonly -values [account_labels]
    $h.from current [lsearch [accounts::ids] $data($w,id)]
    bind $h.from <<ComboboxSelected>> [list compose::account_changed $w]
    grid $h.lfrom $h.from - -sticky ew -pady 2

    ttk::label $h.lto -text [mc "To:"]
    ttk::entry $h.to -textvariable ::compose::data($w,to)
    grid $h.lto $h.to - -sticky ew -pady 2

    # Cc, with a button on the right to show Bcc
    ttk::label $h.lcc -text [mc "Cc:"]
    ttk::entry $h.cc -textvariable ::compose::data($w,cc)
    ttk::button $h.showbcc -text [mc "Bcc"] -style Toolbutton \
        -command [list compose::toggle_bcc $w]
    tooltip::add $h.showbcc [mc "Show or hide blind copy"]
    grid $h.lcc $h.cc $h.showbcc -sticky ew -pady 2

    # Bcc: normally hidden (DESIGN.md section 8)
    ttk::label $h.lbcc -text [mc "Bcc:"]
    ttk::entry $h.bcc -textvariable ::compose::data($w,bcc)
    grid $h.lbcc $h.bcc - -sticky ew -pady 2

    ttk::label $h.lsubject -text [mc "Subject:"]
    ttk::entry $h.subject -textvariable ::compose::data($w,subject)
    grid $h.lsubject $h.subject - -sticky ew -pady 2
    # The title of the window follows the subject
    trace add variable ::compose::data($w,subject) write [list compose::title_trace $w]

    # Attachments: a row, only visible when there are some
    ttk::frame $h.att
    grid $h.att -column 1 -columnspan 2 -sticky w -pady {4 0}
    grid remove $h.att

    grid configure $h.lfrom $h.lto $h.lcc $h.lbcc $h.lsubject -sticky w -padx {0 8}
    grid columnconfigure $h 1 -weight 1
    # Hide Bcc only now: "grid configure" above would bring it back
    if {!$data($w,show_bcc)} {
        grid remove $h.lbcc $h.bcc
    }
}

# Text field: mail font, quote colours and grey signature while typing
proc compose::editor {w} {
    ttk::frame $w.f
    pack $w.f -fill both -expand 1
    text $w.text -wrap word -undo 1 -font mailfont -padx 12 -pady 10
    ttk::scrollbar $w.sb -orient vertical -command [list $w.text yview]
    $w.text configure -yscrollcommand [list $w.sb set]
    pack $w.sb -in $w.f -side right -fill y
    pack $w.text -in $w.f -fill both -expand 1
    theme::register_text $w.text
    colours $w
    # After every change (typing, pasting) colour the whole text anew
    # (DESIGN.md section 7: fast enough for mails, and simple)
    bind $w.text <<Modified>> [list compose::modified $w]
}

# "From" shows the accounts like this
proc compose::account_labels {} {
    set result {}
    foreach id [accounts::ids] {
        set name [accounts::get $id sender_name]
        set address [accounts::get $id address]
        lappend result [expr {$name eq "" ? $address : "$name <$address>"}]
    }
    return $result
}

# Title of the window: the subject, or "New message"
proc compose::title {w} {
    variable data
    set subject [string trim $data($w,subject)]
    wm title $w [expr {$subject eq "" ? [mc "New message"] : $subject}]
}

proc compose::title_trace {w args} {
    if {[winfo exists $w]} {
        title $w
    }
}

# Show or hide the line "Bcc"
proc compose::toggle_bcc {w} {
    variable data
    set data($w,show_bcc) [expr {!$data($w,show_bcc)}]
    if {$data($w,show_bcc)} {
        # One at a time: "grid <widget>" puts it back where it was before
        # "grid remove"; two at once would start a new row
        grid $w.h.lbcc
        grid $w.h.bcc
        focus $w.h.bcc
    } else {
        grid remove $w.h.lbcc $w.h.bcc
    }
}

# --- Signature ------------------------------------------------------------------------------

# Insert the signature of the account at an index ("end" or a position).
# Separator "-- " plus newline, built as a string, never as {…}: the
# space at the end must stay (DESIGN.md section 7).
proc compose::insert_signature {w index} {
    variable data
    set t $w.text
    set signature [string trimright [accounts::signature $data($w,id)] \n]
    if {[$t compare $index == end]} {
        set index "end-1c"
    }
    $t mark set sigstart $index
    $t mark gravity sigstart left
    $t mark set sigend $index
    $t mark gravity sigend right
    if {$signature ne ""} {
        # Always an empty line, the separator, the signature
        $t insert $index "\n-- \n$signature"
    }
    # From now on typing next to the signature stays outside of it:
    # text typed at sigstart goes before it, text at sigend after it
    $t mark gravity sigstart right
    $t mark gravity sigend left
}

# A draft already contains its signature: put the marks around it, so
# that a change of the account replaces it. Only the exact signature of
# the account counts; a "-- " in forwarded text must never be replaced.
proc compose::adopt_signature {w text} {
    variable data
    set t $w.text
    set signature [string trimright [accounts::signature $data($w,id)] \n]
    set block "\n-- \n$signature"        ;# built as a string, the space must stay
    set start -1
    if {$signature ne ""} {
        set start [string last $block $text]
    }
    if {$start < 0} {
        # No known signature: empty range at the end, nothing is added
        $t mark set sigstart "end-1c"
        $t mark set sigend "end-1c"
    } else {
        set end [expr {$start + [string length $block]}]
        $t mark set sigstart "1.0 + $start chars"
        $t mark set sigend "1.0 + $end chars"
        # Text below the signature: a reply written above the quote
        set data($w,above) [expr {[string trim [string range $text $end end]] ne ""}]
    }
    $t mark gravity sigstart right
    $t mark gravity sigend left
}

# Another account in "From": replace the signature (DESIGN.md section 8)
proc compose::account_changed {w} {
    variable data
    set index [$w.h.from current]
    set data($w,id) [lindex [accounts::ids] $index]
    set t $w.text
    set start [$t index sigstart]
    $t delete sigstart sigend
    insert_signature $w $start
    recolour $w
}

# --- Colours ----------------------------------------------------------------------------------

proc compose::modified {w} {
    if {![winfo exists $w.text] || ![$w.text edit modified]} {
        return
    }
    recolour $w
    # Reset the flag, otherwise <<Modified>> does not come again; the
    # window remembers that something changed
    variable data
    set data($w,changed) 1
    $w.text edit modified 0
}

# Colour quotes and signature like in the card view (DESIGN.md section 7)
proc compose::recolour {w} {
    variable data
    set t $w.text
    foreach tag {q1 q2 q3 q4 sig} {
        $t tag remove $tag 1.0 end
    }
    set last_sig [lindex [split [$t index sigend] .] 0]   ;# last line of the signature
    set number 0
    foreach entry [message::lines [$t get 1.0 end-1c]] {
        incr number
        lassign $entry kind level line
        # Reply above the quote: the quote below the signature keeps its colours
        if {$data($w,above) && $kind eq "sig" && $number > $last_sig} {
            lassign [lindex [message::lines $line] 0] kind level line
        }
        switch $kind {
            quote   { set tag q[expr {($level - 1) % 4 + 1}] }
            sig     { set tag sig }
            default { continue }
        }
        $t tag add $tag $number.0 "$number.0 lineend"
    }
}

# Colours of the tags; for all open windows after a switch of the mode
proc compose::colours {w} {
    foreach tag {q1 q2 q3 q4 sig} {
        $w.text tag configure $tag -foreground [theme::color $tag]
    }
}

proc compose::colours_all {} {
    foreach w [winfo children .] {
        if {[string match .compose* $w]} {
            colours $w
            $w configure -background [theme::color bg]
        }
    }
}
theme::on_change compose::colours_all

# --- Attachments -------------------------------------------------------------------------------

proc compose::add_attachment {w} {
    variable data
    variable last_dir
    set files [tk_getOpenFile -parent $w -multiple 1 -title [mc "Attach files"] \
        -initialdir $last_dir]
    foreach file $files {
        if {$file ni $data($w,attachments)} {
            lappend data($w,attachments) $file
        }
        set last_dir [file dirname $file]
    }
    show_attachments $w
}

proc compose::remove_attachment {w file} {
    variable data
    set i [lsearch -exact $data($w,attachments) $file]
    if {$i >= 0} {
        set data($w,attachments) [lreplace $data($w,attachments) $i $i]
    }
    show_attachments $w
}

# The row of attachments: name, size, button to remove
proc compose::show_attachments {w} {
    variable data
    set f $w.h.att
    foreach child [winfo children $f] {
        destroy $child
    }
    if {[llength $data($w,attachments)] == 0} {
        grid remove $f
        return
    }
    set i 0
    foreach file $data($w,attachments) {
        incr i
        set size [expr {[file exists $file] ? [cardview::size [file size $file]] : "?"}]
        ttk::label $f.l$i -image img::attach -compound left \
            -text " [file tail $file] · $size"
        ttk::button $f.x$i -text "×" -style Toolbutton -width 2 \
            -command [list compose::remove_attachment $w $file]
        tooltip::add $f.x$i [mc "Remove attachment"]
        pack $f.l$i $f.x$i -side left -padx {0 2}
    }
    grid $f
}

# --- Values, closing ----------------------------------------------------------------------------

# The values of the window for outgoing::build
proc compose::fields {w} {
    variable data
    set fields [dict create id $data($w,id) \
        body [$w.text get 1.0 end-1c] attachments $data($w,attachments)]
    foreach key {to cc bcc subject in_reply_to references} {
        dict set fields $key $data($w,$key)
    }
    if {!$data($w,show_bcc)} {
        dict set fields bcc ""           ;# hidden Bcc is not sent
    }
    return $fields
}

# Names of all attachments that could start a program, whether they
# were forwarded or added by hand (DESIGN.md section 8)
proc compose::risky_attachments {w} {
    variable data
    set result {}
    foreach file $data($w,attachments) {
        if {[attach::is_risky_file $file]} {
            lappend result [file tail $file]
        }
    }
    return $result
}

# Button "Save draft": replaces the draft of this window. On a problem
# the window stays as it is, so nothing is lost. Returns 1 if saved.
proc compose::save_draft {w} {
    variable data
    if {[catch {drafts::store [fields $w] $data($w,draft)} result]} {
        tk_messageBox -parent $w -icon error -title [mc "Save draft"] \
            -message [mc "The draft could not be saved."] -detail $result
        return 0
    }
    set data($w,draft) $result
    set data($w,changed) 0
    drafts::refresh $data($w,id)
    mainwindow::status [mc "The draft was saved."]
    return 1
}

# The open window that has this draft, or ""
proc compose::window_of_draft {reference} {
    variable data
    foreach key [array names data *,draft] {
        if {$data($key) eq $reference} {
            return [string range $key 0 end-6]   ;# without ",draft"
        }
    }
    return ""
}

# The reference of the draft of this window ("" = none)
proc compose::draft {w} {
    variable data
    return $data($w,draft)
}

# Close the window; if something was written, ask first
proc compose::close_window {w} {
    variable data
    set changed [expr {[info exists data($w,changed)] && $data($w,changed)}]
    if {$changed || [string trim "$data($w,to)$data($w,subject)"] ne ""} {
        set reply [tk_messageBox -parent $w -icon question -type yesno -default no \
            -title [mc "Close"] -message [mc "Discard this message?"]]
        if {$reply ne "yes"} {
            return
        }
    }
    discard $w
}

# Close the window without asking (after sending)
proc compose::discard {w} {
    variable data
    trace remove variable ::compose::data($w,subject) write [list compose::title_trace $w]
    # Copies of forwarded attachments are no longer needed. The mail
    # was built before sending, so this is safe even while msmtp runs.
    if {$data($w,temp_folder) ne ""} {
        catch {file delete -force $data($w,temp_folder)}
    }
    destroy $w
    array unset data $w,*
}
