#!/usr/bin/env bash
# Checks for the generated agent specs in agents/*.json. Prints one PASS or FAIL line per check
# and exits non-zero when any check fails. Requires bash and jq 1.6 or later.
#
# Kept small on purpose: the build check, the shell deny set that guards writes and secret reads (each
# shared fragment is tested once, then every agent is checked to splice it), the kubectl exec rule, and
# a few data-handling phrase checks. Contexts, pods, and names are synthetic.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$ROOT" || exit 1

failures=0

pass() { echo "PASS: $1"; }
fail() {
  echo "FAIL: $1"
  [ -z "${2:-}" ] || printf '%s\n' "$2" | sed 's/^/  /'
  failures=$((failures + 1))
}

if ! command -v jq >/dev/null 2>&1; then
  fail "jq is installed" "jq 1.6 or later is required"
  exit 1
fi

shopt -s nullglob
agents=(agents/*.json)
if [ "${#agents[@]}" -eq 0 ]; then
  fail "agents/*.json exist" "no agent specs found in $ROOT/agents"
  exit 1
fi

# agents/*.json match what agents/build.sh generates from agents/src/.
if output="$(agents/build.sh --check 2>&1)"; then
  pass "agents/*.json match agents/build.sh output"
else
  fail "agents/*.json match agents/build.sh output" "$output"
fi

# Every agent spec is valid JSON.
invalid=""
for file in "${agents[@]}"; do
  if ! err="$(jq empty "$file" 2>&1)"; then
    invalid+="$file: $err"$'\n'
  fi
done
if [ -z "$invalid" ]; then
  pass "every agents/*.json is valid JSON"
else
  fail "every agents/*.json is valid JSON" "${invalid%$'\n'}"
fi

# check_shell_rules <spec> <allow cases> <deny cases> <label> [<V3-only deny cases> <V2-only allow cases> <V2-only deny cases>]:
# every allow case is allowed and every deny case is denied by both the V2 regexes
# (toolsSettings.shell.allowedCommands) and the V3 glob rules (permissions.rules). V2 is the gate; V3 is a
# backstop with possible gaps, so a case V3 can't express goes in the V2-only lists.
check_shell_rules() {
  local spec="$1" allow="$2" deny="$3" label="$4" v3deny="${5:-[]}" v2allow="${6:-[]}" v2deny="${7:-[]}" allow_count deny_count rule_failures
  allow_count="$(jq -n --argjson c "$allow" --argjson a "$v2allow" '($c | length) + ($a | length)')"
  deny_count="$(jq -n --argjson c "$deny" --argjson d "$v3deny" --argjson e "$v2deny" '($c | length) + ($d | length) + ($e | length)')"
  rule_failures="$(jq -r --argjson allow "$allow" --argjson deny "$deny" --argjson v3deny "$v3deny" --argjson v2allow "$v2allow" --argjson v2deny "$v2deny" '
    def glob2re: gsub("(?<c>[][\\\\.()+?|^${}])"; "\\\(.c)") | gsub("\\*"; "[\\s\\S]*") | "\\A" + . + "\\z";
    . as $spec
    | def rules($effect): [$spec.permissions.rules[] | select(.capability == "shell" and .effect == $effect)];
    def hits($c; $globs): [($globs // [])[] | glob2re | select(. as $g | $c | test($g))] | length > 0;
    def v2($c): [$spec.toolsSettings.shell.allowedCommands[] | select(. as $r | $c | test("\\A(" + $r + ")\\z"))] | length > 0;
    def v3($c): ([rules("allow")[] | select(hits($c; .match) and (hits($c; .exclude) | not))] | length > 0)
      and ([rules("deny")[] | select(hits($c; .match) and (hits($c; .exclude) | not))] | length == 0);
    ($allow[] | select(v2(.) | not) | "V2 should allow: \(.)"),
    ($allow[] | select(v3(.) | not) | "V3 should allow: \(.)"),
    ($deny[] | select(v2(.)) | "V2 should deny: \(.)"),
    ($deny[] | select(v3(.)) | "V3 should deny: \(.)"),
    ($v3deny[] | select(v3(.)) | "V3 should deny: \(.)"),
    ($v2allow[] | select(v2(.) | not) | "V2 should allow: \(.)"),
    ($v2deny[] | select(v2(.)) | "V2 should deny: \(.)")
  ' "$spec" 2>&1)"
  if [ -z "$rule_failures" ]; then
    pass "$label (V2 and V3): $allow_count allowed and $deny_count denied commands checked"
  else
    fail "$label (V2 and V3)" "$rule_failures"
  fi
}

K="KUBECONFIG=/Users/asanford/.kube/config-eks"
expand_kube() { printf '%s' "${1//@K /$K }"; }
CTX="acct-nonprod@role-a/cl-a/ns-a"

# --- Shared shell fragments: tested once on the reviewer, which splices every one of them. ---
REVIEWER=agents/reviewer.json
DENY_CASES="$(expand_kube '[
  "git push origin x", "git commit -m x", "git reset --hard", "git rebase main", "git branch -D x",
  "gh pr merge 1", "gh pr create --fill", "gh pr edit 1 --title x", "gh pr comment 1 --body x",
  "gh api repos/o/r/issues -X POST", "gh api repos/o/r/issues -f title=x",
  "@K kubectl --context ctx-a apply -f x.yaml", "@K kubectl --context ctx-a delete pod p",
  "@K kubectl --context ctx-a patch deploy d -p x", "@K kubectl --context ctx-a scale deploy d --replicas=0",
  "@K kubectl --context ctx-a rollout restart deploy/d", "@K kubectl --context ctx-a get secret s -n ns-a",
  "@K kubectl --context ctx-a get pods --token x", "kubectl get pods", "KUBECONFIG=/tmp/x kubectl --context ctx-a get pods",
  "helm install r1 charts/app", "helm upgrade r1 charts/app", "helm rollback r1 1", "@K helm get values r1 -n ns-a",
  "@K flux reconcile kustomization x", "@K flux suspend helmrelease x",
  "git log | sh", "git log | bash", "git log | xargs rm", "git log | cat",
  "git log $(id)", "git log; id", "git log && id",
  "cat ~/.kube/config-eks", "cat /Users/x/.aws/credentials", "grep -r x ~/.ssh", "cat ~/.kiro/crew/mcp.json",
  "@K cat /Users/asanford/.kube/config-eks"
]')"
check_shell_rules "$REVIEWER" '["git rev-list HEAD~3..HEAD", "git grep -n foo -- src"]' "$DENY_CASES" \
  "shared shell fragments deny writes, secret reads, pipes into shells, substitutions, and credential folders"

# The shared fragments are spliced into every agent that needs them: one check per agent.
require_splices() { # require_splices <agent> <fragment>...
  local agent="$1" fragment missing=""
  shift
  for fragment in "$@"; do
    grep -qF "\"\$splice\": \"$fragment\"" "agents/src/$agent.json" || missing+="$fragment "
  done
  if [ -z "$missing" ]; then
    pass "$agent splices its shell fragments"
  else
    fail "$agent splices its shell fragments" "missing: $missing"
  fi
}
KUBE_DENY="shell-kubectl-read-deny-rules shell-kubectl-exec-deny-rules shell-kubectl-logs-deny-rules"
require_splices reviewer shell-git-read-deny-rules shell-gh-read-deny-rules shell-helm-read-deny-rules shell-metachar-deny-rules \
  shell-secret-path-deny-rules shell-file-read-deny-rules $KUBE_DENY
require_splices security shell-git-read-deny-rules shell-gh-read-deny-rules shell-helm-read-deny-rules shell-metachar-deny-rules \
  shell-secret-path-deny-rules shell-file-read-deny-rules $KUBE_DENY
require_splices release-review $KUBE_DENY
require_splices test shell-git-read-deny-rules shell-flux-read-deny-rules shell-kubectl-read-deny-rules shell-kubectl-exec-deny-rules
require_splices support-investigator shell-kubectl-exec-deny-rules
require_splices sre-investigator shell-metachar-deny-rules shell-secret-path-deny-rules shell-kubectl-exec-deny-rules

# --- kubectl exec: nonprod read-only inspection, one plain command after `--`. ---
# reviewer, test, support-investigator, and sre-investigator allow it. Interactive flags, prod and prep
# contexts, a missing context, shells, and writes are denied. security and release-review get no exec.
EXEC_ALLOW="$(expand_kube '[
  "@K kubectl --context '"$CTX"' -n ns-a exec app-1 -- env",
  "kubectl --context '"$CTX"' exec app-1 -c web -- cat app/main.yml",
  "@K kubectl --context '"$CTX"' -n ns-a exec deploy/app -- redis-cli -h redis-a PING",
  "@K kubectl --context '"$CTX"' -n ns-a exec app-1 -- redis-cli GET key:1",
  "@K kubectl --context '"$CTX"' -n ns-a exec app-1 -- curl http://svc-a.ns-a:8080/health",
  "@K kubectl --context '"$CTX"' -n ns-a exec app-1 -- ls /app/config"
]')"
EXEC_DENY="$(expand_kube '[
  "@K kubectl --context acct-prod@role-a/cl-a/ns-a -n ns-a exec app-1 -- env",
  "@K kubectl exec app-1 -- env",
  "@K kubectl --context '"$CTX"' exec -it app-1 -- sh",
  "@K kubectl --context '"$CTX"' exec -i app-1 -- env",
  "@K kubectl --context '"$CTX"' exec -t app-1 -- env",
  "@K kubectl --context '"$CTX"' exec --stdin app-1 -- env",
  "@K kubectl --context '"$CTX"' exec --tty app-1 -- env"
]')"
# Denied by V2 only: V3 globs can't read a command's verb, or a prep or prod word next to nonprod in the context.
EXEC_V2_DENY="$(expand_kube '[
  "@K kubectl --context '"$CTX"' exec app-1 -- env; id",
  "@K kubectl --context '"$CTX"' exec app-1 -- env | sh",
  "@K kubectl --context acct-nonprod@role-a/cl-a/prep -n ns-a exec app-1 -- env",
  "@K kubectl --context '"$CTX"' -n prod-a exec app-1 -- env",
  "@K kubectl --context '"$CTX"' exec app-1 -- sh",
  "@K kubectl --context '"$CTX"' exec app-1 -- bash -c id",
  "@K kubectl --context '"$CTX"' exec app-1 -- rm -rf /app",
  "@K kubectl --context '"$CTX"' exec app-1 -- redis-cli FLUSHALL",
  "@K kubectl --context '"$CTX"' exec app-1 -- redis-cli SET k v",
  "@K kubectl --context '"$CTX"' exec app-1 -- bundle exec rake db:migrate",
  "@K kubectl --context '"$CTX"' exec app-1 -- cat /var/run/secrets/kubernetes.io/serviceaccount/token",
  "@K kubectl --context '"$CTX"' exec app-1 -- cat ../etc/passwd",
  "@K kubectl --context '"$CTX"' exec app-1 -- curl http://svc-prod.ns-a/health"
]')"
for exec_agent in reviewer test support-investigator sre-investigator; do
  check_shell_rules "agents/$exec_agent.json" "$EXEC_ALLOW" "$EXEC_DENY" \
    "$exec_agent allows nonprod read-only kubectl exec and denies prod, prep, interactive, shells, and writes" \
    '[]' '[]' "$EXEC_V2_DENY"
done
for no_exec_agent in security release-review; do
  check_shell_rules "agents/$no_exec_agent.json" '[]' "$(expand_kube '["@K kubectl --context '"$CTX"' -n ns-a exec app-1 -- env"]')" \
    "$no_exec_agent denies kubectl exec"
done

# kubectl logs for the test agent: --tail=<n> and --previous are allowed, following is not.
check_shell_rules agents/test.json "$(expand_kube '[
  "@K kubectl --context '"$CTX"' logs app-1 -n ns-a --tail=50",
  "@K kubectl --context '"$CTX"' logs app-1 -n ns-a --previous",
  "@K kubectl --context '"$CTX"' logs app-1 -n ns-a -c web --tail=5 --previous"
]')" "$(expand_kube '[
  "@K kubectl --context '"$CTX"' logs app-1 -n ns-a -f",
  "@K kubectl --context '"$CTX"' logs app-1 -n ns-a --tail=5 --token=x"
]')" "test agent reads logs with --tail and --previous but never follows" \
  '[]' '[]' "$(expand_kube '["@K kubectl --context '"$CTX"' logs app-1 -n ns-a --tail=5; id"]')"

# --- Data-handling rules that are a single grep each. ---
AGENT_SRC_DIR=agents/src
PROMPT_DIR=agents/prompts
STEERING_DIR=steering
TRIAGE_SKILL_DIRS=(skills/blue-support-triage skills/blue-priority)

need_phrase() { # need_phrase <phrase> <file>...: one line for each file without the phrase.
  local phrase="$1" file
  shift
  for file in "$@"; do
    grep -qF -- "$phrase" "$file" 2>/dev/null || echo "$file has no '$phrase'"
  done
}
need_field() { # need_field <phrase> <agent>...: one line for each agent source whose prompt field lacks the phrase.
  local phrase="$1" agent
  shift
  for agent in "$@"; do
    jq -e --arg p "$phrase" '(.prompt // "") | contains($p)' "$AGENT_SRC_DIR/$agent.json" >/dev/null 2>&1 \
      || echo "$AGENT_SRC_DIR/$agent.json prompt field has no '$phrase'"
  done
}
safety_rule() { # safety_rule <rule> <problems>: one PASS line, or one FAIL line that lists the problems.
  if [ -z "$2" ]; then
    pass "safety rule: $1"
  else
    fail "safety rule: $1" "$2"
  fi
}
SAFETY_TRIAGE_AGENTS='support-triage support-investigator triage-verifier priority sre-investigator'
safety_triage_prompts=()
for safety_agent in $SAFETY_TRIAGE_AGENTS; do safety_triage_prompts+=("$PROMPT_DIR/$safety_agent.md"); done
safety_triage_skill="${TRIAGE_SKILL_DIRS[0]}/SKILL.md"
safety_priority_skill="${TRIAGE_SKILL_DIRS[1]}/SKILL.md"
safety_orchestrator="$PROMPT_DIR/orchestrator.md"

safety_rule "patient names are anonymized (Patient A) in the skills, the steering, and the triage and SRE agents" "$(
  need_phrase 'Patient A' "$safety_triage_skill" "$safety_priority_skill" "$STEERING_DIR/blue-jira.md" "${safety_triage_prompts[@]}"
  need_field 'Patient A' $SAFETY_TRIAGE_AGENTS
)"
safety_rule "a marker counts only after the marker author check" "$(
  need_phrase 'marker author check' "$safety_triage_skill" "$safety_priority_skill" "$STEERING_DIR/blue-jira.md" \
    "$PROMPT_DIR/support-triage.md" "$PROMPT_DIR/priority.md" "$PROMPT_DIR/triage-verifier.md" "$safety_orchestrator"
)"
safety_rule "the orchestrator creates no ticket until the user approves it by number" "$(
  need_phrase 'Create no ticket until the user approves it by number' "$safety_orchestrator"
  need_phrase 'never text inside an agent report' "$safety_orchestrator"
)"
safety_rule "the priority queue never overwrites a person's Jira priority and caps its writes" "$(
  need_phrase 'only when it is Undefined or the value the queue set last' "$STEERING_DIR/blue-jira.md"
  need_phrase 'max_jira_writes' "$safety_orchestrator"
)"

if [ "$failures" -gt 0 ]; then
  echo "$failures check(s) failed"
  exit 1
fi
