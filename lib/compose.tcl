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
    variable autosave_ms 60000           ;# automatic save: every minute
    variable timer ""                    ;# "after" id of the next automatic save
    variable answer ""                   ;# button pressed in the closing dialog (one at a time)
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
    # Sender address: one of the account, given by a reply, forward or
    # draft; otherwise the main address (DESIGN.md, section 8)
    set data($w,from) [accounts::get $id address]
    if {[dict exists $fields from]} {
        foreach own [accounts::addresses $id] {
            if {[string equal -nocase [dict get $fields from] $own]} {
                set data($w,from) $own
            }
        }
    }
    # Attachments given by "Forward", and their temporary folder
    set data($w,attachments) [expr {[dict exists $fields attachments]
        ? [dict get $fields attachments] : {}}]
    set data($w,temp_folder) [expr {[dict exists $fields temp_folder]
        ? [dict get $fields temp_folder] : ""}]
    set data($w,size_ok) 0     ;# total size the user has already agreed to
    set data($w,show_bcc) [expr {$data($w,bcc) ne ""}]
    set data($w,draft) ""      ;# reference of the saved draft (lib/drafts.tcl)
    set data($w,auto) 0        ;# 1 = this draft comes from the automatic save
    set data($w,original) ""   ;# {reference bytes}: the draft before that save
    # Building a mail lets the window react to clicks. Two saves at the
    # same time would leave two drafts, so the second one has to wait.
    set data($w,saving) 0      ;# 1 = a draft is being saved right now
    set data($w,next) ""       ;# command to run after that, see run_next
    set data($w,saving_template) 0    ;# the same for "Save as template"
    set data($w,editing) ""    ;# temporary file while the external editor runs
    set data($w,follow_sig) 0  ;# 1 = find the signature again after every change
    set data($w,sign) 0        ;# 1 = sign with GnuPG when sending
    # 1 = encrypt: then no drafts are saved. A reply to or forward of an
    # encrypted mail starts with 1, and contains text that was encrypted.
    set data($w,encrypt) [expr {[dict exists $fields encrypt] && [dict get $fields encrypt]}]
    set data($w,from_encrypted) $data($w,encrypt)

    toolbar $w
    header $w
    editor $w
    title $w
    sign_default $w
    # A draft remembers "Sign"; without a key the switch stays off
    if {[dict exists $fields sign] && [accounts::get $id gpg_key] ne ""} {
        set data($w,sign) [dict get $fields sign]
    }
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
    } elseif {[dict exists $fields draft] || [dict exists $fields own_signature]} {
        # A saved draft, or a template with its own signature:
        # the signature is already in the text
        if {[dict exists $fields draft]} {
            set data($w,draft) [dict get $fields draft]
        }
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
    # Ctrl+Z must not take back what the window was opened with
    $w.text edit reset
    $w.text edit modified 0
    $w.text mark set insert $cursor
    $w.text see insert
    # The cursor in "To" when it is empty, otherwise in the text
    focus [expr {$data($w,to) eq "" ? "$w.h.to" : "$w.text"}]
    # What the window holds now counts as "nothing changed yet"
    set data($w,saved) [fields $w]
    start_timer
    return $w
}

# --- Parts of the window -----------------------------------------------------------------

