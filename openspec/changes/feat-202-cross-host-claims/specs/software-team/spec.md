## ADDED Requirements

### Requirement: Cross-host claims
With `cross_host_claims` true, a host SHALL take a `ready` issue only by posting a claim comment, reading all comments back and winning. A claim comment SHALL start with the hidden line `<!-- dnw-claim:v1 host=<id> nonce=<nonce> -->`, where `<id>` is a random 16 hex digit id kept in `$TEAM_STATE_DIR/host-id` and never derived from a host name, user name or path. Only comments by `label_actors` SHALL count. Among counted claims that are live, the lowest comment id SHALL win. A claim SHALL be stale when the newest claim `updated_at` on the issue exceeds its own by more than `claim_stale_minutes` (default 45); only GitHub stamps SHALL be used. Only the winner SHALL edit labels or start an engineer; a loser SHALL delete its comment and continue the tick. Any `gh` error, unreadable page or malformed claim by a counted author SHALL mean no start and a counted error. With the key false or absent the dispatcher SHALL make the same calls as before and create no claim file.

#### Scenario: Both hosts claim, the other is first
- **WHEN** another host's claim has the lower id when this host reads back
- **THEN** this host deletes its claim, edits no label and starts no engineer

#### Scenario: Both hosts claim, this host is first
- **WHEN** this host's claim has the lowest id
- **THEN** it claims the labels and starts the engineer

#### Scenario: Forged claim
- **WHEN** an author outside `label_actors` posts a claim with a lower id
- **THEN** it is ignored and the host wins

#### Scenario: Read failure
- **WHEN** the read-back fails on any page, or a counted author's claim is malformed
- **THEN** no label changes and no engineer starts, the error is counted, and the host's claim is withdrawn

#### Scenario: Feature off
- **WHEN** `cross_host_claims` is false
- **THEN** the call log equals the log of a config without the key, and no `host-id` file exists

### Requirement: Claim renewal, takeover and release
Each tick a host SHALL renew the claim of every `running`, `handoff` or `answered` run, after checking it still wins. A host that does not win SHALL kill the engineer if alive, mark the record `superseded`, keep the worktree, and SHALL NOT edit a label or PR, or any comment other than its own claim. A host whose claim is followed by another host's release marker SHALL count as not holding it. A claim SHALL be marked released (deleted if it never won) when its run ends as `pr`, `failed`, `blocked`, `question` or `superseded`, or when a handoff's issue is closed or no longer `claimed:eng`. A stale claim SHALL let another host take over.

#### Scenario: Renewal
- **WHEN** a run is live at a tick and its claim wins
- **THEN** the claim comment is edited and nothing else changes

#### Scenario: Stale takeover
- **WHEN** a claim was not renewed for longer than `claim_stale_minutes` and the issue is `ready` again
- **THEN** another host's claim wins

#### Scenario: Old host wakes
- **WHEN** a host whose claim was taken over ticks with its engineer still alive or finished
- **THEN** the engineer is stopped, the record is `superseded`, the worktree remains, and no label or PR call follows

#### Scenario: Old host wakes after the taker finished
- **WHEN** another host took over a stale claim, ran, and released its claim, and the old host then ticks
- **THEN** the old host is not the winner, stops its run, and makes no label, PR or foreign comment call

#### Scenario: Crash after posting
- **WHEN** a host died after posting a claim and before reading it back
- **THEN** its next tick deletes that claim, and a later claim by the same host is not blocked by it

#### Scenario: Release at the end
- **WHEN** a run ends in any way that is not a resumable handoff
- **THEN** its claim comment is marked released in the same tick
