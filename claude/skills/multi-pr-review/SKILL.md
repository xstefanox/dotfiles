---
name: multi-pr-review
description: Plan and run the review and merge of the open GitHub PRs opened by thevot in the top-deliverability org (several repos) over multiple days. Finds the PRs, detects git stacks and configures them as GitHub stacks, groups related PRs, checks each PR against the repo agent guides (AGENTS.md), follows up on already reviewed PRs, approves the PRs with nothing left to comment, keeps a durable state file and prints a colored recap after every step. Use when the user asks to review a list/search/view of PRs together, including two or more PRs given as URLs or numbers (e.g. a client + server pair), or to resume such a campaign.
---

# Multi-PR review campaign

STATUS: DRAFT. Phases 1-4 are validated (2026-12-08). Phase 5 is not validated yet: follow it, then propose updates to this file with the user's OK.

## Scope

- Only PRs opened by `thevot` in the `top-deliverability` org. Ignore every other author and org, even when listed in a view or search.
- Reviewer: the authenticated user (`get_me`).

## GitHub access

Use the GitHub MCP tools (`mcp__github__*`) for everything they cover. Fall back to `gh` / `gh api` only for what they do not provide:

| Need | MCP tool | Fallback (no MCP equivalent) |
|---|---|---|
| Find PRs | `search_pull_requests` | |
| PR details, diff, files, commits, reviews, review threads, conversation comments, check runs | `pull_request_read` (`get`, `get_diff`, `get_files`, `get_commits`, `get_reviews`, `get_review_comments`, `get_comments`, `get_check_runs`) | |
| File at a ref (e.g. AGENTS.md on the base) | `get_file_contents` (`ref`) | |
| Commit details | `get_commit` | |
| Retarget a PR base | `update_pull_request` (`base`) | |
| Post a review (approve, request changes, inline comments) | `pull_request_review_write` (`create`, or pending + `add_comment_to_pending_review` + `submit_pending`) | |
| Reply in a review thread / resolve it | `add_reply_to_pull_request_comment` / `pull_request_review_write` (`resolve_thread`) | |
| Merge | `merge_pull_request` (`expectedHeadSha`) | |
| Merge a stack (top PR) | | `gh api -X PUT repos/{owner}/{repo}/pulls/<top>/merge-async` + poll `.../merge-async/<uuid>` |
| GitHub stacks (read, create, add) | | `gh api repos/{owner}/{repo}/stacks...` |
| Compare two commits (stack detection, incremental diff, `behind_by`) | | `gh api repos/{owner}/{repo}/compare/<a>...<b>` |
| CI job logs (Pact verifier, failures) | | `gh run view <run-id> --log-failed` / `gh api .../actions/jobs/<id>/logs` |
| Check runs of a non-PR commit (merge commit on the base) | | `gh api repos/{owner}/{repo}/commits/<sha>/check-runs` |
| Repo merge methods allowed | | `gh api repos/{owner}/{repo}` |
| Search in code at a ref | | existing checkout (`PROJECTS.md`): `git fetch origin pull/<n>/head`, `git grep <pattern> <ref>` |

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

- PR diff: `pull_request_read` (`get_diff`); changed files: `get_files`. Files at a ref: `get_file_contents` with `ref` = the PR head (or base) sha.
- Fallbacks only (see GitHub access): incremental diff with `gh api -H "Accept: application/vnd.github.diff" repos/{owner}/{repo}/compare/<a>...<b>` saved to a file in the scratchpad; code search at a ref with `git grep` / `git cat-file blob <ref>:<path>` in the existing checkout listed in `PROJECTS.md` (never a new clone) after `git fetch origin pull/<n>/head`. Do not use `git show` or `gh pr diff`: their output can be filtered and truncated (RTK).

## Phase 1: find the PRs

