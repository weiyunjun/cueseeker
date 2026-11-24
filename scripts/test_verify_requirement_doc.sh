#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERIFY_SCRIPT="$SCRIPT_DIR/verify_requirement_doc.sh"
TMP_DIR="$(mktemp -d)"

cleanup() {
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

MOCK_REPO="$TMP_DIR/repo"
git init -q "$MOCK_REPO"
git -C "$MOCK_REPO" config user.name "Test User"
git -C "$MOCK_REPO" config user.email "test@example.com"
mkdir -p "$MOCK_REPO/docs/human/requirements" "$MOCK_REPO/docs/human/design/ui"
printf "# UI Design Rules\n" > "$MOCK_REPO/docs/human/design/ui/UI Design Rules.md"
printf "# UI Interaction Rules\n" > "$MOCK_REPO/docs/human/design/ui/UI Interaction Rules.md"

# Historical legacy requirement with irregular format already in HEAD must not block unrelated commits
printf "# 旧版需求单\n\n历史遗留格式。\n" > "$MOCK_REPO/docs/human/requirements/20260501-Legacy.md"
git -C "$MOCK_REPO" add .
git -C "$MOCK_REPO" commit -q -m "initial baseline"

pass_count=0
fail_count=0

assert_exit() {
    local desc="$1"
    local expected_exit="$2"
    shift 2

    set +e
    "$@" > /dev/null 2>&1
    local actual_exit=$?
    set -e

    if [ "$actual_exit" -eq "$expected_exit" ]; then
        echo "PASS: $desc"
        pass_count=$((pass_count + 1))
    else
        echo "FAIL: $desc (expected exit $expected_exit, got $actual_exit)"
        fail_count=$((fail_count + 1))
    fi
}

run_req_test() {
    local desc="$1"
    local filename="$2"
    local content="$3"
    local expected_exit="$4"

    local target_dir="$TMP_DIR/cases"
    rm -rf "$target_dir"
    mkdir -p "$target_dir"
    local req_file="$target_dir/$filename"
    printf "%s\n" "$content" > "$req_file"
    assert_exit "$desc" "$expected_exit" env CUESEEKER_REPO_ROOT="$MOCK_REPO" "$VERIFY_SCRIPT" "$req_file"
}

VALID_DESIGN_BODY="# 版本

main

# 关联设计

- \`docs/human/design/ui/UI Design Rules.md\`
- \`docs/human/design/ui/UI Interaction Rules.md\`

# 需求描述

1. 调整设置界面顶栏高度与前进后退按钮间距，支持 \`.srt\` 与 \`.ass\` 字幕条目展示。

# 验收标准

1. 打开设置界面切换各分类页，顶栏按钮对齐且悬停表现符合规范。"

echo "=== Running requirement document verification tests ==="

# Valid cases
run_req_test "Allow valid UI requirement citing existing design docs and media formats (.srt/.ass)" \
    "20261124-UI-Settings Topbar And Icon Button Alignment.md" \
    "$VALID_DESIGN_BODY" \
    0

run_req_test "Allow valid Engineering requirement explicitly stating no related design" \
    "20261124-Engineering-Workflow Hierarchy And Requirement Hook.md" \
    "# 版本

main

# 关联设计

- 无。本需求仅优化研发协作流程，不改变产品界面。

# 需求描述

1. 新增需求单提交前自动检查。

# 验收标准

1. 提交前检查正常阻断违规需求单。" \
    0

# Filename validation cases
run_req_test "Reject unknown category in filename" \
    "20261124-Refactor-Settings Topbar.md" \
    "$VALID_DESIGN_BODY" \
    1

run_req_test "Reject Chinese characters in filename title" \
    "20261124-UI-设置顶栏对齐.md" \
    "$VALID_DESIGN_BODY" \
    1

run_req_test "Reject invalid calendar date in filename" \
    "20260230-UI-Invalid Date Check.md" \
    "$VALID_DESIGN_BODY" \
    1

# Heading structure cases
run_req_test "Reject missing # 验收标准 heading" \
    "20261124-UI-Missing Acceptance Section.md" \
    "# 版本

main

# 关联设计

- 无

# 需求描述

1. 缺少验收标准章节。" \
    1

run_req_test "Reject reordered top-level headings" \
    "20261124-UI-Reordered Headings.md" \
    "# 版本

main

# 需求描述

1. 顺序颠倒。

# 关联设计

- 无

# 验收标准

1. 验证通过。" \
    1

run_req_test "Reject empty section body" \
    "20261124-UI-Empty Section Body.md" \
    "# 版本

main

# 关联设计

- 无

# 需求描述

# 验收标准

1. 需求描述为空。" \
    1

# Related design validation cases
run_req_test "Reject non-existent design document path" \
    "20261124-UI-Nonexistent Design Doc.md" \
    "# 版本

main

# 关联设计

- \`docs/human/design/ui/UI Missing File.md\`

# 需求描述

1. 引用不存在的设计文档。

# 验收标准

1. 应被拦截。" \
    1

run_req_test "Reject vague # 关联设计 with neither design path nor explicit 无/None" \
    "20261124-UI-Vague Related Design.md" \
    "# 版本

main

# 关联设计

- 详见界面设计相关说明。

# 需求描述

1. 未写具体设计路径也未写无。

# 验收标准

1. 应被拦截。" \
    1

# Forbidden content cases
run_req_test "Reject machine-local /Users/ path" \
    "20261124-UI-Local User Path.md" \
    "# 版本

main

# 关联设计

- 无

# 需求描述

1. 参考本地文件 /Users/demo/sample.txt。

# 验收标准

1. 应被拦截。" \
    1

run_req_test "Reject machine-local /Volumes/ path" \
    "20261124-UI-Local Volume Path.md" \
    "# 版本

main

# 关联设计

- 无

# 需求描述

1. 测试目录位于 /Volumes/NAS/Videos。

# 验收标准

1. 应被拦截。" \
    1

run_req_test "Reject swift test CLI command" \
    "20261124-Engineering-Swift Test Command.md" \
    "# 版本

main

# 关联设计

- 无

# 需求描述

1. 执行 \`swift test --filter FooTests\`。

# 验收标准

1. 应被拦截。" \
    1

run_req_test "Reject docs/engineering/ path inside requirement" \
    "20261124-Engineering-Engineering Doc Path.md" \
    "# 版本

main

# 关联设计

- 无

# 需求描述

1. 修改 \`docs/engineering/02_git_workflow.md\`。

# 验收标准

1. 应被拦截。" \
    1

run_req_test "Reject Swift source file suffix or apps/macos-native path" \
    "20261124-UI-Code Symbol Leak.md" \
    "# 版本

main

# 关联设计

- 无

# 需求描述

1. 修改 \`AppCoordinator.swift\` 中的状态。

# 验收标准

1. 应被拦截。" \
    1

# Pre-commit git staging tests
assert_exit "Ignore untouched historical legacy requirement when staging non-requirement file" \
    0 env CUESEEKER_REPO_ROOT="$MOCK_REPO" "$VERIFY_SCRIPT"

printf "%s\n" "$VALID_DESIGN_BODY" \
    > "$MOCK_REPO/docs/human/requirements/20261124-UI-Staged Valid Requirement.md"
git -C "$MOCK_REPO" add "docs/human/requirements/20261124-UI-Staged Valid Requirement.md"
assert_exit "Allow staged valid requirement while untouched legacy requirement exists" \
    0 env CUESEEKER_REPO_ROOT="$MOCK_REPO" "$VERIFY_SCRIPT"

mkdir -p "$MOCK_REPO/docs/human/requirements/sub"
printf "%s\n" "$VALID_DESIGN_BODY" \
    > "$MOCK_REPO/docs/human/requirements/sub/20261124-UI-Nested Invalid.md"
git -C "$MOCK_REPO" add "docs/human/requirements/sub/20261124-UI-Nested Invalid.md"
assert_exit "Block requirement staged inside nested subdirectory" \
    1 env CUESEEKER_REPO_ROOT="$MOCK_REPO" "$VERIFY_SCRIPT"

echo "=== Test Results: $pass_count passed, $fail_count failed ==="

if [ "$fail_count" -ne 0 ]; then
    exit 1
fi
exit 0
