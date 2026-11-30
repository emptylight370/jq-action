#!/usr/bin/env bash
# jq-action 主脚本。inputs 以 INPUT_* 环境变量传入（见 action.yml 的 env 映射），
# 结果写入 $GITHUB_OUTPUT。由 action.yml 通过 bash "$GITHUB_ACTION_PATH/scripts/runjq.sh" 调用。
#
# GitHub 对 composite action 的 shell: bash 默认以 `bash -e -o pipefail` 运行内联脚本；
# 外置后由 `bash script.sh` 调起的新进程不带这些 flag，需显式声明以保持语义等价。
set -e -o pipefail

# 将 stderr 摘要压缩为单行：去空行、合并空白、限长约 200 字符
# （用 sed 剔除空行：grep -v 无匹配行时以非零退出，在 pipefail 下会中断脚本）
summarize_stderr() {
  printf '%s' "$1" \
    | sed '/^[[:space:]]*$/d' \
    | tr '\n' ' ' \
    | tr -s '[:space:]' ' ' \
    | cut -c 1-200
}

# 退出时清理临时文件（stderr 捕获文件 + 输出写入的临时文件）
cleanup() {
  if [ -n "$STDERR_FILE" ] && [ "$STDERR_FILE" != "/dev/null" ]; then
    rm -f "$STDERR_FILE"
  fi
  if [ -n "${TMP_TARGET:-}" ]; then
    rm -f "$TMP_TARGET"
  fi
  if [ -n "${STDOUT_FILE:-}" ]; then
    rm -f "$STDOUT_FILE"
  fi
}
trap cleanup EXIT

# 临时文件捕获 jq stderr；mktemp 失败时退化为 /dev/null（仅丢失摘要，不影响主流程）
STDERR_FILE=$(mktemp) || STDERR_FILE=/dev/null

# jq stdout 捕获文件（04b：result-empty 判定 + RESULT 来源）；stdout 捕获为必需路径，mktemp 失败直接报错
STDOUT_FILE=$(mktemp) || {
  echo "::error::Failed to create temp file for capturing jq stdout."
  exit 1
}

# 生成 stderr 摘要（stderr 为空或捕获失败时返回空串）
stderr_summary() {
  if [ -s "$STDERR_FILE" ]; then
    summarize_stderr "$(cat "$STDERR_FILE")"
  fi
}

# 将完整 jq stderr 回放到日志（仅失败分支调用，保留完整细节）
replay_stderr() {
  if [ -s "$STDERR_FILE" ]; then
    echo "--- jq stderr ---" >&2
    cat "$STDERR_FILE" >&2
    echo "-----------------" >&2
  fi
}