- A saved view URL (`github.com/pulls/SSC_...`) cannot be resolved through the API. Fall back to search and tell the user the query used; ask for the exact filters if the list may differ.
- Query: `search_pull_requests` with `org:top-deliverability is:open draft:false archived:false author:thevot` (perPage 100). Ignore drafts unless asked.
- For each PR, `pull_request_read` `get` (base/head ref and sha, size) and `get_reviews` (my reviews: state, commit_id, submitted_at). Keep: repo, number, title, author, base ref/sha, head ref/sha, my reviews.
- Classify each PR from my reviews: **new** (no review of mine), **in progress** (my last review is CHANGES_REQUESTED or COMMENTED), **approved, unchanged** (my last review is APPROVED on the current head: nothing to do), **approved, changed** (APPROVED, but the head moved: follow-up on the new commits only).

## Phase 2: detect stacks

- GitHub stack per PR (no MCP tool): `gh api "repos/{owner}/{repo}/stacks?pull_request={n}"` (`[]` = not stacked, 404 = feature off).
- Git stack: a PR is stacked on another if its base is the other's head branch, or if `gh api repos/{owner}/{repo}/compare/<A.headOid>...<B.headOid>` (no MCP tool) returns status `ahead` (B contains A). Check every pair in the same repo, in parallel.
- Also list the commits of each PR (`pull_request_read` `get_commits`) to catch shared or cherry-picked commits.
- Configure a GitHub stack only when PRs are already stacked in git. GitHub stacks are per repo: cross-repo dependencies stay in the plan only.
- For every git stack (bottom → top) not already configured as such on GitHub, configure it without asking:
  - Each PR's base must be the head branch of the PR below. When it is not (e.g. B targets `main` but contains A), retarget it with `update_pull_request` (`base` = A's head branch).
  - Stack creation has no MCP tool. None of the PRs in a stack: `gh api -X POST repos/{owner}/{repo}/stacks --input -` with `{"pull_requests": [<bottom>, ..., <top>]}`.
  - Lower part already a stack: `gh api -X POST repos/{owner}/{repo}/stacks/<stack_number>/add --input -` with the new PRs, from the current top upward.
  - On 422, read the error, fix the cause (usually the base chain) and retry once; otherwise report it. On 404 (feature off) report it and skip the repo.
  - Report the stacks created or extended (and the retargeted bases) below the recap.

## Phase 3: group by branch dependencies

- Only branch dependencies count: a PR depends on another only when it is stacked on it (Phase 2). Stacked PRs form one group, reviewed together, merged bottom-up.
- Do NOT group or order by shared files, merge conflicts or rebases: the author resolves conflicts. Do not mention them in the plan or as dependencies.
- Related PRs = a client PR + the server PR it uses (e.g. suite + suite-api): the client calls an endpoint, field or trigger type that the server PR adds. Related PRs are reviewed together, in one step.
  - Detect: from each server diff, extract the added routes, request/response fields and enum values; search them in the added lines of the client diffs; confirm by reading both sides (match on real usage, not on generic words like `resend`).
  - Other links (landing + suite, shared files, CI failures) are NOT related: review them separately; report CI failures as findings only.
- PRs without branch dependencies are independent: any review and merge order is valid.

## Phase 4: plan and order

- One step per stack (bottom-up merge order), one step per client + server pair, and one final step for the independent PRs.
- Write the plan in the state file, show it to the user, then print the recap.

## Verification tool exceptions

A PR must not add exceptions to the configuration of the verification tools. Check every PR for it, follow-up commits included, comparing with its base. Read every changed tool configuration and CI file in full diff, and search the added lines for inline suppressions.

An exception is anything that makes a check see less or accept more, for example:
- inline suppressions: `eslint-disable`, `biome-ignore`, `@ts-ignore`, `@ts-expect-error`, `# noqa`, `# type: ignore`, `# pragma: no cover`, `//nolint`, `#[allow(...)]`, `gitleaks:allow`, `hadolint ignore`;
- configuration: a rule disabled or downgraded, a new ignore/exclude/allow-list entry (`biome.json`, `eslint.config.*`, `knip.json`, `tsconfig*.json`, `pyproject.toml`, `mypy.ini`, `.coveragerc`, `pytest.ini`, `.gitleaks*`, `.trivyignore`, `.hadolint*`);
- thresholds and baselines: lower coverage, a higher violation baseline (e.g. `test/i18n-baseline.json`);
- execution: a check, hook or CI step removed, made optional (`continue-on-error`, `|| true`) or narrowed to fewer files; a test skipped, deselected or marked as expected to fail.

