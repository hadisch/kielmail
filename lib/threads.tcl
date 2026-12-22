# KielMail - conversations of a folder (DESIGN.md, section 17)
#
# mblaze does the work:
#   mthread -r                      groups the mails into conversations,
#                                   own replies from the sent folder included
#   mscan -f ...                    one line per mail: depth, date, flags,
#                                   file, sender, subject
#   mpick                           mails with attachment, signature, encryption
#   mshow                           text of a mail for the preview
#
# Usage:
#   threads::load <id> <folder>     ;# list of conversations, newest first
#   threads::build ...              ;# the same from a list of files (search)
#   threads::preview <file>         ;# first line of text of a mail
#
# A conversation is a dict with the keys:
#   people   senders, each once, in the order of their first mail
#   count    number of mails (own replies included)
#   newest   time of the newest mail (seconds since 1970)
#   last     file of the newest mail (for the preview)
#   subject  subject of the first mail, without "Re:" and "Fwd:"
#   unread   1 if a mail is unread
#   flagged  1 if a mail has a star
#   attach / signed / encrypted   1 if a mail has an attachment, a
#            signature (PGP/MIME, S/MIME) or is encrypted
#   files    all files, oldest first
#   here     the files in the shown folder (actions only affect these)

namespace eval threads {}

proc threads::load {id folder} {
    set dir [folders::path $id $folder]
    set standard [folders::standard $id]
    set sent_folder [expr {[dict exists $standard sent] ? [dict get $standard sent] : ""}]

    # 1. All mails of the folder. mlist reads cur/ and new/; mthread
    #    itself would only read cur/ when given a folder.
    if {[catch {exec -ignorestderr mlist $dir} list] || $list eq ""} {
        return {}
    }

    # 2. Own replies: the mails of the sent folder are part of the input
    #    (not when it is the shown folder itself). Not with "mthread -S":
    #    mblaze 1.1 leaves out such a mail when it answers the first mail
    #    directly and has no answer yet (DESIGN.md, section 17).
    if {$sent_folder ne "" && $sent_folder ne $folder
            && ![catch {exec -ignorestderr mlist [folders::path $id $sent_folder]} sent]
            && $sent ne ""} {
        # The shown folder last: a mail to oneself is in both folders with
        # the same Message-ID, and mthread only keeps the last one it reads.
        # Otherwise such a mail would be missing in the inbox.
        set list $sent\n$list
    }
    return [build [list mthread -r] $list $dir [expr {$folder eq $sent_folder}] ""]
}

# Turn a list of mail files (one per line) into conversations, newest
# first. Used for a folder (threads::load) and for search results.
#   cmd       the mthread command
#   list      the mail files, one per line
#   dir       path of the shown folder; "" = search, no folder is shown
#   in_sent   1 when the sent folder itself is shown
#   keep_dirs only for search: paths of the folders whose mails actions
#             leave alone (sent, drafts, templates). "here" is then every
#             mail outside of them (DESIGN.md, section 20).
proc threads::build {cmd list dir in_sent keep_dirs} {
    if {[catch {exec -ignorestderr {*}$cmd << $list} threaded] || $threaded eq ""} {
        return {}
    }
    # A folder: only the conversations with a mail in it go on to mscan
    if {$dir ne ""} {
        set threaded [only_here $threaded $dir]
        if {$threaded eq ""} {
            return {}
        }
    }

    # 3. One line per mail. mscan cuts lines to the width of the terminal;
    #    without a terminal the width must be given with COLUMNS.
    #    Fields separated by tabs, the subject last (it may contain anything).
    set ::env(COLUMNS) 10000
    set failed [catch {
        exec -ignorestderr mscan -f "%i\t%19D\t%M\t%R\t%f\t%S" << $threaded
    } scanned]
    unset ::env(COLUMNS)
    if {$failed} {
        return {}
    }

    # 4. Collect the mails per conversation. A line with depth 0
    #    (no indent) starts a new conversation. That is also the line
    #    "\_ <Message-ID>" of a first mail that is not there (deleted, or
    #    only the replies are in this folder): its replies below it are a
    #    conversation of their own, not part of the one before.
    set threads {}
    set mails {}
    foreach line [split $scanned \n] {
        if {$line ne "" && [string index $line 0] ne " " && [llength $mails] > 0} {
            lappend threads $mails
            set mails {}
        }
        set fields [split $line \t]
        if {[llength $fields] < 6} {
            continue                     ;# also the line of a missing mail
        }
        lassign $fields indent date flags file from
        set subject [join [lrange $fields 5 end] \t]
        # mthread also prints Message-IDs of mails that are not there
        if {![file isfile $file]} {
            continue
        }
        # Date from mscan; without a readable "Date:" the time of the file
        if {[catch {clock scan [string trim $date] -format "%Y-%m-%d %H:%M:%S"} time]} {
            set time [file mtime $file]
        }
        # Folder of the mail: the file lies in <folder>/cur or <folder>/new
        set home [file dirname [file dirname $file]]
        set here [expr {$dir ne "" ? $home eq $dir : $home ni $keep_dirs}]
        lappend mails [dict create time $time file $file \
            flags [string trim $flags] from $from subject $subject here $here]
    }
    if {[llength $mails] > 0} {
        lappend threads $mails
    }

    # 5. Attachment, signature, encryption: from the Content-Type of the
    #    mail. Only the outer type is looked at (simple, nearly always right).
    set files {}
    foreach mails $threads {
        foreach mail $mails {
            lappend files [dict get $mail file]
        }
    }
    set kinds [dict create \
        attach    [pick $files multipart/mixed] \
        signed    [pick $files multipart/signed] \
        encrypted [pick $files multipart/encrypted]]

    # Senders that need a closer look than the text of mscan
    set checked [check_senders [concat {*}$threads]]

    # 6. One dict per conversation; only those with a mail in this folder
    set result {}
    foreach mails $threads {
        set conversation [summary $mails $in_sent $kinds $checked]
        # Search: a conversation that lies only in those folders
        # is acted on there (DESIGN.md, section 20)
        if {$dir eq "" && [llength [dict get $conversation here]] == 0} {
            dict set conversation here [dict get $conversation files]
        }
        if {[llength [dict get $conversation here]] > 0} {
            lappend result $conversation
        }
    }
    # Newest conversation first
    return [lsort -decreasing -command threads::compare $result]
}

