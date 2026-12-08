# Design and safety model

Handoff Git Bridge solves one narrow problem: safely committing completed Markdown handoffs without sweeping unrelated work into Git.

## Trust boundary

The bridge trusts only:

1. files reported as changed or untracked by Git;
2. Markdown files below explicitly watched folders;
3. regular files that are not symbolic links or reparse points;
4. a `status:` field found within the first 50 lines;
5. terminal statuses supplied by configuration.

Everything else is ignored.

## Fail-closed behavior

The bridge stops when:

- the repository already has staged changes;
- a merge, rebase, cherry-pick, or revert is in progress;
- Git returns an unexpected error;
- the final staged set contains a path the bridge did not select;
- a requested push is rejected.

It does not delete Git locks, resolve conflicts, merge branches, rewrite history, or store credentials.

## Non-goals

- Agent orchestration
- Secret management
- Automatic conflict resolution
- General-purpose repository synchronization
- Committing arbitrary working-tree changes
