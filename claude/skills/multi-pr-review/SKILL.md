---
name: multi-pr-review
description: Plan and run the review and merge of many open GitHub PRs across one org (several repos) over multiple days. Finds the PRs, detects git stacks, groups related PRs, writes a review/merge order, keeps a durable state file and prints a colored recap after every step. Use when the user asks to review a list/search/view of PRs together, including two or more PRs given as URLs or numbers (e.g. a client + server pair), or to resume such a campaign.
---

# Multi-PR review campaign

STATUS: DRAFT. Phases 1-4 are validated (2026-12-08). Phase 5 is not validated yet: follow it, then propose updates to this file with the user's OK.

## State

- One campaign = one file: `~/.claude/skills/multi-pr-review/state/<org>-<YYYY-MM-DD>.json` (start date).
- On resume: read the newest state file, refresh live PR data from GitHub, print the recap, then continue from the first step not done.
- Update the state file after every change (review result, merge, new finding). Never keep campaign state only in the conversation or in the scratchpad.

Schema:
```json
{
  "org": "", "source": "", "query": "", "created": "YYYY-MM-DD",
  "steps": [{"n": 1, "name": "", "why": "", "status": "todo|doing|done",
             "prs": ["repo#num"], "mergeOrder": ["repo#num"]}],
  "prs": {"repo#num": {"title": "", "url": "", "size": "+a/-d", "ci": "SUCCESS|FAILURE|PENDING",
                       "review": "todo|doing|ok|changes", "merge": "open|merged|blocked",
                       "notes": []}},
  "findings": []
}
```

## Reading code

- Read files and diffs only with `git cat-file blob <ref>:<path>`, `git grep` and `gh api -H "Accept: application/vnd.github.diff" repos/{owner}/{repo}/pulls/{n}` (save to a file in the scratchpad). Do not use `git show` or `gh pr diff`: their output can be filtered and truncated (RTK).
- Fetch PR heads locally with `git fetch origin pull/<n>/head:pr-<n>`.

## Phase 1: find the PRs

- A saved view URL (`github.com/pulls/SSC_...`) cannot be resolved through the API. Fall back to search and tell the user the query used; ask for the exact filters if the list may differ.
- Query: `gh api graphql` search `org:<org> is:pr is:open draft:false archived:false` (type ISSUE, first 100). Ignore drafts unless asked.
- Keep for each PR: repo, number, title, author, baseRefName, headRefName, baseRefOid, headRefOid.
- When re-checking for new PRs, ignore bot PRs (e.g. renovate[bot]) unless the user asks for them.

## Phase 2: detect stacks

- GitHub stack per PR: `gh api "repos/{owner}/{repo}/stacks?pull_request={n}"` (`[]` = not stacked, 404 = feature off).
- Git stack: a PR is stacked on another if its base is the other's head branch, or if `compare/<A.headOid>...<B.headOid>` returns status `ahead` (B contains A). Check every pair in the same repo, in parallel.
- Also list the commits of each PR (`pulls/{n}/commits`) to catch shared or cherry-picked commits.
- Configure a GitHub stack only when PRs are already stacked in git. GitHub stacks are per repo: cross-repo dependencies stay in the plan only. (Stack creation: not validated yet.)

## Phase 3: group by branch dependencies

- Only branch dependencies count: a PR depends on another only when it is stacked on it (Phase 2). Stacked PRs form one group, reviewed together, merged bottom-up.
- Do NOT group or order by shared files, merge conflicts or rebases: the author resolves conflicts. Do not mention them in the plan or as dependencies.
- Related PRs = a client PR + the server PR it uses (e.g. suite + suite-api): the client calls an endpoint, field or trigger type that the server PR adds. Related PRs are reviewed together, in one step.
  - Detect: from each server diff, extract the added routes, request/response fields and enum values; search them in the added lines of the client diffs; confirm by reading both sides (match on real usage, not on generic words like `resend`).
  - Other links (landing + suite, shared files, CI failures) are NOT related: review them separately; report CI failures as findings only.
- PRs without branch dependencies are independent: any review and merge order is valid.

