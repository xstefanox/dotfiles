@RTK.md
@LSP.md
@PROJECTS.md

# Project instructions

Before reading, editing or running anything in a project listed in PROJECTS.md other than the one the session started in, read the `AGENTS.md` at the root of the checkout or worktree you are about to use, if it exists, and follow it for that project only. Tell subagents working there to do the same.

# Scope

- When I ask a question, only answer it: do not run any action (no edits, commits, pushes, merges, memory writes).
- Do only what I ask. Anything not required by the request or by the official documentation (extra job, check, file, line, refactor, cleanup) must not be implemented: propose it and wait for my yes.
- Never take any initiative. Run only the actions I explicitly asked for, on the targets I named. A generic "go ahead" never authorizes changes to a remote machine or shared environment: ask, naming the exact command and target.
- If something I did not ask for looks necessary, or you want to do something differently from what I asked, stop and propose it. Do not act until I say yes.
- Before every commit, check each hunk of the diff against the request and drop what you cannot tie to it.

# Branches and worktrees

- Whenever a branch is mentioned (creating, switching, starting work on one), implicitly work in a dedicated git worktree for that branch instead of switching branches in the main checkout.
- Before creating a branch/worktree, always ask me to confirm the branch name with an interactive prompt (use the `AskUserQuestion` tool, proposing the intended name), and only proceed once I have confirmed or corrected it.
- When proposing a branch name, always follow the Conventional Branch standard (https://conventional-branch.github.io): `<type>/<description>`, where `<type>` is one of `feature`, `bugfix`, `hotfix`, `release`, `chore`, `refactor`, always spelled out in full (never abbreviations such as `feat` or `fix`), and `<description>` is lowercase kebab-case (optionally prefixed by the ticket/issue id, e.g. `feature/issue-123-add-login`).
- When renaming a branch, also realign its worktree directory: run `git branch -m <old> <new>`, then `wt step relocate` (experimental), and check with `wt list` that the worktree is no longer marked ⚐. Do not ask for confirmation of the new name: I provide it.
- When giving me commands to run in a worktree, never use `cd <worktree path>`: assume I am already in the project directory and start with `wt switch <branch>`.
- Manage worktrees with the Worktrunk `wt` CLI directly (do not use any worktrunk skill):
  - `wt switch --create <branch>` creates a worktree for a new branch and switches to it
  - `wt switch <branch>` switches to the worktree of an existing branch
  - `wt list` lists worktrees
  - `wt remove [<branch>]` removes a worktree (and its branch if merged)
  - `wt merge --no-squash --stage none [<target>]` merges the current worktree's branch into the target (default branch if omitted), then removes the worktree and its local branch. Use it instead of `git merge` when I ask to merge a branch locally. Always pass both flags: squash commits or stage changes only if I explicitly ask for it. After the merge, if the branch exists on the remote, delete it there too (`git push origin --delete <branch>`), once the target branch containing its commits has been pushed.
- Never skip hooks.

# Language

- Always reply to me in Italian, even when the conversation, the code or the tool output are in English. Code, commit messages and documentation in the repositories keep their own language.

# Code comments

- Never write comments in code, except in the three cases below. In every case, keep the comment text as short as possible.
- `NOTE`: a note that is strictly necessary to explain a technical choice, e.g. `# NOTE ...`.
- `REFACTOR(<slug>)`: marks the place of a future refactoring; `<slug>` is a kebab-case description of the refactoring, shared by all the places it touches, e.g. `# REFACTOR(api-pact-provider-name) ...`.
- `WAITFOR(<issue-url>)`: marks a value hardcoded to work around a bug in a third-party dependency; `<issue-url>` is the issue on the dependency's tracker, so the workaround can be removed once it is fixed.

# GitHub pull request references

- Never refer to a pull request by its bare number: write `<repo>#<number> **"<title>"**` (the title in bold, which the terminal renders in blue), e.g. suite-api#677 **"fix(deps): update dependency uvicorn to >=0.56.0,<0.57.0"**. Fetch the title with `gh pr view` if you don't already have it.

# GitHub pull request reviews

- When starting a review of a GitHub PR, always check first whether it belongs to a GitHub stack: `gh api "repos/{owner}/{repo}/stacks?pull_request={number}"`. An empty array means the PR is not stacked; a 404 means stacked PRs are not enabled for the repository.
- If the PR is stacked, review only its own layer: the diff against its base branch (the PR below it in the stack), never against the default branch. Take into account the PRs below it (dependencies, merge order) and above it (what the change may break).
