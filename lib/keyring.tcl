# KielMail - passwords in the desktop keyring via secret-tool
# (DESIGN.md, section 12)
#
# Passwords are never written to a file, a log or an error message.
# Each password is stored under: service kielmail, account <key>.
# The key is the mail address for the mail password and
# "carddav:<mail address>" for the CardDAV password (section 14).
#
# Usage:
#   keyring::store <key> <password>   ;# "" on success, else error text
#   keyring::lookup <key>             ;# password, or "" if none
#   keyring::open_lookup <key>        ;# channel to read the password from
#   keyring::delete <key>
#
# The generated mbsyncrc and msmtprc fetch the password themselves with
# the command from keyring::lookup_command.

namespace eval keyring {}

# Save a password. Returns "" on success, otherwise the error message
# of secret-tool (which never contains the password).
proc keyring::store {key password} {
    # The password goes to secret-tool on standard input, not as an
    # argument: arguments can be seen by every user with "ps".
    # A pipe is used instead of "exec ... << $password", because Tcl
    # writes "<<" data to a temporary file first.
    # 2>@1: error messages of secret-tool come back through the pipe too.
    set cmd [list secret-tool store --label "KielMail: $key" \
        service kielmail account $key 2>@1]
    if {[catch {open |$cmd r+} fd]} {
        return $fd                       ;# secret-tool could not be started
    }
    puts -nonewline $fd $password
    chan close $fd write                 ;# end of input: secret-tool saves now
    set output [read $fd]                ;# error message, if any
    if {[catch {close $fd} err]} {
        # Prefer the message of secret-tool over Tcl's general one
        if {[string trim $output] ne ""} {
            return [string trim $output]
        }
        return $err
    }
    return ""
}

# Return the password, or "" if there is none (or no keyring is running;
# secret-tool lookup does not tell the difference).
proc keyring::lookup {key} {
    if {[catch {exec secret-tool lookup service kielmail account $key} password]} {
        return ""
    }
    return $password
}

# Like lookup, but for use in the background: returns a channel from
# which the password can be read. A locked keyring can make secret-tool
# wait for the user, and the window must not freeze during that time.
proc keyring::open_lookup {key} {
    return [open |[list secret-tool lookup service kielmail account $key \
        </dev/null 2>/dev/null] r]
}

# Remove the password, e.g. when the account is deleted.
# Errors are ignored: if there is no entry, there is nothing to remove.
proc keyring::delete {key} {
    catch {exec secret-tool clear service kielmail account $key}
}

# Command line for PassCmd (mbsync) and passwordeval (msmtp).
# These tools run it with a shell, so the key must only contain a mail
# address checked with accounts::valid_address (no special characters).
proc keyring::lookup_command {key} {
    return "secret-tool lookup service kielmail account $key"
}
