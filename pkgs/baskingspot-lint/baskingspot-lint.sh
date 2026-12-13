# shellcheck shell=bash
# baskingspot-lint: run the house ast-grep rules and the changelog rules over
# a checkout.
#
#   baskingspot-lint [PATH...]   default: the current directory
#
# ast-grep takes one --rule per invocation, so the rules run in a loop: the
# shared ones from the flake, then any in the repo's own .ast-grep/rules.

status=0
paths=("$@")
if [ "${#paths[@]}" -eq 0 ]; then
	paths=(.)
fi

shopt -s nullglob

for rule in "$BASKINGSPOT_RULES"/*/*.yml; do
	ast-grep scan --rule "$rule" "${paths[@]}" || status=$?
done

for rule in .ast-grep/rules/*.yml; do
	ast-grep scan --rule "$rule" "${paths[@]}" || status=$?
done

# A checkout with a CHANGELOG.md also gets the six changelog rules, the ones
# quic's tools/changelog.zig defines. They are text rules, so they run here as
# awk rather than in a program this flake would have to build. The report goes
# to stderr, and the failure count joins the exit status.
if [ -f CHANGELOG.md ]; then
	# LC_ALL=C keeps the byte-for-byte reading the Zig tool does: no locale
	# lowercasing, no multibyte character lengths in the subject extractor.
	LC_ALL=C gawk -f - CHANGELOG.md >&2 <<'AWK' || status=$?
# Check the structure of CHANGELOG.md: a semantic check, not a formatter.
#
# The rules and the messages are the Zig tool's in quic/tools/changelog.zig.
# They are text rules, so they run here rather than in a program this flake
# would have to build: one implementation, in every repo that runs this lint.
#
# A failure is counted, and the report is printed; the caller folds the count
# into the exit status.
#
# The contradiction stays inside Unreleased: a Changed bullet there that names
# a subject this block's Added bullets also name is two descriptions of one
# unreleased feature. A subject an earlier release's Added section names has
# shipped, though, so a bullet that names one is a change to shipped API, not
# a fold: `mem.isShellNameByte` shipped in 0.8.0 and moved to
# `shell.isNameByte` in a block that adds `shell`. A shipped subject counts
# when it is the changed subject or a prefix of it, which is how
# `dotenv.Entry` is shipped API once a release added `dotenv`.
#
# One limit is deliberate: only the first physical line of a bullet is
# scanned for subjects, so a bullet whose subject is named only on a
# continuation line is invisible to the rule and its change can look clean.
#
# The subject is the identifier's dotted path, and two subjects match when one
# is a prefix of the other at a segment boundary: `dotenv` and `dotenv.Entry`
# are one feature, while `image.resize` and `image.tiff.encode` are not. The
# first segment still has to be three characters and not on the stoplist.

BEGIN {
	nstop = split("std true false null void none any undefined u8 u16 u32 u64 i32 i64 usize isize f32 f64", stoplist)
	nfileext = split("zig zon md toml json jsonc yaml yml txt lock sh py rs c h mp4 gz br zst", fileext)
	nsections = split("Added Changed Deprecated Removed Fixed Security", sections)

	previous = ""
	release = 1
	section = 0
	open = 0
	added_count = 0
	changed_count = 0
	failures = 0

	# Room for the subjects one section of an Unreleased block can name. A
	# block with more bullets stops collecting instead of crashing.
	subject_capacity = 256

	# Room for the subjects the released blocks' Added sections name. The
	# largest changelog in this family names fewer than 300.
	shipped_capacity = 1024
	shipped_count = 0

	# The Unreleased block closes before the releases below it are read, so
	# what has shipped has to be collected first.
	collect_shipped(ARGV[1])
}

# Trim the line's end the way the Zig tool does: spaces and carriage returns,
# nothing else. A line of only spaces is blank; one with a tab is not.
function trim_end(s) {
	sub(/[ \r]+$/, "", s)
	return s
}

# A backticked span that ends in one of the file extensions is a file name,
# not an identifier: `build.zig` says where a sentence points, and its root
# `build` is not a subject.
function is_file_name(span,   dot, extension, i) {
	dot = 0
	for (i = 1; i <= length(span); i++) {
		if (substr(span, i, 1) == ".") dot = i
	}
	if (dot == 0) return 0

	extension = substr(span, dot + 1)
	for (i = 1; i <= nfileext; i++) {
		if (extension == fileext[i]) return 1
	}
	return 0
}

# The subject of one backticked identifier: its dotted path, up to the first
# character that is not a letter, a digit, an underscore, a hyphen, or a dot,
# so `dotenv.Entry` keeps both segments, `expand(*Doc)` is `expand`, and
# `quic-io` is `quic-io`. A trailing dot is punctuation, not a segment, so
# `dotenv.` is `dotenv`. A command-line flag or a linker symbol names no
# feature: `-fno-llvm`, `-ffuzz` and `__udivti3` come back empty, as does a
# file name such as `build.zig`. A first segment under three characters, or
# one on the stoplist, names a type or a language constant rather than a
# feature, and comes back empty.
function subject(identifier,   end, character, root, path, i) {
	if (is_file_name(identifier)) return ""
	if (substr(identifier, 1, 1) == "-") return ""
	if (substr(identifier, 1, 2) == "__") return ""

	# The first segment is what the minimum and the stoplist measure.
	end = 0
	while (end < length(identifier)) {
		character = substr(identifier, end + 1, 1)
		if (character !~ /[A-Za-z0-9_-]/) break
		end++
	}

	root = substr(identifier, 1, end)
	if (length(root) < 3) return ""
	for (i = 1; i <= nstop; i++) {
		if (root == stoplist[i]) return ""
	}

	# The subject is the whole dotted path.
	end = 0
	while (end < length(identifier)) {
		character = substr(identifier, end + 1, 1)
		if (character !~ /[A-Za-z0-9_.-]/) break
		end++
	}
	path = substr(identifier, 1, end)
	sub(/\.+$/, "", path)
	return path
}

# Record the subjects a bullet names under the section it sits in. Added is
# what a contradiction is measured against; the other five are what it is
# measured from.
function record(bullet, number,   rest, open_tick, stop, span, root) {
	if (!open) return
	if (section == 0) return

	rest = bullet
	while ((open_tick = index(rest, "`")) > 0) {
		rest = substr(rest, open_tick + 1)
		stop = index(rest, "`")
		if (stop == 0) return
		span = substr(rest, 1, stop - 1)
		rest = substr(rest, stop + 1)
		root = subject(span)
		if (root == "") continue

		if (section == 1) {
			# Full: stop collecting and keep checking. The rule is a gate,
			# not a parser.
			if (added_count >= subject_capacity) return
			added_count++
			added_root[added_count] = root
			added_line[added_count] = number
		} else {
			if (changed_count >= subject_capacity) return
			changed_count++
			changed_root[changed_count] = root
			changed_line[changed_count] = number
			changed_section[changed_count] = section
		}
	}
}

# Two subjects are the same when one is a prefix of the other at a segment
# boundary: `dotenv` matches `dotenv.Entry`, while `image.resize` and
# `image.tiff.encode` do not.
function same_subject(a, b,   shorter, longer) {
	if (length(a) <= length(b)) {
		shorter = a
		longer = b
	} else {
		shorter = b
		longer = a
	}

	if (substr(longer, 1, length(shorter)) != shorter) return 0
	if (length(shorter) == length(longer)) return 1
	return substr(longer, length(shorter) + 1, 1) == "."
}

# The subjects the released blocks' Added sections name: what has shipped.
# A Changed bullet that names one is a change to shipped API, not part of
# what this block introduces. Unreleased is not a release: what it adds is
# what the contradiction rule checks.
function record_shipped(bullet,   rest, open_tick, stop, span, path) {
	rest = bullet
	while ((open_tick = index(rest, "`")) > 0) {
		rest = substr(rest, open_tick + 1)
		stop = index(rest, "`")
		if (stop == 0) return
		span = substr(rest, 1, stop - 1)
		rest = substr(rest, stop + 1)
		path = subject(span)
		if (path == "") continue

		# Full: stop collecting and keep checking.
		if (shipped_count >= shipped_capacity) return
		shipped_count++
		shipped_path[shipped_count] = path
	}
}

# Walk the file before the main check does: the Unreleased block closes before
# the releases below it are read, and those are the earlier releases a change
# is measured against.
function collect_shipped(file,   line, trimmed, unreleased, added, bullet) {
	unreleased = 0
	added = 0
	while ((getline line < file) > 0) {
		trimmed = trim_end(line)
		if (substr(trimmed, 1, 3) == "## ") {
			unreleased = (trimmed == "## [Unreleased]")
			added = 0
			continue
		}
		if (substr(trimmed, 1, 4) == "### ") {
			added = (substr(trimmed, 5) == "Added")
			continue
		}
		if (unreleased || !added) continue
		bullet = trimmed
		sub(/^ +/, "", bullet)
		if (substr(bullet, 1, 2) != "- ") continue
		record_shipped(bullet)
	}
	close(file)
}

# True when a released Added bullet names `path`, or a subject that is a
# prefix of it. The direction matters: `dotenv` covers `dotenv.Entry`,
# because the member shipped with the module, while a member cannot make the
# whole namespace shipped.
function shipped_introduced(path,   i) {
	for (i = 1; i <= shipped_count; i++) {
		if (length(shipped_path[i]) > length(path)) continue
		if (same_subject(shipped_path[i], path)) return 1
	}
	return 0
}

# True when any subject on the Changed bullet at `line` shipped in an earlier
# release. One shipped name is enough: a bullet that moves
# `mem.isShellNameByte` to `shell.isNameByte` is about the old name even
# though it also names the new module's member.
function shipped_bullet(line,   i) {
	for (i = 1; i <= changed_count; i++) {
		if (changed_line[i] != line) continue
		if (shipped_introduced(changed_root[i])) return 1
	}
	return 0
}

# Report the contradictions collected in the block that is closing, once.
# Nothing is collected outside Unreleased, so a released block has nothing to
# say: what a release adds is what the next release may change.
function close_block(   i, j, found, added_line_number) {
	found = 0
	for (i = 1; i <= changed_count; i++) {
		# A bullet that names shipped API is a change, not a fold.
		if (shipped_bullet(changed_line[i])) continue

		added_line_number = 0
		for (j = 1; j <= added_count; j++) {
			if (same_subject(added_root[j], changed_root[i])) {
				added_line_number = added_line[j]
				break
			}
		}
		if (added_line_number == 0) continue

		found++
		printf "changelog: %d: '%s' is %s, but it was added at line %d and this block is unreleased\n", changed_line[i], changed_root[i], tolower(sections[changed_section[i]]), added_line_number
	}

	# Once, after the failures and not once per failure: deleting the change
	# is the fix, and this says where its content belongs.
	if (found != 0) {
		print "changelog: a feature this release introduces is described by its Added entry; fold the change into it"
	}
	failures += found
}

{
	number = NR
	trimmed = trim_end($0)

	# A new release starts a new set of sections, and ends the Unreleased
	# block: what it collected is due before the next heading's bullets mean
	# anything.
	if (substr(trimmed, 1, 3) == "## ") {
		close_block()

		for (i = 1; i <= nsections; i++) seen[i] = 0
		release++
		open = (trimmed == "## [Unreleased]")
		section = 0
		added_count = 0
		changed_count = 0
	}

	# A known heading has to be the whole line. This is the glued case, and
	# it is checked before the heading check below so the message says what
	# happened rather than "unknown section".
	for (i = 1; i <= nsections; i++) {
		heading = "### " sections[i]
		if (index(trimmed, heading) == 0) continue
		if (trimmed != heading) {
			failures++
			printf "changelog: %d: '%s' does not own its line\n", number, heading
		}
		break
	}

	if (substr(trimmed, 1, 4) == "### ") {
		name = substr(trimmed, 5)
		known = 0
		for (i = 1; i <= nsections; i++) {
			if (name == sections[i]) {
				known = i
				break
			}
		}

		if (known != 0) {
			if (seen[known]) {
				failures++
				printf "changelog: %d: '%s' appears twice in release %d\n", number, name, release
			}
			seen[known] = 1
		} else {
			failures++
			printf "changelog: %d: '### %s' is not one of the six sections\n", number, name
			print "changelog: the six are"
			print "changelog: Added, Changed, Deprecated, Removed, Fixed, Security"
		}

		# The bullets under it belong to the section it named, unknown or
		# not: an unknown one collects nothing, since it can be none of the
		# five a change can be.
		section = known

		# A heading starts a block, so the line above it is blank.
		if (previous != "") {
			failures++
			printf "changelog: %d: '### %s' needs a blank line before it\n", number, name
		}
	}

	# A bullet names subjects. Inside Unreleased they are what the block
	# compares when it ends.
	bullet = trimmed
	sub(/^ +/, "", bullet)
	if (substr(bullet, 1, 2) == "- ") record(bullet, number)

	previous = trimmed
}

END {
	# A file that ends inside Unreleased owes the report its heading would
	# have given; one that ended the block earlier has already given it.
	close_block()

	if (failures != 0) {
		printf "changelog: %d structure failure(s)\n", failures
		exit 1
	}
}
AWK
fi

exit "$status"