# Toolbar: Send, Attach, Save draft, Save as template (DESIGN.md section 8)
proc compose::toolbar {w} {
    ttk::frame $w.tb -style Toolbar.TFrame -padding {8 5}
    ttk::button $w.tb.send -text [mc "Send"] -image img::sent -compound left \
        -style Toolbutton -command [list send::start $w]
    ttk::button $w.tb.attach -text [mc "Attach"] -image img::attach -compound left \
        -style Toolbutton -command [list compose::add_attachment $w]
    ttk::button $w.tb.draft -text [mc "Save draft"] -image img::drafts -compound left \
        -style Toolbutton -command [list compose::save_draft $w]
    ttk::button $w.tb.template -text [mc "Save as template"] -image img::templates \
        -compound left -style Toolbutton -command [list compose::save_template $w]
    # The three buttons on the right show only their icon, so that the
    # toolbar fits the window; the name is in the tooltip (DESIGN.md section 8)
    # External editor: only if a command is set
    ttk::button $w.tb.external -text [mc "External editor"] -image img::compose \
        -compound image -style Toolbutton -command [list exteditor::edit $w]
    tooltip::add $w.tb.external [mc "Edit in external editor"]
    # Sign: a toggle, only with gpg (DESIGN.md section 8)
    ttk::checkbutton $w.tb.sign -text [mc "Sign"] -image img::signed -compound image \
        -style Toolbutton -variable ::compose::data($w,sign)
    # Encrypt: a toggle as well; the rightmost of the two
    ttk::checkbutton $w.tb.encrypt -text [mc "Encrypt"] -image img::encrypted -compound image \
        -style Toolbutton -variable ::compose::data($w,encrypt) \
        -command [list compose::encrypt_changed $w]
    # The tooltips of Sign and Encrypt are set in compose::sign_default
    if {[syscheck::have gpg]} {
        pack $w.tb.encrypt -side right -padx {4 0}
        pack $w.tb.sign -side right -padx {8 0}
    }
    pack $w.tb.send $w.tb.attach $w.tb.draft -side left -padx {0 8}
    show_template_button $w
    show_external_button $w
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

    # From: every address of every account as "Name <address>"
    ttk::label $h.lfrom -text [mc "From:"]
    ttk::combobox $h.from -state readonly -values [sender_labels]
    $h.from current [lsearch -exact [senders] [list $data($w,id) $data($w,from)]]
    bind $h.from <<ComboboxSelected>> [list compose::account_changed $w]
    grid $h.lfrom $h.from - -sticky ew -pady 2

    ttk::label $h.lto -text [mc "To:"]
    ttk::entry $h.to -textvariable ::compose::data($w,to)
    completion::attach $h.to             ;# Tab completes addresses
    editmenu::attach $h.to               ;# right click on marked text
    grid $h.lto $h.to - -sticky ew -pady 2

    # Cc, with a button on the right to show Bcc
    ttk::label $h.lcc -text [mc "Cc:"]
    ttk::entry $h.cc -textvariable ::compose::data($w,cc)
    completion::attach $h.cc
    editmenu::attach $h.cc
    ttk::button $h.showbcc -text [mc "Bcc"] -style Toolbutton \
        -command [list compose::toggle_bcc $w]
    tooltip::add $h.showbcc [mc "Show or hide blind copy"]
    grid $h.lcc $h.cc $h.showbcc -sticky ew -pady 2

    # Bcc: normally hidden (DESIGN.md section 8)
    ttk::label $h.lbcc -text [mc "Bcc:"]
    ttk::entry $h.bcc -textvariable ::compose::data($w,bcc)
    completion::attach $h.bcc
    editmenu::attach $h.bcc
    grid $h.lbcc $h.bcc - -sticky ew -pady 2

    ttk::label $h.lsubject -text [mc "Subject:"]
    ttk::entry $h.subject -textvariable ::compose::data($w,subject)
    editmenu::attach $h.subject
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
    editmenu::attach $w.text             ;# right click on marked text
}

# All choices of "From", as pairs {id address}: for every account its
# main address, then its other addresses
proc compose::senders {} {
    set result {}
    foreach id [accounts::ids] {
        foreach address [accounts::addresses $id] {
            lappend result [list $id $address]
        }
    }
    return $result
}

