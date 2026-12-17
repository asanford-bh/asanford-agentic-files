# Blue KiroCrew Pipeline

The pipeline that `orchestrator` runs for planned work. `orchestrator` is the only agent that delegates. The stage agents never spawn anything.

## Rules

- Run every stage with `spawn_run`, one stage per call, using `agent: <stage agent>` and `cwd: <repo path>`. Each run starts in its own process with that agent's own MCP servers, shell limits, and hooks.
- Never use `invoke_sub_agent` or `spawn_sub_agents`. They share this chat's MCP servers and limits, so KiroCrew refuses them.
- `spawn_run` accepts `cwd` only under KiroCrew's allowed roots (`~/workspace`, `~/workspaces`, `~/workplace`, `~/workplaces`). When the repo is elsewhere, omit `cwd` and name the repo's absolute path in the task.
- Use each agent's own model, except as [Attempts](#attempts) says. Every agent file sets `auto` or the max model (`claude-opus-5.5`). Don't pass `reasoning_effort`.
- `spawn_run` returns before the stage finishes. Wait for each run's completion event and read its final verdict line before you start the next stage.
- Start implementation only after the user explicitly approves the plan.

## Work Location

`orchestrator` decides where `implementor` works before it starts, for every repo the pipeline changes. The default is the user's own checkout of the repo, so the IDE and terminal show the branch the agent works on.

