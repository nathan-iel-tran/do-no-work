#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOKS="$REPO/claude/hooks"
fail=0
tmp="$(mktemp -d)"
export HOME="$tmp/home"
export CLAUDE_GUARD_LOG=/dev/null
mkdir -p "$HOME/.claude"
echo full > "$HOME/.claude/autonomy-level"

guard_kind() { jq -nc --arg c "$1" --arg d "$tmp" '{tool_input:{command:$c},cwd:$d}' | python3 "$HOOKS/push-guard.py" | cut -f1; }
gate_decision() {
  local got
  got=$(jq -nc --arg c "$1" --arg d "$tmp" '{tool_input:{command:$c},cwd:$d}' | bash "$HOOKS/autonomy-gate.sh" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecision // empty')
  echo "${got:-none}"
}

route() {
  local name=$1 want_guard=$2 want_gate=$3 cmd=$4 g d
  g=$(guard_kind "$cmd")
  d=$(gate_decision "$cmd")
  if [ "$g" = "$want_guard" ] && [ "$d" = "$want_gate" ]; then echo "ok   [$name] push-guard $g, autonomy-gate $d"; else echo "FAIL [$name] push-guard $g (want $want_guard), autonomy-gate $d (want $want_gate)"; fail=1; fi
}
deny() { route "$1" MAIN deny "$2"; }
ask() { route "$1" ASK ask "$2"; }
left_alone() { route "$1" OK none "$2"; }

ENQ='mutation { enqueuePullRequest(input: {pullRequestId: "PR_kwDOabc"}) { clientMutationId } }'
MERGE='mutation { mergePullRequest(input: {pullRequestId: "PR_kwDOabc", expectedHeadOid: "abc"}) { clientMutationId } }'
BRANCH='mutation { mergeBranch(input: {repositoryId: "R_x", base: "main", head: "x"}) { clientMutationId } }'
AUTO='mutation { enablePullRequestAutoMerge(input: {pullRequestId: "PR_kwDOabc"}) { clientMutationId } }'
ENQ_VARS='mutation($id: ID!) { enqueuePullRequest(input: {pullRequestId: $id}) { clientMutationId } }'

echo "-- GraphQL merge mutations"
deny enqueue-payload "gh api graphql -f query='$ENQ'"
deny enqueue-with-variables "gh api graphql -f query='$ENQ_VARS' -f id=PR_kwDOabc"
deny enqueue-raw-field "gh api graphql --raw-field query='$ENQ'"
deny enqueue-slash-graphql "gh api /graphql -f query='$ENQ'"
deny enqueue-full-url "gh api https://api.github.com/graphql -f query='$ENQ'"
deny enqueue-query-string "gh api 'graphql?x=1' -f query='$ENQ'"
deny enqueue-after-cd "cd /tmp && gh api graphql -f query='$ENQ'"
deny enqueue-in-bash-c "bash -c 'gh api graphql -f query=\"$ENQ_VARS\" -f id=PR_x'"
deny enqueue-with-env "GH_TOKEN=x gh api graphql -f query='$ENQ'"
deny merge-pull-request "gh api graphql -f query='$MERGE'"
deny merge-pull-request-full-url "gh api https://api.github.com/graphql -f query='$MERGE'"
deny merge-branch "gh api graphql -f query='$BRANCH'"
deny enable-auto-merge "gh api graphql -f query='$AUTO'"

deny enqueue-fragment "gh api 'graphql#x' -f query='$ENQ'"
deny enqueue-upper-case-scheme "gh api HTTPS://api.github.com/graphql -f query='$ENQ'"
deny enqueue-percent-encoded "gh api 'gra%70hql' -f query='$ENQ'"
deny enqueue-dot-segments "gh api 'x/../graphql' -f query='$ENQ'"
deny enqueue-double-slash "gh api '/api//graphql' -f query='$ENQ'"
deny enqueue-id-from-a-command-substitution "gh api graphql -f query='$ENQ_VARS' -f id=\$(gh pr view 5 --json id -q .id)"
deny enqueue-id-from-a-backtick "gh api graphql -f query='$ENQ_VARS' -f id=\`gh pr view 5 --json id -q .id\`"
deny enqueue-leading-dot-dot "gh api '../graphql' -f query='$ENQ'"
deny enqueue-leading-dot-dot-url "gh api 'https://api.github.com/../graphql' -f query='$ENQ'"

echo "-- redirections and comments are not arguments, quoted angle brackets are"
route quoted-angle-word-then-no-verify HOOK deny "git commit -m '>x' --no-verify"
deny quoted-angle-word-then-push-main "git push origin '>x' main"
deny redirect-then-push-main "git push origin main > /dev/null"
deny fd-redirect-then-push-main "git push origin main 2> /dev/null"
HASH='#'
route comment-does-not-hide-the-command MAIN deny "git push origin main $HASH ship it"
deny dup-redirect-then-push-main "git push origin main 2>&1"
deny and-redirect-then-push-main "git push origin main &> /dev/null"
deny and-and-then-push-main "true && git push origin main"
deny escaped-angle-then-background-then-push-main 'echo \>& git push origin main'
deny spaced-and-redirect-then-push-main "git push origin main >& out.log"
deny rest-put-merge-spaced-and-redirect-before-the-endpoint "gh api >& /dev/null repos/o/r/pulls/5/merge -X PUT"
left_alone rest-read-spaced-and-redirect "gh api repos/o/r/pulls/5 >& out.json"
left_alone rest-read-spaced-dup-redirect-before-a-flag "gh api repos/o/r/pulls/5 2>& 1 --jq .title"
deny rest-put-merge-pull-number-in-a-variable 'gh api -X PUT repos/o/r/pulls/$N/merge'
deny rest-put-merge-repo-and-number-in-variables 'gh api -X PUT "repos/$REPO/pulls/${N}/merge" -f merge_method=squash'
ask rest-write-endpoint-in-a-variable 'gh api -X PUT "repos/o/r/contents/$F" -f message=x'
deny rest-put-merge-line-continuation $'gh api repos/o/r/pulls/5/merge \\\n-X PUT'
deny rest-put-merge-dup-redirect-before-the-method "gh api repos/o/r/pulls/5/merge 2>&1 -X PUT"
deny rest-put-merge-and-redirect-before-the-method "gh api repos/o/r/pulls/5/merge &>/dev/null -X PUT"
deny rest-put-merge-fd-dup-to-a-file-before-the-method "gh api repos/o/r/pulls/5/merge >&/dev/null --method PUT"
deny rest-merge-dup-redirect-before-a-field "gh api repos/o/r/pulls/5/merge 2>&1 -f merge_method=squash"
deny rest-put-merge-dup-redirect-before-the-endpoint "gh api 2>&1 repos/o/r/pulls/5/merge -X PUT"
deny enqueue-dup-redirect-before-the-query "gh api graphql 2>&1 -f query='$ENQ'"
left_alone rest-read-dup-redirect-before-a-flag "gh api repos/o/r/pulls/5 2>&1 --jq .title"
left_alone rest-read-and-redirect "gh api repos/o/r/pulls/5 &> /dev/null"
left_alone rest-read-digit-ends-the-endpoint "gh api repos/o/r/pulls/5>/dev/null"
left_alone graphql-read-digit-ends-a-field "gh api graphql -f query='query { viewer { login } }' -F n=2>out"

echo "-- REST merge"
deny rest-put-merge-fragment "gh api -X PUT 'repos/o/r/pulls/5/merge#x'"
deny rest-put-merge-double-slash "gh api -X PUT repos/o/r/pulls/5//merge"
deny rest-put-merge-percent-encoded "gh api -X PUT 'repos/o/r/pulls/5/merg%65'"
deny rest-put-merge-dot-segment "gh api -X PUT 'repos/o/r/pulls/5/x/../merge'"
deny rest-put-merge-fragment-then-query "gh api -X PUT 'repos/o/r/pulls/5/merge#x?y=1'"
deny rest-put-merge-leading-dot-dot "gh api -X PUT '../repos/o/r/pulls/5/merge'"
deny rest-put-merge-sha-from-a-command-substitution "gh api -X PUT repos/o/r/pulls/5/merge -f sha=\$(git rev-parse HEAD)"
deny rest-put-merge-with-redirects "gh api -X PUT repos/o/r/pulls/5/merge >/dev/null 2>&1"
deny rest-put-merge-redirect-before-the-method "gh api repos/o/r/pulls/5/merge 2>/dev/null -X PUT"
deny rest-put-merge-redirect-before-the-endpoint "gh api >/dev/null repos/o/r/pulls/5/merge -X PUT"
deny rest-put-merge-spaced-redirect-before-the-endpoint "gh api > /dev/null repos/o/r/pulls/5/merge -X PUT"
deny rest-put-merge-spaced-fd-redirect-before-the-endpoint "gh api 2> /dev/null repos/o/r/pulls/5/merge -X PUT"
deny rest-put-merge-input-redirect-before-the-endpoint "gh api < body.json repos/o/r/pulls/5/merge -X PUT --input -"
deny rest-put-merge-redirect-between-method-and-endpoint "gh api -X PUT > out repos/o/r/pulls/5/merge"
deny enqueue-spaced-redirect-before-the-endpoint "gh api > /dev/null graphql -f query='$ENQ'"
deny rest-put-merge-comment-after "gh api -X PUT repos/o/r/pulls/5/merge $HASH merge it"
deny rest-put-merge-short-flag-cluster "gh api repos/o/r/pulls/5/merge -iX PUT"
deny rest-put-merge-short-flag-cluster-first "gh api -iX PUT repos/o/r/pulls/5/merge"
deny rest-put-merge-short-flag-cluster-attached "gh api repos/o/r/pulls/5/merge -iXPUT"
deny rest-merge-field-in-a-short-flag-cluster "gh api repos/o/r/pulls/5/merge -if merge_method=squash"
deny rest-put-merge "gh api -X PUT repos/o/r/pulls/5/merge -f merge_method=squash"
deny rest-put-merge-method-flag "gh api --method PUT repos/o/r/pulls/5/merge"
deny rest-put-merge-method-eq "gh api --method=PUT repos/o/r/pulls/5/merge"
deny rest-put-merge-lowercase "gh api -X put repos/o/r/pulls/5/merge"
deny rest-put-merge-query-string "gh api -X PUT 'repos/o/r/pulls/5/merge?merge_method=squash'"
deny rest-put-merge-trailing-slash "gh api -X PUT repos/o/r/pulls/5/merge/"
deny rest-put-merge-full-url "gh api -X PUT https://api.github.com/repos/o/r/pulls/5/merge"
deny rest-put-merge-leading-slash "gh api -X PUT /repos/o/r/pulls/5/merge"
deny rest-merge-by-field-only "gh api repos/o/r/pulls/5/merge -f merge_method=squash"
deny rest-branch-merge "gh api repos/o/r/merges -f base=main -f head=x"
deny rest-update-branch "gh api -X PUT 'repos/o/r/pulls/5/update-branch?x=1'"

echo "-- a query the hook cannot read asks"
ask graphql-input-file "gh api graphql --input q.json"
ask graphql-input-eq "gh api graphql --input=q.json"
ask graphql-input-heredoc $'gh api graphql --input - <<\'EOF\'\n{"query":"mutation { enqueuePullRequest(input: {pullRequestId: \\"PR_x\\"}) { clientMutationId } }"}\nEOF'
ask graphql-field-from-file "gh api graphql -F query=@q.graphql"
ask graphql-field-from-stdin "gh api graphql -F query=@-"
ask graphql-command-substitution "gh api graphql -f query=\"\$(cat q.graphql)\""
ask graphql-backtick "gh api graphql -f query=\"\`cat q.graphql\`\""
ask graphql-brace-expansion "gh api graphql -f query=\"\${Q}\""
ask graphql-query-is-a-variable "gh api graphql -f query=\"\$Q\""
ask graphql-full-url-input "gh api https://api.github.com/graphql --input q.json"
SQ="'"
ask graphql-name-from-a-shell-variable 'A=enqueuePullRequest; gh api graphql -f query="mutation { $A(input: {pullRequestId: 1}) { clientMutationId } }"'
ask graphql-ansi-c-quoted-name "gh api graphql -f ${SQ}query=mutation { enq${SQ}\$${SQ}\\x75${SQ}${SQ}euePullRequest(input: {pullRequestId: 1}) { clientMutationId } }${SQ}"
ask graphql-whole-field-in-a-variable "F=${SQ}query=mutation { enqueuePullRequest(input: {pullRequestId: 1}) { clientMutationId } }${SQ}; gh api graphql -f \"\$F\""
ask graphql-brace-expansion-builds-the-name 'gh api graphql -fquery="mutation { enq"{ueue,ueue}"PullRequest(input: {pullRequestId: 1}) { clientMutationId } }"'
ask graphql-brace-expansion-in-a-raw-field 'gh api graphql --raw-field=query="mutation { enq"{ueue,ueue}"PullRequest(input: {pullRequestId: 1}) { clientMutationId } }"'
ask graphql-brace-range 'gh api graphql -f query=x{1..2}'
ask graphql-glob-in-the-query 'gh api graphql -f query=mut*'
ask endpoint-from-a-command-substitution "gh api \$(echo graphql) -f query='$ENQ'"
ask endpoint-from-a-backtick "gh api \`echo graphql\` -f query='$ENQ'"
ask rest-endpoint-from-a-command-substitution 'gh api $(echo repos/o/r/pulls/5/merge) -X PUT'
ask endpoint-part-from-a-command-substitution "gh api repos/o/r/pulls/\$(echo 5)/merge -X PUT"
ask endpoint-glob-question-mark "gh api 'graph?ql' -f query='$ENQ'"
ask endpoint-glob-bracket "gh api graphq[l] -f query='$ENQ'"
ask endpoint-glob-star "gh api graph* -f query='$ENQ'"
ask api-with-no-endpoint "gh api -f query='$ENQ'"
ask rest-merge-method-from-a-backtick 'gh api repos/o/r/pulls/5/merge `echo -X PUT`'
ask rest-merge-method-from-a-command-substitution 'gh api repos/o/r/pulls/5/merge $(echo -X PUT)'
ask rest-merge-method-from-a-variable 'M="-X PUT"; gh api repos/o/r/pulls/5/merge $M'
ask rest-merge-method-from-a-brace-expansion 'gh api repos/o/r/pulls/5/merge {-X,PUT}'
ask rest-merge-method-from-braces-with-a-redirect-in-a-value 'gh api {-X,PUT} repos/o/r/pulls/5/merge --jq .a>b'
ask rest-merge-method-from-a-variable-with-a-redirect-in-a-value 'M="-X PUT"; gh api $M repos/o/r/pulls/5/merge --jq .a>b'
ask graphql-unquoted-command-substitution 'gh api graphql -f query=$(cat q.graphql)'
ask graphql-unquoted-backtick 'gh api graphql -f query=`cat q.graphql`'
ask graphql-no-query-field "gh api graphql -F n=1"
ask graphql-empty-query-field "gh api graphql -f query="
ask graphql-expansion-outside-the-query "gh api graphql -f query='query { viewer { login } }' -F owner=\"\$OWNER\""

echo "-- reads and unrelated calls are left alone"
left_alone graphql-read-with-variable "gh api graphql -f query='query(\$n: Int!) { viewer { login } }' -F n=1"
left_alone graphql-read-plain "gh api graphql -f query='query { viewer { login } }'"
left_alone graphql-read-escaped-variable "gh api graphql -f query=\"query(\\\$n: Int!) { viewer { login } }\" -F n=1"
left_alone graphql-other-mutation "gh api graphql -f query='mutation { addComment(input: {subjectId: \"x\", body: \"y\"}) { clientMutationId } }'"
left_alone rest-merge-state-read "gh api repos/o/r/pulls/5/merge"
left_alone rest-merge-state-read-query "gh api 'repos/o/r/pulls/5/merge?x=1'"
left_alone rest-pull-read "gh api repos/o/r/pulls/5"
left_alone rest-read-with-jq-and-header "gh api repos/o/r/pulls/5 -H 'Accept: application/json' --paginate --jq .title"
left_alone rest-merge-state-read-with-include "gh api -i repos/o/r/pulls/5/merge"
left_alone rest-read-stderr-to-dev-null "gh api repos/o/r/pulls/5 --jq .title 2>/dev/null"
left_alone rest-read-redirect-to-file "gh api repos/o/r/pulls/5 > out.json"
left_alone rest-read-both-streams-to-dev-null "gh api user >/dev/null 2>&1"
left_alone rest-read-in-a-substitution-with-redirect "x=\$(gh api repos/o/r/pulls/5 --jq .title 2>/dev/null)"
left_alone rest-read-redirect-in-a-condition "if gh api repos/o/r >/dev/null; then echo ok; fi"
left_alone rest-write-body-from-a-here-string "gh api -X POST repos/o/r/issues --input - <<< '{\"title\":\"x\"}'"
left_alone rest-write-body-from-a-file "gh api -X POST repos/o/r/issues --input - < body.json"
left_alone rest-write-body-from-a-heredoc $'gh api -X POST repos/o/r/issues --input - <<\'EOF\'\n{"title":"x"}\nEOF'
left_alone rest-read-quoted-angle-bracket "gh api repos/o/r/pulls/5 --jq '.n > 1'"
left_alone rest-read-spaced-redirect-before-the-endpoint "gh api > out.json repos/o/r/pulls/5"
left_alone rest-read-angle-in-a-flag-value "gh api repos/o/r/pulls/5 --jq .n>1"
left_alone rest-read-trailing-comment "gh api repos/o/r/pulls/5 $HASH the pull request"
left_alone rest-write-body-from-a-spaced-dash-heredoc $'gh api -X POST repos/o/r/issues --input - <<- \'EOF\'\n{"title":"x"}\nEOF'
left_alone rest-read-process-substitution-input "gh api user --input - < <(echo x)"
left_alone rest-read-unquoted-query-string "gh api repos/o/r/pulls?per_page=100"
left_alone rest-read-owner-repo-placeholders 'gh api repos/{owner}/{repo}/pulls'
left_alone rest-read-quoted-query-string "gh api 'repos/o/r/issues?state=open&per_page=1'"
left_alone rest-pull-edit "gh api repos/o/r/pulls/5 -f title=x"
left_alone pr-merge-left-to-the-gate "gh pr merge 5 --squash"

exit $fail
