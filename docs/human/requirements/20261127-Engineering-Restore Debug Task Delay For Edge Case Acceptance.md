# 版本

main

# 关联设计

- `docs/human/design/workbench/Library and File.md`（`# 5. 后台任务队列（Task Queue）状态流转与互斥规则`）
- `docs/human/design/playback/Playback Edge Cases.md`

# 需求描述

为便于人工复现与验证后台任务执行期间的界面并发交互、取消中断及跨页面边界异常情况，恢复 Debug 构建专用的任务启动延迟环境变量并长期保留：

1. **环境变量读取与各构建环境行为**：

| 构建与环境变量条件 | 生效行为 |
| --- | --- |
| **Debug 构建**，且 `CUESEEKER_DEBUG_TASK_DELAY_SECONDS` 为有限正数（秒，支持小数，忽略首尾空白） | 后台任务进入 `Task` 面板 `Current`（`In Progress`）状态后，先等待指定秒数，再开始执行实际任务读写 |
| **Debug 构建**，未设置 `CUESEEKER_DEBUG_TASK_DELAY_SECONDS`，或值为空、`0`、负数、非数字、无穷大 | 不产生任何额外等待，直接按正常流程立即执行 |
| **Release 构建**（无论是否设置该环境变量） | 完全不编译且不读取该环境变量，零延迟、零体积与性能影响 |

2. **覆盖任务范围与取消回滚边界**：
   - **覆盖范围**：对全部后台队列任务统一生效，包含 `Add Folder`、`Index All`、`Index`（单文件夹索引）、`Remove Folder`、`Export to Anki`、`Rename Files` 与 `Rename Folder`。
   - **等待期取消与回滚不重复延迟**：在延迟等待期间，从 `Task` 面板对支持执行中移除的任务（`Add Folder`、`Index All`、`Index`、`Export to Anki`）执行取消时，立即结束等待并按正常取消流程进入 `Incomplete`（其中未完成的 `Add Folder` 同步清理已登记配置且后台回滚清理不触发二次延迟）；任务入队前或启动前被直接拦截的场景（如重命名执行期间发起涉及同视频的导出）不触发延迟等待。

3. **工程规范同步**：
   - 在仓库工程架构、测试边界与端到端验证规范中，将仅限 Debug 构建编译、专供人工边界验收的 `CUESEEKER_DEBUG_TASK_DELAY_SECONDS` 明确登记为受控验收开关（继续严禁在正式构建或单元测试后门中引入人工延迟开关）。

## 防退步边界（保持不变）

1. 未设置该环境变量时的任务排队顺序、并发互斥、进度刷新、失败多语言提示及任务完成后自动压缩数据库行为保持不变。
2. 既有自动化纯逻辑测试静默运行行为保持不变。

# 验收标准

1. 在 Debug 构建下设置环境变量 `CUESEEKER_DEBUG_TASK_DELAY_SECONDS=15` 启动应用，依次触发 `Add Folder`、`Index All` / `Index`、`Remove Folder`、`Export to Anki`、`Rename Files` 与 `Rename Folder`：各任务均在 `Task` 面板 `Current` 中保持 `In Progress` 约 15 秒后再实际执行完成。
2. 在 `CUESEEKER_DEBUG_TASK_DELAY_SECONDS=15` 的 15 秒等待期间，在 `Task` 面板中取消正在等待的 `Add Folder`、`Index` 或 `Export to Anki`：任务立即停止并记入 `Incomplete`（不会继续死等满 15 秒，且未完成添加的文件夹不会残留）。
3. 未设置该环境变量（或设为 `0`、负数、非法字符）启动 Debug 构建，或设置该环境变量启动 Release 构建：触发上述任务均立即执行，无额外等待。
4. 仓库工程规范与端到端验证文档已同步载明该 Debug 验收开关的边界约束，并通过工程文档纯英文规范检查。
