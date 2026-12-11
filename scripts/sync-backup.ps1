# 电脑端定时同步（Windows 任务计划程序调用）
# 对齐方案 §4.1.1：rclone 从 R2 增量拉密文到本地硬盘，校验并保留版本。
# 用法：先复制 rclone-photo-vault.conf.example 填好凭证，放同目录为 rclone.conf
# 然后在「任务计划程序」里每天 03:00 执行本脚本。

param(
    [string]$Config = "$PSScriptRoot\rclone.conf",
    [string]$Remote = "photovault-r2:bucket-name",   # 改成你的 bucket
    [string]$LocalDir = "F:\photo-vault-backup",
    [string]$Rclone = "rclone.exe"                    # 确保在 PATH 里
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $Config)) { throw "缺少 rclone.conf，请先从样例复制并填凭证" }
if (-not (Test-Path $LocalDir)) { New-Item -ItemType Directory -Path $LocalDir -Force | Out-Null }

# --dry-run 先预演；正式同步加 --delete-before 保持与云端一致（谨慎：会删本地多余文件）
# 拉密文（--checksum 校验完整性）
& $Rclone sync $Remote $LocalDir `
    --config $Config `
    --checksum `
    --transfers 4 `
    --retries 3 `
    --log-file "$PSScriptRoot\rclone-sync.log" `
    --stats-one-line

if ($LASTEXITCODE -ne 0) { throw "rclone sync 失败，退出码 $LASTEXITCODE，详见 rclone-sync.log" }

# 统计本地密文数量与体积，便于巡检
$count = (Get-ChildItem -Path $LocalDir -Recurse -File | Measure-Object).Count
$sizeGB = [math]::Round(((Get-ChildItem -Path $LocalDir -Recurse -File | Measure-Object -Property Length -Sum).Sum / 1GB), 2)
Write-Output "同步完成：本地 $count 个密文对象，共 $sizeGB GB"
