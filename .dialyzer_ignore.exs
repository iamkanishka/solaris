# .dialyzer_ignore.exs
#
# Dialyzer warning suppressions for known false positives.
#
# Format accepted by dialyxir:
#   [{warning_atom, file_pattern, line}]  -- exact match
#   [{warning_atom, file_pattern}]        -- any line in file
#   [~r/regex pattern/]                   -- regex on full warning string
#
# Run `mix dialyzer` to view remaining warnings.
# The `list_unused_filters: true` option in mix.exs warns when entries
# stop matching — remove them promptly to keep this file clean.
#
# All previous suppressions have been removed because the root-cause code
# issues were fixed directly. This file is intentionally empty.
#
[]