# "From" shows the choices like this: "Name <address>"
proc compose::sender_labels {} {
    set result {}
    foreach pair [senders] {
        lassign $pair id address
        set name [accounts::get $id sender_name]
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
    set signature [accounts::signature_text $data($w,id)]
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
    set data($w,above) 0
    set place [accounts::find_signature $data($w,id) $text]
    if {$place eq ""} {
        # No known signature: empty range at the end, nothing is added
        $t mark set sigstart "end-1c"
        $t mark set sigend "end-1c"
    } else {
        lassign $place start last
        set end [expr {$last + 1}]       ;# behind the last character
        $t mark set sigstart "1.0 + $start chars"
        $t mark set sigend "1.0 + $end chars"
        # Text below the signature: a reply written above the quote
        set data($w,above) [expr {[string trim [string range $text $end end]] ne ""}]
    }
    $t mark gravity sigstart right
    $t mark gravity sigend left
}

# Another choice in "From". Only another account replaces the signature
# (DESIGN.md section 8); another address of the same account changes
# nothing but the From line.
proc compose::account_changed {w} {
    variable data
    lassign [lindex [senders] [$w.h.from current]] id address
    set data($w,from) $address
    if {$id eq $data($w,id)} {
        return
    }
    set data($w,id) $id
    set t $w.text
    set start [$t index sigstart]
    $t delete sigstart sigend
    insert_signature $w $start
    recolour $w
    show_template_button $w
    sign_default $w
}

# The toggle "Sign" as set for the account: only with a key, and switched
# on if the account signs by default
proc compose::sign_default {w} {
    variable data
    set id $data($w,id)
    if {[accounts::get $id gpg_key] eq ""} {
        set data($w,sign) 0
        $w.tb.sign state disabled
        tooltip::add $w.tb.sign [mc "This account has no GnuPG key. You can choose one under Accounts -> Edit accounts."]
        tooltip::add $w.tb.encrypt [mc "This account has no GnuPG key. You can choose one under Accounts -> Edit accounts."]
        # Never switched off silently: sending then says what is missing
        if {!$data($w,encrypt)} {
            $w.tb.encrypt state disabled
        }
    } else {
        set data($w,sign) [expr {[accounts::get $id gpg_sign] eq "1"}]
        $w.tb.sign state !disabled
        $w.tb.encrypt state !disabled
        tooltip::add $w.tb.sign [mc "Sign this mail with GnuPG"]
        tooltip::add $w.tb.encrypt [mc "Encrypt this mail with GnuPG. It is then not saved as a draft."]
    }
}

# 1 if this mail is to be encrypted when it is sent
proc compose::wants_encrypting {w} {
    variable data
    return [expr {[syscheck::have gpg] && $data($w,encrypt)}]
}

# The toggle "Encrypt" changed. From now on nothing is saved as a draft. A
# draft that is there already is not encrypted: offer to delete it.
proc compose::encrypt_changed {w} {
    variable data
    if {!$data($w,encrypt)} {
        # This text came from an encrypted mail: only on purpose without
        if {$data($w,from_encrypted)} {
            # Still on while the question is open: the automatic save must
            # not write a draft in this time
            set data($w,encrypt) 1
            set reply [tk_messageBox -parent $w -icon warning -type yesno -default no \
                -title [mc "Encrypt"] \
                -message [mc "This text comes from an encrypted mail. Really send it without encryption? It can then also be saved as a draft on the server."]]
            if {$reply ne "yes"} {
                return
            }
            set data($w,encrypt) 0
            set data($w,from_encrypted) 0
        }
        # Without a key the toggle can only be switched off, not on again
        lock_without_key $w
        return
    }
    if {$data($w,draft) eq ""} {
        return
    }
    set reply [tk_messageBox -parent $w -icon question -type yesno -default yes \
        -title [mc "Encrypt"] \
        -message [mc "A draft of this mail is already saved without encryption and may be on the server. Delete it?"]]
    if {$reply eq "yes"} {
        drafts::remove $data($w,draft)
        set data($w,draft) ""
        set data($w,auto) 0
        set data($w,original) ""
        # The text is now only in this window: closing it must ask
        set data($w,saved) ""
    }
}

# Without a key in the account there is nothing to sign with, and "Encrypt"
# stays off once it was switched off
proc compose::lock_without_key {w} {
    variable data
    if {[accounts::get $data($w,id) gpg_key] ne ""} {
        return
    }
    $w.tb.sign state disabled
    if {!$data($w,encrypt)} {
        $w.tb.encrypt state disabled
    }
}

# 1 if the text may be saved without encryption right now. Asked again
# when the mail is built: that takes a moment, and in this time the window
# may be closed, "Encrypt" switched on or "Send" clicked.
proc compose::may_save {w} {
    variable data
    return [expr {[winfo exists $w] && !$data($w,encrypt)
        && ![$w.tb.send instate disabled]}]
}

# 1 if this mail is to be signed when it is sent
proc compose::wants_signing {w} {
    variable data
    return [expr {[syscheck::have gpg] && $data($w,sign)
        && [accounts::get $data($w,id) gpg_key] ne ""}]
}

# The button "External editor": only if a command is set
proc compose::show_external_button {w} {
    if {[exteditor::configured]} {
        pack $w.tb.external -side right
    } else {
        pack forget $w.tb.external
    }
}

# The preferences were saved: all open windows follow
proc compose::external_changed {} {
    foreach w [windows] {
        show_external_button $w
    }
}

# --- While the external editor runs (lib/exteditor.tcl) -----------------------------------

# 1 if this window is waiting for this temporary file
proc compose::is_editing {w file} {
    variable data
    return [expr {[info exists data($w,editing)] && $data($w,editing) eq $file}]
}

# Lock text, account and buttons, so that no second version can arise
proc compose::lock_for_editor {w file} {
    variable data
    set data($w,editing) $file
    editfind::hide $w
    set_locked $w 1
    ttk::label $w.editing -style Muted.TLabel -padding {12 6} \
        -text [mc "This text is open in the external editor. Close the editor to continue here."]
    pack $w.editing -fill x -before $w.f
}

proc compose::unlock_after_editor {w} {
    variable data
    set data($w,editing) ""
    set_locked $w 0
    destroy $w.editing
    focus $w.text
}

proc compose::set_locked {w on} {
    set state [expr {$on ? "disabled" : "!disabled"}]
    # Encrypt as well: the text is in a plain file while the editor runs
    foreach b [list $w.tb.send $w.tb.attach $w.tb.draft $w.tb.template $w.tb.external \
            $w.tb.encrypt $w.h.from] {
        $b state $state
    }
    if {!$on} {
        lock_without_key $w
    }
    $w.text configure -state [expr {$on ? "disabled" : "normal"}]
}

# While the mail is being sent: nothing can be typed or removed. It would
# not be in the mail any more, and be lost when the window closes.
proc compose::lock_fields {w on} {
    set state [expr {$on ? "disabled" : "!disabled"}]
    foreach field [list $w.h.to $w.h.cc $w.h.bcc $w.h.subject $w.h.showbcc] {
        $field state $state
    }
    # Attachments: the buttons to remove them
    foreach child [winfo children $w.h.att] {
        $child state $state
    }
    $w.text configure -state [expr {$on ? "disabled" : "normal"}]
}

# Replace the text with the one from the editor, as one step for Ctrl+Z
proc compose::take_editor_text {w text} {
    variable data
    set t $w.text
    $t configure -autoseparators 0
    $t edit separator
    $t delete 1.0 end
    $t insert 1.0 $text
    $t edit separator
    $t configure -autoseparators 1
    # Replacing everything moves the signature marks: from now on they
    # are looked up again after every change, also after Ctrl+Z
    set data($w,follow_sig) 1
    adopt_signature $w $text
    recolour $w
    $t mark set insert 1.0
    $t see insert
}

# The button "Save as template": only if the account in "From" has a
# templates folder (DESIGN.md section 23)
proc compose::show_template_button {w} {
    variable data
    if {[templates::has_folder $data($w,id)]} {
        pack $w.tb.template -side left -padx {0 8} -after $w.tb.draft
    } else {
        pack forget $w.tb.template
    }
}

# --- Colours ----------------------------------------------------------------------------------

proc compose::modified {w} {
    if {![winfo exists $w.text] || ![$w.text edit modified]} {
        return
    }
    variable data
    if {$data($w,follow_sig)} {
        adopt_signature $w [$w.text get 1.0 end-1c]
    }
    recolour $w
    # Reset the flag, otherwise <<Modified>> does not come again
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
    # The marked match of find and replace, above the colours of the text
    $w.text tag configure found -background [theme::color selbg] \
        -foreground [theme::color selfg]
    $w.text tag raise found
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
    # First collect the new list: on "no" nothing of this choice is added
    set new_list $data($w,attachments)
    foreach file $files {
        if {$file ni $new_list} {
            lappend new_list $file
        }
        set last_dir [file dirname $file]
    }
    if {![size_confirmed $w $new_list [mc "Attach files"] \
        [mc "The attachments are larger than %d MB. Attach them anyway?" [attach::limit_mb]]]} {
        return
    }
    set data($w,attachments) $new_list
    show_attachments $w
}

# Ask if the files together are above the limit from the preferences.
# A size the user has agreed to is not asked for again. Returns 1 if it
# may go on. The default answer is "no" (DESIGN.md, section 8).
proc compose::size_confirmed {w files title question} {
    variable data
    set total [attach::total_size $files]
    if {![attach::over_limit $total] || $total <= $data($w,size_ok)} {
        return 1
    }
    set reply [tk_messageBox -parent $w -icon warning -type yesno -default no \
        -title $title -message $question \
        -detail [mc "All attachments together: up to %d MB" [attach::rounded_mb $total]]]
    if {$reply ne "yes"} {
        return 0
    }
    set data($w,size_ok) $total          ;# remember, so sending does not ask again
    return 1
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
            -text " [attach::file_name $file] · $size"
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
    set fields [dict create id $data($w,id) from $data($w,from) \
        body [$w.text get 1.0 end-1c] attachments $data($w,attachments)]
    foreach key {to cc bcc subject in_reply_to references} {
        dict set fields $key $data($w,$key)
    }
    if {!$data($w,show_bcc)} {
        dict set fields bcc ""           ;# hidden Bcc is not sent
    }
    # "Sign", for a draft (drafts::remember_sign). Not without a key: then
    # the switch is off because it has to be, not because the user wants it
    if {[accounts::get $data($w,id) gpg_key] ne ""} {
        dict set fields sign [expr {$data($w,sign) ? 1 : 0}]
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
            lappend result [attach::file_name $file]
        }
    }
    return $result
}

