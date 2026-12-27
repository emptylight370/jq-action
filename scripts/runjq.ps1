#!/usr/bin/env pwsh
# jq-action 主脚本。inputs 以 INPUT_* 环境变量传入（见 action.yml 的 env 映射），
# 结果写入 $GITHUB_OUTPUT。由 action.yml 以 shell: pwsh 调起（三平台 runner 均预装 PowerShell 7）。
#
# 设计说明：
# - jq 通过 System.Diagnostics.Process + ArgumentList 直接调起，不经任何 shell/宿主解析层：
#   参数（含含引号、空格的 filter）逐个原样传递，Windows 上由 .NET 做 Win32 转义、
#   Unix 走 execve 无转义层，规避 pwsh 原生命令参数拼装（$PSNativeCommandArgumentPassing）的差异；
# - stdin/stdout/stderr 显式按 UTF-8 解码（Windows 的 [Console] 代码页可能非 UTF-8）；
# - 失败语义：pwsh 无 set -e 等价物，所有失败路径显式 exit 1，不允许静默成功
#   （test.yml 的 error-path 断言是对抗静默失败的最后一道网）；
# - bash 版的 stderr 临时文件在此简化为进程内存捕获（RedirectStandardError 天然支持），
#   失败回放、成功告警（::warning::）的语义不变；
# - 工作流命令合规（docs.github.com workflow-commands）：环境文件以 UTF-8 无 BOM + LF 写入；
#   annotation 消息按 %25/%0D/%0A 转义；回放任意 stderr 前后用 ::stop-commands:: 包裹防日志注入；
#   heredoc 分隔符使用 GUID。
$ErrorActionPreference = 'Stop'

$Utf8 = [System.Text.UTF8Encoding]::new($false)

# 将 jq stderr 压缩为单行摘要：合并全部空白、去首尾、限长约 200 字符
function Get-StderrSummary {
  param([string]$Text)
  if ([string]::IsNullOrEmpty($Text)) { return '' }
  $squeezed = [regex]::Replace($Text, '\s+', ' ').Trim()
  if ($squeezed.Length -gt 200) { $squeezed = $squeezed.Substring(0, 200) }
  return $squeezed
}

# 按 GitHub 工作流命令的数据转义规则处理 annotation 消息：%→%25、CR→%0D、LF→%0A
# runner 读取命令时会反向还原；不转义时消息中的 % 序列（如含字面 "%0A" 的错误或路径）会被错误还原为换行
function ConvertTo-AnnotationMessage {
  param([string]$Text)
  if ([string]::IsNullOrEmpty($Text)) { return '' }
  return ($Text -replace '%', '%25' -replace '\r', '%0D' -replace '\n', '%0A')
}

# 调起 jq：参数逐个经 ArgumentList 传递；stdin/stdout/stderr 均按 UTF-8
# 返回 ExitCode、StdOut（原始文本，行尾形态保留原样）、StdErr（原始文本）
function Invoke-Jq {
  param(
    [string[]]$JqArguments,
    [string]$StdinText
  )
  $psi = [System.Diagnostics.ProcessStartInfo]::new()
  $psi.FileName = 'jq'
  $psi.RedirectStandardInput = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.StandardInputEncoding = $Utf8
  $psi.StandardOutputEncoding = $Utf8
  $psi.StandardErrorEncoding = $Utf8
  foreach ($arg in $JqArguments) { [void]$psi.ArgumentList.Add($arg) }

  try { $proc = [System.Diagnostics.Process]::Start($psi) } catch {
    throw "Failed to start jq: $($_.Exception.Message)"
  }
  # stdout/stderr 均异步读取，避免任一管道缓冲区写满导致的死锁
  $outTask = $proc.StandardOutput.ReadToEndAsync()
  $errTask = $proc.StandardError.ReadToEndAsync()
  if ($PSBoundParameters.ContainsKey('StdinText')) {
    # 与 bash 版 printf '%s\n' "$INPUT_DATA" | jq 等价：文本 + 换行
    $proc.StandardInput.Write($StdinText)
    $proc.StandardInput.Write("`n")
  }
  $proc.StandardInput.Close()
  [void]$outTask.GetAwaiter().GetResult()
  [void]$errTask.GetAwaiter().GetResult()
  $proc.WaitForExit()

  [pscustomobject]@{
    ExitCode = $proc.ExitCode
    StdOut   = $outTask.Result
    StdErr   = $errTask.Result
  }
}

