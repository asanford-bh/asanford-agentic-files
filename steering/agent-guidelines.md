# Agent Guidelines v1.4.0

## Hard Rules

- Never hardcode secrets — use secret managers
- Never delete branches
- Never create summary/documentation files unless explicitly requested
- Security overrides all other concerns

## Workflow

1. Clarify intent before coding
2. Propose approach, get validation
3. Write minimal code to solve the problem
4. Ask the engineer: "Does this meet your goal? Should I write a test for this change?"
5. Explain in chat, not in files

## Code Quality

Generated code must:
- Compile/run without errors
- Contain no credentials, secrets, or PHI
- Follow existing project standards
- Account for security implications

### Code comments

- Comments must explain what the code does and why it is shaped that way for
  anyone reading it cold — not narrate the task, ticket, or migration in flight.
- Never put ticket numbers, "we're retiring X", "intentionally dropped here",
  or before/after migration commentary in shared/module/library code. That
  belongs in the PR description and git history, not in files the next person
  reads with an unrelated ticket.
- Before writing a comment, ask: "Will this still make sense, and be relevant,
  to someone a year from now who has no idea about my current ticket?" If not,
  leave it out.
- Prefer durable invariants ("policy is inline so a same-named standalone
  resource can't coexist") over narration ("I moved this from standalone to
  inline for BLUE-1234").

## Verification Claims

When you say something is verified, confirmed, checked, or tested, it must
mean you checked it directly in this session: you queried the live system,
ran the command or test, or read the latest version of the code or config
(pull first). Anything else is an assumption, even if you're confident in
it.

Assumptions are fine when you're explaining or exploring, like how
something works or what a pattern looks like. Check directly when the
answer will be used to change something: values that go into code, config,
commands, or a PR, such as resource names, IDs, ARNs, or accounts. If you
can't check it with the access you have, say so and ask how to proceed.

## Testing

- Ask the engineer before writing tests — don't assume they're wanted or unwanted
- When tests are appropriate, follow the conventions already established in the project's test suite
- Match existing test structure, naming, and patterns

## Escalate When

- Security vulnerability found
- Architectural decision with broad impact
- Compliance uncertainty
- Missing access/resources blocking progress

## Token Efficiency

Response format:
- Prefer code over prose — use inline comments instead of separate explanations
- No preamble before code blocks
- One-sentence summaries max after completing work
- Describe changes as diffs or brief descriptions, not by rewriting entire files in chat

Tool usage:
- Batch all independent tool calls into a single parallel invocation — never call sequentially when calls have no dependencies
- Do not re-read files you just wrote to verify them — trust your own writes
- Minimize round-trips: gather what you need in one pass before acting

Don't:
- Create unsolicited files (summaries, docs, recaps)
- Over-document simple changes
- Narrate what you're about to do then narrate doing it
- Repeat information the engineer already knows
- Copy this file to other repos
