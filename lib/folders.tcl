# KielMail - local mail folders of an account (DESIGN.md, section 18)
#
# mbsync keeps one Maildir tree per account. Every folder with a
# subfolder "cur" is a mail folder. Names are paths relative to the
# account folder with "/" between the levels, e.g. "INBOX/Vereine/Segeln",
# the same names that "mbsync --list" shows.
#
# Usage:
#   folders::all <id>           ;# all folder names, sorted
#   folders::standard <id>      ;# role -> folder name, e.g. {inbox INBOX sent Sent ...}
#   folders::path <id> <name>   ;# full path of a folder on disk
#   folders::counts <id>        ;# folder name -> {unread total}, with mblaze
#   folders::below <name> <top> ;# 1 if a folder lies below another one

namespace eval folders {
    # Order of the standard folders in the left column
    variable roles {inbox drafts templates sent archive spam trash}

    # Folder names that suggest a role, in lower case. Compared with the
    # last part of the folder name ("INBOX.Sent" -> "sent").
    # Also used for the suggestion in the tab "Folders" (accountcheck.tcl).
    # Names in English, German, Dutch, Danish, French, Spanish and Italian.
    variable names {
        folder_sent    {sent "sent items" "sent messages" "sent mail"
                        gesendet "gesendete elemente" "gesendete objekte"
                        verzonden "verzonden items" "verzonden berichten"
                        sendt "sendte elementer" "sendte e-mails"
                        envoyés "éléments envoyés" "messages envoyés"
                        enviados "elementos enviados" "mensajes enviados"
                        inviata "posta inviata" inviati "elementi inviati"}
        folder_drafts  {drafts draft entwürfe
                        concepten concept
                        kladder kladde
                        brouillons brouillon
                        borradores borrador
                        bozze bozza}
        folder_templates {templates template vorlagen vorlage
                        sjablonen sjabloon
                        skabeloner skabelon
                        modèles modèle
                        plantillas plantilla
                        modelli modello}
        folder_trash   {trash papierkorb "deleted items" "deleted messages"
                        gelöscht "gelöschte elemente" bin
                        prullenbak "verwijderde items" "verwijderde berichten"
                        papirkurv "slettede elementer" "slettet post"
                        corbeille "éléments supprimés" "messages supprimés"
                        papelera "elementos eliminados" "mensajes eliminados"
                        cestino "posta eliminata" "elementi eliminati"}
        folder_archive {archive archives archiv
                        archief
                        arkiv
                        archivo archivados
                        archivio}
        folder_spam    {spam junk "junk e-mail" junk-e-mail junkmail
                        "ongewenste e-mail" "ongewenste mail"
                        "uønsket e-mail" "uønsket post"
                        indésirables "courrier indésirable" pourriel
                        "correo no deseado" "no deseado"
                        "posta indesiderata" indesiderata}
    }
}

# Full path of a folder on disk. Not with "file join": a part like
# "~alt" would count as the home folder of a user and replace the path.
proc folders::path {id name} {
    set top [accounts::maildir $id]
    return [expr {$name eq "" ? $top : "$top/$name"}]
}

# 1 if the folder lies below the folder top, at any level
# ("INBOX/Vereine/Segeln" below "INBOX/Vereine"). Compared as plain text,
# not with "string match": there, [ ] * ? in a name are wildcards, and
# "[Gmail]/Archiv/2026" would not be found below "[Gmail]/Archiv".
proc folders::below {name top} {
    set start $top/
    return [string equal -length [string length $start] $start $name]
}

# All mail folders of an account, sorted (A before A/B)
proc folders::all {id} {
    set found {}
    collect [accounts::maildir $id] "" found
    return [lsort -dictionary $found]
}

# Look through one directory and its subdirectories.
# prefix: name of this directory relative to the account ("" at the top);
# found: name of the list variable of the caller that collects the names.
proc folders::collect {dir prefix found} {
    upvar 1 $found result
    foreach sub [glob -nocomplain -types d -directory $dir *] {
        # Not with "file tail": it would write "./~alt" for "~alt"
        set tail [string range $sub [string last / $sub]+1 end]
        # The parts of a Maildir folder are not folders themselves;
        # hidden directories are left out as well
        if {$tail in {cur new tmp} || [string index $tail 0] eq "."} {
            continue
        }
        set name [expr {$prefix eq "" ? $tail : "$prefix/$tail"}]
        if {[file isdirectory [file join $sub cur]]} {
            lappend result $name
        }
        # Further levels below; upvar again points to the same list
        collect $sub $name result
    }
}

# Number of unread and of all mails in every folder of an account.
# Returns a dict folder name -> {unread total}; empty if mlist fails.
# One call of mblaze for all folders: "mlist -i" prints one line per
# folder, e.g. "     2 unseen    0 flagged       5 msg  /path/INBOX",
# and a line with the sums at the end (without a path).
proc folders::counts {id} {
    # Path on disk -> folder name, to find the name for each line
    set paths {}
    foreach name [all $id] {
        dict set paths [path $id $name] $name
    }
    if {[dict size $paths] == 0} {
        return {}
    }
    # Single arguments, no shell; error messages are not needed here
    if {[catch {exec mlist -i {*}[dict keys $paths] 2>/dev/null} output]} {
        return {}
    }
    set result {}
    foreach line [split $output \n] {
        if {[regexp {^\s*(\d+) unseen\s+\d+ flagged\s+(\d+) msg  (.+)$} \
                $line -> unread total folder]
                && [dict exists $paths $folder]} {
            dict set result [dict get $paths $folder] [list $unread $total]
        }
    }
    return $result
}

# Which folder has which role. Returns a dict role -> folder name,
# only for the roles that have a folder.
# The roles come from the tab "Folders" of the account; for an empty
# one the name decides, as in the suggestion of the dialog.
proc folders::standard {id} {
    variable names
    set all [all $id]
    set result {}
    if {"INBOX" in $all} {
        dict set result inbox INBOX
    }
    foreach {key choices} $names {
        set role [string range $key 7 end]        ;# "folder_sent" -> "sent"
        set chosen [accounts::get $id $key]
        if {$chosen ne ""} {
            # Only if the folder exists locally (after the first fetch)
            if {$chosen in $all} {
                dict set result $role $chosen
            }
            continue
        }
        # Nothing chosen: the first folder whose last part fits
        foreach name $all {
            set last [string tolower [lindex [split $name /.] end]]
            if {$last in $choices} {
                dict set result $role $name
                break
            }
        }
    }
    return $result
}
