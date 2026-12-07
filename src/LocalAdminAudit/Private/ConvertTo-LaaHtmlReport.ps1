function ConvertTo-LaaHtmlReport {
    <#
    .SYNOPSIS
        Builds the single-file HTML report (inline CSS and JavaScript, no external files).
    .DESCRIPTION
        Sections: summary cards, top unexpected accounts, all memberships (sortable and
        filterable), computers that could not be read, and baseline changes when a
        baseline was compared. Rows are rendered here, HTML-encoded; the script only
        sorts and hides existing rows, so no data is ever parsed as code. A
        Content-Security-Policy blocks any external load.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyCollection()]
        [object[]] $Result = @(),

        [AllowEmptyCollection()]
        [object[]] $Finding = @(),

        # $null when no baseline was compared; empty when nothing changed.
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]] $Change,

        [string] $BaselinePath,

        [datetime] $GeneratedAt = (Get-Date)
    )

    $style = @'
:root { --surface: #fcfcfb; --card: #ffffff; --text: #0b0b0b; --muted: #52514e; --line: #e1e0d9; --good: #006300; --critical: #d03b3b; --serious: #b4501f; }
@media (prefers-color-scheme: dark) {
  :root { --surface: #1a1a19; --card: #232322; --text: #f0efec; --muted: #c3c2b7; --line: #383835; --good: #0ca30c; --critical: #ef6b6b; --serious: #ec835a; }
}
* { box-sizing: border-box; }
body { margin: 0; padding: 24px; background: var(--surface); color: var(--text); font: 14px/1.45 "Segoe UI", system-ui, -apple-system, sans-serif; }
h1 { margin: 0 0 4px; font-size: 22px; }
h2 { margin: 32px 0 8px; font-size: 17px; }
.muted { color: var(--muted); }
.cards { display: flex; flex-wrap: wrap; gap: 12px; margin-top: 16px; }
.card { background: var(--card); border: 1px solid var(--line); border-radius: 8px; padding: 12px 16px; min-width: 150px; }
.card .value { font-size: 28px; font-weight: 600; font-variant-numeric: tabular-nums; }
.card .label { color: var(--muted); font-size: 13px; }
.card.alert .value { color: var(--critical); }
table { border-collapse: collapse; width: 100%; background: var(--card); border: 1px solid var(--line); }
th, td { text-align: left; padding: 6px 10px; border-bottom: 1px solid var(--line); vertical-align: top; word-break: break-word; }
th { cursor: pointer; user-select: none; white-space: nowrap; color: var(--muted); font-weight: 600; }
th[aria-sort="ascending"]::after { content: " \25B2"; }
th[aria-sort="descending"]::after { content: " \25BC"; }
.badge { font-weight: 600; white-space: nowrap; }
.badge.unexpected::before, .badge.added::before { content: "\26A0 "; }
.badge.unexpected, .badge.added { color: var(--critical); }
.badge.expected::before, .badge.removed::before { content: "\2713 "; }
.badge.expected, .badge.removed { color: var(--good); }
.badge.unreachable, .badge.accessdenied, .badge.error { color: var(--serious); }
.filters { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; margin-bottom: 8px; }
.filters input, .filters select { font: inherit; padding: 4px 8px; color: var(--text); background: var(--card); border: 1px solid var(--line); border-radius: 4px; }
.filters input { min-width: 260px; }
footer { margin-top: 32px; color: var(--muted); font-size: 12px; }
'@

    $script = @'
(function () {
  function cellText(row, index) { var cell = row.cells[index]; return cell ? cell.textContent.trim() : ''; }
  function compare(a, b) {
    var x = parseFloat(a), y = parseFloat(b);
    if (!isNaN(x) && !isNaN(y) && String(x) === a && String(y) === b) { return x - y; }
    return a.localeCompare(b, undefined, { sensitivity: 'base', numeric: true });
  }
  function sortBy(table, header, index) {
    var descending = header.getAttribute('aria-sort') === 'ascending';
    var headers = table.tHead.rows[0].cells;
    for (var i = 0; i < headers.length; i++) { headers[i].removeAttribute('aria-sort'); }
    header.setAttribute('aria-sort', descending ? 'descending' : 'ascending');
    var body = table.tBodies[0];
    var rows = Array.prototype.slice.call(body.rows);
    rows.sort(function (r1, r2) { var c = compare(cellText(r1, index), cellText(r2, index)); return descending ? -c : c; });
    for (var j = 0; j < rows.length; j++) { body.appendChild(rows[j]); }
  }
  var tables = document.querySelectorAll('table.sortable');
  Array.prototype.forEach.call(tables, function (table) {
    Array.prototype.forEach.call(table.tHead.rows[0].cells, function (header, index) {
      header.addEventListener('click', function () { sortBy(table, header, index); });
      header.addEventListener('keydown', function (e) { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); sortBy(table, header, index); } });
    });
  });
  var table = document.getElementById('memberships');
  var text = document.getElementById('filter-text');
  var status = document.getElementById('filter-status');
  var count = document.getElementById('filter-count');
  if (!table || !text || !status) { return; }
  var statusIndex = parseInt(table.getAttribute('data-status-column'), 10);
  function applyFilter() {
    var needle = text.value.trim().toLowerCase();
    var wanted = status.value;
    var shown = 0;
    Array.prototype.forEach.call(table.tBodies[0].rows, function (row) {
      var visible = (!needle || row.textContent.toLowerCase().indexOf(needle) !== -1) && (!wanted || cellText(row, statusIndex) === wanted);
      row.style.display = visible ? '' : 'none';
      if (visible) { shown++; }
    });
    count.textContent = shown + ' of ' + table.tBodies[0].rows.length + ' shown';
  }
  text.addEventListener('input', applyFilter);
  status.addEventListener('change', applyFilter);
  applyFilter();
})();
'@

    $findings = @($Finding | Where-Object { $null -ne $_ })
    $results = @($Result | Where-Object { $null -ne $_ })
    $unexpected = @($findings | Where-Object { $_.Status -eq 'Unexpected' })
    $notRead = @($results | Where-Object { $_.Status -ne 'Success' } | Sort-Object -Property Status, ComputerName)
    $unexpectedComputers = @($unexpected | ForEach-Object { [string] $_.ComputerName } | Sort-Object -Unique)
    $topAccounts = @()
    if ($findings.Count -gt 0) {
        $topAccounts = @($findings | Get-LaaSummary | Where-Object { $_.UnexpectedComputerCount -gt 0 } |
                Sort-Object -Property @{ Expression = 'UnexpectedComputerCount'; Descending = $true }, @{ Expression = 'Account'; Descending = $false } |
                Select-Object -First 10)
    }

    $cards = @(
        @{ Label = 'Computers'; Value = $results.Count }
        @{ Label = 'Read successfully'; Value = $results.Count - $notRead.Count }
        @{ Label = 'Not read (unreachable, denied, error)'; Value = $notRead.Count; Alert = $notRead.Count -gt 0 }
        @{ Label = 'Admin memberships'; Value = $findings.Count }
        @{ Label = 'Unexpected memberships'; Value = $unexpected.Count; Alert = $unexpected.Count -gt 0 }
        @{ Label = 'Computers with unexpected admins'; Value = $unexpectedComputers.Count; Alert = $unexpectedComputers.Count -gt 0 }
    )
    if ($null -ne $Change) {
        $changeCount = @($Change | Where-Object { $null -ne $_ }).Count
        $cards += @{ Label = 'Changes since baseline'; Value = $changeCount; Alert = $changeCount -gt 0 }
    }

    $html = New-Object -TypeName 'System.Text.StringBuilder'
    [void] $html.Append('<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">')
    [void] $html.Append('<meta http-equiv="Content-Security-Policy" content="default-src ''none''; style-src ''unsafe-inline''; script-src ''unsafe-inline''">')
    [void] $html.Append('<meta name="viewport" content="width=device-width, initial-scale=1">')
    [void] $html.Append('<title>Local administrators audit</title><style>' + $style + '</style></head><body>')
    [void] $html.Append('<h1>Local administrators audit</h1>')
    [void] $html.Append('<div class="muted">Generated ' + (ConvertTo-LaaHtmlText -Value $GeneratedAt.ToString('yyyy-MM-dd HH:mm:ss zzz')) + ' by LocalAdminAudit (read-only).</div>')

    [void] $html.Append('<section class="cards">')
    foreach ($card in $cards) {
        $class = 'card'
        if ($card.ContainsKey('Alert') -and $card.Alert) {
            $class = 'card alert'
        }
        [void] $html.Append('<div class="' + $class + '"><div class="value">' + (ConvertTo-LaaHtmlText -Value $card.Value) + '</div><div class="label">' + (ConvertTo-LaaHtmlText -Value $card.Label) + '</div></div>')
    }
    [void] $html.Append('</section>')

    [void] $html.Append('<h2>Top unexpected accounts</h2>')
    if ($topAccounts.Count -eq 0) {
        [void] $html.Append('<p class="muted">No unexpected accounts.</p>')
    }
    else {
        $columns = [ordered] @{ 'Account' = 'Account'; 'Type' = 'MemberType'; 'Unexpected on (computers)' = 'UnexpectedComputerCount'; 'Admin on (computers)' = 'ComputerCount'; 'Flags' = 'Flags' }
        [void] $html.Append((ConvertTo-LaaHtmlTable -Id 'top-accounts' -Column $columns -InputObject $topAccounts))
    }

    [void] $html.Append('<h2>Memberships</h2>')
    if ($findings.Count -eq 0) {
        [void] $html.Append('<p class="muted">No memberships were read.</p>')
    }
    else {
        [void] $html.Append('<div class="filters"><input id="filter-text" type="search" placeholder="Filter by computer, account, reason..." aria-label="Filter memberships">')
        [void] $html.Append('<select id="filter-status" aria-label="Status"><option value="">All statuses</option><option value="Unexpected">Unexpected</option><option value="Expected">Expected</option></select>')
        [void] $html.Append('<span id="filter-count" class="muted"></span></div>')
        $columns = [ordered] @{ 'Computer' = 'ComputerName'; 'Account' = 'Account'; 'Type' = 'MemberType'; 'Via' = 'Via'; 'Status' = 'Status'; 'Reason' = 'Reason'; 'Flags' = 'Flags' }
        $sorted = @($findings | Sort-Object -Property @{ Expression = { $_.Status -ne 'Unexpected' } }, ComputerName, Account)
        $table = ConvertTo-LaaHtmlTable -Id 'memberships' -Column $columns -InputObject $sorted -BadgeColumn 'Status'
        # The filter script finds the Status column by index.
        [void] $html.Append($table.Replace('<table id="memberships" class="sortable">', '<table id="memberships" class="sortable" data-status-column="4">'))
    }

    [void] $html.Append('<h2>Computers not read</h2>')
    if ($notRead.Count -eq 0) {
        [void] $html.Append('<p class="muted">Every computer was read.</p>')
    }
    else {
        $columns = [ordered] @{ 'Computer' = 'ComputerName'; 'Status' = 'Status'; 'Message' = 'Message' }
        [void] $html.Append((ConvertTo-LaaHtmlTable -Id 'not-read' -Column $columns -InputObject $notRead -BadgeColumn 'Status'))
    }

    if ($null -ne $Change) {
        [void] $html.Append('<h2>Changes since baseline</h2>')
        if (-not [string]::IsNullOrWhiteSpace($BaselinePath)) {
            [void] $html.Append('<div class="muted">Baseline: ' + (ConvertTo-LaaHtmlText -Value $BaselinePath) + '</div>')
        }
        $changes = @($Change | Where-Object { $null -ne $_ })
        if ($changes.Count -eq 0) {
            [void] $html.Append('<p class="muted">No changes.</p>')
        }
        else {
            $columns = [ordered] @{ 'Change' = 'ChangeType'; 'Computer' = 'ComputerName'; 'Account' = 'Account'; 'Type' = 'MemberType' }
            [void] $html.Append((ConvertTo-LaaHtmlTable -Id 'changes' -Column $columns -InputObject $changes -BadgeColumn 'ChangeType'))
        }
    }

    [void] $html.Append('<footer>LocalAdminAudit only reads group membership. It never changes it, never stores credentials and never tries passwords.</footer>')
    [void] $html.Append('<script>' + $script + '</script></body></html>')
    $html.ToString()
}