For each exception, show this warning (in Italian) as soon as it is found, before any verdict or recap, and repeat it below every recap only while the user has not decided yet. It always ends with the question and its options (see *Closing line*):

> ⚠️ **ECCEZIONE AI CONTROLLI** — <repo>#<num> **"<title>"**
> - Strumento: <tool>
> - Dove: `<path>:<line>`
> - Eccezione: `<added or changed line>`
> - Cosa non viene più controllato: <effect>
> - Motivo dichiarato dall'autore: <reason, or "nessuno">
> - **DECISIONE RICHIESTA**: <question with the options>

Do not post a review on a PR with a new exception, neither APPROVE nor REQUEST_CHANGES, until the user has decided how to treat it. Record the exception and the decision in the PR `notes` of the state file. Once the user has decided, never print the warning again: the block means "a decision is needed from you".

## Recap (approved format)

Print it before starting, and after every completed step. Refresh CI/review/merge from GitHub first.

Legend: ⚪ todo · 🟡 in progress · 🟢 OK / merged · 🔴 blocked / changes requested

| Step | PR | Size | CI | Review | Merge |
|---|---|---|---|---|---|
| 1 | <PR> | +a/−d | 🟢 | ⚪ | ⚪ |

Add a short note below the table for: who reviewed, open review requests.

## Verdict rule (set by the user, 2026-12-08; auto-approve and auto-post 2026-12-19)

- A PR with a new verification tool exception is never posted automatically (see *Verification tool exceptions*).
- No finding and no open earlier point → **APPROVE automatically**, without asking: post the review (`pull_request_review_write` `create`, `event: APPROVE`, `commitID` = head sha) with a one-line summary of what was checked (agent guides, contract), or `Thanks, all the points are fixed (<sha>).` on a follow-up.
- Otherwise apply the rule below and **post the review automatically**, without asking: `REQUEST_CHANGES` or `APPROVE` with the findings as numbered points in the body (`commitID` = head sha). Only the classification of a finding that does not clearly fit one kind needs the user: ask it, then post.

Request changes if the PR has at least one finding of these kinds, otherwise Approve (with comments):
- RC: (a) a feature does not work; (b) wrong data or results, shown to the user or collected for the team (e.g. analytics double counting); (c) the PR does not do what its title/description promises; (d) incomplete client/server contract (Pact, HTTP codes); (e) security or abuse risk; (f) violation of the project architecture; (h) dead or unused code; (i) weak tests.
- Comment only: (g) weak but working UX; (j) nits (names, texts, style).
- When a finding does not clearly fit one kind, ask the user; do not choose.
- When asking the user to classify findings at the end of a review, first print the full list of kinds above (letter + meaning, grouped RC / comment only), then ask each question with the candidate kinds spelled out (letter + meaning + resulting verdict), never bare letters.

## Phase 5: run a step (DRAFT)

