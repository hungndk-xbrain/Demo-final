[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$outputPath = Join-Path $root 'k8s\configmap.yaml'

function Add-BlockScalar {
    param(
        [System.Collections.Generic.List[string]]$Lines,
        [string]$Key,
        [string]$SourcePath
    )

    # YAML clip chomping (`|`) preserves the source file's single final newline.
    $Lines.Add("  ${Key}: |")
    $content = [System.IO.File]::ReadAllText($SourcePath, [System.Text.Encoding]::UTF8)
    $content = $content.Replace("`r`n", "`n").Replace("`r", "`n")
    if ($content.EndsWith("`n")) {
        $content = $content.Substring(0, $content.Length - 1)
    }
    foreach ($line in $content.Split("`n")) {
        $Lines.Add("    $line")
    }
}

$lines = [System.Collections.Generic.List[string]]::new()
$lines.Add('apiVersion: v1')
$lines.Add('kind: ConfigMap')
$lines.Add('metadata:')
$lines.Add('  name: load-simulator-script')
$lines.Add('  namespace: demo-load')
$lines.Add('  labels:')
$lines.Add('    app.kubernetes.io/name: load-simulator')
$lines.Add('    service: load-simulator')
$lines.Add('    app.kubernetes.io/part-of: xora-demo')
$lines.Add('data:')
Add-BlockScalar -Lines $lines -Key 'simulator.py' -SourcePath (Join-Path $root 'simulator.py')
Add-BlockScalar -Lines $lines -Key 'index.html' -SourcePath (Join-Path $root 'index.html')

$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[System.IO.File]::WriteAllText($outputPath, (($lines -join "`n") + "`n"), $utf8NoBom)
Write-Host "Đã tạo $outputPath"