# Keep only the conversations of the output of mthread that have a mail
# in the folder dir; the others hold only mails of the sent folder.
# A line without indent starts a conversation, deeper lines belong to it.
# A line is a file, or "<Message-ID>" of a mail that is not there.
proc threads::only_here {threaded dir} {
    set result {}
    set lines {}                         ;# lines of the current conversation
    set keep 0                           ;# 1 = it has a mail in dir
    foreach line [split $threaded \n] {
        if {[string index $line 0] ne " " && [llength $lines] > 0} {
            if {$keep} {
                lappend result {*}$lines
            }
            set lines {}
            set keep 0
        }
        lappend lines $line
        # The file lies in <folder>/cur or <folder>/new
        set file [string trimleft $line " "]
        if {[file dirname [file dirname $file]] eq $dir} {
            set keep 1
        }
    }
    if {$keep} {
        lappend result {*}$lines
    }
    return [join $result \n]
}

# The files whose Content-Type starts with the given type, e.g.
# "multipart/mixed". mpick reads the list of files on stdin and prints
# the matching ones. Returns a dict file -> 1 (quick to look up).
proc threads::pick {files type} {
    # Expression of mpick: header name and text in double quotes;
    # =~~ is a regular expression without regard to case
    set expression "\"content-type\" =~~ \"^$type\""
    set result {}
    if {[catch {exec -ignorestderr mpick -t $expression << [join $files \n]} found]} {
        return {}                        ;# also when no mail matches
    }
    foreach file [split $found \n] {
        dict set result $file 1
    }
    return $result
}

# Look closer at senders whose text from mscan could deceive:
#   "TO:..."  mscan writes this and the recipient for own mails, but a
#             stranger can have a name like "TO:Max"
#   with "@"  the address of a mail without a name, or an address that a
#             stranger wrote into the name
# Here the "From" line itself decides. Returns a dict file -> {own label}.
# One call of mhdr for all of them; -H prints "<file><tab><From line>".
proc threads::check_senders {mails} {
    set files {}
    foreach mail $mails {
        # \uff20 and \ufe6b look like "@", the others change the direction
        if {[regexp {^TO:|[@\uff20\ufe6b\u200e\u200f\u202a-\u202e\u2066-\u2069]} [dict get $mail from]]} {
            lappend files [dict get $mail file]
        }
    }
    if {[llength $files] == 0
            || [catch {exec -ignorestderr mhdr -H -h from << [join $files \n]} text]} {
        return {}
    }
    set result {}
    foreach line [split $text \n] {
        set tab [string first \t $line]
        set from [string range $line $tab+1 end]
        set own [accounts::is_own_address [message::sender_address $from]]
        # The name is only needed for strangers
        set label [expr {$own ? "" : [message::sender_label [message::senders $from]]}]
        dict set result [string range $line 0 $tab-1] [list $own $label]
    }
    return $result
}

