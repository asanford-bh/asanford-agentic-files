# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Watch one pull request until it is approved and wake the pipeline chat once.

A no-LLM KiroCrew script cron. Every run reads the pull request with `gh` and stays silent (raises Skip)
until it is approved. It wakes the chat with one message (raises Done) only when:

- the pull request is approved (reviewDecision APPROVED, an APPROVED review from anyone's latest review, or a `policy-bot` check that passed)
- the job arguments were bad

A merged or closed pull request ends the job without a message. A new head doesn't end it, and it has
no time limit. `sha` is kept in the arguments for the job name and is not checked.

The job message is JSON, for example:

    {"repo": "o/r", "pr": 1, "sha": "<40 hex characters>", "armed_at": <unix seconds>}

The message says only which of these happened. It holds no check name, reviewer name, or review text,
because that text comes from outside and could read as instructions in the chat it wakes.

Needs `gh` signed in. Installed by agents/build.sh into ~/.kiro/crew/crons. Use only the standard library
plus kiro_crew.cron_script. Don't run it with `uv run`: kiro_crew comes from the KiroCrew host.
"""

from __future__ import annotations

import json
import re
import subprocess
import time

from kiro_crew.cron_script import Done, Skip

APPROVAL_GATE = "policy-bot"
ACT_LINE = "Act on this as Review Watch in pipeline.md says."
CLOCK_SKEW_SECS = 300
GH_TIMEOUT_SECS = 30

# Owner: no leading "-". Repo: no leading "-", and never "." or "..". Matched with fullmatch, because
# "$" also matches before a trailing newline.
_REPO_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9-]*/(?!\.{1,2}\Z)[A-Za-z0-9_.][A-Za-z0-9_.-]*")
_SHA_RE = re.compile(r"[0-9a-f]{40}")


def _gh(args):
    """Run gh without a shell. Return (returncode, stdout, stderr)."""
    result = subprocess.run(["gh", *args], capture_output=True, text=True, timeout=GH_TIMEOUT_SECS)
    return result.returncode, result.stdout, result.stderr


def _done(text):
    return Done("%s %s" % (text, ACT_LINE))


def _is_gate(name):
    name = str(name)
    return name == APPROVAL_GATE or name.startswith(APPROVAL_GATE + ": ")


def _parse_args(message, current):
    try:
        args = json.loads(message)
    except (TypeError, ValueError):
        return None
    if not isinstance(args, dict):
        return None
    repo, pr, sha, armed_at = (args.get(key) for key in ("repo", "pr", "sha", "armed_at"))
    if not isinstance(repo, str) or not _REPO_RE.fullmatch(repo):
        return None
    if not isinstance(pr, int) or isinstance(pr, bool) or pr <= 0:
        return None
    if not isinstance(sha, str) or not _SHA_RE.fullmatch(sha):
        return None
    if not isinstance(armed_at, int) or isinstance(armed_at, bool):
        return None
    if armed_at > current + CLOCK_SKEW_SECS:
        return None
    return repo, pr, sha, armed_at


def _gate_passed(gh, repo, pr):
    rc, out, err = gh(["pr", "checks", str(pr), "--repo=" + repo, "--json", "name,bucket"])
    if rc in (0, 8):
        try:
            checks = json.loads(out)
        except ValueError:
            checks = None
        if isinstance(checks, list):
            return any(_is_gate(c.get("name", "")) and c.get("bucket") == "pass" for c in checks)
    elif rc == 1 and "no checks reported" in err:
        return False
    raise RuntimeError("gh pr checks failed (exit %s): %s" % (rc, err.strip()[:200]))


def check(message, gh, now):
    current = now()
    args = _parse_args(message, current)
    if args is None:
        raise _done("Review watch: bad arguments; job removed.")
    repo, pr, sha, armed_at = args
    label = "Review watch %s#%d" % (repo, pr)

    rc, out, err = gh(["pr", "view", str(pr), "--repo=" + repo, "--json", "state,headRefOid,reviewDecision,latestReviews"])
    if rc != 0:
        raise RuntimeError("gh pr view failed (exit %s): %s" % (rc, err.strip()[:200]))
    view = json.loads(out)
    if view.get("state") in ("MERGED", "CLOSED"):
        # The user handles a merged or closed PR; end without waking the chat.
        raise Done()
    # reviewDecision stays empty on a repo with no required-review rule, so also count an approving review.
    approved = any(r.get("state") == "APPROVED" for r in view.get("latestReviews") or [])
    if view.get("reviewDecision") == "APPROVED" or approved or _gate_passed(gh, repo, pr):
        raise _done("%s: the pull request is approved." % label)
    raise Skip()


def run(ctx):
    check(ctx.message, gh=_gh, now=time.time)