# 归一化 raw 输入（忽略大小写与空白）：仅 "true" 启用 -r，其余值按非 raw 处理。
# 不用 ${var,,}（bash 4.0+）：macOS runner 的 shell: bash 是系统自带的 /bin/bash 3.2，会报 bad substitution
RAW_NORMALIZED=$(printf '%s' "$INPUT_RAW" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')

# 将所有参数转换为数组
JQ_ARGS=()
if [ "$RAW_NORMALIZED" = "true" ]; then
  JQ_ARGS+=(-r)
fi

# 将 options 按空白拆分为数组：read 不做 glob 展开，避免 '*' 被展开为文件名
if [ -n "$INPUT_OPTIONS" ]; then
  read -ra OPTION_ARGS <<< "$INPUT_OPTIONS"
  JQ_ARGS+=("${OPTION_ARGS[@]}")
fi

# 解析 args 输入：JSON object → --argjson 键值对（04a）
# 统一映射为 --argjson：对字符串值与 --arg 等价，且保留数字/布尔/对象/数组的 JSON 类型
if [ -n "$INPUT_ARGS" ]; then
  # 校验：必须是合法 JSON object，且键为合法 jq 变量名
  if ! printf '%s' "$INPUT_ARGS" | jq -e '
      (type == "object") and
      (to_entries | all(.key | test("^[a-zA-Z_][a-zA-Z0-9_]*$")))' > /dev/null 2>&1; then
    echo "::error::'args' must be a JSON object with valid jq variable names as keys."
    exit 1
  fi
  # 逐条展开为 --argjson 对：NUL 分隔避免值/键中的空格与换行破坏拆分
  # （tojson 输出恒为单行：值中的换行/NUL 等均被转义为字面转义序列，不会引入裸 NUL）
  while IFS= read -r -d '' name && IFS= read -r -d '' jsonval; do
    JQ_ARGS+=(--argjson "$name" "$jsonval")
  done < <(printf '%s' "$INPUT_ARGS" | jq -rj 'to_entries[] | (.key + "\u0000" + (.value | tojson) + "\u0000")')
fi

# 将 data 按行拆分为候选文件列表（剔除空行与首尾空白，容忍 CRLF；bash 3.2 兼容写法）
DATA_CANDIDATES=()
while IFS= read -r line; do
  line="${line%$'\r'}"                      # 去除 CRLF 尾随 \r
  line="${line#"${line%%[![:space:]]*}"}"   # ltrim
  line="${line%"${line##*[![:space:]]}"}"   # rtrim
  [ -n "$line" ] && DATA_CANDIDATES+=("$line")
done <<< "$INPUT_DATA"

# 检查是否为合法 JSON 字符串
if printf '%s\n' "$INPUT_DATA" | jq . > /dev/null 2>&1; then
  # 是合法的 JSON 字符串
  # Windows 的 jq.exe 以文本模式输出 CRLF，捕获时统一归一化为 LF（仅剥行尾 \r，保留数据中的裸 \r）
  printf '%s\n' "$INPUT_DATA" | jq "${JQ_ARGS[@]}" "$INPUT_FILTER" 2>"$STDERR_FILE" | sed 's/\r$//' > "$STDOUT_FILE" || {
    replay_stderr
    STDERR_SUMMARY=$(stderr_summary)
    if [ -n "$STDERR_SUMMARY" ]; then
      echo "::error::jq command failed on JSON input: $STDERR_SUMMARY"
    else
      echo "::error::jq command failed on JSON input (no stderr captured)"
    fi
    exit 1
  }
# 检查是否为存在的文件（单文件为列表长度 1 的特例，命令与原单文件完全等价）
elif [ "${#DATA_CANDIDATES[@]}" -gt 0 ]; then
  # 预检：逐个校验文件存在性，错误信息指明缺失的具体文件
  for f in "${DATA_CANDIDATES[@]}"; do
    [ -f "$f" ] || {
      echo "::error::Input file not found: '$f'"
      exit 1
    }
  done
  jq "${JQ_ARGS[@]}" "$INPUT_FILTER" "${DATA_CANDIDATES[@]}" 2>"$STDERR_FILE" | sed 's/\r$//' > "$STDOUT_FILE" || {
    replay_stderr
    STDERR_SUMMARY=$(stderr_summary)
    if [ -n "$STDERR_SUMMARY" ]; then
      echo "::error::jq command failed on files [${DATA_CANDIDATES[*]}]: $STDERR_SUMMARY"
    else
      echo "::error::jq command failed on files [${DATA_CANDIDATES[*]}] (no stderr captured)"
    fi
    exit 1
  }
else
  echo "::error::Input is neither a valid JSON string nor an existing file."
  exit 1
fi

# RESULT 取自落盘的 stdout（cat 与命令替换同样剥离尾随换行，语义一致）
RESULT=$(cat "$STDOUT_FILE")

# 成功但 jq 向 stderr 写入了内容（如弃用警告）：发 warning annotation
STDERR_SUMMARY=$(stderr_summary)
if [ -n "$STDERR_SUMMARY" ]; then
  echo "::warning::jq stderr: $STDERR_SUMMARY"
fi

# 将结果写入文件（output 输入）：覆盖语义，output 与 data 同路径即为原地更新。
# 放在 RESULT 计算成功之后，jq 失败时不会产生写副作用；原地更新时 RESULT 已读入内存，无读写冲突。
if [ -n "$INPUT_OUTPUT" ]; then
  # 原子写入：同目录临时文件（mktemp 保证同分区，mv 为原子 rename），失败不破坏原文件
  TMP_TARGET=$(mktemp "$INPUT_OUTPUT.jqtmp.XXXXXX") || {
    echo "::error::Failed to create temp file for writing to '$INPUT_OUTPUT'."
    exit 1
  }
  if ! printf '%s\n' "$RESULT" > "$TMP_TARGET"; then
    echo "::error::Failed to write jq result to '$INPUT_OUTPUT'."
    exit 1
  fi
  if ! mv -f "$TMP_TARGET" "$INPUT_OUTPUT"; then
    echo "::error::Failed to replace '$INPUT_OUTPUT' with jq result."
    exit 1
  fi
fi

# 输出统一采用 heredoc 格式（05）：runner 对 heredoc 体不附加尾随换行，
# 单行/多行值经此路径输出的 result 值完全一致；multiline 为内容行数描述符
DELIMITER="JQMULTILINE$$_${RANDOM}_$(date +%s)"
printf 'result<<%s\n' "$DELIMITER" >> "$GITHUB_OUTPUT"
printf '%s\n' "$RESULT" >> "$GITHUB_OUTPUT"
printf '%s\n' "$DELIMITER" >> "$GITHUB_OUTPUT"
IS_MULTILINE=false
if [[ "$RESULT" = *$'\n'* ]]; then
  IS_MULTILINE=true
fi
printf 'multiline=%s\n' "$IS_MULTILINE" >> "$GITHUB_OUTPUT"

# result-empty（04b）：stdout 零字节 = 无任何输出；与 multiline=true 天然互斥
if [ -s "$STDOUT_FILE" ]; then
  printf 'result-empty=false\n' >> "$GITHUB_OUTPUT"
else
  printf 'result-empty=true\n' >> "$GITHUB_OUTPUT"
fi