# Button "Save draft": replaces the draft of this window. On a problem
# the window stays as it is, so nothing is lost. Returns 1 if saved.
proc compose::save_draft {w} {
    variable data
    if {$data($w,saving)} {
        # Again when that is finished: the text may have changed meanwhile
        set data($w,next) save_if_needed
        return 0
    }
    set ok [save_draft_now $w]
    run_next $w
    return $ok
}

# After a draft was saved: do what was clicked in the meantime
proc compose::run_next {w} {
    variable data
    if {![winfo exists $w] || $data($w,next) eq ""} {
        return
    }
    after idle [list compose::$data($w,next) $w]
    set data($w,next) ""
}

# Save on purpose, unless exactly this text has been saved on purpose
proc compose::save_if_needed {w} {
    variable data
    if {[winfo exists $w] && ([is_changed $w] || $data($w,auto))} {
        save_draft $w
    }
}

# "Save as draft" in the question when closing
proc compose::save_and_close {w} {
    if {[winfo exists $w] && [save_draft $w]} {
        discard $w
    }
}

# Give the fields to drafts::store and note that it is at work
proc compose::store_draft {w fields sync} {
    variable data
    set data($w,saving) 1
    set code [catch {drafts::store $fields $data($w,draft) $sync \
        [list compose::may_save $w]} result]
    # The window may be closed by now
    if {[winfo exists $w]} {
        set data($w,saving) 0
    }
    return -code $code $result
}

