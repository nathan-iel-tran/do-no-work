## Approach
One more step in the question path, and everything that decides what happens next stays in bash, `gh` and `jq`. The model reads context and writes one JSON object; it never labels, comments, edits or chooses who may answer. Names, paths and record fields below are fixed. This file extends `feat-36-software-team/design.md` and `feat-37-team-question/design.md` and changes nothing there that it does not name.

```
question result --> cap reached? --yes--> blocked, needs-human (unchanged)
        | no
        v
chief_answers true? --no--> post team question (unchanged)
        | yes
        v
owner-only topic? / chief.md or approved text missing? --yes--> escalate
        | no
        v
claude -p --agent chief-answer (stdin, no tools, chief_answer_seconds)
        |
   valid JSON? --no--> escalate (reason names the cause)
        | yes
   decision answer --> post "## team answer (chief)", record answered --> resume engineer (same tick)
   decision escalate --> post team question + reason line, question label (owner flow)
```

## Where it runs
`finalize_question` runs while the tick reaps finished runs, before `schedule`. The chief pass runs there, synchronously, under the tick lock, and `run_bounded` caps it at `chief_answer_seconds` (default 300). A tick that reaps several questions runs the passes one after another. The resume of an `answered` record is part of `resume_pass`, which `schedule` runs next, so the engineer restarts in the same tick when a slot is free. `max_run_minutes` bounds the engineer only; it does not include the pass. `--dry-run` reaps nothing, so it never runs the pass.

## The pass
`claude -p --agent chief-answer --tools "" --strict-mcp-config --disable-slash-commands --permission-mode dontAsk --max-turns 4 --no-session-persistence --output-format json --json-schema <schema> "<fixed prompt>"`, with `DNW_TEAM_ROLE=chief-answer`, from an empty scratch directory (never the worktree), standard input from a file, standard output to a file. `--tools ""` removes every built-in tool and `--strict-mcp-config` with no `--mcp-config` removes every MCP server, so the pass can read nothing but its input and can change nothing. The model comes from the agent file (`sonnet`). `--max-turns` is 4 because `--json-schema` structured output was seen to use 3 turns for a one-shot reply, and a limit of 2 risks an `error_max_turns` envelope, which would escalate a question for no reason. The fixed prompt carries only the fence token and the instruction to reply with the JSON object; no issue, question or file text is ever in an argument. `claude -p` reads standard input as the prompt body.

## Input (standard input)
Written by the dispatcher into one file, in this order:

| Section | Source | Trust | Clip |
|---|---|---|---|
| owner instructions | `$TEAM_CONFIG_DIR/chief.md` | trusted, outside the fence | 20000 bytes |
| question | the engineer's validated question | fenced, untrusted | 4000 (already capped) |
| issue | `runs/<key>.approved` (the approved title and body kept at the first claim) | fenced | 12000 |
| handoff | `<worktree>/.claude/HANDOFF.md` | fenced | 8000 |
| repo rules | `CLAUDE.md` on `origin/HEAD` in the clone cache (a note when there is none) | fenced | 12000 |
| lessons | `$TEAM_CONFIG_DIR/lessons/*.md` whose strict front matter names exactly the repo in `repos`, has only pull requests of the repo in `sources` and is not `stale: true`, most sources first, then newest `last_verified`, then file name, at most 8 | fenced | 6000 |
| memory index | `memory_index` from config when set and readable, first 80 lines | fenced | 6000 |

A clipped section ends with a line `[clipped]`. Each fenced section goes through `team_fenced_file` with the pass's one `team_fence` token; a fence collision in any section is an escalation. The repo's `CLAUDE.md` is read from the clone cache at the default branch, not from the worktree, because the engineer can edit the worktree. The owner's daily log is not included. REPOS-style context is not a config key today; the memory index and `chief.md` carry it, and a dedicated key is a follow-up.

## Output and validation
The envelope printed by `--output-format json` must have `type` `result`, `subtype` `success` and `is_error` false, and the reply is its `structured_output` field, the object `--json-schema` makes the CLI return. The `result` text is never read: depending on the CLI version it holds the same JSON as a string or prose about it, and a pass whose envelope has no `structured_output` object escalates. A real run of the exact flags printed an envelope with the keys `api_error_status`, `credential_expires_at`, `duration_api_ms`, `duration_ms`, `fast_mode_disabled_reason`, `fast_mode_state`, `first_content_frame_ms`, `is_error`, `modelUsage`, `num_turns`, `permission_denials`, `queued_turn_count`, `result`, `result_index`, `safety_stops`, `session_id`, `stop_reason`, `structured_output`, `subagent_stats`, `subtype`, `terminal_reason`, `time_to_request_ms`, `total_cost_usd`, `ttft_ms`, `ttft_stream_ms`, `type`, `usage` and `uuid`. The object is valid only when it has exactly `decision`, `answer` and `reason`, `decision` is `answer` or `escalate` and the other two are strings. For `answer`: the text with control characters other than tab and newline removed has a non-space character, is at most 4000 bytes and does not contain the fence token. A `reason` is flattened to one line and clipped to 500 characters; an `escalate` with an empty reason gets `no reason given`. `--json-schema` is passed so the model is steered to the shape, but the script's `jq` check is the only authority: the pass could print anything.

