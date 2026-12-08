# Handoff Git Bridge

A small, fail-closed PowerShell tool that commits completed Markdown handoffs without sweeping unrelated work into Git.

It is designed for local workflows where humans and AI coding agents exchange structured notes through folders such as `HANDOFFS/` and `TASKS/`.

## Why it exists

Broad automation such as `git add .` can accidentally commit drafts, credentials, generated files, or unrelated work. Handoff Git Bridge selects only Markdown files that:

- live below explicitly watched folders;
- contain an approved terminal `status:` near the top;
- have remained unchanged for a configurable quiet period;
- are regular files rather than symbolic links.

The bridge then verifies the staged set before creating a commit.

## Safety properties

- Never runs `git add .`
- Refuses to run when the index already contains staged changes
- Refuses unfinished merges, rebases, cherry-picks, and reverts
- Ignores files outside configured folders
- Ignores non-Markdown files and non-terminal statuses
- Does not delete locks or resolve conflicts
- Does not store Git credentials
- Push is disabled unless explicitly requested

## Requirements

- PowerShell 7 or later
- Git 2.28 or later
- An existing Git repository

## Quick start

Copy `src/Handoff-GitBridge.ps1` into a trusted local tools directory, then run:

```powershell
pwsh ./src/Handoff-GitBridge.ps1 -RepoPath C:\path\to\repository -DryRun
```

If the dry run selects only the expected files:

```powershell
pwsh ./src/Handoff-GitBridge.ps1 -RepoPath C:\path\to\repository
```

To push the new commit:

```powershell
pwsh ./src/Handoff-GitBridge.ps1 `
  -RepoPath C:\path\to\repository `
  -Push `
  -Remote origin `
  -Branch main
```

## Handoff format

The bridge looks for `status:` within the first 50 lines.

```markdown
---
id: TASK-123
status: READY_FOR_QA
owner: coding-agent
---

# Result

The implementation is ready for review.
```

Default terminal statuses:

- `READY_FOR_QA`
- `DONE`
- `BLOCKED`
- `NEEDS_DECISION`

See [`examples/handoff.md`](examples/handoff.md) for a complete example.

## Configuration

All configuration is supplied through command-line parameters.

| Parameter | Default | Purpose |
| --- | --- | --- |
| `RepoPath` | Required | Path to the local Git repository |
| `WatchFolders` | `HANDOFFS`, `TASKS` | Folders eligible for selection |
| `TerminalStatuses` | Four statuses above | Statuses eligible for commit |
| `QuietSeconds` | `30` | Minimum time since the file's last write |
| `CommitMessage` | `handoff: commit terminal notes` | Commit subject |
| `Push` | Off | Push after a successful commit |
| `Remote` | `origin` | Remote used with `Push` |
| `Branch` | `main` | Destination branch used with `Push` |
| `DryRun` | Off | Print selections without changing Git |

## Scheduling on Windows

Use Windows Task Scheduler to run the bridge at a conservative interval, such as every five minutes. Start with `-DryRun`, inspect the output, and enable commits only after validating the watched folders and statuses.

Do not pass passwords or tokens as parameters. Use Git Credential Manager or SSH authentication.

## Testing

```powershell
pwsh ./tests/Test-HandoffGitBridge.ps1
```

The test creates an isolated temporary repository and verifies that a terminal handoff is committed while a draft and unrelated note remain untouched.

## Project status

This is an early public release. Review the script in your own environment before scheduling it against important repositories.

## Contributing

Bug reports and focused pull requests are welcome. Read [`CONTRIBUTING.md`](CONTRIBUTING.md) and report security issues according to [`SECURITY.md`](SECURITY.md).

## License

[MIT](LICENSE) © 2026 Márcio Duarte.