1. Set the step to `doing`, print the recap.
2. Review = reading the code; never run tests, builds or the app (CI does it). Review the PRs of the step together: read each diff against its own base (for a stacked PR, the PR below it), check CI failures.
   - Agent guides, with special care: read `AGENTS.md` (and `CLAUDE.md`) **from the PR's base branch**, at the repo root and in every directory the PR touches (`get_file_contents` with `ref` = the base sha, on the root and on each touched directory, looking for `AGENTS.md` / `CLAUDE.md`). Check every added or changed line against every rule that applies to it; each violation is a finding quoting the rule and its section (e.g. "AGENTS.md §1 *No comments*"). Legacy violations in existing code are no precedent. If the PR edits a guide, review that change too and apply the new rules to the rest of the PR.
   - Already reviewed PRs (**in progress** / **approved, changed**): follow-up instead of a full review.
     - Collect my open points (numbered points in my review bodies from `get_reviews`, my inline threads from `get_review_comments`) and the author's comments and replies after my last review (`get_comments`, thread comments).
     - Read the commits after my last reviewed commit (`get_commits`, `get_commit`) and the incremental diff `<last reviewed commit>...<head>` (compare: `gh api` fallback). After a rebase, compare the two versions of the PR instead, saving the output to a file in the scratchpad: `git range-diff <old base>..<last reviewed commit> <new base>..<head>`. If the old commit is unreachable, re-read the whole PR diff.
     - Read the commits landed on the base branch since my last review and check whether they invalidate anything in the PR (renamed or removed routes, new rules in the agent guides).
     - For each earlier point: **fixed** (cite the commit sha), **settled by a reply** (the author's argument is technically right), or **open** (not fixed, or the reply does not hold: restate it, answering the argument).
     - Review the new code with all the rules of this step: fixes can bring new problems.
   - Verification tool exceptions: apply the section of that name to the whole diff (on a follow-up, to the new commits).
   - Server PRs that add enum values to a response: search the open client PRs and the client default branch for closed unions or switches over that enum without a fallback; a missing case is a finding on the client PR (a), even when the PRs are not related.
   - Pact contract changes: when the provider CI log does not show which consumer versions were verified, mark the contract finding as unconfirmed and check the verification results on PactFlow.
   - CI failures and other technical facts (e.g. a Gitleaks hit: real secret or test value? what fix?): investigate them yourself and give the user the answer and the fix. Never ask the user about facts in code they did not write; ask only for judgment calls (verdict kind).
   - Pact failures: read in the verifier log which consumer versions are verified ("currently deployed to <env>", "latest version from the main branch") and the `Failures:` summary. Do not guess the culprit from branch names: a broken contract already on the consumer main branch fails every provider PR.
3. Post the review as the Verdict rule says (no OK needed, with or without findings), then report to the user the findings and the verdict posted. GitHub stack configuration (Phase 2) needs no OK either. Merge nothing without the user's explicit OK for that action.
4. Set the step to `done`, update the state file, print the recap.
5. Propose the lessons learned as edits to this skill.

## Recap sections

- Print the recap as two tables: "Aperte" (open PRs, in merge order) and "Mergiate" (merged or closed PRs, with the merge commit and who merged it when it was not me). Never collapse rows.

## Closing line

- Every report ends with one of these lines, nothing after it:
  - `Nessuna decisione richiesta.`
  - the numbered list of the decisions needed from the user, each with its options.
- The ⚠️ block is printed only when a decision is needed; it is never a status report.

## Merging

- Before merging a Pact consumer PR, check that every new provider state (`.given(...)`) it adds already has a handler on the provider's default branch. If not, the provider handler must be merged first. (with the user's explicit OK)

- Merge with `merge_pull_request`, passing `expectedHeadSha` = the full head sha and a `merge_method` the repo allows (read allow_squash_merge / allow_merge_commit / allow_rebase_merge with `gh api repos/{o}/{r}`: no MCP tool).
- Before each merge: approved, CI green (`get_check_runs`), `mergeable_state == clean` (`get`), AND the PR head is up to date with the base (`gh api .../compare/<base>...<head>` has `behind_by == 0`). A green CI on a stale head does not cover the merged result: two PRs that are each green can break the base together (e.g. import order after a squash). If behind, ask the author to rebase, or wait for CI on the updated head.
- Stacks: merge a GitHub stack in one go by merging its top PR with the asynchronous endpoint (no MCP tool; `merge_pull_request` returns 403 on stacked PRs): `gh api -X PUT repos/{o}/{r}/pulls/<top>/merge-async --input -` with `{"sha": "<top head sha>", "merge_method": "<allowed method>"}`, then poll `GET repos/{o}/{r}/pulls/<top>/merge-async/<uuid>` until `status` is `merged` (or `failed`). All the open PRs below it are merged with it. Run the checks above on every PR of the stack (approved, CI green, `mergeable_state == clean`) and `behind_by == 0` on the bottom PR against the base. Never merge a stack one PR at a time.
- Non-stacked PRs: merge one PR at a time; after each merge check the base branch CI before the next.
- Waiting for a pipeline: poll the check-runs of the merge commit until all are `completed` and no new one appears for 1-2 minutes. Do not wait for a job by name (names vary, e.g. `Deployment / Release`). Keep each wait script under the REPL time limit and loop across calls.
- Respect client/server merge order: a Pact consumer fix must be on the consumer main branch before the provider PR that verifies it.