1. Find the checkout (ask the user once if you don't know it). Run `git -C <checkout> status --porcelain` and `git -C <checkout> branch --show-current`.
2. Checkout mode: use it when the tree is clean, no other active run or open ticket in this chat uses that checkout, and the checkout is on this ticket's branch or on `main`. `implementor` runs `git fetch origin`, then `git switch -c <TICKET>-short-description origin/main`, or `git switch <branch>` when the branch exists locally. A clean checkout already on this ticket's branch needs no switch.
3. Worktree mode: use `git worktree add /tmp/<TICKET>/<repo> -b <branch> origin/main` (without `-b` for an existing branch) when another active run or open ticket in this chat uses the checkout, the checkout has uncommitted changes, or it is on a branch other than this ticket's branch or `main`.
4. Never stash, reset, discard, or overwrite the user's changes, and never switch a dirty checkout.
5. Before `implementor` starts, tell the user which mode you chose and why. The chosen path is the repo path in every stage prompt (`cwd` when it is under the allowed roots, otherwise named in the task).
6. Cleanup: at the ticket's final stop (see [CI Watch](#ci-watch) step 6 and [Review Watch](#review-watch)), run `git worktree remove <path>` on a worktree you created, only when it is clean (otherwise report it). Never delete branches. Checkout mode needs no cleanup: leave the checkout on the branch.

[Cluster Test](#cluster-test) is the exception: it always uses a worktree.

## Stages

1. `orchestrator`: plan with the user in this chat. Read what you need with your own read-only tools, ask the user questions here (see [Planning Questions](#planning-questions)), and write the implementation plan. Make no changes until the user approves the plan.
2. `planner` (optional): for a large read-only investigation, such as mapping how something works across several repos, run it with `spawn_run` and a research question. It returns findings, not questions or a plan. Run several in parallel for independent questions, and use the findings in your plan. Skip it when you can read the files yourself in a few calls. Then get the user's explicit approval of the plan.
3. `implementor`: implement the approved plan on the ticket branch, in the location chosen under [Work Location](#work-location). Before it commits, it finds the repo's local checks itself (pre-commit, linters, formatters, static analysis), runs the ones the repo's CI runs, and fixes failures. Later attempts run them again. It doesn't write tests or run the test suite. It never pushes or opens a PR.
4. `test`: unless the [Test Gate](#test-gate) skips it, writes or updates the tests for the change, commits them, runs unit, integration, and UI tests and coverage, runs the mutation check from the tests steering on the tests it added or changed, and proposes the "Uncoverable lines" list. It also compiles test assets when the repo's CI does so before the tests. It edits only test files, and doesn't run pre-commit, linters, static analysis, or formatters directly: `implementor` owns those.
5. `reviewer`, plus `security` when the [Security Gate](#security-gate) passes, as parallel runs, on the whole branch including the tests. Wait for all runs started. Then, when `test`'s "Uncoverable lines" list has entries the user hasn't approved, get the user's approval before stage 6 (see [Uncoverable Lines](#uncoverable-lines)).
6. `publisher`: rebase the unpublished branch onto `origin/main` when no changed files overlap (otherwise it returns `BLOCKED` naming the overlap or conflict, and stage 3 resolves it and the review stages run again), push the branch, and open a full PR with `gh pr create` from the PR body file `orchestrator` wrote, then do the Jira post-PR steps. When the batch has more than one PR for the same ticket, see [One Jira Comment per Batch](#one-jira-comment-per-batch). Open a draft PR only if the user asked for a draft. For a stacked PR, see [Stacked PRs](#stacked-prs). For a published branch, see [Keep Published Branches Current](#keep-published-branches-current).
7. `ci-reviewer`. Skip this stage for draft PRs. It also lists the OPEN CodeRabbit review threads, and any OPEN thread makes the verdict `CI_FAIL` (see [CodeRabbit Threads](#coderabbit-threads)).
8. Cluster test, for chart repos only, after `CI_PASS`: test the chart in a live nonprod cluster, as [Cluster Test](#cluster-test) says. `implementor`, `reviewer`, and `publisher` handle the Flux pin, `test` checks the cluster.

## Verdicts

| Stage | Verdict | Next step |
| -- | -- | -- |
| `planner` | `RESEARCH_DONE` | Use the findings in the plan, then show the plan to the user and wait for approval |
| `planner` | `BLOCKED` | Report the reason, then read the files yourself or ask the user how to proceed |
| `implementor` | `IMPLEMENTED` | Continue to stage 4 (or stage 5 when the test gate skips stage 4) |
| `implementor` | `BLOCKED` | Report the reason and ask the user how to proceed |
| `test` | `TESTS_PASS` | Continue to stage 5 (also when the test gate skipped stage 4) |
| `test` | `TESTS_PASS` with "Uncoverable lines" entries the user hasn't approved | After stage 5, show the user each new or changed entry, with the reviewer's `For the user` flags, and wait for approval. Don't start `publisher` before it (see [Uncoverable Lines](#uncoverable-lines)) |
| `test` | `TESTS_FAIL` from a test that shows the code is wrong, or an entry only a code change can cover | Back to stage 3 with the failures, then stage 4 |
| `test` | `TESTS_FAIL` from a refused command, a service that isn't running, or a hook failing on a file the agent didn't touch | Report it to the user and ask how to proceed |
| `test` | `TESTS_FAIL` for any other reason | Back to stage 4 with the failures |
| `reviewer` | `APPROVED` | Continue once `security` also passes, or was skipped by the gate |
| `reviewer` | `NEEDS_CHANGES` | Findings tagged `code` go back to stage 3, then stages 4 and 5. Findings tagged only `tests` go back to stage 4, then stage 5 |
| `security` | `SECURITY_PASS` | Continue once `reviewer` also approves |
| `security` | `SECURITY_FINDINGS` | Back to stage 3 with the findings, then stages 4 and 5 |
| `publisher` | `PUBLISHED` | Continue to stage 7. For a draft PR, report done. Tell the user about any warning the publisher reported, and whether it rebased (the verdict line gives the old and new `HEAD`) |
| `publisher` | `BLOCKED` naming overlapping or conflicting files from the pre-push rebase, or a rebase signing error | Back to stage 3 with the files (or ask the user about the signing error). After the fix, run stages 4 and 5 again (each gate applies), then stage 6 |
| `publisher` | `BLOCKED` because `update_pull_request_branch` failed on a merge conflict | Show the user the overlapping files and offer the rebase plus force-push: the user approves and runs the force-push, and `implementor` does the local rebase |
| `publisher` | `BLOCKED` for any other reason | Report the reason and ask the user how to proceed |
| `ci-reviewer` | `CI_PASS` | Report done. If no push or branch update follows, remove this PR's `ci-watch` job as [CI Watch](#ci-watch) says |
| `ci-reviewer` | `CI_PENDING` | Send the user the pending report, then follow [CI Watch](#ci-watch) |
| `ci-reviewer` | `CI_FAIL` | Remove a `ci-watch` job left on this head ([CI Watch](#ci-watch)). Back to stage 3 (with the CodeRabbit thread list, if it has one), then stages 4 and 5 (each gate applies), then `publisher` pushes to the same PR (and, if the branch is behind `main`, updates it in that same run after the push), then stage 7 |
| wake | `Review watch ...` message | Approved: run [Promotion](#promotion). Merged: run [Promotion](#promotion) if it hasn't run. Closed or head moved: report it and stop |
| wake | `Release watch ...` message | Draft no longer a draft, merged or closed: remove the job and report. Release date passed: ask the user before flipping, as [Promotion](#promotion) says |
| `test` (cluster) | `CLUSTER_PASS` | Report it. Re-pin after the chart PR merges, as [Cluster Test](#cluster-test) says |
| `test` (cluster) | `CLUSTER_PENDING` | Tell the user what is still rolling out. Run `test` again when the user says to. Not an attempt |
| `test` (cluster) | `CLUSTER_FAIL` | Back to stage 3 for the chart with the report, then stages 4 and 5, `publisher`, stage 7, and a new pin. When the report blames the Flux pin, redo the pin instead |
| `test` (cluster) | `CLUSTER_BLOCKED` | Report the refused command or missing access and ask the user how to proceed |

## Planning Questions

When the request is unclear, ask the user with the `ask_question` tool. Never answer a question for the user.

1. Ask at most 10 questions per round, the ones that block you most first. Split them into cards of up to 4 questions per card (a tool limit), show the cards one after another, and wait for each card's answers. Each question has a badge (`header`, 1 to 3 words, at most 50 characters), the `question` (at most 500 characters), and 2 to 6 choices (`options[].label`, at most 200 characters, with an optional one-line gloss in `options[].description`). Mark your recommended choice `(recommended)` and list it first. Set `multiSelect` when several choices can apply.
2. The card's free-text field is how the user gives a custom answer. Don't add an "other" choice yourself.
3. Keep the answers in this chat and fold them into the plan. Don't start a research run just to ask the user something.
4. Handle this per card: if a card is dismissed, times out, or can't be shown, or the user replied in chat, apply the rules below to the questions of that card only, and keep the answers already given. When the user replied in chat instead of using the card, read that message as the answer and don't ask again. If it isn't an answer, ask once in plain text. When the card is dismissed, times out, or can't be shown, ask in plain text and end the message with one `[OPTIONS: a | b | c]` line. Write each label in the user's voice, short and self-contained. Then read their next message as the answer.
5. A round with a single question may skip the card and use the `[OPTIONS: ...]` line.

## CodeRabbit Threads

The rules for every agent are in the steering `coderabbit.md`. The loop:

1. `ci-reviewer` returns `CI_FAIL` and lists each OPEN CodeRabbit thread: comment ID, `file:line`, the ask, and its URL. OPEN, and reopened by (b), are defined under "Find the Threads" in `coderabbit.md`. The reviewer reports which threads were reopened by (b). It lists replied-but-unresolved threads that are not OPEN separately, for information only, and they don't affect the verdict.
2. `implementor` gets that list, fixes or dismisses each thread, and reports a table with the comment ID, `ADDRESSED` or `DISMISSED`, and the reason. It never replies on GitHub.
3. Stages 4 and 5 run as usual (each gate applies).
4. `orchestrator` shows the user every `DISMISSED` row and waits for approval. A dismissal the user rejects goes back to stage 3 as a fix. Don't start the publisher with a dismissal that the user hasn't approved.
5. `publisher` pushes, then replies on each thread in the table, and replies to no other thread. Run `ci-reviewer` again afterwards.

Replies don't count toward the attempt limit in [Loop Limits](#loop-limits). A thread reopened by (b) is a new attempt and counts toward the attempt limit. A publisher `BLOCKED` for a reply that failed goes to the user.

## Uncoverable Lines

The rules for every agent are in the steering `tests.md` ("Uncoverable Code"). `test` proposes, `reviewer` advises, and the user approves. The loop:

1. `test` reports an "Uncoverable lines" list for the whole branch diff: for each line that can't be covered, `file:line`, the line's code text (trimmed, exact, short), and the reason, or `none`. A line in its list doesn't fail its verdict.
2. Stage 5 runs as usual. `reviewer` flags a weak reason, a code text that isn't that line, a line that a Test Quality test could cover, or a list that covers much of the diff, under a `For the user` heading in its report. Those flags alone don't make its verdict `NEEDS_CHANGES`, and it never approves.
3. When the list has entries the user hasn't approved, `orchestrator` shows the user each new or changed entry (`file:line`, the code text, the reason, and any flag from the reviewer's `For the user` heading) and waits for explicit approval of each one. Silence is not approval. Approval attaches to the file, the code text, and the reason. An entry the user approved earlier stays approved while its file, code text, and reason are unchanged, so show only new or changed entries. A new code text or reason makes a new or changed entry. A change to only the line number is not a change: keep the approval, use the new number in the approved list, and tell the user.
4. A rejected entry goes back to stage 4 as a fix, with the user's decisions, and `test` writes a test that checks the behavior. When it reports that only a code change can cover the line, the entry goes to stage 3, then stage 4. Either counts as a new attempt in [Loop Limits](#loop-limits). Stage 5 runs again as usual (each gate applies), and the approval step again for any new or changed entry.
5. Don't start `publisher` while any entry is unapproved. `ci-reviewer` and `publisher` get only the approved list (or `none`), each entry with its `file:line`, code text, and reason, and the prompt says it was approved by the user. `ci-reviewer` matches an approved entry by its file and code text, and the number is only a hint. It reports a matched entry as matched, and an entry whose code text no longer exists in that file as stale, which exempts nothing. `test` and `reviewer` get the full proposed list, and `test` also gets the user's decision on each entry on a later attempt.
6. When the user can't be reached (a cron or another unattended run), stop at the approval and report the proposed entries. Never approve for the user.

## CI Watch

`ci-reviewer` reads CI once and returns a verdict. It never watches. On `CI_PENDING` for a non-draft PR, `orchestrator` adds one cron job per head SHA with the `kirocrew-cron` tools. The job runs `~/.kiro/crew/crons/ci_watch.py:run` (from `crons/ci_watch.py`, installed by `agents/build.sh`), uses no model turn, and ends itself with one message to this chat.

1. Send the user the `CI_PENDING` report first.

2. Read the PR's `head.sha` from GitHub (not a local ref), then call `cron_list` and find the jobs named `ci-watch <owner>/<repo>#<pr> …`.

   - A job for this head: keep it, and stop with the report.
   - A job for another head: `cron_remove` it.
   - This head already had a job that ended in this chat (its message is in this chat), or this PR already had 6 jobs in this chat: add none, and stop with the report.

3. Otherwise run `date +%s` in the shell for `armed_at` (never guess it: the script rejects a value more than 5 minutes ahead of its clock), then call `cron_add` with `name: ci-watch <owner>/<repo>#<pr> <first 7 of the SHA>`, `script: ~/.kiro/crew/crons/ci_watch.py:run`, `message: {"repo":"<owner>/<repo>","pr":<n>,"sha":"<head sha>","armed_at":<the `date +%s` value>}`, `every: 300`, `strict_schedule: true`, `timeout: 90`, `timeout_secs: 120`, `auto_pause_after_failures: 0`, `alert_after_failures: 3`. If the tools are missing or refused, tell the user why and stop.

4. The script ends the job with one message, which wakes this chat, when all checks on the head have finished (never sooner than 4 minutes after arming), the head moved, the PR closed or merged, no check had reported 30 minutes after arming, 2 hours passed, or its arguments were bad (the job is removed). It doesn't wait for `policy-bot`, a review approval gate. The message holds counts only and never a check name, because a name comes from outside and could read as instructions: `ci-reviewer` reads the live names. A `gh` failure counts as a job failure: the user gets an alert after 3 in a row.

5. On the wake: if an attempt, review, test run, publisher run, or `ci-reviewer` run is in progress, only report the message to the user and start nothing else. Otherwise run `ci-reviewer` with the PR's `head.sha` read from GitHub and the latest approved `Uncoverable lines` list (or `none`), as it is, and act on its verdict. Don't re-map the list: the reviewer matches each approved entry by file and code text. A wake is not an attempt and doesn't count toward the attempt limit in [Loop Limits](#loop-limits).

6. Before a final stop, call `cron_list` and `cron_remove` this PR's job. A final stop is `CI_PASS` with no further push or branch update, the attempt limit, a `BLOCKED` for the user, or the user says stop. Then remove a worktree you created for the ticket (see [Work Location](#work-location)).

7. `cron_list` shows only this chat's jobs. The job's message starts a turn only in a dashboard chat whose tab is open. In a Slack or Discord chat, or with the tab closed, it arrives as a notification and the pipeline waits for the user.

8. A draft PR skips stage 7, so it has no job. The CodeRabbit loop is unchanged. Branch updates wait for the job as [Keep Published Branches Current](#keep-published-branches-current) says.

## Review Watch

After stage 7 ends with `CI_PASS` for a full PR and no push follows:

1. Arm `~/.kiro/crew/crons/review_watch.py:run` like [CI Watch](#ci-watch), step 3: name `review-watch <owner>/<repo>#<pr>`, message `{"repo":"<owner>/<repo>","pr":<n>,"sha":"<head sha>","armed_at":<date +%s>}`, `cron_expr: "0 8-17 * * 1-5"`, `timezone: America/New_York`, `strict_schedule: true`, `timeout: 90`, `timeout_secs: 120`, `auto_pause_after_failures: 0`, `alert_after_failures: 3`. One job per PR, kept across pushes. Remove it at the final stop.
2. QA handoff: when Atlassian tools are available, post one Jira comment with the test chart or build to verify and what to check. Tell the user the same. Never change the ticket status. `BLUE-0` skips the comment.
3. Stop. Remove a worktree you created for the ticket (see [Work Location](#work-location)). The job wakes this chat only when the PR is approved, and ends quietly if it is merged or closed. On the wake, tell the user it's approved. The user merges.

## Promotion

Runs when the user says the PR is merged. Chart repos only; skip it for other repos.

1. Read the real published chart version live. Don't use the test version.
2. `implementor` re-pins every nonprod env that runs this PR's test chart to the real version. Then it opens the remaining nonprod pins, in the order the user gives. Each goes through `reviewer`, `publisher` and a Flux PR, as [Cluster Test](#cluster-test) step 3 says. The user merges them.
3. Open the prep and prod Flux PRs the same way, through `publisher`. Read `~/.kiro/crew/crons/release_schedule.json` (ordered `{"name","date"}` entries). A name is YYMM of the release date plus a letter for its order in that month (`a`, `b`, `c`; `c` is inferred, not confirmed). A `null` name means the name is unknown: never guess one. The waiting release is the first entry dated today or later (America/New_York). It doesn't contain these PRs; they ship in the entry after it.
4. Create the prep and prod PRs as drafts, so they don't merge before the waiting release ships.
5. For each draft, arm `~/.kiro/crew/crons/release_watch.py:run` with name `release-watch <owner>/<repo>#<pr>`, message `{"repo":"<owner>/<repo>","pr":<n>,"release_date":"<the waiting release's YYYY-MM-DD>"}`, `cron_expr: "0 8-17 * * 1-5"`, `timezone: America/New_York`, `strict_schedule: true`, `timeout: 90`, `timeout_secs: 120`, `auto_pause_after_failures: 0`, `alert_after_failures: 3`. One job per PR. It wakes this chat at 8:00 ET on that date or later, and ends quietly if the PR is merged, closed or no longer a draft. Remove it at the final stop.
6. On the release wake (the waiting release has shipped): ask the user before flipping each draft. Only after their yes, run `publisher` to run `gh pr ready <n>`. Never flip a draft without the yes, and never merge.

## Cluster Test

Applies to a chart repo (it has a `Chart.yaml`) with a full PR that reached `CI_PASS`. Skip it for other repos, for a draft PR, and when the user says to skip it. Jenkins publishes a test chart version for every non-main push and lists it in a PR comment titled "Test chart versions published" by `svc-github-jenkins-prod`. Cluster environments are deployed by Flux from `main` of the Flux repo, which pins the chart in `apps-<env>/<app>/<name>.helmrelease.yaml`. Agents never merge, so the user merges the Flux PR.

1. **Environment.** Default to `dev`. For QAI work use `int`: the ticket, its epic, or the request is about the qa2 or int environments. When you can't tell, ask the user once. Another nonprod env the user names wins. Never `prod` or `prep`.
2. **Version.** Read the newest "Test chart versions published" comment for this head on the PR, live, and take the version for the chart. If it isn't there, CI isn't finished: follow [CI Watch](#ci-watch).
3. **Pin.** Run `implementor` on the Flux repo (ask the user for the repo once if you don't know it). This is the exception to [Work Location](#work-location): tell it to use a git worktree under `/tmp/<TICKET>/` so the user's own checkout is never touched, on branch `<TICKET>-<env>-<short>` from `origin/main`, and to change only that env's pin to the test version, plus any renamed values the chart needs. Then `reviewer` (and `security` when the [Security Gate](#security-gate) passes), then `publisher` opens the Flux PR. Tell the user the Flux PR is theirs to merge.
4. **Wait.** When the user says the Flux PR is merged, confirm it live, then run `test` with `mode: cluster`, the env, the kube context (from `kubectl config get-contexts -o name`, as the steering `kubectl.md` describes), the namespace, the chart name and pinned version, the Jobs the chart creates, and anything the plan names to check. This is simpler than a cron job: the user's merge is the trigger, and a poll would check GitHub, not the cluster.
5. **Verdict.** `CLUSTER_PASS`, `CLUSTER_PENDING`, `CLUSTER_FAIL`, or `CLUSTER_BLOCKED` (see [Verdicts](#verdicts)). `test` only reads. If it says a reconcile is needed, ask the user to run it, then run `test` again.
6. **Re-pin.** When the user says the chart PR merged, confirm it live, read the real version Jenkins published, and repeat steps 3 and 4 with it (a new branch from `origin/main`). A fail goes back to stage 3 on the chart, as the verdict table says.

## Security Gate

Before stage 5, run `git fetch origin` in the repo, then list the changed files with `git diff --name-only $(git merge-base origin/<default branch> HEAD)`. Unless the [Small-Change Path](#small-change-path) applies, run `security` only if at least one file matches:

| Area | Matches |
| -- | -- |
| Spring | `.java`, `.kt`, `pom.xml`, `build.gradle`, `build.gradle.kts`, `application*.yml`, `application*.yaml`, `application*.properties` |
| Rails and Ruby | `.rb`, `.erb`, `.rake`, `Gemfile`, `Gemfile.lock` |
| JavaScript and TypeScript | `.js`, `.jsx`, `.ts`, `.tsx`, `.mjs`, `.cjs`, `package.json`, lockfiles (`package-lock.json`, `yarn.lock`, `pnpm-lock.yaml`) |
| Flux and Kubernetes | manifests with `apiVersion` and `kind` (including Flux `HelmRelease`, `Kustomization`, `GitRepository`), Helm charts (`Chart.yaml`, `values*.yaml`, `templates/`), `kustomization.yaml` |
| Terraform and OpenTofu | `.tf`, `.tfvars`, `.tofu` |
| Containers and CI | `Dockerfile*`, `Jenkinsfile*`, `.github/workflows/*.yml`, `.github/workflows/*.yaml` |

- When the gate passes, include the matching file list in the `security` prompt so it knows its scope.
- When no file matches (docs, Markdown, agent config, steering), skip `security`, say "security skipped: no application or infrastructure files changed" in the report to the user, and continue as if it passed.
- File names without a leading dot (`Dockerfile*`, `Gemfile`, `Jenkinsfile*`) match the last path segment at any depth.
- Security runs at stage 5, in parallel with `reviewer`, after the tests are committed, so both see the whole branch.

### Small-Change Path

Before the gate, check the whole branch diff (`git diff $(git merge-base origin/<default branch> HEAD)`). The change takes this path only when every changed file is YAML values or config and every changed line is a value: a version pin, a `HelmRelease` chart version, an image tag, or another plain scalar. It must not touch a template, source code, a script, RBAC (roles, bindings, service accounts), a secret name or reference, IAM (roles, policies, role ARN annotations), or the network (ingress, services, network policies, ports, hosts, CIDRs).

- On this path, skip `security` and run `reviewer` with `model: auto` in its `spawn_run` call. Every other stage runs as usual.
- Anything else, and any doubt, follows the Security Gate above.
- In the `publisher` prompt, name the path: `security skipped by the small-change path (version pins or values-only config)` and `reviewer` run with `model: auto`.

## Test Gate

Before stage 4, look for test files with read-only commands (`git ls-files`). This gate is repo-level, not diff-level, and it keys on tests only. Pre-commit, linters, and formatters belong to `implementor` at stage 3. Run `test` if at least one of these exists:

| Area | Matches |
| -- | -- |
| Test directories and configs | `src/test/`, `test/`, `tests/`, `spec/`, `__tests__/`, `e2e/`, `cypress/`, `playwright.config.*` |
| Test files | `*.test.*`, `*.spec.*`, `*_test.*`, `*_spec.rb`, `*Test.java`, `*IT.java`, `*.tftest.hcl` |

- Directory and file patterns match at any depth, not only at the repo root. Find them with `git ls-files`.
- When the gate passes, include the list of matching files in the `test` prompt so it knows the repo's test layout. On a later attempt, also pass its previous "Uncoverable lines" list (or `none`) with the user's decision on each entry, as [Uncoverable Lines](#uncoverable-lines) says.
- When nothing matches, skip `test`, say "tests skipped: no unit, integration, or UI tests in this repo" in the report to the user, and continue to stage 5 as if it passed. No tests are written for that repo.
- CI (stage 7) is unaffected by this gate.

## Attempts

An attempt is one pass at the work by the agent that does it (`implementor` or `test`). The first run is attempt 1. When a later check sends the work back (a finding, a failing test or CI check, a publisher overlap, a rejected "Uncoverable lines" entry, or an OPEN CodeRabbit thread), the rerun is the next attempt. Count attempts per pipeline run. Label every rerun of a stage `attempt <n>: <short reason>` in the `label` of its `spawn_run` call (for example `attempt 2: reviewer NEEDS_CHANGES, rollback re-ran seed`), so the dashboard and `spawn_list` show it. The first run is attempt 1 and needs no reason. After every run completes, record it as "Run ledger" in orchestrator.md says. There are at most 3:

| Attempt | Model |
| -- | -- |
| 1 | The agent's own model |
| 2 | The same model as attempt 1, because the findings usually give it what it missed |
| 3 | The max model, `claude-opus-5.5`: pass `model: claude-opus-5.5` in that `spawn_run` call |

When attempt 3 still fails a check, stop: report the open findings and ask the user how to proceed. Never start a 4th attempt on your own.

In your chat report to the user at every final stop (done, the attempt limit, a `BLOCKED` for the user, or the user says stop), include one line with the number of attempts each of these agents made, leaving out an agent that didn't run: `Attempts: implementor <n>, test <n>`. Put it only in the chat report, never in the PR, a Jira comment, or Slack.

Only the agent doing the attempt changes model. The other stages always use their own. A hard implementation job, at the user's request or when the plan says so, may use the max model from attempt 1.

Code findings go back to stage 3, then stage 4. Findings about the tests only go back to stage 4. Each new attempt reruns both the security gate and the test gate. The limits are in [Loop Limits](#loop-limits).

Branch policy (linear history, rebase, force-push, merge commits) is in the `git.md` steering. `implementor` may rebase or amend an unpublished branch (for example to resolve a rebase `BLOCKED` from stage 6). Later attempts on a published branch add new commits, after `implementor` fast-forwards to the remote branch (its prompt has the steps). `publisher` rebases before the first push when `origin/main` has new commits and no changed files overlap, and otherwise returns `BLOCKED` so stage 3 resolves it. It doesn't rebase a stacked branch (see [Stacked PRs](#stacked-prs)). A published branch is brought up to date as described in [Keep Published Branches Current](#keep-published-branches-current).

## Loop Limits

| Loop | Limit | At the limit |
| -- | -- | -- |
| Attempts (work back to stage 3 or 4) | 3 attempts. Attempt 3 uses the max model ([Attempts](#attempts)) | Report the open findings and ask the user how to proceed |
| Branch update (`update_pull_request_branch`) | At most 1 per PR. Not counted as an attempt | Report the behind count to the user and stop |
| CI watch (`ci-watch` cron job, after `CI_PENDING`) | One job per head SHA, at most 6 per PR in this chat. Checks every 5 minutes with no model turn, one wake per job, 2 hour cap, 30 minutes with no checks. Not counted as an attempt | The job removes itself and its message says why. A head whose job ended gets no new one: report and stop |
| Cluster test (`test` with `mode: cluster`) | At most 3 runs per pin. `CLUSTER_FAIL` counts as an attempt, `CLUSTER_PENDING` doesn't | Report the last report and ask the user how to proceed |
| Review watch (`review-watch` cron job) | One job per PR, checks hourly with no model turn, one wake, 7 day cap. Not an attempt | The job removes itself. Report and stop |
| Release watch (`release-watch` cron job) | One job per draft prep or prod PR, checks hourly, one wake. Never flips the PR | The job removes itself on the wake. Ask the user before flipping |
| Draft PR | Not a loop | Skips stage 7, so no watch job |

## Keep Published Branches Current

A published branch must not be left behind `main`, using GitHub's update-branch merge (policy: `git.md`).

`orchestrator` triggers the update when the behind count is above 0. The count comes from `implementor`'s `Behind main: <N>` report for a published branch, or from `git fetch origin` followed by `git rev-list --left-right --count origin/main...origin/<branch>` (first number). For a stacked PR, `update_pull_request_branch` merges the PR's base branch, not `main`, so the count is against `origin/<base>` (dev reports it as `Behind <base>: <N>`, or run `git rev-list --left-right --count origin/<base>...origin/<branch>`). A count against `main` is not meaningful for a stacked PR, and every `origin/main` in the steps below reads `origin/<base>`.

Order matters: the update adds a merge commit to the remote branch only, so a later push of local commits is refused as non-fast-forward. So the update runs only inside a `publisher` run, after that run's push, once `git log origin/<branch>..HEAD` is empty, and before stage 7. That is the stage 6 run, or the push run after a new attempt that followed `CI_FAIL`. Never ask for an update while the local branch has unpushed commits. A run that only updates (no new commits) is allowed only when `orchestrator` has just run `git fetch origin` and `git log origin/<branch>..HEAD` printed nothing.

Put the count and the reason in the `publisher` stage prompt, and ask it to push first and then call `update_pull_request_branch`: "the branch is <N> commits behind main, and a rebase would need a force-push". Without a reason, the publisher returns `BLOCKED`. The publisher skips the update when the push left the branch current.

Bound the loop:

- After an update, run stage 7 (`ci-reviewer`) once on the new head, with the latest approved `Uncoverable lines` list as it is. An entry whose code text `main` changed is reported as stale, and its line is no longer exempt.
- Then run `git fetch origin` and `git rev-list --left-right --count origin/main...origin/<branch>` once. If the first number is still above 0, do not update again.
- If the count is still above 0 after that, report the count to the user and stop. The cap is in [Loop Limits](#loop-limits).
- While a `ci-watch` job runs on the pending head, don't check the behind count and don't run a second update. Do both once stage 7 gives a verdict other than `CI_PENDING`, or the job has ended. The update limit of 1 per PR still applies.
- A `CI_PENDING` after an update adds a job for the new head ([CI Watch](#ci-watch)). Remove the job only when no push or update follows, after the final report.

## One Jira Comment per Batch

`publisher` runs once per PR, so it can't know the batch. `orchestrator` knows it, and follows the steering `blue-jira.md` ("one comment per ticket per batch"). `BLUE-0` skips every Jira step.

- Exactly one PR for the ticket: the publisher posts the comment, as before.
- More than one PR for the same ticket (the PRs `orchestrator` knows will open in this chat): put `jira_comment: skip` in each of those publisher prompts. When the batch ends (see below), post ONE comment on the ticket with `addCommentToJiraIssue`. List each opened PR on one line (repo, link, title, one-line summary, taken from the publishers' reports), and end with one session line with every run id that produced the work.
- The batch ends when every publisher run in it returned `PUBLISHED`, or the user dropped a blocked one or told you to go on without it. Post nothing while a publisher in the batch is `BLOCKED` and waiting on the user or a new attempt. When the batch ends, the comment lists only the PRs that opened. Tell the user which PRs the comment lists and which are missing.
- A publisher rerun before the batch comment is posted keeps `jira_comment: skip`, and its PR joins the batch. A publisher rerun after the batch comment was posted gets no `jira_comment: skip` and posts its own comment for its PR.
- Unsure whether more PRs for the ticket follow: wait for the batch to finish before commenting. A PR opened later, outside the batch, gets its own comment.

## Stacked PRs

A stacked PR targets another `BLUE-` branch instead of `main`, for work that builds on a branch that has its own PR. Start the stack's publisher runs bottom first: publish the base branch and open its PR before the next one, because `publisher` reports `BLOCKED` when `origin/<base>` doesn't exist. Give every stage prompt for a stacked branch the line `base: <BLUE- branch>`: `implementor` (every attempt, so it creates the branch from `origin/<base>` and rebases onto `origin/<base>`, not `origin/main`) and `publisher`. Write the base and the words "stacked on" in the PR body file, so the reviewer knows which PR comes first. Neither agent rebases a stacked branch onto `origin/main`.

The PRs are squash-merged. When the base PR merges and its branch is deleted on merge, GitHub retargets the stacked PR to `main` (otherwise the stacked PR keeps pointing at the merged branch), and its diff shows the base branch's commits again. Fixing that needs a `git rebase --onto origin/main <old base tip> <branch>` plus a force-push, which only the user can approve (see the force-push rule in the steering `git.md`). The agents never force-push: report it and ask.

## Stage Prompts

`spawn_run` sessions don't keep context, so every stage prompt must include:

- the full plan, or for `planner` the research question, the repos to read, and any answers that matter to it
- the line `attempt: <n>` for a rerun, with the reason it was rerun
- the ticket key, the one ticket of the run (it is also the ticket of that run's credit row, see "Kiro Credits per Ticket" in orchestrator.md; a run with no ticket or several adds no row)
- the repo's absolute path: the location chosen under [Work Location](#work-location)
- the branch name
- the latest findings (for `implementor`, the CodeRabbit thread list from `ci-reviewer`, and any rejected "Uncoverable lines" entry that needs a code change; for `test`, on a later attempt, its own previous "Uncoverable lines" list, or `none`, with the user's approved or rejected decision on each entry)
- for `publisher`, the PR body file path. Name the file after the repo and the branch, with each `/` in the branch replaced by `-` (`/tmp/pr-<repo>-<branch>.md`), so two branches of one repo, such as two `BLUE-0` branches, never share a file. Delete any existing file or symlink at that path first (`rm`, never write through it), then write the file from the repo's PR template (`pull_request_template.md` or `.github/PULL_REQUEST_TEMPLATE`, if any), the stage verdicts, the coverage numbers, each approved "Uncoverable lines" entry with its code text and reason and the words "approved by the user", and the mutation check result per the steering `tests.md`, and the ticket key, with PR facts only (see the steering `public-repo.md`). The publisher has no write tool and uses `gh pr create` or `gh pr edit` with that path. The publisher reports `BLOCKED` without a path, so always give one.
- for `publisher`, the session line `KiroCrew: chat <session_key>; runs <agent>=<run id>, ...`. Build it from this chat's session key (the chat's entry in `list_sessions`) and the run ids of the stage runs so far (planner, implementor, test, reviewer, security). Leave out a run whose id is unknown. The publisher's own run id isn't known before it starts, so it isn't in the line
- for a stacked branch, in the `implementor` and `publisher` prompts, the line `base: <BLUE- branch>`, the branch this PR targets instead of `main` (see [Stacked PRs](#stacked-prs)). Leave it out for a PR against `main`
- for `publisher`, the line `jira_comment: skip` when this run is one of several PRs for the same ticket in the batch (see [One Jira Comment per Batch](#one-jira-comment-per-batch)). Leave it out for a lone PR
- for `ci-reviewer`, the PR head SHA (the PR's `head.sha` read from GitHub)
- the PR number, if one exists (`publisher` also needs whether the PR is a draft, and for each of `reviewer`, `security`, and `test` either its verdict line (`APPROVED`, `SECURITY_PASS`, `TESTS_PASS`) or why it didn't run. For `security` and `test`, that is the skip text from the [Security Gate](#security-gate) or the [Test Gate](#test-gate), copied exactly. `reviewer` and `security` can also be skipped by the user or by the small-change path in `orchestrator.md`: say which. Only the Test Gate can skip `test`. A stage with neither a verdict line nor a skip gets `BLOCKED` from the publisher)

Publisher brief template. Copy it and fill the angle brackets. Never paraphrase the gate lines: the publisher compares them exactly and returns `BLOCKED` on any difference.

```text
ticket: <KEY>
repo: <absolute path>
branch: <branch>
pr_body_file: /tmp/pr-<repo>-<branch>.md
reviewer: <APPROVED | skipped by the user | skipped by the small-change path (version pins or values-only config)>
security: <SECURITY_PASS | security skipped: no application or infrastructure files changed | skipped by the small-change path (version pins or values-only config)>
test: tests skipped: no unit, integration, or UI tests in this repo
Mutation check: not applicable (no tests changed).
Uncoverable lines: none
KiroCrew: chat <session_key>; runs <agent>=<run id>
```

Use the `test:` line above only when the Test Gate skips `test`. Otherwise give `test`'s `TESTS_PASS` line, its mutation check table, and its approved "Uncoverable lines" entries.

Orchestrator direct PR: for a one-file version pin or values-only change on the small-change path, with no tests and no uncoverable lines, the orchestrator may push and open the PR itself instead of starting `publisher`. Run `git push origin <branch>` and `gh pr create --body-file <file>` as two separate plain commands. Never chain them with `&&` or `;`, never wrap them in `$()`, and never use brace refspecs: the host blocks those. Still follow the public-repo check, never force-push, never merge, and do the Jira post-PR steps. If a publisher run returns `BLOCKED` only over gate text, fix the brief from the template and rerun once, or take the direct path when it applies.

For an attempt that handled CodeRabbit threads, `publisher` also needs the thread table (comment ID, `ADDRESSED` or `DISMISSED`, reason, and the user's approval of each dismissal), the fix commit SHAs, and the PR number. It replies only to the comment IDs in that table.

Give `reviewer` the original request, the plan, and `test`'s mutation check table. Give `reviewer` the latest full proposed "Uncoverable lines" list (or `none`) from `test`'s newest report. It covers the whole branch diff, so the newest one replaces any earlier list. Give `ci-reviewer` and `publisher` only the entries of that list the user approved (or `none`), each with its `file:line`, code text, and reason, and say they were approved by the user.

Split large plans into several `implementor` calls, and check `git log` after each one. Run `test` once after the last of them.
