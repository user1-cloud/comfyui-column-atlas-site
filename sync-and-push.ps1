# 一键同步并发布（本地手动运行）：
#   1) 调用 sync.ps1：采集 B 站动态 -> 解析工作流 -> 发布派生数据 -> 校验 -> 构建 -> 隐私扫描
#   2) 自动生成详细的中文提交说明（对比 HEAD 与本次结果：新增/更新/删除的专栏、图片、工作流、LoRA 模型、媒体文件等）
#   3) git add / commit / push 到当前分支（默认 main），GitHub Actions 会自动构建并部署 GitHub Pages
#   4) 等待 deploy-pages 工作流完成并报告结果
#
# 用法：
#   .\sync-and-push.ps1               # 完整流水线 + 提交 + 推送 + 等待部署
#   .\sync-and-push.ps1 -DryRun       # 只运行 sync 并打印生成的提交说明，不提交不推送
#   .\sync-and-push.ps1 -SkipPush     # 运行并本地提交，但不推送
#   .\sync-and-push.ps1 -NoWatch      # 推送后不等待部署完成
#
# 登录 Cookie（可选）通过环境变量 BILIBILI_COOKIE 提供。

[CmdletBinding()]
param(
    [switch]$DryRun,
    [switch]$SkipPush,
    [switch]$NoWatch,
    [switch]$SkipSync,
    [string]$Note
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$OutputEncoding = [Text.Encoding]::UTF8
Set-Location -LiteralPath $PSScriptRoot

function Write-Step([string]$text) { Write-Host "`n==> $text" -ForegroundColor Cyan }
function Fail([string]$text) { Write-Host "`n错误：$text" -ForegroundColor Red; exit 1 }

function git {
    & git.exe -c core.quotepath=false @args
}

function Read-ArticleFromGit([string]$gitRef, [string]$path) {
    $raw = @(& git -c core.quotepath=false show "${gitRef}:$path" 2>$null)
    if ($LASTEXITCODE -ne 0 -or $raw.Count -eq 0) { return $null }
    try { return (($raw -join "`n") | ConvertFrom-Json) } catch { return $null }
}

function Read-JsonFile([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try { return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Get-ArticleStats($article) {
    $images = @($article.images)
    $workflowImages = @($images | Where-Object { @($_.prompt_entries).Count -gt 0 }).Count
    $loraUsages = 0
    foreach ($img in $images) { $loraUsages += @($img.lora_usages).Count }
    return [pscustomobject]@{
        Title         = [string]$article.title
        ImageCount    = $images.Count
        WorkflowCount = $workflowImages
        LoraUsages    = $loraUsages
    }
}

if (-not (Test-Path -LiteralPath '.git')) { Fail '当前目录不是站点仓库（缺少 .git）' }

$branch = (& git rev-parse --abbrev-ref HEAD 2>$null)
if ($LASTEXITCODE -ne 0 -or -not $branch) { Fail '无法读取当前 git 分支' }
$branch = $branch.Trim()

$pre = @(& git -c core.quotepath=false status --porcelain)
if ($pre.Count -gt 0) {
    Write-Host "提示：运行前工作区已有 $($pre.Count) 项未提交改动，将一并纳入本次提交。" -ForegroundColor Yellow
}

# ---------- 1. 运行同步脚本 ----------
if ($SkipSync) {
    Write-Host '已指定 -SkipSync：跳过 sync.ps1，直接处理当前工作区已有变更。' -ForegroundColor Yellow
} else {
    Write-Step '运行 sync.ps1（采集 -> 解析 -> 发布 -> 校验 -> 构建 -> 隐私扫描）'
    & (Join-Path $PSScriptRoot 'sync.ps1')
    if ($LASTEXITCODE -ne 0) { Fail "sync.ps1 失败（退出码 $LASTEXITCODE），未提交任何改动" }
}

# ---------- 2. 暂存变更 ----------
Write-Step '暂存变更'
git add -A
if ($LASTEXITCODE -ne 0) { Fail 'git add 失败' }

$diffLines = @(git diff --cached --name-status --no-renames)
if ($diffLines.Count -eq 0) {
    Write-Host '本次同步没有产生任何数据变更，无需提交。' -ForegroundColor Green
    exit 0
}

$articleRegex = '^data/articles/(\d+)/([^/]+)\.json$'
$addedArticles = [System.Collections.Generic.List[string]]::new()
$updatedArticles = [System.Collections.Generic.List[string]]::new()
$deletedArticles = [System.Collections.Generic.List[string]]::new()
$derivedCount = 0
$mediaAdded = 0; $mediaUpdated = 0; $mediaDeleted = 0
$otherChanges = [System.Collections.Generic.List[string]]::new()

foreach ($line in $diffLines) {
    if (-not $line) { continue }
    $parts = $line -split "`t", 2
    if ($parts.Count -lt 2) { continue }
    $code = $parts[0].Substring(0, 1)
    $path = $parts[1]

    if ($path -match $articleRegex) {
        $uid = $Matches[1]
        $newArticle = Read-JsonFile $path
        $oldArticle = Read-ArticleFromGit 'HEAD' $path
        switch ($code) {
            'A' {
                $s = Get-ArticleStats $newArticle
                $addedArticles.Add("+ 新增《$($s.Title)》 — UID $uid，$($s.ImageCount) 张图（$($s.WorkflowCount) 张含工作流），LoRA 用量 $($s.LoraUsages)") | Out-Null
            }
            'M' {
                $n = Get-ArticleStats $newArticle
                $o = if ($oldArticle) { Get-ArticleStats $oldArticle } else { $null }
                $details = [System.Collections.Generic.List[string]]::new()
                if ($o) {
                    if ($o.Title -ne $n.Title) { $details.Add("标题《$($o.Title)》→《$($n.Title)》") }
                    if ($o.ImageCount -ne $n.ImageCount) { $details.Add("图片 $($o.ImageCount)→$($n.ImageCount)") }
                    if ($o.WorkflowCount -ne $n.WorkflowCount) { $details.Add("含工作流图 $($o.WorkflowCount)→$($n.WorkflowCount)") }
                    if ($o.LoraUsages -ne $n.LoraUsages) { $details.Add("LoRA 用量 $($o.LoraUsages)→$($n.LoraUsages)") }
                }
                if ($details.Count -eq 0) { $details.Add('元数据更新') }
                $updatedArticles.Add("~ 更新《$($n.Title)》 — $($details -join '；')") | Out-Null
            }
            'D' {
                $title = if ($oldArticle) { [string]$oldArticle.title } else { $path }
                $deletedArticles.Add("- 删除《$title》 — UID $uid") | Out-Null
            }
            default {
                if ($oldArticle) {
                    $n = Get-ArticleStats $newArticle
                    $updatedArticles.Add("~ 更新《$($n.Title)》 — $code") | Out-Null
                }
            }
        }
        continue
    }

    if ($path -match '^public/media/') {
        switch ($code) {
            'A' { $mediaAdded++ }
            'D' { $mediaDeleted++ }
            default { $mediaUpdated++ }
        }
        continue
    }

    if ($path -match '^data/(articles\.index\.json|authors\.json|manifest\.json|search/)') {
        $derivedCount++
        continue
    }

    if ($path -eq 'data/models.index.json') { continue }

    $otherChanges.Add("$code $path") | Out-Null
}

# ---------- 3. 模型变化 ----------
$modelLines = [System.Collections.Generic.List[string]]::new()
$oldModelsJson = Read-ArticleFromGit 'HEAD' 'data/models.index.json'
$newModelsJson = Read-JsonFile 'data/models.index.json'
if ($oldModelsJson -or $newModelsJson) {
    $oldMap = @{}
    foreach ($m in @($oldModelsJson.models)) { $oldMap[[string]$m.model_key] = $m }
    $newMap = @{}
    foreach ($m in @($newModelsJson.models)) { $newMap[[string]$m.model_key] = $m }
    foreach ($key in $newMap.Keys) {
        if (-not $oldMap.ContainsKey($key)) {
            $m = $newMap[$key]
            $name = if ($m.marker) { $m.marker } elseif ($m.filename) { $m.filename } else { $key }
            $modelLines.Add("+ 新增模型 $name（$($m.kind)，用法 $($m.usages.Count) 处）") | Out-Null
        }
    }
    foreach ($key in $oldMap.Keys) {
        if (-not $newMap.ContainsKey($key)) {
            $m = $oldMap[$key]
            $name = if ($m.marker) { $m.marker } elseif ($m.filename) { $m.filename } else { $key }
            $modelLines.Add("- 移除模型 $name（$($m.kind)）") | Out-Null
        }
    }
    if ($modelLines.Count -eq 0 -and ($diffLines -match 'data/models\.index\.json').Count -gt 0) {
        $modelLines.Add("~ 模型用法记录更新（共 $($newMap.Count) 个模型）") | Out-Null
    }
}

# ---------- 4. 生成提交说明 ----------
$titleParts = [System.Collections.Generic.List[string]]::new()
if ($addedArticles.Count -gt 0) { $titleParts.Add("新增 $($addedArticles.Count) 篇") }
if ($updatedArticles.Count -gt 0) { $titleParts.Add("更新 $($updatedArticles.Count) 篇") }
if ($deletedArticles.Count -gt 0) { $titleParts.Add("删除 $($deletedArticles.Count) 篇") }

$headline = if ($titleParts.Count -gt 0) {
    "chore: 同步 B 站内容（$($titleParts -join '，')）"
} else {
    'chore: 同步 B 站内容与站点数据'
}

$body = [System.Collections.Generic.List[string]]::new()
$body.Add('通过 sync-and-push.ps1 自动提交：sync.ps1 完成采集 -> 解析 -> 发布 -> 校验 -> 构建 -> 隐私扫描。')
if ($Note) {
    $body.Add('')
    $body.Add($Note.Trim())
}

if ($addedArticles.Count + $updatedArticles.Count + $deletedArticles.Count -gt 0) {
    $body.Add('')
    $body.Add('专栏变更：')
    foreach ($l in @($addedArticles) + @($updatedArticles) + @($deletedArticles)) { $body.Add("  $l") }
}

if ($modelLines.Count -gt 0) {
    $body.Add('')
    $body.Add('模型变更：')
    foreach ($l in $modelLines) { $body.Add("  $l") }
}

if ($mediaAdded + $mediaUpdated + $mediaDeleted -gt 0) {
    $body.Add('')
    $body.Add('媒体文件：')
    $body.Add("  新增 $mediaAdded 个，更新 $mediaUpdated 个，删除 $mediaDeleted 个（public/media 缩略图与预览图）")
}

if ($derivedCount -gt 0) {
    $body.Add('')
    $body.Add('派生数据：')
    $body.Add("  索引、作者、清单与搜索数据已重建（$derivedCount 个文件）")
}

if ($otherChanges.Count -gt 0) {
    $body.Add('')
    $body.Add('其他变更：')
    $limit = 20
    $shown = @($otherChanges | Select-Object -First $limit)
    foreach ($l in $shown) { $body.Add("  $l") }
    if ($otherChanges.Count -gt $limit) { $body.Add("  ... 其余 $($otherChanges.Count - $limit) 个文件") }
}

$body.Add('')
$body.Add('推送后由 GitHub Actions deploy-pages 自动构建并部署站点。')

$message = ($headline + "`n`n" + ($body -join "`n"))

Write-Step '生成的提交说明'
Write-Host $message

if ($DryRun) {
    Write-Host "`n-DryRun：未提交、未推送。变更已暂存在 git 暂存区（如需撤销暂存请运行 git reset）。" -ForegroundColor Yellow
    exit 0
}

# ---------- 5. 提交 ----------
Write-Step '提交变更'
$tmp = [System.IO.Path]::GetTempFileName()
try {
    [System.IO.File]::WriteAllText($tmp, $message + "`n", [System.Text.UTF8Encoding]::new($false))
    git commit -F $tmp
    if ($LASTEXITCODE -ne 0) { Fail 'git commit 失败' }
} finally {
    Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
}
$sha = (& git rev-parse HEAD).Trim()
Write-Host "已提交：$sha"

if ($SkipPush) {
    Write-Host "`n-SkipPush：已本地提交，未推送。需要时运行 git push origin $branch。" -ForegroundColor Yellow
    exit 0
}

# ---------- 6. 推送 ----------
Write-Step "推送到 origin/$branch"
git push origin $branch
if ($LASTEXITCODE -ne 0) { Fail "git push 失败，请检查网络/凭据或先 git pull --rebase origin $branch（本地提交 $sha 已保留）" }

if ($NoWatch) { exit 0 }

# ---------- 7. 等待部署 ----------
$gh = Get-Command gh -ErrorAction SilentlyContinue
if (-not $gh) { Write-Host '未找到 gh CLI，跳过部署状态跟踪。' -ForegroundColor Yellow; exit 0 }
& gh auth status *> $null
if ($LASTEXITCODE -ne 0) { Write-Host 'gh 未登录，跳过部署状态跟踪。' -ForegroundColor Yellow; exit 0 }

Write-Step '等待 GitHub Actions deploy-pages 完成'
$runId = $null
for ($i = 0; $i -lt 30 -and -not $runId; $i++) {
    Start-Sleep -Seconds 2
    try {
        $runs = & gh run list --workflow deploy-pages.yml --branch $branch --limit 15 --json databaseId,headSha | ConvertFrom-Json
    } catch { $runs = @() }
    $hit = @($runs | Where-Object { $_.headSha -eq $sha }) | Select-Object -First 1
    if ($hit) { $runId = $hit.databaseId }
}
if (-not $runId) {
    Write-Host '未找到本次提交对应的部署运行，请稍后手动查看：gh run list --workflow deploy-pages.yml' -ForegroundColor Yellow
    exit 0
}

$deadline = (Get-Date).AddMinutes(30)
$runUrl = ''
while ((Get-Date) -lt $deadline) {
    $run = & gh run view $runId --json status,conclusion,url | ConvertFrom-Json
    $runUrl = [string]$run.url
    if ($run.status -eq 'completed') {
        if ($run.conclusion -eq 'success') {
            Write-Host "`n部署成功：$runUrl" -ForegroundColor Green
            Write-Host '站点：https://user1-cloud.github.io/comfyui-column-atlas-site/' -ForegroundColor Green
            exit 0
        }
        Write-Host "`n部署失败（$($run.conclusion)）：$runUrl" -ForegroundColor Red
        exit 1
    }
    Start-Sleep -Seconds 8
}
Write-Host "`n等待超时，部署可能仍在进行：$runUrl" -ForegroundColor Yellow
exit 0