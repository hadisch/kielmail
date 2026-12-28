# KielMail - search with notmuch (DESIGN.md, section 20)
#
# Index: after every fetch
#   notmuch new --no-hooks --quiet
# runs in the background (open | with fileevent), so the window can
# still be used. notmuch only reads the mails, it never changes them
# (settings in toolconf::write_notmuch).
#
# Query: notmuch finds the mails, threads.tcl groups them into
# conversations, exactly as for a folder.
#
# Usage:
#   search::update_index    ;# bring the index up to date
#   search::show_error      ;# click on the error in the status line
#   search::find <id> <text> ;# conversations with a hit, newest first;
#                            ;# raises an error if the search fails
#   search::focus_field     ;# key /: into the search field
#   search::submit          ;# Enter in the search field
#   search::stop            ;# Escape, button: end the search
# A conversation is a dict as in threads.tcl, with one more key:
#   found   the folders in which the hits lie

namespace eval search {
    variable running 0     ;# 1 while notmuch new is running
    variable again 0       ;# 1 if mails changed during the run: run once more
    variable first 0       ;# 1 while the index is built for the first time
    variable output ""     ;# what notmuch has written so far
    variable limit 1000    ;# show at most so many conversations, the newest
    variable total 0       ;# how many the last search has found altogether
    variable last_error "" ;# message of notmuch after a failed run
    variable fresh 0       ;# 1 = the index was updated just now (reload)
}

# Bring the index up to date. Does nothing without notmuch.
proc search::update_index {} {
    variable running
    variable again
    variable first
    variable output

    if {![syscheck::have notmuch]} {
        return
    }
    # mbsync is at work: the end of the fetch calls this procedure again
    if {$fetch::running ne ""} {
        return
    }
    # Only one notmuch at a time; run again when this one has finished
    if {$running} {
        set again 1
        return
    }

    # No complete index yet: this run can take minutes, so say what is going
    # on. An error in the status line stays visible.
    set first [expr {![is_complete]}]
    if {$first && $mainwindow::status_kind ne "error"} {
        mainwindow::status [mc "Building the search index for the first time. This can take a few minutes …"]
    }

    # Single arguments, no shell. 2>@1: error messages together with
    # the normal output; </dev/null: notmuch never waits for input.
    # --no-hooks: scripts for the user's own notmuch are none of our business.
    set output ""
    set cmd [list notmuch new --no-hooks --quiet </dev/null 2>@1]
    if {[catch {open |$cmd r} fd]} {
        # notmuch could not be started at all
        finished 0 $fd
        return
    }
    set running 1
    fconfigure $fd -encoding utf-8 -blocking 0
    fileevent $fd readable [list search::on_output $fd]
}

# An empty file next to the index: the first build has come to its end. If
# KielMail is closed before that, the index lacks most of the mails, and
# nothing else would show it.
proc search::mark {} {
    return [file join [toolconf::notmuch_db] kielmail-complete]
}

# 1 if there is an index with all mails
proc search::is_complete {} {
    return [expr {[file isdirectory [file join [toolconf::notmuch_db] xapian]]
        && [file exists [mark]]}]
}

# Called whenever notmuch has written something, and at its end
proc search::on_output {fd} {
    variable output
    variable running
    append output [read $fd]
    if {![eof $fd]} {
        return
    }
    # Blocking again, so that close waits for notmuch and reports
    # its exit status as an error if it failed
    fconfigure $fd -blocking 1
    set failed [catch {close $fd} message]
    set running 0
    # Without any output of its own, the message of close explains it
    set text [string trim $output]
    if {$text eq ""} {
        set text $message
    }
    finished [expr {!$failed}] $text
}

# A run has ended. ok: 1 = index is up to date, 0 = error (text: its message)
proc search::finished {ok text} {
    variable again
    variable first
    variable last_error

    # The first build is done: remember that, and replace the hint
    if {$ok && $first} {
        close [open [mark] w]
        if {$mainwindow::status_kind ne "error"} {
            mainwindow::status [mc "The search index is ready."]
        }
    }
    # Mails changed during the run. A failure may come from a file that
    # was moved meanwhile, so the next run decides.
    if {$again} {
        set again 0
        update_index
        return
    }
    if {!$ok} {
        set last_error $text
        mainwindow::status [mc "The search index could not be updated (click for details)"] \
            error search::show_error
        return
    }
    reload
}