Every other outcome is an escalation with a reason the dispatcher writes: `the chief answer pass failed: claude exited <n>`, `timed out after <n>s`, `printed nothing`, `claude reported an error (<subtype>)`, `not a claude result`, `the pass returned no structured_output`, `the reply was not the expected JSON object`, `the answer is empty`, `the answer is over 4000 bytes`, `the answer holds the fence token`, `chief.md is missing or empty`, `the approved issue text is missing`, `fence collision in the <section>`, `the question touches <topic>, which only the owner decides`.

## Owner-only topics
Checked before `claude` runs, by one case-insensitive extended regex over the question text (`OWNER_ONLY`): credentials and secrets (`password`, `passphrase`, `credential`, `secret`, `api key`, `private key`, `access token`), production (`production deploy`, `deploy to prod`, `production release`, `prod database`), data deletion (`drop table`, `drop database`, `delete ... data|records|rows|users|database`), guard and review machinery (`guard hook`, `autonomy`, `deny rule`, `settings.json`, `branch protection`, `claude-review`, `review workflow`, `force push`) and money (`billing`, `invoice`, `payment`, `pricing`). A match escalates with the topic as the reason. It is a floor, not the policy: false positives cost the owner a minute and fall back to today's flow, and the model's own escalation rules (product, design, scope, client, low confidence, anything `chief.md` reserves) cover what a regex cannot. The question text is engineer-written from untrusted issue text, so the list is not trusted to be sufficient; it is one more layer.

## Answer path
1. Post `## team answer (chief)`, a blank line and the answer from a file with `--body-file`. The id comes from the URL `gh issue comment` prints, exactly as for a question.
2. `team_record`: `status` `answered`, `questions + 1`, `question` (clipped text), `answer_comment` (the id), `answer_text` (the validated answer), `ended`, and `chief_log += {at, outcome:"answered", comment}`.
3. `claimed:eng` stays; no label changes. The worktree stays.
4. `resume_list` now returns `handoff` and `answered` records with their status. `try_resume` for `answered`: the same issue-open, `claimed:eng`, no `needs-human`, repo-allowed and kept-text checks as a handoff resume; then it writes `$SCRATCH/answer.txt` as `From chief of staff:` and the recorded `answer_text`, `begin_record ... answer`, and `launch ... answer`, which writes `issue.md` from the kept text, fences `answer.txt` into `answer.md` and starts the engineer with the existing answer-resume prompt.
5. `begin_record` for `answer` keeps `questions` and `chief_log` and deletes `question`, `question_comment`, `answer_comment` and `answer_text`. The id lives on in the `chief_log` entry.

A failure in step 1 or 2 concludes the run `failed` (`cannot post the chief answer`, `cannot read the chief answer comment id`, `cannot record the chief answer`), which adds `needs-human` like every other failure. When the comment was posted and only the record failed, the run log gets a line with the posted comment's URL and the cause, and the failure reason, hence the `needs-human` comment, names the URL, so the owner can find the public text. The same holds for a posted `team question` that cannot be recorded.

## Public text
The answer and the escalation reason are posted to a public issue and written by a model that has read untrusted text and private notes, so both pass two gates in the dispatcher before they reach GitHub.
- Defanging. Every `@` before a word character, every `#` before a digit (issue references, `org/repo#n`, closing keywords then link nothing), `GH-<n>`, every `://`, `www.`, every `](` and every `<` gets a zero width space after it, so no mention, cross reference, autolink, markdown link or image, or HTML tag is live. The words stay readable. Only the posted comment and the recorded reason are defanged; the engineer receives the validated answer as the model wrote it (fenced as data), so package names such as `@types/node`, URLs and generics it copies into code stay exact.
- Private notes. For a repo that `gh repo view --json visibility` does not report as `PRIVATE` (a failed lookup counts as public), an answer or reason is not posted when, with case folded and whitespace collapsed, it holds any run of 40 characters of `chief.md` or of the memory index text sent to the pass, or any line of those files of at least 8 characters once list and heading marks are dropped. An answer that does so is escalated with the reason `the answer copied text from your private notes, so it was not posted to a public repo` (an awk failure is escalated too, as `could not be checked`); a model reason that does so is replaced by `the reason copied text from your private notes and was withheld`. This catches copying, not paraphrase; the agent file still tells the pass never to repeat private notes.

