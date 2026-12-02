# Reading build.zig.zon from Nix.
#
# A zon file is not TOML. `.name = .stdx` is an enum literal, and fromTOML
# rejects the file there before it ever reaches a field we want:
#
#   error: toml::parse_table: newline (LF / CRLF) or EOF is expected
#          .name = .stdx,
#
# So read the one field off its line. Every field we need is a plain string on
# a line of its own, and anything else is an error rather than a guess.
{ lib }:
let
  # A commented-out line can hold a stale value. Nothing we read is a string
  # that contains `//`, so cutting there is safe.
  uncommented = line: builtins.head (lib.splitString "//" line);

  named = field: line: builtins.match ".*\\.${field}[[:space:]]*=.*" line != null;

  quoted =
    line:
    let
      m = builtins.match ".*\"([^\"]+)\".*" line;
    in
    if m == null then null else builtins.head m;
in
{
  # The value of `.${field} = "..."` in a zon file, or a throw.
  readField =
    field: file:
    let
      lines = map uncommented (lib.splitString "\n" (builtins.readFile file));
      found = builtins.filter (v: v != null) (map quoted (builtins.filter (named field) lines));
    in
    if builtins.length found == 1 then
      builtins.head found
    else
      throw "${toString file}: expected one .${field} = \"...\", found ${toString (builtins.length found)}";
}
