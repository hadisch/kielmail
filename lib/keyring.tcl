# KielMail - passwords in the desktop keyring via secret-tool
# (DESIGN.md, section 12)
#
# Passwords are never written to a file, a log or an error message.
# Each password is stored under: service kielmail, account <mail address>.
#
# Usage:
#   keyring::store <address> <password>   ;# "" on success, else error text
#   keyring::lookup <address>             ;# password, or "" if none
#   keyring::delete <address>
#
# The generated mbsyncrc and msmtprc fetch the password themselves with
# the command from keyring::lookup_command.

namespace eval keyring {}

# Save a password. Returns "" on success, otherwise the error message
# of secret-tool (which never contains the password).
proc keyring::store {address password} {
    # The password goes to secret-tool on standard input, not as an
    # argument: arguments can be seen by every user with "ps".
    # A pipe is used instead of "exec ... << $password", because Tcl
    # writes "<<" data to a temporary file first.
    # 2>@1: error messages of secret-tool come back through the pipe too.
    set cmd [list secret-tool store --label "KielMail: $address" \
        service kielmail account $address 2>@1]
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
proc keyring::lookup {address} {
    if {[catch {exec secret-tool lookup service kielmail account $address} password]} {
        return ""
    }
    return $password
}

# Remove the password, e.g. when the account is deleted.
# Errors are ignored: if there is no entry, there is nothing to remove.
proc keyring::delete {address} {
    catch {exec secret-tool clear service kielmail account $address}
}

# Command line for PassCmd (mbsync) and passwordeval (msmtp).
# These tools run it with a shell, so the address must be checked with
# accounts::valid_address before; it then contains no special characters.
proc keyring::lookup_command {address} {
    return "secret-tool lookup service kielmail account $address"
}
