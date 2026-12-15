# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Watch one draft pull request until the release before it ships and wake the pipeline chat once.

A no-LLM KiroCrew script cron for a draft prep or prod Flux pull request. `release_date` is the date of
the scheduled release that does NOT contain this pull request. Every run reads the pull request with
`gh`. It wakes the chat with one message (raises Done) only when:

- it is WAKE_HOUR or later (America/New_York) on or after release_date: that release has shipped
- the job arguments were bad

A pull request that was merged, closed or is no longer a draft ends the job without a message.

Otherwise it raises Skip. It never changes the pull request: only the user decides to flip a draft.

The job message is JSON, for example:

    {"repo": "o/r", "pr": 1, "release_date": "2027-01-13"}

The message says only which of these happened, never any text read from GitHub.

Needs `gh` signed in. Installed by agents/build.sh into ~/.kiro/crew/crons. Use only the standard library
plus kiro_crew.cron_script. Don't run it with `uv run`: kiro_crew comes from the KiroCrew host.
"""

from __future__ import annotations

import datetime
import json
import re
import subprocess
import time
from zoneinfo import ZoneInfo

from kiro_crew.cron_script import Done, Skip

TIMEZONE = "America/New_York"
ACT_LINE = "Act on this as Release Watch in pipeline.md says."
GH_TIMEOUT_SECS = 30
# Hour (America/New_York) on the release date after which the release counts as shipped.
WAKE_HOUR = 17

# Owner: no leading "-". Repo: no leading "-", and never "." or "..". Matched with fullmatch, because
# "$" also matches before a trailing newline.
_REPO_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9-]*/(?!\.{1,2}\Z)[A-Za-z0-9_.][A-Za-z0-9_.-]*")
_DATE_RE = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}")


def _gh(args):
    """Run gh without a shell. Return (returncode, stdout, stderr)."""
    result = subprocess.run(["gh", *args], capture_output=True, text=True, timeout=GH_TIMEOUT_SECS)
    return result.returncode, result.stdout, result.stderr


def _done(text):
    return Done("%s %s" % (text, ACT_LINE))


def _parse_args(message):
    try:
        args = json.loads(message)
    except (TypeError, ValueError):
        return None
    if not isinstance(args, dict):
        return None
    repo, pr, release_date = (args.get(key) for key in ("repo", "pr", "release_date"))
    if not isinstance(repo, str) or not _REPO_RE.fullmatch(repo):
        return None
    if not isinstance(pr, int) or isinstance(pr, bool) or pr <= 0:
        return None
    if not isinstance(release_date, str) or not _DATE_RE.fullmatch(release_date):
        return None
    try:
        return repo, pr, datetime.date.fromisoformat(release_date)
    except ValueError:
        return None


def check(message, gh, now):
    args = _parse_args(message)
    if args is None:
        raise _done("Release watch: bad arguments; job removed.")
    repo, pr, release_date = args
    label = "Release watch %s#%d" % (repo, pr)

    rc, out, err = gh(["pr", "view", str(pr), "--repo=" + repo, "--json", "state,isDraft"])
    if rc != 0:
        raise RuntimeError("gh pr view failed (exit %s): %s" % (rc, err.strip()[:200]))
    view = json.loads(out)
    if view.get("state") in ("MERGED", "CLOSED") or not view.get("isDraft"):
        # Nothing left to flip; end without waking the chat.
        raise Done()

    local = datetime.datetime.fromtimestamp(now(), ZoneInfo(TIMEZONE))
    if (local.date(), local.hour) >= (release_date, WAKE_HOUR):
        raise _done(
            "%s: the %s release has shipped, so this draft can be flipped to ready." % (label, release_date.isoformat())
        )
    raise Skip()


def run(ctx):
    check(ctx.message, gh=_gh, now=time.time)
