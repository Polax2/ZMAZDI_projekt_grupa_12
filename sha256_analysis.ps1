param([string]$Directory = $PSScriptRoot)
$ErrorActionPreference = 'Stop'
$Directory = (Resolve-Path -LiteralPath $Directory).Path
$references = @{}
Get-Content -LiteralPath (Join-Path $Directory 'SHA256.txt') | ForEach-Object {
    if ($_ -match '^\s*((?:AI|R)\d{2})\.\w+\s+([A-Fa-f0-9]{64})\s*$') {
        if ($references.ContainsKey($Matches[1])) { throw 'Duplicate reference ID' }
        $references[$Matches[1]] = $Matches[2].ToUpper()
    }
}
if ($references.Count -ne 12) { throw "Expected 12 reference hashes; found $($references.Count)" }
$PSVersionTable | Out-File (Join-Path $Directory 'powershell_version.txt')
$results = @(Get-ChildItem -LiteralPath $Directory -File |
    Where-Object { $_.Extension -in '.jpg','.jpeg','.png','.webp' } |
    Sort-Object Name | ForEach-Object {
        $id = ($_.BaseName -split '_')[0]
        if (!$references.ContainsKey($id)) { throw "Unknown image ID: $($_.Name)" }
        [PSCustomObject]@{
            ID = $id
            Filename = $_.Name
            Format = $_.Extension.TrimStart('.').ToUpper()
            Size_Bytes = $_.Length
            SHA256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
        }
    })
if ($results.Count -ne 25) { throw "Expected 25 downloaded files; found $($results.Count)" }
$results | Export-Csv (Join-Path $Directory 'google_lens_sha256.csv') -NoTypeInformation -Encoding UTF8
$duplicates = @($results | Group-Object SHA256 | Where-Object { $_.Count -gt 1 })
$duplicates | ForEach-Object { $_.Group } | Export-Csv (Join-Path $Directory 'identical_copies.csv') -NoTypeInformation -Encoding UTF8
$comparison = @($results | ForEach-Object {
    [PSCustomObject]@{
        ID = $_.ID
        Filename = $_.Filename
        SHA256 = $_.SHA256
        Reference_SHA256 = $references[$_.ID]
        Match = ($_.SHA256 -eq $references[$_.ID])
    }
})
$comparison | Export-Csv (Join-Path $Directory 'reference_comparison.csv') -NoTypeInformation -Encoding UTF8
$summary = @($references.Keys | Sort-Object | ForEach-Object {
    $id = $_
    $files = @($comparison | Where-Object ID -eq $id)
    [PSCustomObject]@{
        ID = $id
        Files = $files.Count
        Unique_SHA256 = @($files | Select-Object -ExpandProperty SHA256 -Unique).Count
        Matches = @($files | Where-Object { $_.Match }).Count
        Different = @($files | Where-Object { !$_.Match }).Count
    }
})
$summary | Export-Csv (Join-Path $Directory 'sha256_summary.csv') -NoTypeInformation -Encoding UTF8
Write-Host "Reference hashes: $($references.Count)"
Write-Host "Analysed files: $($results.Count)"
Write-Host "Unique SHA-256: $(@($results.SHA256 | Sort-Object -Unique).Count)"
Write-Host "Identical file groups: $($duplicates.Count)"
Write-Host "Reference matches: $(@($comparison | Where-Object { $_.Match }).Count)"
Write-Host "Different hashes: $(@($comparison | Where-Object { !$_.Match }).Count)"
Write-Host "IDs with reference matches: $(@($summary | Where-Object { $_.Matches -gt 0 }).Count)"
$duplicates | ForEach-Object {
    Write-Host "`nSHA-256: $($_.Name)"
    $_.Group | Select-Object Filename,Size_Bytes | Format-Table -AutoSize | Out-Host
}
$summary | Format-Table -AutoSize | Out-Host
