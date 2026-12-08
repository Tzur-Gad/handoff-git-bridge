[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [string]$RepoPath,

    [string[]]$WatchFolders = @('HANDOFFS', 'TASKS'),
    [string[]]$TerminalStatuses = @('READY_FOR_QA', 'DONE', 'BLOCKED', 'NEEDS_DECISION'),
    [ValidateRange(0, 3600)]
    [int]$QuietSeconds = 30,
    [string]$CommitMessage = 'handoff: commit terminal notes',
    [switch]$Push,
    [string]$Remote = 'origin',
    [string]$Branch = 'main',
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$env:GIT_TERMINAL_PROMPT = '0'

function Invoke-Git {
    param(
        [Parameter(Mandatory)]
        [string[]]$Arguments,
        [switch]$AllowExitOne
    )

    $output = @(& $script:Git -C $script:Repository @Arguments 2>&1)
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0 -and -not ($AllowExitOne -and $exitCode -eq 1)) {
        $rendered = $Arguments -join ' '
        throw "git $rendered failed with exit code $exitCode`n$($output -join [Environment]::NewLine)"
    }

    [pscustomobject]@{
        ExitCode = $exitCode
        Output   = $output
    }
}

function Test-UnfinishedGitOperation {
    param([Parameter(Mandatory)][string]$GitDirectory)

    $markers = @(
        'MERGE_HEAD',
        'CHERRY_PICK_HEAD',
        'REVERT_HEAD',
        'rebase-merge',
        'rebase-apply'
    )

    foreach ($marker in $markers) {
        if (Test-Path (Join-Path $GitDirectory $marker)) {
            return $marker
        }
    }

    return $null
}

function Test-WatchedMarkdownPath {
    param(
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter(Mandatory)][string[]]$Folders
    )

    $normalized = $RelativePath -replace '\\', '/'
    if (-not $normalized.EndsWith('.md', [StringComparison]::OrdinalIgnoreCase)) {
        return $false
    }

    foreach ($folder in $Folders) {
        $prefix = ($folder -replace '\\', '/').Trim('/')
        if ($prefix -and $normalized.StartsWith("$prefix/", [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }

    return $false
}

function Get-HandoffStatus {
    param([Parameter(Mandatory)][string]$Path)

    $head = @(Get-Content -LiteralPath $Path -TotalCount 50 -ErrorAction Stop)
    foreach ($line in $head) {
        if ($line -match '^\s*status:\s*([A-Z0-9_-]+)\s*$') {
            return $matches[1].ToUpperInvariant()
        }
    }

    return $null
}

$gitCommand = Get-Command git -ErrorAction Stop
$script:Git = $gitCommand.Source
$script:Repository = (Resolve-Path -LiteralPath $RepoPath -ErrorAction Stop).Path

$inside = Invoke-Git -Arguments @('rev-parse', '--is-inside-work-tree')
if (($inside.Output -join '').Trim() -ne 'true') {
    throw "Not a Git repository: $script:Repository"
}

$gitDirResult = Invoke-Git -Arguments @('rev-parse', '--git-dir')
$gitDirRaw = ($gitDirResult.Output -join '').Trim()
$gitDirectory = if ([IO.Path]::IsPathRooted($gitDirRaw)) {
    $gitDirRaw
} else {
    Join-Path $script:Repository $gitDirRaw
}

$unfinished = Test-UnfinishedGitOperation -GitDirectory $gitDirectory
if ($unfinished) {
    throw "Git operation in progress ($unfinished). Finish or abort it before running the bridge."
}

$stagedBefore = Invoke-Git -Arguments @('diff', '--cached', '--name-only')
if ($stagedBefore.Output.Count -gt 0) {
    throw 'The index already contains staged changes. Commit or unstage them before running the bridge.'
}

$modified = (Invoke-Git -Arguments @('diff', '--name-only')).Output
$untracked = (Invoke-Git -Arguments @('ls-files', '--others', '--exclude-standard')).Output
$candidates = @($modified + $untracked | Where-Object { $_ } | Sort-Object -Unique)
$selected = [System.Collections.Generic.List[string]]::new()

foreach ($relativePath in $candidates) {
    if (-not (Test-WatchedMarkdownPath -RelativePath $relativePath -Folders $WatchFolders)) {
        continue
    }

    $fullPath = Join-Path $script:Repository ($relativePath -replace '/', [IO.Path]::DirectorySeparatorChar)
    if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        continue
    }

    $item = Get-Item -LiteralPath $fullPath -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        Write-Warning "Skipping symbolic link or reparse point: $relativePath"
        continue
    }

    $ageSeconds = ((Get-Date) - $item.LastWriteTime).TotalSeconds
    if ($ageSeconds -lt $QuietSeconds) {
        Write-Verbose "Skipping file still inside quiet window: $relativePath"
        continue
    }

    $status = Get-HandoffStatus -Path $fullPath
    if (-not $status -or $TerminalStatuses -notcontains $status) {
        continue
    }

    $selected.Add($relativePath)
    Write-Host "Selected $relativePath (status=$status)"
}

if ($selected.Count -eq 0) {
    Write-Host 'No terminal handoff files are ready.'
    return
}

if ($DryRun) {
    Write-Host 'Dry run: no files were staged or committed.'
    return
}

foreach ($relativePath in $selected) {
    if ($PSCmdlet.ShouldProcess($relativePath, 'Stage terminal handoff')) {
        Invoke-Git -Arguments @('add', '--', $relativePath) | Out-Null
    }
}

$stagedAfter = Invoke-Git -Arguments @('diff', '--cached', '--name-only')
$stagedPaths = @($stagedAfter.Output | Where-Object { $_ })
$unexpected = @($stagedPaths | Where-Object { $selected -notcontains $_ })
if ($unexpected.Count -gt 0) {
    Invoke-Git -Arguments @('reset', '--') | Out-Null
    throw "Safety check failed: unexpected staged paths: $($unexpected -join ', ')"
}

if ($PSCmdlet.ShouldProcess($script:Repository, "Commit $($selected.Count) terminal handoff file(s)")) {
    Invoke-Git -Arguments @('commit', '-m', $CommitMessage) | Out-Null
    Write-Host "Committed $($selected.Count) terminal handoff file(s)."
}

if ($Push) {
    if ($PSCmdlet.ShouldProcess("$Remote/$Branch", 'Push committed handoffs')) {
        Invoke-Git -Arguments @('push', $Remote, "HEAD:$Branch") | Out-Null
        Write-Host "Pushed to $Remote/$Branch."
    }
}