# 退出时清理输出写入的在途临时文件（stderr 已内存捕获，无临时文件）
$TmpTarget = $null
try {
  $InputData     = [string]$env:INPUT_DATA
  $InputFilter   = [string]$env:INPUT_FILTER
  $InputRaw      = [string]$env:INPUT_RAW
  $InputOptions  = [string]$env:INPUT_OPTIONS
  $InputOutput   = [string]$env:INPUT_OUTPUT
  $InputArgs     = [string]$env:INPUT_ARGS

  # 预检 jq 可用性（给出比进程启动异常更明确的错误）
  if (-not (Get-Command jq -ErrorAction SilentlyContinue)) {
    Write-Output '::error::jq is not installed or not on PATH.'
    exit 1
  }

  # 归一化 raw 输入（忽略大小写与全部空白）：仅 "true" 启用 -r，其余值按非 raw 处理
  $RawNormalized = ($InputRaw.ToLowerInvariant() -replace '\s', '')

  # 构造 jq 参数列表（raw/options/args），filter 与文件名在调用点追加
  $JqArgs = [System.Collections.Generic.List[string]]::new()
  if ($RawNormalized -eq 'true') {
    $JqArgs.Add('-r')
  }

  # options 按空白拆分为独立参数：pwsh 原生不展开通配符，'*' 原样传递
  if ($InputOptions.Trim()) {
    foreach ($opt in ($InputOptions.Trim() -split '\s+')) {
      $JqArgs.Add($opt)
    }
  }

  # 解析 args 输入：JSON object → --argjson 键值对（保留数字/布尔/对象/数组的 JSON 类型）
  # 值经 ConvertTo-Json 重序列化为 JSON 字面量；个别字符以 \uXXXX 转义形式出现，
  # 与原字符在 JSON 语义上等价，jq 解析结果一致（纯数字字面量的文本表示可能规范化，如 1.10 → 1.1）
  if ($InputArgs.Trim()) {
    $ArgsObject = $null
    try { $ArgsObject = $InputArgs | ConvertFrom-Json -ErrorAction Stop } catch { $ArgsObject = $null }
    if ($ArgsObject -isnot [System.Management.Automation.PSCustomObject]) {
      Write-Output "::error::'args' must be a JSON object with valid jq variable names as keys."
      exit 1
    }
    foreach ($prop in $ArgsObject.PSObject.Properties) {
      if ($prop.Name -notmatch '^[a-zA-Z_][a-zA-Z0-9_]*$') {
        Write-Output "::error::'args' must be a JSON object with valid jq variable names as keys."
        exit 1
      }
      $JqArgs.Add('--argjson')
      $JqArgs.Add($prop.Name)
      $JsonValue = $prop.Value | ConvertTo-Json -Compress -Depth 100
      $JqArgs.Add($JsonValue)
    }
  }

  # 将 data 按行拆分为候选文件列表（剔除空行与首尾空白，容忍 CRLF）
  $DataCandidates = @(
    $InputData -split '\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' }
  )

  # 校验 data 是否为合法 JSON（jq empty 与 jq . 校验等价且不产生输出；字符串优先）
  $IsJsonString = $false
  if ($InputData) {
    $probe = Invoke-Jq -JqArguments @('empty') -StdinText $InputData
    $IsJsonString = ($probe.ExitCode -eq 0)
  }

  # 失败文案的场景前缀（与 bash 版措辞一致）
  if ($IsJsonString) {
    $FailContext = 'jq command failed on JSON input'
  } else {
    $FailContext = "jq command failed on files [$($DataCandidates -join ' ')]"
  }

  # 检查是否为合法 JSON 字符串
  if ($IsJsonString) {
    # 字符串分支：data 整体经 stdin 传入（多行 pretty JSON 不被误拆为文件列表）
    $run = Invoke-Jq -JqArguments (@($JqArgs.ToArray()) + @($InputFilter)) -StdinText $InputData
  } elseif ($DataCandidates.Count -gt 0) {
    # 文件分支：预检存在性（-PathType Leaf 约等价 [ -f ]），错误信息指明缺失的具体文件
    foreach ($f in $DataCandidates) {
      if (-not (Test-Path -LiteralPath $f -PathType Leaf)) {
        Write-Output "::error::$(ConvertTo-AnnotationMessage "Input file not found: '$f'")"
        exit 1
      }
    }
    $run = Invoke-Jq -JqArguments (@($JqArgs.ToArray()) + @($InputFilter) + $DataCandidates)
  } else {
    Write-Output '::error::Input is neither a valid JSON string nor an existing file.'
    exit 1
  }

  # jq 执行失败：完整回放 stderr 到日志（保留多行布局），再发带单行摘要的 annotation
  if ($run.ExitCode -ne 0) {
    if ($run.StdErr) {
      # stderr 是任意内容：先用 stop-commands 停止工作流命令处理，防止其中以 :: 开头的行
      # （如 ::add-mask:: / ::stop-commands::）被 runner 当作命令执行（日志注入），回放完立即恢复
      $StopToken = [guid]::NewGuid().ToString()
      Write-Output "::stop-commands::$StopToken"
      [Console]::Error.WriteLine('--- jq stderr ---')
      [Console]::Error.WriteLine($run.StdErr)
      [Console]::Error.WriteLine('-----------------')
      Write-Output "::$StopToken::"
    }
    $Summary = Get-StderrSummary $run.StdErr
    if ($Summary) {
      Write-Output "::error::$(ConvertTo-AnnotationMessage "${FailContext}: $Summary")"
    } else {
      Write-Output "::error::$(ConvertTo-AnnotationMessage $FailContext) (no stderr captured)"
    }
    exit 1
  }

  # 成功但 jq 向 stderr 写入了内容（如弃用警告）：发 warning annotation
  $Summary = Get-StderrSummary $run.StdErr
  if ($Summary) {
    Write-Output "::warning::jq stderr: $(ConvertTo-AnnotationMessage $Summary)"
  }

  # 归一化行尾：逐行剥行尾 \r（仅行尾位置，保留数据中的裸 \r），
  # 与 bash 版 sed 's/\r$//' 等价——Windows 的 jq.exe 以文本模式输出 CRLF。
  # 用 String.Split 而非 -split（保留尾部空段；-split 的 ", -1" 会把模式与上限并成数组导致不切分）
  $Normalized = ($run.StdOut.Split("`n") | ForEach-Object { $_ -replace '\r$', '' }) -join "`n"
  # bash $() 语义：剥掉全部尾随换行
  $Result = $Normalized.TrimEnd("`n")

  # result-empty 判定：jq stdout 零字节（UTF-8 解码/再编码无损，字节计数等于原始长度）
  $StdoutByteCount = $Utf8.GetByteCount($run.StdOut)

  # 将结果写入文件（output 输入）：覆盖语义，output 与 data 同路径即为原地更新。
  # 原子写入：同目录临时文件 + Move 替换（同分区 rename 为原子操作），失败不破坏原文件
  if ($InputOutput) {
    $TargetDir = Split-Path -Parent -Path $InputOutput
    if ([string]::IsNullOrEmpty($TargetDir)) { $TargetDir = '.' }
    $TmpTarget = Join-Path $TargetDir ([System.IO.Path]::GetRandomFileName())
    try {
      [System.IO.File]::WriteAllText($TmpTarget, "$Result`n", $Utf8)
    } catch {
      Write-Output "::error::$(ConvertTo-AnnotationMessage "Failed to write jq result to '$InputOutput'.")"
      exit 1
    }
    try {
      Move-Item -LiteralPath $TmpTarget -Destination $InputOutput -Force
    } catch {
      Write-Output "::error::$(ConvertTo-AnnotationMessage "Failed to replace '$InputOutput' with jq result.")"
      exit 1
    }
  }

  # 输出统一采用 heredoc 格式：runner 对 heredoc 体不附加尾随换行，单行/多行值路径一致；
  # multiline 为内容行数描述符；UTF-8 无 BOM + 显式 LF 写入，不受平台换行符影响。
  # 分隔符按文档建议使用 GUID（任意值场景防碰撞：值中出现独立成行的分隔符的概率可忽略）
  $Delimiter = "JQMULTILINE-$([guid]::NewGuid().ToString())"
  $IsMultiline = $Result.Contains("`n")
  $ResultEmpty = ($StdoutByteCount -eq 0)
  # 布尔值强制小写：PowerShell 对 bool 插值渲染为 "True"/"False"，
  # 而 outputs 契约（README/测试断言/消费者）是小写 "true"/"false"（bash 版 printf 即小写）
  $MultilineText = if ($IsMultiline) { 'true' } else { 'false' }
  $ResultEmptyText = if ($ResultEmpty) { 'true' } else { 'false' }
  $OutputBlock = "result<<$Delimiter`n$Result`n$Delimiter`nmultiline=$MultilineText`nresult-empty=$ResultEmptyText`n"
  [System.IO.File]::AppendAllText($env:GITHUB_OUTPUT, $OutputBlock, $Utf8)
} finally {
  if ($TmpTarget -and (Test-Path -LiteralPath $TmpTarget -PathType Leaf)) {
    Remove-Item -LiteralPath $TmpTarget -Force -ErrorAction SilentlyContinue
  }
}
