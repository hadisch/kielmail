# KielMail - remove the huge gaps w3m makes in HTML mails
# (DESIGN.md, section 5). Used in the filter file of mblaze, which
# toolconf::write_mblaze creates.
#
# w3m gets a very wide page (-cols 400), so that it does not break the
# lines. Centered text then starts after about 160 spaces, and the columns
# of a table as wide as the page are just as far apart.
#
# The text is handled in blocks (separated by empty lines). In every block
# the smallest huge indentation is cut off, so lists and program code keep
# their form. Smaller indentations stay as they are.

BEGIN { huge = 40 }                  # from this many spaces a gap is huge

# Number of spaces at the start of a line
function indent(line) {
    match(line, /^ */)
    return RLENGTH
}

# Print the lines collected for this block, without the huge gaps
function print_block(    i, n, cut, start, rest) {
    # The smallest huge indentation. Other lines do not count, e.g. the
    # "*" of a tracking pixel at the start of a line.
    cut = 0
    for (i = 1; i <= count; i++) {
        n = indent(lines[i])
        if (n >= huge && (cut == 0 || n < cut)) {
            cut = n
        }
    }
    for (i = 1; i <= count; i++) {
        n = indent(lines[i])
        if (n >= huge) {
            lines[i] = substr(lines[i], cut + 1)
        }
        # Go through the gaps inside the line: huge ones become 3 spaces
        start = ""
        rest = lines[i]
        while (match(rest, /   +/)) {
            start = start substr(rest, 1, RSTART - 1) \
                (RLENGTH >= huge ? "   " : substr(rest, RSTART, RLENGTH))
            rest = substr(rest, RSTART + RLENGTH)
        }
        print start rest
    }
    count = 0
}

/^ *$/ { print_block(); print; next }    # an empty line ends the block
       { lines[++count] = $0 }           # collect the lines of the block
END    { print_block() }
