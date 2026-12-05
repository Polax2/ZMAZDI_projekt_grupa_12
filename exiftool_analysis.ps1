$ErrorActionPreference = 'Stop'
$exe = '.exe'
$root = ' '
$out = Join-Path $root ('results\run_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
New-Item -ItemType Directory -Path $out -Force | Out-Null
Start-Transcript -Path (Join-Path $out 'session_log.txt')
try {
    $files = @(foreach ($folder in @('refernece','lens')) {
        Get-ChildItem -LiteralPath (Join-Path $root $folder) -File | Where-Object { $_.Extension -in @('.jpg','.jpeg','.png','.webp') } | Sort-Object Name
    })
    if (!$files.Count) { throw 'No images found' }
    $version = & $exe -ver
    @("ExifTool: $version", "Date: $(Get-Date -Format o)", ($PSVersionTable | Out-String), (Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber | Out-String)) | Set-Content -Encoding UTF8 (Join-Path $out 'environment.txt')
    $paths = @($files | ForEach-Object FullName)
    $before = @{}; foreach ($f in $files) { $before[$f.FullName] = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash }
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [Console]::OutputEncoding = $utf8
    $OutputEncoding = $utf8
    $ErrorActionPreference = 'Continue'
    $json = & $exe -charset filename=UTF8 -a -u -G1:4 -s -j -struct @paths 2> (Join-Path $out 'exiftool_stderr.txt')
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $json | Set-Content -Encoding UTF8 (Join-Path $out 'metadata_full.json')
    if ($code -ne 0) { throw "ExifTool JSON exit code: $code. Inspect logs." }
    $data = ConvertFrom-Json -InputObject ($json -join "`n")
    $data = @($data)
    Write-Host "JSON records: $($data.Count); expected: $($files.Count)"
    if ($data.Count -ne $files.Count) { throw "JSON record count mismatch: got $($data.Count), expected $($files.Count)" }
    $ErrorActionPreference = 'Continue'
    $csv = & $exe -charset filename=UTF8 -G1 -s -csv -FileType -ImageWidth -ImageHeight -EXIF:Make -EXIF:Model -EXIF:DateTimeOriginal -EXIF:Software -XMP:CreatorTool -XMP:Creator -EXIF:Artist -Composite:GPSPosition -XMP:DigitalSourceType -XMP:Description -Comment -Warning -Error @paths 2>> (Join-Path $out 'exiftool_stderr.txt')
    $csvCode = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $csv | Set-Content -Encoding UTF8 (Join-Path $out 'metadata_selected.csv')
    $rows = @(foreach ($f in $files) {
        $after = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
        [pscustomobject]@{ Dataset=$f.Directory.Name; FileName=$f.Name; SHA256Before=$before[$f.FullName]; SHA256After=$after; Unchanged=($before[$f.FullName] -eq $after) }
    })
    $rows | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $out 'integrity.csv')
    if ($csvCode -ne 0) { throw "ExifTool CSV exit code: $csvCode" }
    $rows | Group-Object Dataset | Select-Object Name,Count | Format-Table
    Write-Host "JSON records: $($data.Count)"
    Write-Host "Unchanged files: $(@($rows | Where-Object Unchanged).Count) / $($files.Count)"
    Write-Host "Results: $out"
} finally { Stop-Transcript }