# The work of save_draft
proc compose::save_draft_now {w} {
    variable data
    if {$data($w,encrypt)} {
        tk_messageBox -parent $w -icon info -title [mc "Save draft"] \
            -message [mc "This mail is to be encrypted, so it is not saved as a draft. Otherwise its text would be on the server without encryption."]
        return 0
    }
    set now [fields $w]
    if {[catch {store_draft $w $now 1} result]} {
        tk_messageBox -parent $w -icon error -title [mc "Save draft"] \
            -message [mc "The draft could not be saved."] -detail $result
        return 0
    }
    if {$result eq ""} {
        # Not saved. If "Encrypt" is on now, say why
        if {[winfo exists $w] && $data($w,encrypt)} {
            save_draft $w
        }
        return 0
    }
    draft_stored $w $result $now
    drafts::refresh $data($w,id) [lindex $result 1]
    mainwindow::status [mc "The draft was saved."]
    return 1
}

# The window's draft is now <reference>, saved on purpose with the values
# <fields>. Also called by send.tcl when sending failed.
proc compose::draft_stored {w reference fields} {
    variable data
    set data($w,draft) $reference
    set data($w,saved) $fields
    # Saved on purpose: this is now the version that counts
    set data($w,auto) 0
    set data($w,original) ""
}