## Phase 4: plan and order

- One step per stack (bottom-up merge order), one step per client + server pair, and one final step for the independent PRs.
- Write the plan in the state file, show it to the user with every PR as `<repo>#<n> **"<title>"**`, then print the recap.

## Recap (approved format)

Print it before starting, and after every completed step. Refresh CI/review/merge from GitHub first.

Legend: ⚪ todo · 🟡 in progress · 🟢 OK / merged · 🔴 blocked / changes requested

| Step | PR | Size | CI | Review | Merge |
|---|---|---|---|---|---|
| 1 | repo#n **"short title…"** | +a/−d | 🟢 | ⚪ | ⚪ |

Add a short note below the table for: who reviewed, open review requests.

## Verdict rule (set by the user, 2026-12-08)

Request changes if the PR has at least one finding of these kinds, otherwise Approve (with comments):
- RC: (a) a feature does not work; (b) wrong data or results, shown to the user or collected for the team (e.g. analytics double counting); (c) the PR does not do what its title/description promises; (d) incomplete client/server contract (Pact, HTTP codes); (e) security or abuse risk; (f) violation of the project architecture; (h) dead or unused code; (i) weak tests.
- Comment only: (g) weak but working UX; (j) nits (names, texts, style).
- When a finding does not clearly fit one kind, ask the user; do not choose.
- When asking the user to classify findings at the end of a review, first print the full list of kinds above (letter + meaning, grouped RC / comment only), then ask each question with the candidate kinds spelled out (letter + meaning + resulting verdict), never bare letters.

## Phase 5: run a step (DRAFT)

1. Set the step to `doing`, print the recap.
2. Review = reading the code; never run tests, builds or the app (CI does it). Review the PRs of the step together: read each diff against its own base (for a stacked PR, the PR below it), check CI failures.
   - Pact contract changes: when the provider CI log does not show which consumer versions were verified, mark the contract finding as unconfirmed and check the verification results on PactFlow.
   - CI failures and other technical facts (e.g. a Gitleaks hit: real secret or test value? what fix?): investigate them yourself and give the user the answer and the fix. Never ask the user about facts in code they did not write; ask only for judgment calls (verdict kind).
   - Pact failures: read in the verifier log which consumer versions are verified ("currently deployed to <env>", "latest version from the main branch") and the `Failures:` summary. Do not guess the culprit from branch names: a broken contract already on the consumer main branch fails every provider PR.
3. Report findings to the user neutrally; the user decides the verdict (Approve / Request changes) unless they stated a verdict rule. Post nothing on GitHub (comments, reviews, approvals) and merge nothing without the user's explicit OK for that action.
4. Set the step to `done`, update the state file, print the recap.
5. Propose the lessons learned as edits to this skill.

## Recap sections

- Print the recap as two tables: "Aperte" (open PRs, in merge order) and "Mergiate" (merged or closed PRs, with the merge commit and who merged it when it was not me). Never collapse rows.

## Merging

- Before merging a Pact consumer PR, check that every new provider state (`.given(...)`) it adds already has a handler on the provider's default branch. If not, the provider handler must be merged first. (with the user's explicit OK)

- Use a merge method the repo allows (`gh api repos/{o}/{r}`: allow_squash_merge / allow_merge_commit / allow_rebase_merge); pass `--match-head-commit <full sha>`.
- Before each merge: approved, CI green, `mergeable_state == clean`, AND the PR head is up to date with the base (`compare/<base>...<head>` has `behind_by == 0`). A green CI on a stale head does not cover the merged result: two PRs that are each green can break the base together (e.g. import order after a squash). If behind, ask the author to rebase, or wait for CI on the updated head.
- Merge one PR at a time; after each merge check the base branch CI before the next.
- Waiting for a pipeline: poll the check-runs of the merge commit until all are `completed` and no new one appears for 1-2 minutes. Do not wait for a job by name (names vary, e.g. `Deployment / Release`). Keep each wait script under the REPL time limit and loop across calls.
- Respect client/server merge order: a Pact consumer fix must be on the consumer main branch before the provider PR that verifies it.
