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

namespace eval settings {
    variable file [file join $::env(HOME) .config kielmail kielmail.conf]
    # All settings as a dict: section -> {key value key value ...}
    # A dict keeps the order, so the file is written in the same order.
    variable data [dict create]
}

# Read the settings file. A missing or unreadable file means: defaults.
proc settings::load {} {
    variable file
    variable data
    set data [parse_file $file]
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

# Change a value in memory; settings::save writes it to the file
proc settings::put {section key value} {
    variable data
    dict set data $section $key $value
}

# Write all settings to the file. Returns 1 on success, 0 on error.
proc settings::save {} {
    variable file
    variable data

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
        set fd [open $tmp w]
        fconfigure $fd -encoding utf-8
        puts -nonewline $fd $out
        close $fd
        file rename -force $tmp $file
    } err]} {
        tk_messageBox -icon error -title [mc "Error"] \
            -message [mc "The settings could not be saved:\n%s" $err]
        return 0
    }
    return 1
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