# Sort helper: compare two conversations by their newest mail
proc threads::compare {a b} {
    return [expr {[dict get $a newest] - [dict get $b newest]}]
}

# Build the dict of one conversation from its mails (list of dicts).
# in_sent: 1 when the sent folder itself is shown; then the recipients of
# own mails are shown instead of "me". kinds: see step 5 in threads::load;
# checked: from check_senders.
proc threads::summary {mails in_sent kinds checked} {
    # The first mail (top of the tree) gives the subject
    set subject [dict get [lindex $mails 0] subject]
    # Everything else in the order of time
    set mails [lsort -command threads::compare_time $mails]
    set people {}
    set files {}
    set here {}
    set unread 0
    set flagged 0
    set marks [dict create attach 0 signed 0 encrypted 0]
    foreach mail $mails {
        set own 0
        set from [dict get $mail from]
        if {[dict exists $checked [dict get $mail file]]} {
            lassign [dict get $checked [dict get $mail file]] own label
            if {!$own && $label ne ""} {
                set from $label
            }
        }
        set name [person $from $own $in_sent]
        if {$name ni $people} {
            lappend people $name
        }
        lappend files [dict get $mail file]
        if {[dict get $mail here]} {
            lappend here [dict get $mail file]
        }
        # Maildir flags: S = seen, F = flagged (star)
        if {[string first S [dict get $mail flags]] < 0} {
            set unread 1
        }
        if {[string first F [dict get $mail flags]] >= 0} {
            set flagged 1
        }
        foreach kind {attach signed encrypted} {
            if {[dict exists $kinds $kind [dict get $mail file]]} {
                dict set marks $kind 1
            }
        }
    }
    set last [lindex $mails end]
    return [dict create people $people count [llength $mails] \
        newest [dict get $last time] last [dict get $last file] \
        subject $subject unread $unread flagged $flagged \
        files $files here $here {*}$marks]
}

# Name of a mail that stays the same when its flags change: mflag and
# minc rename the file ("1700.123.host:2," -> "...:2,S", new/ -> cur/),
# but the part before ":2," stays (Maildir rule).
proc threads::uid {file} {
    regsub {:2,.*$} [file tail $file] "" uid
    return $uid
}

# Sort helper: compare two mails by time
proc threads::compare_time {a b} {
    return [expr {[dict get $a time] - [dict get $b time]}]
}

# Name to show for a sender: "Name <address>" -> "Name"; only an address
# stays as it is. own = 1: from is the field of mscan for an own mail, i.e.
# "TO:" and the recipient (it knows our addresses from the profile).
proc threads::person {from {own 0} {in_sent 0}} {
    if {$own} {
        if {!$in_sent} {
            return [mc "me"]
        }
        set from [string range $from 3 end]
    }
    set from [string trim $from]
    # Name before "<address>", without quotes
    if {[regexp {^(.*?)\s*<[^>]*>$} $from -> name] && [string trim $name {" }] ne ""} {
        return [string trim $name {" }]
    }
    return [string trim $from {<>}]
}

# First line of text of a mail, without quotes, at most 200 characters.
# mshow decodes the text; HTML is turned into text by the filter in the
# mblaze directory (w3m, see toolconf::write_mblaze).
#   -n  do not change the "current mail" of mblaze
#   -N  no markers for the MIME parts
#   -h  no header lines
proc threads::preview {file} {
    if {[catch {exec -ignorestderr mshow -n -N -h "" $file} text]} {
        return ""
    }
    set result ""
    foreach line [split $text \n] {
        set line [string trim $line]
        # The signature ends the text
        if {$line eq "--"} {
            break
        }
        # Skip empty lines and quotes
        if {$line eq "" || [string index $line 0] eq ">"} {
            continue
        }
        # mshow writes this line for parts it cannot show as text
        # (attachments, signatures, encrypted parts)
        if {$line eq "no filter or default handler"} {
            continue
        }
        append result $line " "
        if {[string length $result] >= 200} {
            break
        }
    }
    # Several spaces as one, and not longer than 200 characters
    regsub -all {\s+} $result " " result
    return [string range [string trim $result] 0 199]
}
