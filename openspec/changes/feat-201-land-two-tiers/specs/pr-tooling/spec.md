## ADDED Requirements

### Requirement: Digest without a veto window
`fleet-digest daily` SHALL replace the veto-window section of the earlier `fleet-digest daily` requirement: it SHALL print no `Veto window:` section, SHALL list an open PR whose `land.sh check` ends `HOLD-WAIT` under `Holds:` and a PR that ends `NEEDS-CARD` or `NEEDS-OWNER` under `Cards waiting:`, and with nothing to report SHALL print `Nothing merged or on hold since <since>.`. `fleet-digest spotcheck` SHALL also skip a merged PR whose current intent card says `Tier: ask`.

#### Scenario: Guard PR waits on the yes
- **WHEN** an open PR's `land.sh check` ends `HOLD-WAIT <url>`
- **THEN** the PR is listed under `Holds:` as waiting on the owner's yes and no hours-left line is printed