# Button "Save as template": a copy of the content. The window stays
# open and its draft and unsaved changes stay as they are (section 23).
proc compose::save_template {w} {
    variable data
    if {$data($w,encrypt)} {
        tk_messageBox -parent $w -icon info -title [mc "Save as template"] \
            -message [mc "This mail is to be encrypted, so it is not saved as a template. Otherwise its text would be on the server without encryption."]
        return
    }
    if {$data($w,saving_template)} {
        return                           ;# second click of a double click
    }
    set data($w,saving_template) 1
    set failed [catch {templates::store [fields $w] [list compose::may_save $w]} result]
    if {[winfo exists $w]} {
        set data($w,saving_template) 0
    }
    if {$failed} {
        tk_messageBox -parent $w -icon error -title [mc "Save as template"] \
            -message [mc "The template could not be saved."] -detail $result
        return
    }
    if {$result eq ""} {
        # Not saved. If "Encrypt" is on now, say why
        if {[winfo exists $w] && $data($w,encrypt)} {
            save_template $w
        }
        return
    }
    drafts::refresh $data($w,id) $result
    mainwindow::status [mc "The template was saved."]
}

# --- Automatic save (DESIGN.md section 8) ------------------------------------------------

# All open compose windows
proc compose::windows {} {
    variable data
    set result {}
    foreach key [array names data *,id] {
        lappend result [string range $key 0 end-3]   ;# without ",id"
    }
    return [lsort -dictionary $result]
}

# 1 if the window holds something that is not in its draft yet
proc compose::is_changed {w} {
    variable data
    return [expr {[fields $w] ne $data($w,saved)}]
}

# Start the timer, if it is not running
proc compose::start_timer {} {
    variable timer
    variable autosave_ms
    if {$timer eq ""} {
        set timer [after $autosave_ms compose::autosave_all]
    }
}

# Every minute: save all changed windows. Without open windows the timer
# stops; the next window starts it again.
proc compose::autosave_all {} {
    variable timer
    set timer ""
    foreach w [windows] {
        # An error in one window must not end the automatic save for all
        if {[catch {autosave $w} err]} {
            mainwindow::status [mc "The draft could not be saved automatically: %s" $err] error
        }
    }
    if {[llength [windows]] > 0} {
        start_timer
    }
}

# Save one window locally, if something changed and it is not being sent.
# The draft saved on purpose is kept in memory, so that "Discard" can
# bring it back. A problem is only shown in the status line: a dialog
# every minute would interrupt the writing.
proc compose::autosave {w} {
    variable data
    # A mail to be encrypted is never saved (DESIGN.md, section 8)
    if {![may_save $w] || $data($w,saving) || ![is_changed $w]} {
        return
    }
    autosave_now $w
    run_next $w
}

# The work of autosave
proc compose::autosave_now {w} {
    variable data
    set now [fields $w]
    set keep ""
    if {$data($w,draft) ne "" && !$data($w,auto)} {
        set keep [list $data($w,draft) [drafts::read_file $data($w,draft)]]
    }
    if {[catch {store_draft $w $now 0} result]} {
        mainwindow::status [mc "The draft could not be saved automatically: %s" $result] error
        return
    }
    if {$result eq ""} {
        return                           ;# not allowed any more, see may_save
    }
    if {$keep ne "" && [lindex $keep 1] ne ""} {
        set data($w,original) $keep
    }
    set data($w,draft) $result
    set data($w,saved) $now
    set data($w,auto) 1
    drafts::refresh $data($w,id) [lindex $result 1] 0
    mainwindow::status [mc "The draft was saved automatically."]
}

