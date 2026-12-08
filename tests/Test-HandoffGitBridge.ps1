$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
$bridge = Join-Path $projectRoot 'src/Handoff-GitBridge.ps1'
$sandbox = Join-Path ([IO.Path]::GetTempPath()) ("handoff-git-bridge-test-" + [Guid]::NewGuid().ToString('N'))

try {
    New-Item -ItemType Directory -Path $sandbox | Out-Null
    & git -C $sandbox init -b main | Out-Null
    & git -C $sandbox config user.name 'Bridge Test'
    & git -C $sandbox config user.email 'bridge-test@example.invalid'

    Set-Content -LiteralPath (Join-Path $sandbox 'README.md') -Value '# Test repository'
    & git -C $sandbox add README.md
    & git -C $sandbox commit -m 'initial' | Out-Null

    New-Item -ItemType Directory -Path (Join-Path $sandbox 'HANDOFFS') | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $sandbox 'NOTES') | Out-Null

    @"
---
status: DONE
---

# Completed handoff
"@ | Set-Content -LiteralPath (Join-Path $sandbox 'HANDOFFS/done.md')

    @"
---
status: IN_PROGRESS
---

# Draft handoff
"@ | Set-Content -LiteralPath (Join-Path $sandbox 'HANDOFFS/draft.md')

    Set-Content -LiteralPath (Join-Path $sandbox 'NOTES/private.md') -Value '# Must remain uncommitted'

    & $bridge -RepoPath $sandbox -QuietSeconds 0 -CommitMessage 'test: terminal handoff'

    $subject = (& git -C $sandbox log -1 --pretty=%s).Trim()
    if ($subject -ne 'test: terminal handoff') {
        throw "Unexpected commit subject: $subject"
    }

    $committedFiles = @(& git -C $sandbox show --name-only --format= HEAD | Where-Object { $_ })
    if ($committedFiles.Count -ne 1 -or $committedFiles[0] -ne 'HANDOFFS/done.md') {
        throw "Unexpected committed files: $($committedFiles -join ', ')"
    }

    $status = @(& git -C $sandbox status --porcelain)
    if ($status -notcontains '?? HANDOFFS/draft.md') {
        throw 'Draft handoff was not preserved as untracked.'
    }
    if ($status -notcontains '?? NOTES/') {
        throw 'Unrelated notes were not preserved as untracked.'
    }

    Write-Host 'PASS: only the terminal handoff was committed.'
}
finally {
    if (Test-Path $sandbox) {
        Remove-Item -LiteralPath $sandbox -Recurse -Force
    }
}
