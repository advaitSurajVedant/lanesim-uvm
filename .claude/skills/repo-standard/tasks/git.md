# Commits, pushes, branches

- Author and committer are the repository owner, as set in `git config user.name` and
  `user.email` for this repository. No co-author lines and no tool lines in messages.
- Dates are the real dates of the work. Never rewrite them.
- One step per commit, 5 to 10 commits on a working day. The repository builds at every commit.
- Message: `<component>: what changed`, imperative, then why in one to three lines. For the whole
  repository, no prefix.
- Work on a branch. `main` only holds code whose tests have been run.
- Never force-push, delete a branch, rename or change visibility without the owner's yes for
  that action. Say what needs their hand.
- Tags mark states worth returning to (`tile-v1`). If a tag push is refused, give the owner the
  tag name and commit.
- Before a push: `tools/check_repo.py`, and `git status` shows nothing unintended (no `build/`,
  no `__pycache__`).