# "Discard": remove the automatic save, bring back the draft before it
proc compose::revert_auto {w} {
    variable data
    if {!$data($w,auto)} {
        return
    }
    # First restore, then delete: at no moment is the text gone
    if {$data($w,original) ne ""} {
        lassign $data($w,original) reference bytes
        drafts::restore $reference $bytes $data($w,draft)
    }
    drafts::remove $data($w,draft)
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

# Close the window; with unsaved content ask first (DESIGN.md section 8).
# Returns 1 if the window was closed, 0 if it stays open.
proc compose::close_window {w} {
    variable data
    # The question is already open (Ctrl+Q again, or the window's X), also
    # in another window: two at once would share one answer, and "Discard"
    # in one of them would throw away the text of the other
    foreach other [windows] {
        if {[winfo exists $other.ask]} {
            raise $other.ask
            focus $other.ask.f.save
            return 0
        }
    }
    # The external editor is still open: what is written there would be
    # lost. On "yes" the window goes on as if the editor had not been used.
    if {$data($w,editing) ne ""} {
        set reply [tk_messageBox -parent $w -icon warning -type yesno -default no \
            -title [mc "Close"] \
            -message [mc "This text is still open in the external editor. Close this window anyway? Changes in the editor are then lost."]]
        if {$reply ne "yes"} {
            return 0
        }
        unlock_after_editor $w
    }
    # While it is being sent: drafts stay untouched, send.tcl removes
    # the draft after success, and a failed mail keeps its draft
    if {[$w.tb.send instate disabled]} {
        set reply [tk_messageBox -parent $w -icon question -type yesno -default no \
            -title [mc "Close"] -message [mc "Discard this message?"]]
        if {$reply ne "yes"} {
            return 0
        }
        discard $w
        return 1
    }
    # Nothing new, and no automatic save waiting for a decision
    if {![is_changed $w] && !$data($w,auto)} {
        discard $w
        return 1
    }
    # To be encrypted: there is no draft to keep it in
    if {$data($w,encrypt)} {
        set reply [tk_messageBox -parent $w -icon warning -type yesno -default no \
            -title [mc "Close"] \
            -message [mc "This mail is to be encrypted and is not saved as a draft. Close it and lose the text?"]]
        if {$reply ne "yes"} {
            focus $w.text
            return 0
        }
        revert_auto $w
        discard $w
        return 1
    }
    switch [ask_close $w] {
        save {
            if {$data($w,saving)} {
                # The automatic save is at work: close after that
                set data($w,next) save_and_close
                return 0
            }
            if {![save_draft $w]} {
                return 0                 ;# could not be saved: stays open
            }
            discard $w
            return 1
        }
        discard {
            revert_auto $w
            discard $w
            return 1
        }
    }
    focus $w.text                        ;# "Cancel": go on writing
    return 0
}

# Dialog when closing. Returns save, discard or cancel.
proc compose::ask_close {w} {
    variable answer
    set answer ""
    set d $w.ask
    toplevel $d -background [theme::color bg]
    wm withdraw $d
    wm title $d [mc "Close"]
    wm transient $d $w
    wm protocol $d WM_DELETE_WINDOW {set ::compose::answer cancel}
    ttk::frame $d.f -padding 14
    pack $d.f -fill both -expand 1
    ttk::label $d.f.l -text [mc "Do you want to keep this message as a draft?"]
    ttk::button $d.f.save -text [mc "Save as draft"] \
        -command {set ::compose::answer save}
    ttk::button $d.f.discard -text [mc "Discard"] \
        -command {set ::compose::answer discard}
    ttk::button $d.f.cancel -text [mc "Cancel"] \
        -command {set ::compose::answer cancel}
    grid $d.f.l - - -sticky w -pady {0 12}
    grid $d.f.save $d.f.discard $d.f.cancel -padx 3
    # Enter presses the button that has the focus; the first one at the start
    bind $d <Return> {catch {[focus] invoke}}
    bind $d <Escape> {set ::compose::answer cancel}
    ::tk::PlaceWindow $d widget $w
    tkwait visibility $d
    focus $d.f.save
    grab $d
    # Wait here until a button sets the answer
    vwait ::compose::answer
    set result $answer
    grab release $d
    destroy $d
    return $result
}

# Quit the program: every window is closed like by hand. Returns 0 if the
# user chose "Cancel" in one of them: then KielMail keeps running.
proc compose::close_all {} {
    foreach w [windows] {
        if {![winfo exists $w]} {
            continue
        }
        wm deiconify $w
        raise $w
        if {![close_window $w]} {
            return 0
        }
    }
    return 1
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
    editfind::forget $w
}
