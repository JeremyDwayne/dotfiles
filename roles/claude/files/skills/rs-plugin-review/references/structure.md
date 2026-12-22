# Structure

Read during step 5 for every change. Jagex rejects code that is hard to follow, and `deep-review` leaves style out, so nothing else stops a plugin growing until it needs a cleanup of its own. A finding here names its cost: a change that has to be made in several places, or a part a moderator cannot follow. Taste is not a finding.

Read the repo's own rules first, in its `CLAUDE.md` and in any spec that checks the code, such as RuneUI's `spec/rules_spec.lua` and `spec/layers_spec.lua`. A repo with no such spec gets a finding that suggests one.

- **Copied.** Does the change repeat a block, a rule, a colour, a default or a list that is already somewhere? Search for its most unusual line and for what it does under another name. The second use moves it to a shared module in the same change. Two copies that differ slightly are the worst case: say which one is right.
- **Made again.** Is there already a control, a row, a list, a reader of saved values or a helper for this? List what the repo's lowest layers give before calling a new one needed.
- **Touched everywhere.** Did one new setting, bar or buff need edits in many files? Name the table or list that should have been the only place.
- **Too long.** A function past about 300 lines, or a module that does two jobs, is split where the jobs meet. Report the change that took it past the limit, not the last one to touch it.
- **Unused.** Exports nothing calls, settings nothing reads, constants passed the same everywhere, branches no state reaches. An upgrade step for a saved format goes once no release and none of the owner's own profiles hold it. Check that before deleting it.
- **Wrong layer.** Drawing in a tracker, client reads outside the adapter, or a folder that requires one above it.
- **Comments.** The first comment of a module says what it does and how to use it. A comment that no longer matches the code is a finding, and so is one that tells history or runs past about 120 words. A client trick with no comment is one too.
- **Limits.** A raised limit, a new exception or an edited spec that lets the change pass is MAJOR, whatever the reason given.
