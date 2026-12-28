# KielMail - settings file ~/.config/kielmail/kielmail.conf
#
# Simple INI format, readable and editable by hand (DESIGN.md, section 12):
#
#   # comment
#   [general]
#   mode = dark
#
# The file is only read as text, never executed. No passwords in it.
# On saving, KielMail writes the whole file anew.
#
# Usage:
#   settings::load                          ;# once at start
#   settings::get general mode light        ;# value, or default if missing
#   settings::put general mode dark
#   settings::save
#   settings::show_load_error               ;# message box, if load failed

namespace eval settings {
    variable file [file join $::env(HOME) .config kielmail kielmail.conf]
    # All settings as a dict: section -> {key value key value ...}
    # A dict keeps the order, so the file is written in the same order.
    variable data [dict create]
    # Why the file could not be used ("" = all fine). As long as this is
    # set, nothing is saved: that would delete all accounts in the file.
    variable load_error ""
}

# Read the settings file. A missing file means: defaults. A file that is
# there but cannot be used sets load_error (DESIGN.md, section 12).
proc settings::load {} {
    variable file
    variable data
    variable load_error
    set load_error ""
    set data [dict create]
    if {![file exists $file]} {
        return
    }
    if {[catch {close [open $file r]} err]} {
        set load_error $err
        return
    }
    set data [parse_file $file]
    # Nothing in it, but the backup has settings: damaged, e.g. by a crash
    if {[dict size $data] == 0 && [dict size [parse_file $file.bak]] > 0} {
        set load_error empty
    }
}

# Tell the user that the settings file cannot be used, and what to do
proc settings::show_load_error {} {
    variable file
    variable load_error
    set detail $load_error               ;# message of the system, untranslated
    if {$load_error eq "empty"} {
        set detail [mc "The file is empty: %s" $file]
    }
    if {[file exists $file.bak]} {
        append detail "\n\n[mc "The last backup is:\n%s" $file.bak]"
    }
    tk_messageBox -icon error -title [mc "Settings file"] \
        -message [mc "The settings file cannot be read. So that no account gets lost, KielMail changes nothing. Please repair the file or replace it with the backup."] \
        -detail $detail
}

# Read any file in this INI format (also used for data/providers.conf).
# Returns a dict: section -> {key value ...}; empty if the file is missing.
proc settings::parse_file {path} {
    set data [dict create]
    if {[catch {
        set fd [open $path r]
        fconfigure $fd -encoding utf-8
        set lines [split [read $fd] \n]
        close $fd
    }]} {
        return $data                     ;# no file: nothing in it
    }

    set section ""
    foreach line $lines {
        set line [string trim $line]
        # Skip empty lines and comments
        if {$line eq "" || [string index $line 0] eq "#"} {
            continue
        }
        # [section]: all following keys belong to it
        if {[string index $line 0] eq "\[" && [string index $line end] eq "\]"} {
            set section [string trim [string range $line 1 end-1]]
            continue
        }
        # key = value (split at the first "=", the value may contain "=")
        set pos [string first = $line]
        if {$pos < 1 || $section eq ""} {
            continue                     ;# not a valid line: ignore it
        }
        set key   [string trim [string range $line 0 [expr {$pos - 1}]]]
        set value [string trim [string range $line [expr {$pos + 1}] end]]
        dict set data $section $key $value
    }
    return $data
}

# Return a value, or the default if the file does not contain it
proc settings::get {section key {default ""}} {
    variable data
    if {[dict exists $data $section $key]} {
        return [dict get $data $section $key]
    }
    return $default
}

# Change a value in memory; settings::save writes it to the file.
# Every value is one line in the file, and many go into the files for
# mbsync and msmtp: line breaks (e.g. from pasting) and other control
# characters become a space, so that no value can add lines of its own.
proc settings::put {section key value} {
    variable data
    regsub -all {[[:cntrl:]]+} $value " " value
    dict set data $section $key $value
}

# Write all settings to the file. Returns 1 on success, 0 on error.
proc settings::save {} {
    variable file
    variable data
    variable load_error
    if {$load_error ne ""} {
        show_load_error
        return 0
    }

    # Which KielMail has written the file: a later version can use this to
    # convert old settings. No entry: written by 0.21.0 or older.
    put general version $::version

    # Build the file content
    set out "# KielMail settings\n"
    append out "# Written by KielMail. Edit by hand only while KielMail is not running.\n"
    append out "# Passwords are never stored here, only in the keyring.\n"
    dict for {section keys} $data {
        append out "\n\[$section\]\n"
        dict for {key value} $keys {
            # Empty value: "key =" without a trailing space
            append out [string trimright "$key = $value"] \n
        }
    }

    # Write to a temporary file first, then rename it. So a crash while
    # writing never leaves a half-written settings file behind.
    set tmp $file.tmp
    if {[catch {
        file mkdir [file dirname $file]
        # Only for the user: the file names mail addresses and servers
        set fd [open $tmp {WRONLY CREAT TRUNC} 0600]
        fconfigure $fd -encoding utf-8
        puts -nonewline $fd $out
        close $fd
        backup
        file rename -force $tmp $file
    } err]} {
        tk_messageBox -icon error -title [mc "Error"] \
            -message [mc "The settings could not be saved:\n%s" $err]
        return 0
    }
    return 1
}

# Keep the version before as kielmail.conf.bak. Copied under another name
# first: on a full disk the old backup stays. A problem here is no reason
# not to save.
proc settings::backup {} {
    variable file
    if {[file exists $file]} {
        catch {
            file copy -force $file $file.bak.tmp
            file attributes $file.bak.tmp -permissions 0600
            file rename -force $file.bak.tmp $file.bak
        }
    }
}

# Names of all sections, in the order of the file
proc settings::sections {} {
    variable data
    return [dict keys $data]
}

# Remove a whole section, e.g. when an account is deleted
proc settings::remove_section {section} {
    variable data
    dict unset data $section
}

# Copy of all settings in memory, e.g. when a dialog opens ...
proc settings::snapshot {} {
    variable data
    return $data
}

# ... and back to that copy when the dialog is cancelled
proc settings::restore {copy} {
    variable data
    set data $copy
}