# The index is up to date now: load the results of a running search again.
# They may lack mails that are new or were renamed during the fetch.
proc search::reload {} {
    variable fresh
    if {$convlist::query eq ""} {
        return
    }
    set fresh 1                          ;# no need to update the index again
    set convlist::outdated 1
    convlist::plan_folder_selected
}

# Click on the error in the status line: the message of notmuch,
# untranslated (DESIGN.md, section 10). A damaged index would fail every
# time, so KielMail offers to build it anew.
proc search::show_error {} {
    variable last_error
    if {![is_damaged $last_error]} {
        tk_messageBox -parent . -icon error -title "KielMail" \
            -message [mc "The search index could not be updated."] -detail $last_error
        return
    }
    if {[tk_messageBox -parent . -icon error -title "KielMail" -type yesno \
            -message [mc "The search index seems to be damaged. Build it anew?"] \
            -detail "[mc "Your mails are not affected. With many mails this can take a few minutes."]\n\n$last_error"] eq "yes"} {
        rebuild
    }
}

# 1 if the message of notmuch comes from Xapian, its database. Waiting for
# another program that uses the index ("write lock", but not "block") is no
# damage.
proc search::is_damaged {message} {
    return [expr {[string match -nocase "*xapian exception*" $message]
        && ![regexp -nocase {\ylock} $message]}]
}

# Delete the index (nothing else) and build it anew in the background
proc search::rebuild {} {
    variable running
    variable last_error
    if {$running} {
        return                           ;# notmuch is at work on it
    }
    file delete [mark]
    file delete -force [file join [toolconf::notmuch_db] xapian]
    set last_error ""
    mainwindow::status ""                ;# the old error is settled
    update_index
}

# --- Query ---------------------------------------------------------------------------

# Search one account. text: words or notmuch syntax, as typed by the user.
proc search::find {id text} {
    variable running
    variable first
    variable limit
    variable total

    set total 0
    set text [string trim [without_single $text]]
    if {$text eq ""} {
        return {}
    }
    # No index yet, or the first build is still running or was cut short
    if {![is_complete] || ($running && $first)} {
        error [mc "The search index is not ready yet."]
    }
    refresh

    # 1. What to look for
    set query [build_query $id $text]
    if {$query eq ""} {
        return {}                        ;# account without folders
    }
    # The conversations with a hit, only the newest ones (DESIGN.md, section
    # 20): with many thousands the window would stand still for seconds
    set ids [split [ask search --output=threads \
        --sort=newest-first --limit=$limit $query] \n]
    if {[llength $ids] == 0} {
        return {}
    }
    set total [llength $ids]
    if {$total == $limit} {
        set total [ask count --output=threads $query]
    }
    # The mails with a hit in them
    set hits [allowed $id [thread_files $ids $query]]

    # 2. All mails of these conversations, also those without a hit
    set files [allowed $id [thread_files $ids]]

    # 3. Group them. Nothing is "shown" as a folder: dir is empty.
    #    Of several copies of a mail, mthread keeps the last one it reads.
    set standard [folders::standard $id]
    set keep_dirs {}
    foreach role {sent drafts templates} {
        if {[dict exists $standard $role]} {
            lappend keep_dirs [folders::path $id [dict get $standard $role]]
        }
    }
    set conversations [threads::build [list mthread -r] [join [by_place $id $files $keep_dirs] \n] "" 0 $keep_dirs]

    # 4. Note where the hits lie. mthread may group a little differently
    #    than notmuch: a part without any hit is left out.
    set is_hit [dict create]
    foreach file $hits {
        dict set is_hit $file 1
    }
    set result {}
    foreach conversation $conversations {
        set found {}
        foreach file [dict get $conversation files] {
            if {[dict exists $is_hit $file]} {
                set name [folder_name $id $file]
                if {$name ni $found} {
                    lappend found $name
                }
            }
        }
        if {[llength $found] > 0} {
            dict set conversation found $found
            lappend result $conversation
        }
    }
    return $result
}

# Ask notmuch something; returns its output. If it fails, the error says
# why: "exec" alone would only report "child process exited abnormally".
proc search::ask {args} {
    if {![catch {exec -ignorestderr notmuch {*}$args 2>/dev/null} output]} {
        return $output
    }
    # Once more, now with the messages of notmuch
    catch {exec notmuch {*}$args 2>@1} message
    regsub {\n?child process exited abnormally$} $message "" message
    # The part of the message that is about the input, untranslated
    if {[regexp -line {parsing query: (.+)$} $message -> reason]} {
        error [mc "notmuch does not understand this search text: %s" $reason]
    }
    error $message
}