## Trust
- The answer reaches the engineer from the dispatcher's own record, not from a read of GitHub. The posted comment is the public copy and its id is recorded for the audit trail and the status line. The bot and the owner share one `gh` account, so an author check could not tell a chief comment from the owner's; the record can.
- Because no comment is ever parsed for `team answer (chief)`, a lookalike from anyone, including an allowed author, cannot become a chief answer or move any boundary. The owner path is unchanged: an escalated question is answered only by `label_actors` authors after the recorded `question_comment` id.
- Input that tries to steer the pass fails by construction: the dispatcher acts on `decision`, `answer` and `reason` only after they validate, an answer is posted as plain comment text and reaches the engineer as fenced data, and the engineer still treats `answer.md` as untrusted.
- The answer is public on a public repo. The agent file says never to repeat private notes, hostnames or personal data, and the script blocks verbatim copies of `chief.md` and the memory index (see Public text). A paraphrase cannot be detected. This is the main residual risk and the reason `chief_answers` exists.
- No new write path for the model, no new label, no change to who may apply `ready` or what the engineer may run.

## Rounds
`questions` counts rounds: a chief answer increments it exactly as a posted question does, and the cap check at the top of `finalize_question` runs before any chief pass. With the cap at 2, an issue can have two chief answers, or one and one escalation, or two escalations, and the third question is `blocked` with `needs-human`.

## Run record
New fields, written by the dispatcher only, read by `team-status`:
- `chief_log`: array of `{at, outcome:"answered", comment}` and `{at, outcome:"escalated", reason}`. Appended on each consulted question; reset to `[]` with `questions` when a run starts fresh in a new worktree; kept on resumes. Absent when `chief_answers` is false.
- `answer_comment`, `answer_text`: only while `status` is `answered`.
- Status `answered`: the run is waiting for the next resume pass.

## Status
`team-status` ranks `answered` right after `question`, shows its question text, appends `answered=<a> escalated=<e>` to a run that has `chief_log` entries and, after the `questions` line, prints `chief  <a> answered, <e> escalated in the last 7 days` when any record has entries; the window is computed from each entry's `at`, with no `gh` or `claude` call.

## Config
`chief_answers` (boolean, default `true`) and `chief_answer_seconds` (integer at least 1, default 300), validated in `_TEAM_CFG_CHECKS` and `_TEAM_CFG_DEFAULTS`. The seconds key exists so the cap is the owner's to set and a test can use 1 second.

## Interactive chief
`chief.md` keeps its `Questions` section. One added sentence: a `team question` comment that ends `Chief of staff escalated this to you: <reason>` is the owner's to answer, so the chief puts the question and the reason to the owner and does not answer it from memory alone; it still relabels `ready` and removes `question` after the owner answers in the thread.

## Testing
`tests/team_chief_answer_test.sh` is a new suite with its own fixture (a trimmed copy of the dispatch suite's fake `gh` and `claude`, because PR 75 is splitting `team_dispatch_test.sh` into suites and the shared fixture is not on main yet). The fake `claude` handles `--agent chief-answer` by saving its argv, its standard input and its working directory and printing whatever `FAKE_CHIEF_*` says: a valid envelope, prose, an extra key, an error envelope, nothing, a non-zero exit, or a sleep. Mandatory cases: answer path (comment text, recorded id, resume with the answer fenced, same worktree, `claimed:eng` kept); escalate path with the reason line; every invalid output and a timeout escalate; owner-only topic never runs `claude`; missing `chief.md` and missing approved text escalate; injected text in the issue and the question changes nothing; a lookalike `## team answer (chief)` comment is never in `answer.md`; chief answers count toward the cap; `chief_answers: false` is the old behaviour; the question, issue text and `chief.md` are on standard input and in no argument; lessons are filtered by repo and `stale`.

## Open items
- `claude/agents/chief-answer.md` decides what is escalated, but `dnw-apply`'s alert list holds only `bin/team-dispatch`, `bin/team-lib.sh` and `claude/agents/eng.md`. Adding it changes `bin/dnw-apply` and its test; left for the owner to decide.
- A `repos_context` key (REPOS-style notes per repo) would give the pass more to answer from than `CLAUDE.md` and the memory index.
- After PR 75 merges, `tests/team_chief_answer_test.sh` can source `tests/team_dispatch_fixture.sh` instead of carrying its own fakes.
- Archive order: `feat-37` (done), `feat-39`, `feat-41`, then this change; it modifies only requirements feat-37 added.
