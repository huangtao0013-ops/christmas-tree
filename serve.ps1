# Minimal static file server for Windows PowerShell (no Node / Python needed).
# Serves this folder over http://127.0.0.1:<port> so ES modules, wasm and the camera work.

$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$startPort = 5188

$mime = @{
    ".html" = "text/html; charset=utf-8"
    ".htm"  = "text/html; charset=utf-8"
    ".css"  = "text/css; charset=utf-8"
    ".js"   = "text/javascript; charset=utf-8"
    ".mjs"  = "text/javascript; charset=utf-8"
    ".json" = "application/json; charset=utf-8"
    ".png"  = "image/png"
    ".jpg"  = "image/jpeg"
    ".jpeg" = "image/jpeg"
    ".gif"  = "image/gif"
    ".webp" = "image/webp"
    ".bmp"  = "image/bmp"
    ".svg"  = "image/svg+xml"
    ".ico"  = "image/x-icon"
    ".wasm" = "application/wasm"
    ".task" = "application/octet-stream"
    ".txt"  = "text/plain; charset=utf-8"
    ".md"   = "text/plain; charset=utf-8"
}

# pick a free port
$listener = New-Object System.Net.HttpListener
$port = $startPort
$bound = $false
for ($p = $startPort; $p -lt $startPort + 30; $p++) {
    try {
        $listener.Prefixes.Clear()
        $listener.Prefixes.Add("http://127.0.0.1:$p/")
        $listener.Start()
        $port = $p
        $bound = $true
        break
    } catch { }
}
if (-not $bound) {
    Write-Host "Could not bind any port between $startPort and $($startPort + 29)." -ForegroundColor Red
    Read-Host "Press Enter to exit"
    exit 1
}

$url = "http://127.0.0.1:$port/"
Write-Host ""
Write-Host "  Christmas Tree is running at $url" -ForegroundColor Green
Write-Host "  Keep this window open while using it. Close it to stop." -ForegroundColor DarkGray
Write-Host ""
Start-Process $url

function Get-PhotoList {
    $images = @(".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp")
    $items = @()
    foreach ($f in (Get-ChildItem -Path $root -File)) {
        if ($images -contains $f.Extension.ToLower()) {
            $base = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
            $title = $base
            if ($base -match "^[0-9a-fA-F]{16,}$") { $title = "" }
            $items += [pscustomobject]@{
                name  = $title
                url   = "/" + [System.Uri]::EscapeDataString($f.Name)
                mtime = $f.LastWriteTime.Ticks / 10000
            }
        }
    }
    return @($items | Sort-Object mtime)
}

try {
    while ($listener.IsListening) {
        $ctx = $listener.GetContext()
        $req = $ctx.Request
        $res = $ctx.Response
        try {
            $rawPath = $req.Url.AbsolutePath
            $path = $rawPath
            try { $path = [System.Uri]::UnescapeDataString($rawPath) } catch { }
            if ([string]::IsNullOrEmpty($path) -or $path -eq "/") { $path = "/index.html" }

            if ($path -eq "/api/photos") {
                $items = @(Get-PhotoList)
                if ($items.Count -eq 0) {
                    $json = '{"photos":[]}'
                } elseif ($items.Count -eq 1) {
                    $json = '{"photos":[' + (ConvertTo-Json -InputObject $items[0] -Compress) + ']}'
                } else {
                    $json = '{"photos":' + (ConvertTo-Json -InputObject $items -Depth 4 -Compress) + '}'
                }
                $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
                $res.ContentType = "application/json; charset=utf-8"
                $res.Headers.Add("Cache-Control", "no-store")
                $res.ContentLength64 = $bytes.Length
                if ($req.HttpMethod -ne "HEAD") { $res.OutputStream.Write($bytes, 0, $bytes.Length) }
                $res.OutputStream.Close()
                continue
            }

            $rel = $path.TrimStart("/") -replace "/", [System.IO.Path]::DirectorySeparatorChar
            $full = [System.IO.Path]::GetFullPath((Join-Path $root $rel))

            $rootFull = [System.IO.Path]::GetFullPath($root)
            if (-not $full.StartsWith($rootFull)) {
                $res.StatusCode = 403
                $res.ContentType = "text/plain; charset=utf-8"
                $body = [System.Text.Encoding]::UTF8.GetBytes("403 Forbidden")
                $res.ContentLength64 = $body.Length
                $res.OutputStream.Write($body, 0, $body.Length)
                $res.OutputStream.Close()
                continue
            }

            if (Test-Path -LiteralPath $full -PathType Leaf) {
                $ext = [System.IO.Path]::GetExtension($full).ToLower()
                $ctype = $mime[$ext]
                if (-not $ctype) { $ctype = "application/octet-stream" }
                $bytes = [System.IO.File]::ReadAllBytes($full)
                $res.ContentType = $ctype
                $res.ContentLength64 = $bytes.Length
                if ($req.HttpMethod -ne "HEAD") { $res.OutputStream.Write($bytes, 0, $bytes.Length) }
                $res.OutputStream.Close()
            } else {
                $res.StatusCode = 404
                $res.ContentType = "text/plain; charset=utf-8"
                $body = [System.Text.Encoding]::UTF8.GetBytes("404 Not Found")
                $res.ContentLength64 = $body.Length
                $res.OutputStream.Write($body, 0, $body.Length)
                $res.OutputStream.Close()
            }
        } catch {
            try { $res.StatusCode = 500; $res.OutputStream.Close() } catch { }
        }
    }
} finally {
    $listener.Stop()
    $listener.Close()
}
