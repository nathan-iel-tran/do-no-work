## Decisions
- One implementation: `land.sh chain` validates; `check` calls the function and `review-pass` calls the subcommand at `$HOME/.claude/skills/land/land.sh`. No environment override of that path.
- Chain limit 5 links (one full, four deltas). Three BLOCKs are the per-PR cap, so a PR rarely needs more than three delta rounds; one more is slack. Past 5 the unread-by-a-full-review surface is large enough that a fresh full review is the cheaper answer.
- Ancestry and delta contents come from the GitHub compare API (`status` of `<link head>...<PR head>` is `ahead` or `identical`; `<prev>...<head>` must be `ahead`), so no clone is needed and a force-pushed-away head fails as `diverged`.
- A delta is refused when it touches any path `tier_of` does not call auto, or any workflow or action path (the weakening detector compares against the merge base and is not run per delta), or when GitHub lists 300 or more files. Such PRs keep a fresh full review.
- The `Reviewer model:` line is the reviewer's own statement; it stops an honest Sonnet delta from counting by accident. It is not proof, like the agent id.
- A BLOCK is never a link. After a BLOCK the chain restarts from a new full review, which must carry the `Prior:` lines the ledger asks for; the ledger check reads the first link.
