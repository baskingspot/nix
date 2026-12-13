{
  ast-grep,
  gawk,
  rules,
  writeShellApplication,
}:

writeShellApplication {
  name = "baskingspot-lint";
  # gawk runs the changelog rules. They are an awk program so they need no
  # build, and gawk is here so no caller has to have awk on its PATH.
  runtimeInputs = [
    ast-grep
    gawk
  ];
  runtimeEnv.BASKINGSPOT_RULES = "${rules}/rules";
  text = builtins.readFile ./baskingspot-lint.sh;
}