# Moved or renamed mails (e.g. marked as read) have a new file name, so
# the index is brought up to date first. This is quick, as only changes
# are read. Not while mbsync or the background run is at work.
proc search::refresh {} {
    variable running
    variable fresh
    if {$fresh} {
        set fresh 0
        return
    }
    if {$running || $fetch::running ne ""} {
        return
    }
    # The window stands still meanwhile, so only for a moment: with very many
    # changes, or while another program uses the index, notmuch is stopped
    # ("timeout": Ctrl+C after 3 seconds, by force after 2 more; it continues
    # there the next time). Then a run in the background does the rest, and
    # the results are loaded again (reload).
    if {[catch {exec -ignorestderr timeout -k 2 -s INT 3 \
            notmuch new --no-hooks --quiet </dev/null} err options]} {
        # Exit status 124 or 137: the time was up
        set code [dict get $options -errorcode]
        if {[lindex $code 0] eq "CHILDSTATUS" && [lindex $code 2] in {124 137}
                || [lindex $code 0] eq "CHILDKILLED"} {
            update_index
        }
    }
}

# The query for notmuch: the input in brackets, limited to the folders of
# the account that are searched. "allowed" checks the result once more,
# because brackets in the input could end this bracket early.
# The folders are named one by one. "not spam, not trash" would be wrong:
# a mail with one copy in the trash would not be found at all, although
# another copy is still in the inbox. Returns "" if there is no folder.
proc search::build_query {id text} {
    set standard [folders::standard $id]
    set places {}
    foreach name [folders::all $id] {
        set wanted 1
        foreach role {spam trash} {
            if {[dict exists $standard $role]} {
                set blocked [dict get $standard $role]
                if {$name eq $blocked || [folders::below $name $blocked]} {
                    set wanted 0
                }
            }
        }
        if {$wanted} {
            lappend places "folder:\"[quoted $id/$name]\""
        }
    }
    if {[llength $places] == 0} {
        return ""
    }
    return "($text) and ([join $places " or "])"
}

