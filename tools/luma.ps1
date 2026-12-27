<#
Creates or exports a Luma addon. Run it from anywhere.

  luma.ps1 new my_shop [-Template counter|menu|hud]   new addon in addons/my_shop
  luma.ps1 export my_shop                             turns an in-game draft project into addons/my_shop
  luma.ps1 pull my_shop [-Addon folder]               copies in-game drafts back over the addon they belong to

Existing files are never replaced by new or export. pull shows what it will change and needs -Yes.
#>
param([Parameter(Mandatory)][ValidateSet('new','export','pull')][string]$Action,
    [Parameter(Mandatory)][string]$Name,[ValidateSet('counter','menu','hud')][string]$Template='counter',
    [string]$Addon='',[switch]$Yes)
$ErrorActionPreference='Stop'
if ($Name -cnotmatch '^[a-z][a-z0-9_]{0,47}$') { throw 'Use a name with lowercase letters, digits and underscores.' }
if ($Addon -and $Addon -notmatch '^[\w-]+$') { throw 'Give the addon folder name only, not a path.' }
$luma=Split-Path $PSScriptRoot
$addons=Split-Path $luma
$data=Join-Path (Split-Path $addons) 'data/luma/dev'
$utf8=New-Object Text.UTF8Encoding $false
function Read-Text($path) { [IO.File]::ReadAllText($path) -replace "`r`n?","`n" }
function Write-Text($path,$text) {
    [void][IO.Directory]::CreateDirectory((Split-Path $path))
    [IO.File]::WriteAllText($path,$text,$utf8)
}
function ConvertTo-LuaList($items) {
    '{' + ((@($items) | Where-Object { $_ } | ForEach-Object {
        if ($_ -isnot [string] -or $_ -cnotmatch '^[a-z0-9_][a-z0-9_./-]{0,63}$' -or $_.Contains('..')) { throw "Unexpected name in the project file: $_" }
        '"' + $_ + '"' }) -join ', ') + '}'
}
function Get-Pixels($v,$default) {
    if ($v -isnot [int] -and $v -isnot [long] -and $v -isnot [double] -and $v -isnot [decimal]) { return "$default" }
    "$([int][Math]::Max(20,[Math]::Min(8192,$v)))"
}
# Refuse to write through a junction or symbolic link that leaves the addon.
function Assert-Inside($root,$path) {
    $full=[IO.Path]::GetFullPath($path); $top=[IO.Path]::GetFullPath($root)
    if (!$full.StartsWith($top + [IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)) { throw "Outside the addon: $full" }
    for ($at=$full; $at.Length -ge $top.Length; $at=Split-Path $at) {
        $item=Get-Item -LiteralPath $at -Force -ErrorAction SilentlyContinue
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Refusing to write through a link: $at" }
    }
}
function ConvertTo-Lua($v) {
    if ($null -eq $v) { return 'nil' }
    if ($v -is [string]) { return '"' + $v.Replace('\','\\').Replace('"','\"').Replace("`n",'\n').Replace("`r",'\r') + '"' }
    if ($v -is [bool]) { return "$v".ToLower() }
    if ($v -is [Array]) { return '{' + (($v | ForEach-Object { ConvertTo-Lua $_ }) -join ', ') + '}' }
    if ($v -is [Management.Automation.PSCustomObject]) {
        return '{' + (($v.PSObject.Properties | ForEach-Object {
            '[' + (ConvertTo-Lua $_.Name) + ']=' + (ConvertTo-Lua $_.Value) }) -join ', ') + '}'
    }
    return [Convert]::ToString($v,[Globalization.CultureInfo]::InvariantCulture)
}
function New-ClientLua($files,$cfg) {
    $preview=if ($files['preview.json']) { $files['preview.json'] | ConvertFrom-Json } else { [pscustomobject]@{} }
    $events=New-Object Collections.Generic.SortedSet[string]
    foreach ($key in $files.Keys) {
        foreach ($m in [regex]::Matches($files[$key],'Luma\.emit\(\s*["'']([\w:.-]+)["'']|data-luma-(?:click|change|submit)="([\w:.-]+)"')) {
            [void]$events.Add($m.Groups[1].Value + $m.Groups[2].Value)
        }
    }
    $handlers=@($events | ForEach-Object { "app:On(`"$_`", function(data)`n        -- Update your data here, then: app:Patch({key=value})`n    end)" }) -join "`n    "
    if (!$handlers) { $handlers='-- This page sends no events yet.' }
    $values=@{id=$Name;styles=(ConvertTo-LuaList $cfg.styles);scripts=(ConvertTo-LuaList $cfg.scripts);requires=(ConvertTo-LuaList $cfg.requires)
        width=(Get-Pixels $preview.width 400);height=(Get-Pixels $preview.height 300)
        hud=$(if ($preview.hud) {'hud=true'} else {'draggable=true'});state=$(if ($preview.state) {ConvertTo-Lua $preview.state} else {'{}'});handlers=$handlers}
    $text=Read-Text (Join-Path $luma 'web/luma/templates/client.lua.txt')
    # One pass, so an inserted value can never act as a placeholder.
    [regex]::Replace($text,'\{\{(\w+)\}\}',[Text.RegularExpressions.MatchEvaluator]{ param($m) [string]$values[$m.Groups[1].Value] })
}
if ($Action -eq 'pull') {
    $target=Join-Path $addons $(if ($Addon) {$Addon} else {$Name})
    $source=Join-Path $data "web/$Name"
    $web=Join-Path $target "web/$Name"
    if (!(Test-Path -LiteralPath $web)) { throw "No addon files at $web. Use -Addon <folder>, or export a new project." }
    $changed=@(Get-ChildItem -LiteralPath $source -File -Recurse -Filter '*.txt' -ErrorAction SilentlyContinue | Where-Object Name -notlike '*.bak.txt' | ForEach-Object {
        $rel=$_.FullName.Substring((Resolve-Path $source).Path.Length+1) -replace '\.txt$',''
        if ($rel -cnotmatch '^[a-z0-9_][a-z0-9_.\\-]*\.(html|css|js|json)$' -or $rel.Contains('..')) { return }
        $to=Join-Path $web $rel
        Assert-Inside $target $to
        $text=Read-Text $_.FullName
        $exists=Test-Path -LiteralPath $to
        if (!$exists -or (Read-Text $to) -cne $text) {
            [pscustomobject]@{File=$rel;Text=$text;To=$to;Exists=$exists;Before=$(if ($exists) { [IO.File]::ReadAllText($to) });Newer=($exists -and (Get-Item -LiteralPath $to).LastWriteTime -gt $_.LastWriteTime)}
        }
    })
    if (!$changed) { Write-Host 'Nothing to copy.'; return }
    foreach ($c in $changed) { Write-Host ("{0,-9} {1}{2}" -f $(if ($c.Exists) {'replace'} else {'create'}),$c.File,$(if ($c.Newer) {'   skipped: the addon file is newer than the draft'} else {''})) }
    if (!$Yes) { Write-Host 'Run again with -Yes to copy these files.'; return }
    foreach ($c in $changed) {
        if ($c.Newer) { continue }
        # Write beside the file, check it, then swap it in. The old version stays as .bak.
        $part="$($c.To).$([Guid]::NewGuid().ToString('N')).part"
        Assert-Inside $target $c.To
        Assert-Inside $target "$($c.To).bak"
        [void][IO.Directory]::CreateDirectory((Split-Path $c.To))
        $stream=[IO.File]::Open($part,[IO.FileMode]::CreateNew)
        try { $bytes=$utf8.GetBytes($c.Text); $stream.Write($bytes,0,$bytes.Length) } finally { $stream.Dispose() }
        if ([IO.File]::ReadAllText($part) -cne $c.Text) { throw "Could not write $part" }
        if ($c.Exists -ne (Test-Path -LiteralPath $c.To) -or ($c.Exists -and [IO.File]::ReadAllText($c.To) -cne $c.Before)) {
            Remove-Item -LiteralPath $part
            throw "$($c.File) changed while copying, so it was left alone. Run pull again."
        }
        if ($c.Exists) { [IO.File]::Replace($part,$c.To,"$($c.To).bak") } else { [IO.File]::Move($part,$c.To) }
    }
    Write-Host "Copied to $web"
    return
}
$target=Join-Path $addons $Name
if (Test-Path -LiteralPath $target) { throw "$target already exists. Nothing was changed." }
$files=[ordered]@{}
if ($Action -eq 'new') {
    $cfg=[pscustomobject]@{styles=@('style.css');scripts=@('app.js');requires=@('luma.ui')}
    foreach ($file in 'index.html','style.css','app.js','preview.json') {
        $files[$file]=(Read-Text (Join-Path $luma "web/luma/templates/$Template/$file")).Replace('{{id}}',$Name)
    }
} else {
    $project=Join-Path $data "projects/$Name.json"
    if (!(Test-Path -LiteralPath $project)) { throw "There is no draft project called $Name in $data" }
    $cfg=Read-Text $project | ConvertFrom-Json
    foreach ($file in @('index.html')+@($cfg.styles)+@($cfg.scripts)+@('preview.json') | Where-Object { $_ }) {
        if ($file -cnotmatch '^[a-z0-9_][a-z0-9_./-]*$' -or $file.Contains('..')) { throw "Unexpected file name $file" }
        $files[$file]=Read-Text (Join-Path $data "web/$Name/$file.txt")
    }
}
$lua=New-ClientLua $files $cfg
# Build beside the target, then rename, so a failure never leaves half an addon.
$work=Join-Path $addons (".luma-$Name-" + [Guid]::NewGuid().ToString('N').Substring(0,8))
try {
    foreach ($file in $files.Keys) { Write-Text (Join-Path $work "web/$Name/$file") $files[$file] }
    Write-Text (Join-Path $work "lua/autorun/$Name.lua") $lua
    [IO.Directory]::Move($work,$target)
} finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
}
Write-Host "Created $target"
Write-Host "Restart the server so it finds the new addon folder, then run $Name in the client console."