# The input without quotes and brackets that have no partner, e.g. in
# 5" Rohr. notmuch would silently find nothing. Pairs stay: they have a
# meaning for the search.
proc search::without_single {text} {
    # An odd number of quotes: the last one has no partner
    if {[regexp -all {"} $text] % 2 == 1} {
        set last [string last \" $text]
        set text [string replace $text $last $last " "]
    }
    set open {}                          ;# places of the "(" still open
    set single {}                        ;# places of brackets without partner
    set quoted 0                         ;# 1 = inside "…", brackets are text
    for {set i 0} {$i < [string length $text]} {incr i} {
        set char [string index $text $i]
        if {$char eq "\""} {
            set quoted [expr {!$quoted}]
        } elseif {$quoted} {
            continue
        } elseif {$char eq "("} {
            lappend open $i
        } elseif {$char eq ")"} {
            if {[llength $open] > 0} {
                set open [lrange $open 0 end-1]
            } else {
                lappend single $i
            }
        }
    }
    foreach i [concat $single $open] {
        set text [string replace $text $i $i " "]
    }
    return $text
}

# Inside a quoted phrase of notmuch, " is written as ""
proc search::quoted {text} {
    return [string map {\" \"\"} $text]
}

# All files of the given conversations ("thread:..."), or with a query only
# those of the mails that match it. Asked in small groups, because a
# command line cannot be arbitrarily long.
proc search::thread_files {ids {query ""}} {
    set files {}
    for {set i 0} {$i < [llength $ids]} {incr i 100} {
        set group [lrange $ids $i [expr {$i + 99}]]
        set wanted "([join $group " or "])"
        if {$query ne ""} {
            append wanted " and ($query)"
        }
        set found [ask search --output=files $wanted]
        lappend files {*}[split $found \n]
    }
    return $files
}

# Keep only existing files inside the account, outside spam and trash.
# This check decides, whatever the query said. While a fetch runs, the
# index can be a little behind: a mail that got other flags or its number
# from mbsync is looked up under the part of its name that stays.
proc search::allowed {id files} {
    set standard [folders::standard $id]
    set blocked {}
    foreach role {spam trash} {
        if {[dict exists $standard $role]} {
            lappend blocked [folders::path $id [dict get $standard $role]]/
        }
    }
    set top [accounts::maildir $id]/
    set result {}
    foreach file $files {
        if {![starts_with $file $top]} {
            continue
        }
        if {![file isfile $file]} {
            set file [lindex [convops::current_files [list $file]] 0]
            if {$file eq ""} {
                continue                 ;# deleted or moved to another folder
            }
        }
        set keep 1
        foreach dir $blocked {
            if {[starts_with $file $dir]} {
                set keep 0
                break
            }
        }
        if {$keep} {
            lappend result $file
        }
    }
    return [lsort -unique $result]
}

# Sort the files so that the copy to be shown comes last, if a mail is there
# several times (e.g. a mail to oneself): first the folders that actions
# leave alone (keep_dirs: sent ...), then the archive, other folders, and
# the inbox at the end. Actions only touch this copy (DESIGN.md, section 20).
proc search::by_place {id files keep_dirs} {
    set standard [folders::standard $id]
    set kept {}
    set archived {}
    set others {}
    set inbox {}
    foreach file $files {
        set name [folder_name $id $file]
        if {[folders::path $id $name] in $keep_dirs} {
            lappend kept $file
        } elseif {[convops::in_archive $name $standard]} {
            lappend archived $file
        } elseif {[dict exists $standard inbox] && $name eq [dict get $standard inbox]} {
            lappend inbox $file
        } else {
            lappend others $file
        }
    }
    return [concat $kept $archived $others $inbox]
}

# 1 if the text begins with the prefix (taken literally, no patterns)
proc search::starts_with {text prefix} {
    return [string equal -length [string length $prefix] $text $prefix]
}

# Name of the folder of a mail, e.g. "INBOX/Vereine"
proc search::folder_name {id file} {
    set dir [file dirname [file dirname $file]]
    set top [accounts::maildir $id]/
    return [string range $dir [string length $top] end]
}

# Names of folders as in the left column, e.g. "Posteingang, Archiv/2026"
proc search::folder_titles {id names} {
    set standard [folders::standard $id]
    set titles {}
    foreach name $names {
        lappend titles [folder_title $standard $name]
    }
    return [join $titles ", "]
}

# Name of one folder. standard: dict role -> folder (folders::standard)
proc search::folder_title {standard name} {
    dict for {role folder} $standard {
        if {$name eq $folder} {
            return [foldertree::title $role]
        }
        # A year or another folder below the archive
        if {$role eq "archive" && [starts_with $name $folder/]} {
            set rest [string range $name [string length $folder/] end]
            return "[foldertree::title archive]/$rest"
        }
    }
    # Own folders are shown without "INBOX/"
    if {[starts_with $name INBOX/]} {
        return [string range $name 6 end]
    }
    return $name
}

# --- Operation -----------------------------------------------------------------------

# The search field can only be used with notmuch. Called again by the system
# check: if notmuch was installed meanwhile, the index is built at once.
proc search::set_available {} {
    set was_off [.tb.search instate disabled]
    if {![syscheck::have notmuch]} {
        .tb.search state disabled
    } elseif {$was_off} {
        .tb.search state !disabled
        update_index
    }
}

# Key /: into the search field, the old text selected (not without notmuch)
proc search::focus_field {} {
    if {[.tb.search instate disabled]} {
        return
    }
    focus .tb.search
    .tb.search selection range 0 end
    .tb.search icursor end
}

# Enter in the search field. An empty field ends the search.
proc search::submit {} {
    set text [string trim [.tb.search get]]
    if {$text eq ""} {
        stop
        return
    }
    set id [account]
    if {$id ne ""} {
        convlist::start_search $id $text
    }
}

# Escape or button: end the search. Without a search, Escape in the
# field just goes back to the list.
proc search::stop {} {
    if {$convlist::query ne ""} {
        convlist::end_search
    } elseif {[focus] eq ".tb.search"} {
        .tb.search delete 0 end
        focus .mid.t
    }
}

# The account to search: of the shown folder, of the selected account
# row, or the first one
proc search::account {} {
    if {$convlist::id ne ""} {
        return $convlist::id
    }
    set row [lindex [.left.tv selection] 0]
    if {[regexp {^account:(.+)$} $row -> id]} {
        return $id
    }
    return [lindex [accounts::ids] 0]
}
