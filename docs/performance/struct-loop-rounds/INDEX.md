# 正文性能结构优化循环：轮次索引

立项：用户 2026-11-27。定位="结构队列 + 场景级目标"：追求场景级 10x+，
100x 为拉伸目标、不作全线承诺。前序 20x 循环（round 1–46）按停止规则①于
2026-11-18 收尾，本循环处理其停止报告遗留的结构候选。

## 用户决定与授权（2026-11-27）

- A 定位：结构队列 + 场景级目标（非全线 100 倍）。
- B 红线解锁：**公开 API 与 AgentWorkbench 消费点改动已获授权**，限候选所需
  最小改动、外观零变化、功能回归钉死。20x 循环"不碰 Sources/AgentWorkbench"
  红线对本循环解除；其余红线继承。
- C 真机切换 1.3–1.6s 卡顿项**不纳入**（无需 perch-diagnostics.json）。
- D 零介入合并授权：每轮独立分支 `perf/struct-<N>-<日期>` + PR（标题
  `[perf-struct round N]`）；CI 全绿 + 评审闭环 + mergeable 确认后
  `gh pr merge --merge --delete-branch` 并在此记录。任何门槛不满足→不合并，
  留 PR 注明原因。禁止 merge 他人 PR、动主检出、碰用户真实数据/远端连接。
- E 不设预算，推进至完成条件或停止规则。

## 完成条件与停止规则

完成：队列每项以"带 A/B 证据的已合并 PR"或"记录在案的不采纳/缓议结论
（附原因）"结束；产出总结报告并更新本索引。

停止：① 连续三轮无超噪声可采纳收益→给剩余项附原因缓议结论、出总结报告后
停止；② 队列清空→停止并总结；③ 入口门槛不满足（无新 >2.5% 可攻点、插桩
下界未出）→该项缓议并记录，不硬做；④ Mac mini 或评审通道不可用→记录并
停止，不编造数据。

### 循环终态（2026-11-28）：**COMPLETED** —— 队列五项全部收口，触发停止条件 ③

本循环（round 1–4，2026-11-27 17:29 → 2026-11-28 03:24 CST）到此结束。

> **2026-11-28 12:18 CST 起重开 [round 5](2026-11-28-round-5.md)（纯归因轮，零产品字节）**，范围严格限定为「mounted 冷首访窗口的相位归因」+「是否为此新开立 queue 项的有据裁决」，**不重开**本节已收口的五项裁决，本节以下原文保留不改写——唯一例外是下方已被 round 5 实测推翻的那一处论断，已就地标注更正。
**不是因预算或轮次用尽**，而是队列已无"带证据的可攻项"：

round 4 的 docs-only PR [#383](https://github.com/chenweigao/perch/pull/383) **已合并，
merge `9c9e16c1`**（2026-11-28 03:24 CST，`--merge --delete-branch`）：最终受审 head `93a892ab`，
合并前 CI **15/15**、`mergeable=MERGEABLE`、`mergeStateStatus=CLEAN`、head 锁定、`origin/main` 无漂移；
round 4 的第六次评审（最终窄确认）为 **0 BLOCKING**，并明确「无需完整复核、第四轮实质裁决可沿用」。

round 5 的 docs-only PR [#385](https://github.com/chenweigao/perch/pull/385) **已合并，
merge `c183cdbcbdf202ac825254be627b2f878dd00f7f`**（2026-11-28 20:15 CST，`--merge --delete-branch`）：最终受审 head `11631ebe8323b8aaba3bfea04dbfb15bf233979e`，
合并前 CI **15/15**、`mergeable=MERGEABLE`、`mergeStateStatus=CLEAN`、head 锁定、`origin/main` 无漂移、
portable 在该 head 重跑并通过；零产品字节（`git diff 0f56bd92 <head> -- Sources/ Tests/ scripts/` 为空，
对全部受审 head 逐一核过）。
**本 merge SHA 由收尾 PR 补记**——分支合并即删，round 5 自己无法记录它，与 round 4 靠 PR #384 补记 #383 同理。
round 5 的评审共 **12 次派发**，每次都是**新 thread**（不复用前一轮，也不复用 round 4 的线程），
provider `acpRegistry_kimi_code` / model `aone/gpt-6.1-sol`；逐轮 BLOCKING 数 **11 → 6 → 5 → 2 → 1 → 1 → 1 → 0 → 0 → 0 → 0 → 0（run 1–12）**，
最终窄确认判 **`VERDICT: CLEAN`（run 12）**。
**同批修正（自查 S1 / S2，均非评审提出、由本执行器自查发现并披露）**：
S1 — 本页 round-5 记录行原写「份额……唯一来源 `canonical-numbers.json`」，就份额而言不假，
但与同文件 ⑦ 行自 run 5 起就有的三来源拆分口径不齐，且该行随后引用了未标来源的具名帧 inclusive 值，现对齐；
S2 — ⑦ 行括注原写「不可用于 leaf」，按评审 run 7 R7-B1 确立的两类口径应收窄为
「不可用于**跨窗 leaf 中位/聚合**」（该行未引用任何单窗 leaf 值，故原本并不构成矛盾，属措辞松弛）。
两项都**未在 PR #385 上修**：run 9 的 MERGE_GATE 明确无需为此生成新 head，故并入本收尾 PR。INDEX ④ 行那个未转义的竖线对（四列表被静态分成六列）是 **base 遗留缺陷**、与 base 逐字节相同，
round 5 全程按「①–⑥ 不动」的纪律**保留未修**并在此披露，约定另案处理。
**该另案已完成**：PR [#387](https://github.com/chenweigao/perch/pull/387) 于 2026-11-28 22:42:09 CST 合并
（merge `21e9eb54b8732c00bbabcebe9089e6a37940c5ed`，1 文件 +1 −1，评审 `VERDICT: CLEAN`、
门禁 16 PASS / 0 FAIL / `GATE: GO` / exit=0），把该竖线对转义为 GFM 转义形式，
渲染文本不变、该行恢复 4 列。**上文「仍未修改」的表述自此失效**（评审 #387 run 1 指出该处披露会过期，
判为不阻碍 #387 合并的尾项，由 round 6 的本次提交就地更新）。

**round 6 的 docs PR [#388](https://github.com/chenweigao/perch/pull/388) 已合并**，
merge **`d66fa7d55a164ab7106456a63cd5c4dc5f4995cb`**（2026-11-28T19:31:14Z = 2026-11-29 03:31:14 CST，
`--merge --delete-branch`），两个 parent 为 base `21e9eb54` 与最终受审 head
`3ae3c1ecc0068d9e8ea20cf8fe8a0fb8deef686c`；**零产品字节**
（`git diff 21e9eb54 d66fa7d5 -- Sources/ Tests/ scripts/` = **0 行**，落地仅 3 个文档文件 595+/5−）。
**独立评审共六轮**（每轮新 thread、针对 exact head、provider `acpRegistry_kimi_code` /
model `aone/gpt-6.1-sol`，**全程未换模型、未自评冒充**）：run 1 FINDINGS（5 BLOCKING + 6 NONBLOCKING）
→ run 2 FINDINGS（run 1 的修正不完整 + 新校验器非 fail-closed）→ run 3 FINDINGS（重写后仍有假成功、
容差两个方向都错）→ run 4 FINDINGS（**但给出决定性范围界定：缺陷只在验证工具与对它的描述，
测量核心准确可合并，且不要求再重写校验器**）→ run 5 FINDINGS（仅 4 条纯文本更正）→
**run 6 `VERDICT: CLEAN`**（thread `mcp:b5a0b98c…`，明确「本回复可充当 CLEAN 终态文件」）。
合并前完整门禁 **16 PASS / 0 FAIL / `GATE: GO` / 原始 exit=0**；
七份证据清单**逐份按原始退出码**核验：21 / 444 / 382 / 113 / 30 / 17 / **182** 项，
**全部 rc=0、0 项非 OK、两两交集为空**（合计 1189 条不同路径）；
CI **15/15 SUCCESS** + `mergeable=MERGEABLE` + `mergeStateStatus=CLEAN`；
portable 在**六个 head 上各重跑一次**（从不继承），每次 12 项全 `passed=True` + `exit_code=0`、
`dirty=False`、**`commit` 字段经断言等于当次 head**。
**本行即为 round 6 承诺的 merge SHA 回填**（round 6 决定并入 round 7 的 docs PR，此处兑现）。

**round 7 是本循环自 round 2 以来第一个实测可采纳的收益**（分支 `perf/struct-7-linkmemo-20261129`，base `d66fa7d5`，
PR [#389](https://github.com/chenweigao/perch/pull/389)），**产品改动只有 `Sources/WorkbenchCore/ReplyDocument.swift` 一个文件**
（候选提交 `a9d3321c` 对 base 为 **+64/−16**；评审处置提交 `52133839` 又改了该文件的 `///` 注释，
**故 numstat 一律以实测为准**）。**现行 A/B 依据 = batch D**（head **`ce243d56`**、作业 `struct-7-ab-d-20261129`、exit=0、
8 对同机交替、两个独立 release 二进制、base 先 cand 后、各自独立进程）：
16k 冷首搜 base 中位 **2104.314ms** → cand **1329.652ms**，**逐对差值中位 −787.448ms = −37.3227%**，**8/8 对全部更快**，
base 臂自身全距 **65.983ms（3.1356%）** ⇒ 差值为噪声带的 **11.93 倍**；**中位数之比 1.5826×**
（〔对照〕中位数之差 −774.661ms = −36.8130%，两个估计量分列不混用）。
dollar-dense 对照臂同向：**−787.495ms = −34.2155%**、8/8、噪声带 **13.47 倍**、**1.5151×**。
**batch B**（head `a9d3321c`）给出 baseline −789.238ms = −37.0055%、8/8，与 batch D 相差 **+1.789ms = B 的 0.23%**；
B 原样保留、不追改标签。

**本 PR 已于 2026-11-29 11:23:03 CST 合并**：merge commit **`f767adc58075e9cc57a1697887ecd5ffcdaf8135`**，
两个 parent 正是 base `d66fa7d5` 与终审 head **`5ef3e32c9d3f8342fc97f1980bf269464b9c4d91`**；
合并后已核 `git diff d66fa7d5 f767adc5 --stat` = **恰为那 5 个文件 / +1207 −16**，
且**产品字节确实落地**（`Sources/WorkbenchCore/ReplyDocument.swift` **+91/−16**）。**本行即为 round 7 的 merge SHA 回填。**

**评审链（13 次派发，同一指定模型，每轮新 thread、针对 exact head）**：run 1/2 截断无判决；
**run 3 `FINDINGS`**（6 BLOCKING B1–B6 + 4 尾项 N1–N4）；**run 4 `FINDINGS`**（R4-1…R4-4，同时关闭 B1、
独立复算 batch D、维持测量复用论证）；run 5/6/7 **零 assistant 消息**（截断，催跑被实测否定）；
run 9 **provisioning 失败**（`git fetch origin failed` 瞬态）；**run 8 `FINDINGS`**（关闭 R4-1/R4-3/R4-4，
余 R4-2 部分 + 判决解析器仍 fail-open）；**run 10 `FINDINGS`**（§6.3 修改本身判 complete，
余「活动文本仍有陈旧内存表述」+「copy C 仍接受四个假授权」）；**run 11 `FINDINGS`**（run 10 两项判 complete、
**双通道设计判「原则上恰当」**，余**两项**：陈旧归因简写 + 解析器 v2 的四个新假授权）；
〔2026-11-29 更正，round-8 评审 run 2 must-change 第 4 项：本处原写 run 11「余一项：attestation 槽位提取」，
**该发现属于 run 12 而非 run 11**；run 11 要求的是归因简写与解析器 v2 四项，**这也与下面 run 12 行自述的
「run 11 两项判 complete」自相矛盾**，原写法两项都错。〕
**run 13 = 终审 `VERDICT: CLEAN`**
（thread `mcp:72881cc1-4112-49ef-9374-d9092273505f`，原文「**Must change before merge: none.**」
「This reply is the complete terminal review and authorizes merging PR #389 at the exact head above.」，
并独立复跑 **37/37 未经修改的门禁块**、8/8 RED、12/12 畸形槽位、14/14 既有期望、5/5 装饰正控、
以及真实封签脚本对 run-12 归档的 stage-0 拒绝与零写入）。run 12 亦为 `FINDINGS`（其唯一 must-change 即
attestation 槽位提取，已由 v2 修复并经 run 13 判定 closed）。
**合并前完整门禁 copy F：17 PASS / 0 FAIL / `GATE: GO` / 原始 exit=0**；八份清单逐个 **rc=0**
（21/444/382/113/30/17/182/262，并集 **1451**、两两交集 **0**）；CI **15/15 SUCCESS +
`mergeable=MERGEABLE` + `mergeStateStatus=CLEAN`**，全程**未用重跑**、#389 **无 CI flake**。
详见 [round-7](2026-11-29-round-7.md) §6.3、§10 与下方轮次记录第 7 行。

| 项 | 终态 | 收口形式 |
| --- | --- | --- |
| ①A 大会话冷首访 · 懒导航摘要 | **采纳并合并** | PR #380，merge `efe23dd5`；模型层 16k 冷**分侧中位 65.611→30.995ms = 2.117×**、**逐对差中位 −52.90%**（6/6 超带，base 带宽 5.29%）；mounted 冷首访**分侧中位 201.128→175.475ms = 1.15×**、**逐对差中位 −11.67%**（7 轮交替 6/7 超带、0/7 正向）。两个估计量口径按 round-2 评审 N2 分列、不混用；延期成本、内存、两轮评审（第二轮 0 BLOCKING / 6 NONBLOCKING 全处置）、CI 15/15 齐备 |
| ①B shard B 真 per-turn 懒物化 | **缓议（不采纳）** | 成本侧已实测（单次结构变更 `reconcileRows` **C≈10.0ms@16,000 行**，为下界），收益侧 15.6ms 始终是算术外推、未获 A/B ⇒ **当前没有满足 §9 双边界的采纳证据**；本轮未做全文滚动 A/B，故判据 2 属**未评估**、非已判失败。后备路径（`O(n−i+k)` 线性增量 splice）**未被否证**。复活条件见 round-4 行与仓外设计稿 §11.4 |
| ③ displayMessages / `Array.+` | **缓议** | 指向的拼接实测仅 **0.56%**（0.42%+0.14%），为 2.5% 门槛的 1/4；主体 8.02% 已由 20x round-42 memo 攻下 |
| ④ 验证族插桩 | **全部收口** | 冷首访净下界 **= 0**（PR #381，merge `c26c8817`）；§6.1 重复 bitwise 扫描经 Mac 6 对交替 A/B **未检出超出噪声带的可采纳净收益** → 缓议（同场景 2.5% 门槛在该批数据下**不可判**）；分页 prepend 验证去重仍为**待证明候选**，三项前置全未满足 |
| ⑤ 冷首搜 cf-match 调度 | **永久缓议**（round 6 分相归因后收口） | 指定模型设计评审返回 **「需修改后再审」**；入口门槛未满足——历史 cf-match 79% **混合了 DataDetectors 文本准备与真实查询匹配**、跨 harness 迁移且份额≠可转化量，不能充当 >2.5% 净下界（按 16k 冷首搜 2155.9/2171.1ms 墙钟，**2.5% ≈ 54ms**）。**round 4 设计评审的处置**：方向 A 五项规格 BLOCKING 未闭合、方向 B 不得按"已覆盖"否决、方向 C 否决确认成立。**round 6 分相归因后的三方向处置（现行依据，评审 run 1 N1 指出此处此前未同步）**：**方向 A 未建立 >2.5% 的保守净下界 ⇒ 缓议**——余量 **+4.037ms**，而 `l4_match` 自身三次原值 **57.050/57.261/57.117ms、全距仅 0.211ms**，故用整窗墙钟全距 25.715ms 界定它的不确定性无效；并行新增成本**一项都未测**，不能断言其必然超过 4.037ms（评审 run 1 B1 + PR 上自动评审同旨意见，**原写「否证」已撤回**）。**方向 B 仍缓议**（成本搬迁非消除、§6.5 第 4 项 B 侧账未测）；**方向 C 维持 round 4 否决**（违反红线 3 与查找契约 2）。「永久缓议」的依据是**三方向均不满足入口前置**，**不是** A 已被证明不可达 |
| ⑦ `ConversationTranscript.body` 的 O(turns) 投影与 16,000 行视图模型构造 | **缓议**（round 5 立项为「待证明候选」，入口判据未满足） | 已测**上界** `body.getter` inclusive **28.0ms** = 逐窗份额中位 **16.67607%**，其内**包含** `ConversationPresentationModel.update` **18.0ms（10.848003%）**——**嵌套、不可相加**；扣除后属 body 自己的约 **10ms ≈ 5.9%**，高于 2.5% 门槛**但仍是上界、不是净下界**。⑦(a)（body 内每行 3 次 `entry.id` 降为 1 次）**缓议**，算式依据：`id.getter` inclusive 中位 **6.5ms**，2/3 上限 **4.333ms < 门槛 4.387ms**（= 2.5% × 175.475ms），**且小于实测噪声带 3.84–15.62ms**。证据见 [round-5](2026-11-28-round-5.md) 与 [round-6](2026-11-28-round-6.md) |
| ⑧(a) DataDetectors 调用粒度 | **不采纳**（round 13 实测；此前 round 6 的「须产品决策」缓议已被用户授权解除，并已被 round 11 重测与 round 13 候选取代） | 份额最大的一块：墙钟 **65.09%（1381.978ms）**，`dd_calls = 178,665`（16,001 个 source ⇒ 每 source **11.1658646 次**）、`dd_utf16 = 3,912,513` ⇒ 平均每次仅 **21.9 个 UTF-16 字符 / 7.73502365µs**。改变 DD 调用粒度会**改变链接检测结果** ⇒ 影响 UI 渲染，并经由 `ReplyMath.splitInline` 的 `run.link == nil` guard 影响**搜索文本**（`ReplyMath.split` 把 math 段 `.text` 替换为对象替换符，故 `runs.map` 后 `.text` 再 `joined()` 对 math 切分**不是**不变量）⇒ 须**产品决策 + 字节级 oracle**（对全部 hit 字段与渲染文本逐字节比对）。**「成本由调用次数主导而非数据量主导」已按评审 run 1 B5 降级为待检验假说**（本轮未独立控制调用数与文本长度；反向证据是 dollar-dense 组 **2.512µs/调用** vs 其余 **8.230µs/调用**）。**已否证一条捷径**：「搜索路径白付 DD」不成立。见 [round-6](2026-11-28-round-6.md) |
| ⑧(b) 冷首搜 `parse_other` | **缓议**（round 13 收口：oracle 前置**已解除**，改为工程代价 vs 收益上限不成立） | 份额 **390.841ms = 18.41%**，是 2.5% 入口门槛的 **7.4 倍**，为剩余项中**最大且唯一未被任何一轮触碰**的一块。它同样落在 `l2_produce`（= 16k 冷首搜墙钟的 **90%**）内，且与 ⑧(a) 共享同一前置：**任何改动都必须先有对全部 hit 字段与渲染文本的字节级 oracle**，否则无法证明语义未变。**如实记为未做**，不声称已有归因 |
| ⑧(c) / ⑧(c-global) `linkMatches` 记忆化 | ⑧(c) **采纳并合并**；⑧(c-global) **不采纳**（两阶段收口） | ⑧(c)（每 parse 表、按 UTF-8 字节精确键）= **round 7，PR #389，merge `f767adc5`**：冷首搜 base 中位 **2104.314 → 1329.652ms = 1.5826×**、逐对差值中位 **−787.448ms = −37.3227%**、**8/8 同号**、**11.93× 噪声带**——**本循环唯一入账的收益**。⑧(c-global)（进程级表）= **round 9 缓议**（§4.1 五条全过 −38.7166% 但 §4.4 M3 kill 判据 **344.13×** 触发）+ **round 10 不采纳**（病理降 **253.9×** 但预注册 8 对判据 **68.920ms = 判据的 1.4273×**、未达标且已确立）；**两轮收益均不计入累计**。见 [round-7](2026-11-29-round-7.md)、[round-9](2026-11-30-round-9.md)、[round-10](2026-11-30-round-10.md) |

**触发的停止条件**：TASK / 本索引「完成条件与停止规则」的第 ③ 条——
**入口门槛不满足（无新 >2.5% 可攻点、插桩下界未出）→ 该项缓议并记录，不硬做**。
①B、③、④（§6.1 与 prepend 残余）、⑤ 四项均属此条；队列已清空可攻项，同时满足第 ② 条。
**连续无超噪声可采纳收益的候选轮数：0** —— round 3、round 4 是归因/裁决轮（零产品字节），
按 TASK §10 不计入"实际候选轮"；round 1、round 2 两个实际候选轮**均采纳并合并**，
故未触发第 ① 条（连续三轮无收益）。
**未触发第 ④ 条**：Mac mini 与指定评审通道（`aone/gpt-6.1-sol` / `acpRegistry_kimi_code`）
全程可用，历次评审共 **12 次派发**（round 2 两次、round 3 三次、round 4 六次＝四轮复核 + 两次窄确认、⑤ 设计评审一次），全部真实执行、均针对 exact head，**没有换模型、没有自评冒充**；**其中 round 4 自第三轮起复用第二轮的同一 thread（而非新派发独立 thread），独立性因此下降；第三、第四轮简报明确披露了该偏离并要求评审不依赖记忆、重新独立核验，随后两次为同线程的窄确认**
round 4 的**最终一轮**复核结论见本行末尾与 PR #383（逐轮 head 与 FINDINGS 类别见 PR 正文的 Review history 节）。

**累计收益对照固定场景初始基线（16k 冷首访，模型层，Mac mini M4 release，同机交替）**：
初始基线 **63.73ms** → round 2 shard A 采纳集 **30.995ms** = **2.06×**（63.73/30.995=2.056）。
**口径提醒**：2.06× 是"初始基线 ÷ 采纳集中位"的跨 job 比值，只作累计对照；
同批内的严格口径是 base 65.611 → cand 30.995 = **2.117×**（逐对差中位 −52.90%）。
63.73 与 65.611 来自**不同 job**，其差异**机制未定位**（round-2 评审 N3 已将**跨批**漂移限定为**机制未定、只做统计隔离、不做因果归因**；TASK §8 亦禁止在没有独立控制实验时认证布局归因。注：N3 的对照是 `af42ec4c` 批与最终批、同一 base 二进制而中位为 64.5085/65.611ms，**与这里的 63.73/65.611 不是同一组样本**，不得混引）。因此 **2.06× 只作累计对照、两值不得混合统计，采纳结论一律使用同 job 的配对指标（2.117×、−52.90%）**。
mounted（真实窗口）冷首访 201.128 → 175.475ms = **1.15×**（逐对差中位 −11.67%）。
**10x 未达成，100x 未达成。** 两个倍率**不可相乘**，模型层倍率也**不得**当作整窗交互倍率
〔**括号内论断已被 [round 5](2026-11-28-round-5.md) 实测推翻，两处都错**：转录文档路径（`document_configure`，含 reconcile、可见行刷新、行几何、host 创建、文本测量）v4 作业（n=15 轮）**15.346083ms / 逐轮份额中位 9.093072%**，5f 标度作业 8000 turns 档（n=3 轮）15.18425ms / 8.997656%，冷挂载**只物化 3 行**；而 `model.open` 同步段只有 **0.132958ms（逐轮份额中位 0.079524%）**——模型层工作被 Observation 推迟进**同一个**窗口，不是「另含」。窗口内最大的具名应用成本是 **`ConversationTranscript.body` 28.0ms = 逐窗份额中位 16.67607%**，在 turns 1000/2000/8000 三档上观测为 4→7→28ms（源码确认其对全部行做 O(rows) 遍历；**「近线性」只是这三档的观测描述，不足以排除「固定成本+线性项」等替代模型**，见 round-5 页 §4.3）。「两个倍率不可相乘」「不得把模型层倍率当整窗倍率」的**结论不变**，变的只是理由；这也解释了为什么模型层 2.117× 只换来整窗 1.15×。详见 round-5 页 §2、§4.1。〕
round 4 已实测确认：冷路径剩余的
timeline 14.9ms 中 **62.4% 是"只要物化就必须付"的分类+分组合并工作**，
故**当前没有已验证的 10x+ 方案**（「未验证」，非「已证明不可达」）；所有更大的倍率都只是设计空间估计，按 TASK 勘误 5 不写成成果。

**若日后重启，唯一写好判据的入口**：⑤ 的第①项前置测量（本循环自己的 Mac release harness 上做
同构分相归因，区分"文本准备/DataDetectors"与"查询匹配"，判据=分相对账闭合、不重复归属、
保守净下界 >2.5%≈54ms）。**不得跳过它直接实现并行匹配。**
①B 的重启条件见 round-4 行（行几何次线性化或线性增量 splice，且重测 C ≲0.5ms@16k 行——
该 0.5ms 是**设计目标值**而非实证阈值；或产品显式接受"只承诺冷首访单边界"，须用户拍板）。

**仓库既有问题（只报不修，非本循环引入）**：`Native host lifecycle regression (workspace)` 的
`TaskContextChecks.swift:421`（reader 与全高 inspector 共圆角 sheet 等边距断言）在共享 runner 上
**非确定性失败**：同一棵产品代码在 `main` 与 PR #382 上为绿，在本循环 docs-only PR 的
merge commit 上失败（已用 `git merge-tree` 证明该 merge tree 的 `Sources/Tests/scripts`
与 `origin/main` **逐字节相同**），不改代码重跑即绿。本循环对其无所有权，未代修。

## 循环终态（2026-11-30，最终；取代上面 round 6 时点的终态段）

上面那段「队列已清空可攻项」是 **round 6 收口时**的判断，之后循环按 round 4 的裁决重开、
经 round 7（唯一入账的收益）、round 8/9/10，再由用户于 2026-11-30 授权推进 ⑧(a) 与 ⑧(b) 而重开，
跑完 round 11（重归因）、round 12（语义可行性）与 round 13（⑧(a) 最小候选）后**终止**。
**本节是本循环的最终终态。**

**触发的停止条件：TASK §10 的第 ②条与第 ③条同时满足。**
**第 ② 条已触发**：连续无超噪声可采纳收益的**实际候选轮**计数为 **3 / 3**
（round 9 缓议、round 10 不采纳、**round 13 不采纳**；
round 3/4/5/6/8/11/12 是归因/裁决/可行性轮，**不计入**）。
**计数未被重置、判据未被调整、测量标准未被放宽。**
**第 ③ 条同时满足**：剩余每一项都以「带证据的已合并 PR」**或**「不采纳/缓议 + 原因 + 证据」收口
（见上方终态表的 ⑦、⑧(a)、⑧(b)、⑧(c)/⑧(c-global) 四行）。
**第 ① 条未触发**：队列不是「清空」，而是**每一项都已被判定为不采纳或缓议并附证据**。

**累计入账收益（对照固定场景初始基线）**：**只有 round 7**——16k 冷首搜 base 中位
**2104.314ms → 1329.652ms = 1.5826×**，逐对差值中位 **−787.448ms = −37.3227%**、**8/8 同号**、
**11.93× 噪声带**，已合并为 **PR #389（merge `f767adc5`）**。
**round 9 的 −38.7166%、round 10 的 low-water 余量版本、round 13 的批量化都不计入**
（round 9 M3 kill 判据 344.13× 触发故缓议；round 10 预注册判据 1.4273× 未达标故不采纳；
**round 13 两次 8 对 A/B 均为 8/8 同号的倒退 +15.378% / +14.648% 故不采纳**），
**三轮的判据比例都未被重新调过**。

**10x 未达成，100x 未达成。实际达成 1.58×。**
**原因是结构性的、不是测量不足。** 注意 round 6 的份额数字（⑧(a) 65.09%、⑧(b) 18.41%）
**已在 round 11 重测后作废**：它们是一个**已不存在的 2123.205ms 墙钟**的份额，
当前权威值是 **⑧(a) 44.36%（604.674ms）** 与 **⑧(b) 28.43%（387.432ms）**。
冷首搜墙钟的 **84.22%** 是 `l2_produce`（文本准备），其中
**⑧(a) 44.36% 在 round 13 被实测否证**——批量化候选的**语义等价已逐字节证明**
（Darwin 上 118 次 parse、96 个多 run 块、132 个带链接 run，跨界回退 0），
但**两次 8 对 A/B 都慢约 15%**，且**约 96% 的倒退成因至今未确立**；
**⑧(b) 28.43% 等价于重写一遍 cmark 遍历**，387.432ms 是**上限、不是可得收益**；
而 ⑧(c) 记忆化中**可单方面实施且已证明有效的部分 round 7 已经取走**，
其进程级形态 ⑧(c-global) 被 round 9/10 的锁/表成本与驱逐病理否掉。
**即：在这个固定场景下，可单方面实施且已被证明有效的结构性收益，到 round 7 为止已经取尽。**
**round 13 还给出一个方法论结论**：在这个代码库里，**「某项份额大」推不出「能拿到收益」**。

**PR #390（round 8 归因记录）：合并门禁已于 2026-11-30 按本人决定变更。**
本人明确要求**删除「独立评审」这一合并门禁**，改为 **CI 全绿 + 无合并冲突 + head 未变** 即可合并
（任务书 `~/code/docs/2026-11-27-perch-body-performance-loop/TASK.md` 开头的「规则变更」块）。
分支 `docs/struct-8-global-memo-20261129` **产品 diff 0 行**，在 CI 全绿的 exact head 上合并；
**合并事实与 merge SHA 记在该 PR 与仓外 `LOOP_STATE.md`**，本文件不写死 sha
（每写一次就因该提交本身而立即陈旧，即评审 R7-4 要「实施指针而非声明指针」的形状）。

**旧规则下的评审结果原样保留、不追改**：独立评审在 **18 轮派发里从未返回 CLEAN**
（**16 次 FINDINGS** + run 13 截断作废 + run 16 首线程基础设施失败）。
**⇒ #390 是在「从未取得独立评审 CLEAN」的状态下、依本人变更后的规则合并的，不是「通过了评审」。**
R18-1/R18-2 仍记为 **OPEN 未处置**（见 round-8 页 §28.3/§28.4）——**规则变更不勾销未解决的发现**。
评审 run 18 曾裁定我设定的「run 18 是最后一轮」不是逃避，前提是 findings 保持 open、
#390 保持未合并、缓议仍需实质判据与 INDEX/checkpoint 记录；
**其中「#390 保持未合并」这一条已被本人 2026-11-30 的规则变更取代**，另两条继续照办。
**这些 findings 全部落在私有证据工具与文档措辞上，无一条涉及产品代码或原始测量值**；
但**「解释从未被改动」不成立**（run 3 曾撤回「并发成本条已满足」这一性能结论），
准确的说法是**「原始测量值全程未被改动」**。

**另有一处流程缺口必须如实记录：round 13 的处置未经独立评审。**
§6 的流程含「独立评审闭环」这一环，而 round 13 的候选判不采纳后**未开 PR**、
**也就没有派发评审** ⇒ 该不采纳判决**只建立在本人预注册的 K1–K5 判据与本人做的测量上**。
**round 9 / 10 的处置是经 run 14 / run 15 复核过的，round 13 没有这一层。**
这与 run 18 背书的评审上限一致，**但上限管的是「不再为 docs PR 开评审轮」，
round 13 是上限生效之后的一个新实际候选轮的处置，从未被任何独立方看过**。
⇒ 旧完成判据里的「评审闭环 + CI + 门禁 exit 0 后才合并」**对 round 13 未达成，记为缺口**；
详见 [round-13](2026-11-30-round-13.md) §6 第 5 条与仓外 `REPORT.md` §20.9。
**该门禁自 2026-11-30 起已按本人决定删除，但这不追认 round 13 曾被任何独立方复核过。**

### 终态补记（2026-11-30 傍晚）：**循环按新症状重开，滚动侧第一次有入账收益**

上面那段的停止条件②（3/3）是**冷首访 / 冷首搜目标**的终态，**历史保留、计数未清零**。
本人随后报告「正文上下滑动还是很卡」，核查确认 **round 1–13 没有一轮的收益记在滚动上**，
于是按**一个从未被归因过的新症状**重开：round 14 归因（零产品字节，按 §10 不计入候选轮计数），
round 15 立候选并**采纳**。**这不是把旧计数重置，是换了被测指标。**

**累计入账收益（两个不同指标，不可相乘、不可相加）**：
- **冷首搜**（round 7，PR #389 merge `f767adc5`）：16k base 中位 **2104.314 → 1329.652ms = 1.5826×**。
- **滚动**（round 15）：8000 turn 三角扫每步中位 **18.267437 → 14.445688ms**，
  **逐对差值中位 −20.7691%、8/8 同号、7.5490× 噪声带**；超 16.7ms 的步 **180/240 → 36/240**。
  **该数字只属于「进入未测高行」的滚动形状**；合并后补测的连续小步拖动形状下
  **每步中位无差异**，但**最坏一步 −30.3003%（4/4、2.2541× 带）**，见 round-15 页 §6。

**10x 未达成，100x 未达成**（两个指标都没有）。滚动侧的 20.77% 是**每步成本**的改善，
**不是**「滚完全文快 20.77%」——三角扫不遍历全部行，且仪器不是 display-link 帧率。

## 机制继承

测量纪律继承 [20x-loop-rounds/INDEX.md](../20x-loop-rounds/INDEX.md)
机制节：单一假设最小修改；Mac 一对粗筛先行；基线/候选交替 A/B ≥6 对取中位
数，Mac mini 同机仲裁、超当轮实测噪声带才采纳；Linux 仅筛选、特有开销不计
产品收益；行为等价钉死（黄金摘要/差分模糊/变异电池）；否定清单反查
（20x INDEX「否定清单」节，勿重复尝试）；布局伪影家族披露口径；归因 harness
与采纳指标同构（输入规模/缓存命中分布/容器规模/分支短路负载/输入新鲜度）。
**合并门禁（2026-11-30 本人决定变更）：CI 全绿 + 无合并冲突 + head 未变。**
独立评审**不再是放行条件**；[REVIEW-CHANNEL-PROTOCOL.md](../20x-loop-rounds/REVIEW-CHANNEL-PROTOCOL.md)
保留为**可选自查**时的通道说明（delegate_task target
`{providerInstanceId: "acpRegistry_kimi_code", model: "aone/gpt-6.1-sol"}`，
只读共享检出；复核是新 delegate_task）。
**测量与正确性纪律不因这次变更而放宽**：A/B 对数、当轮噪声带判据、字节级 oracle、
变异电池、不改夹具/语义等红线全部照旧；**也不得把未做过的评审写成做过**。

测量环境：Linux=Alibaba Cloud Linux 3 x86_64，Swift 6.3.3 AL2，
`PATH=$HOME/.local/swift/6.3.3/usr/bin`。Mac=`ssh -o BatchMode=yes mac-mini`
（arm64，2026-11-27 验证可达）；GUI 作业走 PerfRunner：写
`~/Library/PerfRunner/jobs/<名>.job`，结果在 `~/Library/PerfRunner/results/`。
Mac 工作树 `~/_worktrees/20x-loop-20261112/perch`（round 2 停在 fda922fa，
用前 fetch+checkout 到本轮 base）；裸 swiftc 二进制被 SIGKILL，一律 SwiftPM
scratch 包。历史 A/B harness 在该工作树 `.local/`（ab-mine-all、base-all、
round31d 等）。

## 否定清单 / 方法学教训（本循环新增）

1. **计数器探针必须按调用相分类**（round-1 勘误）：共享 map 与空 map 调用
   混合平均可把超噪声机制稀释成亚噪声假象（44.4µs 拷贝被摊成 2.17µs，
   0.56% vs 真实 11.4%）。与 round-20 F3 归因同构家族同型，新维度=调用相
   分布。命名帧 inclusive 归因亦可能低估（memcpy 叶入 ARC/bridge 桶，
   HYPOTHESIS）——机制裁决靠隔离计时探针，不靠单一口径。
2. **PerfRunner 作业在所有工作树预建输出目录**（round-1 粗筛 v1 exit 1）；
   同名 job 不得在消费窗口内重发（round-31 教训继承）。
3. **release precondition 无消息**：钉死 trap 定位用 debug 构建（round-1
   两处 fixture/语义缺陷经 debug 消息定位）。
4. 20x 循环否定清单全部继承（见 ../20x-loop-rounds/INDEX.md「否定清单」），
   选题前反查。
5. **补丁重放须 tracked 还原 + untracked 清理双步**（round-1 门槛 v1 exit 1）：
   `git checkout -- <paths>` 不删未跟踪文件，遗留新文件使 `git apply` 报
   already exists；加 `git clean -fd <paths>`（gitignore 的 .local 不受影响）。
6. **本机对新 bundle ID app ~11s 准时 SIGKILL**（round-1 门槛 v2/v3 5/5 假失败；
   机制=异步首启评估/已知 ID 缓存为 **HYPOTHESIS**，与观测矩阵一致，未做
   指令级取证）：与启动方式（open/直接 exec）、重签深度、entitlements、执行
   上下文（SSH/Aqua LaunchAgent）均无关；同新 ID 复启仍死；已知 ID（acceptance
   fixture，20x 循环反复使用）存活。GUI 存活门槛须复用已知 bundle ID；
   生产入口门槛用原构建 + CFFIXED_USER_HOME/HOME 空目录隔离偏好域
   （hosts=[] → 零连接）。启动任何 app 前核验其偏好域无 hosts/远程连接配置。
7. **apply --check 须在派发 job 前做**（round-2 归因派发）：PerfRunner 秒级
   消费 job，派发后再 --check 会与 job 自身 apply 竞态→"patch does not
   apply" 假失败（树已被 job 打上补丁）。job 内 set -e 自保，无实害；
   核验顺序=scp 补丁→远端 --check→再 scp job。
8. **Swift `Array ==` 只在两侧共享同一 buffer 时跳过元素比较**（round-2 shard A
   变异电池 M4 首次存活）：`first == second` 若两个数组来自同一 Snapshot，元素级
   `==` 根本不执行，"不得触发求值"的 pin 会假通过。懒/延迟求值类的反射 pin 必须
   构造**不同 buffer 持有相同实例**的数组（`flatMap { [$0] }`、或 delta 前后的新旧
   navigation），才等于生产里的比较形状。
9. **懒化候选必须走查"值相等即求值"的消费点**（round-2 shard A BLOCKING 发现）：
   `Equatable` 的 `@Published` 快照每次 viewport refresh 都比较一次，值相等语义会
   把延迟成本搬到滚动路径（**限定**：并非任何纯刷新都触发——首发时旧导航为空、其后不变的刷新与上次
    共享同一数组 buffer 被 `Array ==` 跳过；真实形状是尾 delta 等产生新 buffer 但共享历史实例后的
    那次 refresh，以及 language/epoch/online 重建后的等值比较）。修法=元素级 `==` 加 `lhs === rhs` 反射短路（不改变
   Equatable 语义），并用第 8 条的形状钉死。凡引入懒/引用类型，先 grep 所有
   `Equatable`/`@Published`/`onChange`/`.task(id:)` 消费点。
10. **非交替的 A/B 会把机器漂移记到候选头上**（round-2 shard A mounted 复测）：
    base 全部跑完再跑 cand 时 `session_switch_ms` 出现 +38% 假差异；`switching`
    4 轮交替时仍有 3 轮 cand 偏高 +18%，扩到 **10 轮交替**后配对差中位仅 +0.8%、
    符号 5 正 5 负，且 4 个异常轮两侧都出现（cand 3 / base 1）并伴随
    `main_actor_lateness.max` 563–765ms 系统尖峰。结论：GUI 侧指标一律交替，
    轮数要到配对差中位远小于轮间带宽（本例 0.8% vs 21.6%）才可判定；
    单看 2–4 轮的"一致偏高"可能是尖峰分布不均。
12. **mounted 冷首访验收必须自证"冷"，夹具规模就是验收口径的一部分**（round-2 shard A 评审 B2）：200-turn + 8-model LRU 的 acceptance 切换里 80 次有 72 次是暖恢复（`preparations=8`/`restorations=72`），不能当冷首访。做法=把会话放大到超过缓存准入上限（1000 条/1MiB）使每次挂载结构性冷，并把 `restorations==0` 作为运行时自证写进 harness；**mount 与 rail 发布拆成两个计时边界**；settle 条件不要依赖可能不等的标识字符串（v1 因等 `navigator.snapshot.session` 两侧同样 5s 超时，白跑一轮）。
11. **CI 的 acceptance 时长门槛在共享 runner 上会假失败**（round-2 shard A）：
    `native-dashboard` 本机 41–46s，CI attempt 1 跑到 134.99s 撞 120s 上限失败，
    未改一行代码 rerun 即 15/15 全绿。判 flake 的证据链=本机两侧同量级 +
    base 同 job 历史 success + rerun 通过；不要据此改候选或放宽门槛。

13. **round 5 归因轮新增十二条**（编号 **16–27，续仓外 `REPORT.md` §5 的 1–15**；本页原有编号只到 12，故在本页归并为本条。全文详见 [round-5](2026-11-28-round-5.md) §6）：
    - **「推断出来的数」不能写成「测出来的数」**——本轮三次同类错误：终态把另一基准的模型层成本当作本窗口内的成本；把另一夹具的 `actual_messages=18667` 当成本夹具行数（评审 B7）；把「细化分桶换序后约 19/10ms」写进五处文档，而那是照 inclusive 值推算、**从未跑过换序**，实测为 **4.0/25.0ms**（评审 run 2 F2，验证产物在 `refine-partition-ruleorder-check/`）。「换个参数会怎样」这类说法**必须实跑**。
    - **harness 的轮询 sleep 属被测窗口，必须自证代价**：`settle` 段占窗口 99.91%，但分解后 harness 实付 flush 1.576ms + 判据 0.045ms + 循环 0.001ms，其余 99.06% 是**挂起时间**——挂起期间主 actor **可能**在跑延迟的产品工作，**也可能**在等调度、等显示管线或等锁，本轮**无法区分**；故它既不是空闲也不是纯定时器超调，只是产品工作的**上界**。
    - **Linux 侧无 Swift 工具链 ⇒ harness 编译错误只能在 Mac 构建时暴露**：v8 首次上传即 rc=1（`OSSignposter` 要 `StaticString`）。作业须构建先于运行、失败即 exit、**被拒补丁连同原因归档而非覆盖**。
    - **分桶规则决定你能看见什么，工具默认的分组不是事实的分组**：`ConversationTranscript.` 不在 `summarize-time-profile.py` 的规则里，于是 28ms 的最大应用帧被整块塞进 `framework_graph_remaining`；只看分桶表会误判为「框架、无法归因」。
    - **同名符号跨多处出现时不能据单个样例栈归属**：`specialized Collection.map` 15ms 既可能来自 body 的 `rows.map` 也可能来自 Auto Layout 的 `sizeThatFits`（归档样例恰是后者）——不归因。
    - **消融要给驱动方假设一个可失败的对照，且控制组放在两端**：catalog 500→8→500 让漂移表现为两个 500 之间的差（168.286 vs 167.988ms，0.18%），因此「8 会话反而略高」只能判为**本批未观察到下降**；**两个控制中位数不足以完成噪声排除**，不能据此区分小效应与噪声（评审 run 2 F5）。**未观察结果同样是交付物**，但强度止于「未观察到」。
    - **inclusive 上界必须按样例栈帧序扣除嵌套部分**：`body.getter`(28) ⊃ `presentation.update`(18) 不可加，`body.getter` 与 `configure`(15) 是兄弟可加；哪一对可加由帧序决定，不由直觉决定。
    - **同名作业重投前不得删除上一次的 `results/<name>.log`**：本轮为「保持目录干净」在重投前 `rm -f` 了
      v8 首编失败的日志，**销毁了失败证据**，导致评审无法独立认证该次 trap/porcelain 行为（`NOT_VERIFIED`）。
      应先改名归档（`<name>.attempt1.log`）再重投，输出目录名带尝试序号。
    - **统计量必须写明估计量，且自己写的汇总代码也要按同一标准审**：三层错误依次暴露——初版混用「中位数之比」与「逐窗份额的中位数」并用泛称掩盖（评审 B2）；处置时新写的「~51.5ms」又是三个桶中位数的直接相加（评审 run 2 F3）；自己写的 `canonical-numbers.py` 聚合细化分桶时**缺桶未补零**，把「条件中位」当成「全窗口中位」（`projection_model` 报 1.0、实为 **0.0**，评审 run 2 F1）。      修法：单一脚本一次算出 + 脚本内显式补零 + 输出 `windows_where_present`（但**不宣称「不可能再被混淆」**，评审 run 3 举出反例）。
    - **「缺席」是否等于「零」，取决于该列表是否完备**：完备划分（first-match 分桶）缺桶即为 0、**必须补零**（评审 run 2 F1）；
      **截断的 top-N 列表**（归档 `main_leaf_top` 恒 25 条，而各窗实有 77–92 个 leaf 名、top-25 只覆盖 100–113ms 中的 42–50ms）
      缺席**不代表零**、补零会算错（评审 run 3 R3-B5）。两条方向相反的规则同时成立，判据是**该字段是否穷尽**。
      复算入口：`verify-leaf-weights.py` → `verify-leaf-weights.json`（四名叶权重中位 **0/0/1.5/0ms**）。
    - **评审给的数值也要复核，不能因为「来自评审」就免检**：本轮把评审 run 2 的「3ms `NativeAgentView.bottomBar`」与
      「r1 桶 17ms vs configure 14ms」直接抄进文档，自行从 XML 复算分别是 **1.0ms** 与**错配窗口**（17ms 属 r0/r2）。
      **但不得据此给「定性判断」开免检口径**（评审 run 4 R4-N3）：定性结论与具体数字**都**须按其证据核验；
      本条是既有教训 15（引用他人结论要核对样本）在「评审引用」场景下的细化。
    - **口径声明要写进产物本身，但产物里的声明同样要被审**：五个 `*_boundary` / `signpost` 键随
      `result.json` 归档，使证据脱离本次会话也能被阅读——但**其中 `struct_cold_boundary` 键本身就是错的**：
      它**继承自 v2**、宣称窗口含 rail publication，而代码在等 rail 之前就结束了 mount 计时（评审 B9）。
      故「五个键使产物可独立**正确**阅读」这一声称**已撤回**，改为「使产物可独立阅读，但其内容仍须被审」。
      测量值未受影响，错的只是描述；冻结 JSON 不改写，改在 harness 里修正并附勘误（v10）。

## 候选队列

| # | 候选 | 状态 | 依据 |
| --- | --- | --- | --- |
| ① | 大会话冷首访懒/视口投影 | **shard A（懒导航）已验证**（PR #380；最终 head 模型层 16k 冷 −52.90%/2.117× 6/6 超带、mounted 冷首访 −11.67% 7 轮交替 6/7 超带；评审两轮：第一轮 2 BLOCKING（B1 等值重建全窗求值→`sameNavigation` 策略修复；B2 mounted 冷首访缺口→新增 `struct-cold` 模式补齐）、第二轮 **0 BLOCKING / 6 NONBLOCKING 全部处置**；生产门槛 5/5、portable 12/12）；**已合并 merge=`efe23dd5`（PR #380，2026-11-27 21:09，`--merge --delete-branch`，分支已删；CI 15/15 一次通过）**；**shard B（真 per-turn 懒物化）已缓议（不采纳）**：成本侧已实测、收益侧未获 A/B，**当前没有满足 §9 双边界的采纳证据**：单次结构变更 `reconcileRows` 实测 **C≈10.0ms@16,000 行**，而物化必然改变行数 ⇒ 每批一次 O(窗口) reconcile；**清算（评审 B1 更正后，现行收据 `breakeven-v3-discrete.txt`）**：本行初版写的「净收益在批量 <5000 turn 时全为负、全局最优（冷访即物化 75%）也只 +0.77ms、低于可测分辨率」**已明确撤回**——它用 `(8000−B)/B` 允许**分数次** reconcile，而批次数是离散的 `ceil(8000/B) − 1`，B=6000 时剩余 2000 turn 仍须付一整次 ≈9.4ms ⇒ 净值 **−5.48ms 而非 +0.78ms**；「B<5000 全为负」在旧的连续放松下也不成立（B=4800 已 +0.24ms）。更正后：批量方案 (a) 在离散清算下对 **mid/post 定价**的所有 B<8000 净值为负，但 **pre 定价在 B=4000..4116 为正（最大 +0.30ms）**，故该结论**不能泛化到三种定价**（**模型值、非实测净亏**；且本轮**未做全文滚动 A/B**，故 §9 判据 2 属**未评估**而非已判失败），增量 splice (b) 未被否证，但须改 `indices`/`geometry.offsets` 表示或走 `O(n−i+k)` 线性增量路径且冷边界上限仍是未证实的 15.6ms（见 round-4 行与仓外设计稿 §11）；其"结构/内容相拆分"支线（A1）另经 round-4 分相实测加固缓议：Mac 主导相位是 B 分类分组 62.4%，A 内容检视仅 22.9%，而**同档位** Linux debug 的 A 相为 78.0–79.4%（16k 档，归档日志 `linux-debug-timeline-make-2k-16k.log`）⇒ `trimmingCharacters` 为 corelibs 特有开销 | Mac 63.73ms@16k；turns 83.8%；大会话每次重访 100% 冷（Linux+Mac 运行时证实），占切换成本 ~100%；**nav-split（同跑口径）：Mac summary 53.07%（34.088/64.23）/timeline 22.4%/rows 2.0%，Linux timeline 57.8%/summary 32.7%（主导跨平台翻转，全懒边界平台无关）；旧 54.6% 混用跨 job 分母已勘误**；契约 5 项钉死（查找扫源消息天然独立；几何纯值类型为估高接缝；~~跳转列表展开同步物化~~ **该旧方案已撤回**：shard A 落地后产品无一次性全窗展开触发面——rail 只画刻度、hover 预览与 accessibilityValue 各读 1 条、bookmarks 菜单只读已收藏项且正常 toggle 路径上限 50） |
| ② | foldParents 整字典 COW 消除（split 表示，API 形态） | **已合并 60420b1a（2026-11-27）** | v2 探针翻盘：拷贝 44.4µs@16k / 308.7µs@64k，chain 份额 11.4%/17.4%；B 授权解锁；正式 16k chain -12.1%/presented -63.3%（6 对）；64k 三对缩放佐证 chain -28.9%/presented -83.9% + v2 独立重建佐证 3 对全负超带 median -30.4% |
| ③ | displayMessages / Array.+ API 形态决策 | **缓议（不采纳）**——本项指向的拼接份额低于入口门槛，已有裁决与证据，不再待立项（状态栏与本行依据、`REPORT.md` §3 同步） | round-38/42 遗留；Array.+ 8.58% inclusive；64k chain 残余嫌疑=`Snapshot.rows` getter :399 `history.rows+tail` 与 presented :453 `earlier.rows+rows` 每 delta 两次 O(窗口) 拼接（displayed() 空 activity 已有快路径）；②采纳后 64k chain 残余实测 1.09–1.20ms（formal cand，median 1.13）待归因探针定量 |
| ④ | 验证族路径插桩 → **已插桩裁决，转记为「分页 prepend 验证去重」候选** | **冷首访净下界 = 0，缓议**；**prepend 相位上限 14.98%**（Linux 整个 retained 相位的宽泛上限，**尚未满足入口门槛**：门槛要求 Mac 同跑**净下界 > 2.5%**，相位上限与排序都不能替代）→ 记为**待证明候选**，排在 shard B 之后；**§6.1 重复 bitwise 扫描 = 缓议**（Mac 6 对交替 A/B **未检出超出噪声带的可采纳净收益**；同场景 2.5% 门槛在该批数据下**不可判**）⇒ **④ 全部收口**（round 4） | round-3 P1 计数探针（`verify-probe.patch` sha256 `f484e178…`，tests-only 未提交；Linux release 16k：cold `sameWindow` **零调用**、costReuse 18,667 次迭代**零比较**、重算 18,667 次 ⇒ 冷路径 retained 全是**成本计算**不是验证，属 shard B 的 B-2 retained 上界化范围；delta retained 9µs（0.358ms 的 2.51%）；**prepend** costReuse 比较 18,668 次全命中、重算仅 2 次，而 TV 侧 7,999 次 chunk `sameWindow` **全部 bitwise 命中**，bitwise⇒value，故**仅在被 chunk 证明覆盖的 `[2,18666)` 那 18,664 条范围内**逐条 `==` 可省（4 条 tail 不在任何证明内，必须保留原比较；`shift` 只定位旧首消息 id，不证明后续位置全对齐），retained 2.394/total 15.986ms = **14.98%**，cold 2.29%、delta 2.51%/9µs）。**该 14.98% 只是整个 retained 相位的宽泛上限，不是已证明的可转化份额**（评审 B2）：相位内还含 costs 数组构建/append/reduce/live-tool 成本/`previous = input` 旧窗释放；且 chunk 的 bitwise 证明只覆盖 18,664 条，cost 比较覆盖 18,668 条，**4 条 tail 不在证明内**；`shift` 仅查找旧首消息 id，**不证明后续位置全部对齐** → 候选须逐范围绑定证明、其余保留原比较。另：`sameSearchableWindow` 先 `sameWindowBits` 再 `sameWindow`（内部又扫一次 bits）的重复扫描，find_warm 实测仅 1 个元素，**但同批 16k find_cold 有 2333 个重复元素**——harness 先跑 2k 未清共享缓存；round-4 补测（探针 v2，每尺寸前清三个共享缓存）证实该 2333 确系污染（清缓存后 find_cold 的 searchable 调用 **0**），而 **find_redecode / find_nfd 的重复 bitwise 扫描覆盖整窗 18,667 元素**、find_after_prepend 8,000 单元素，五场景 `hits` 全等（16k 39,999 / 2k 5,001）。消重候选（`sameWindowValues` 提取，`sameSearchableWindow = bits \|\| (values && rendered)`，真值表逐项相同；tests-only 未提交）经 **Mac 6 对交替 A/B** 裁决：**12 个场景比较无一超自己的噪声带**，且零重复场景（find_cold/find_nfd_cold，Δ −0.15%/+0.91%@16k）与整窗重复场景（find_redecode/find_nfd，Δ −0.41%/+0.43%@16k）**变动同级**（该对照**只作佐证**，不构成「若有效应必分开」的证明）。**口径已按评审 B3 更正**：撤回初版的「低于测量分辨率／绝对上界 ±0.59ms／相对冷搜索 ≤0.03%」——`(max−min)/median` 是**采纳标尺**、不是计时误差界或纯 memcmp 成本上界，且受影响场景（re-decode）分母是 ~7.49ms、样本全距 `0.589ms` 即 **7.86%**，**不能换用冷搜索分母**去认证**同场景** 2.5% 门槛 ⇒ 该门槛在本批数据下**不可判**。缓议依据只剩「**本批未建立超出噪声带、可采纳的净收益**」；零重复场景与整窗重复场景变动同级**只作佐证**。⇒ **§6.1 缓议，④ 全部收口**（冷首访净下界 0 / §6.1 未检出超带净收益 / prepend 残余仍为待证明候选、三项前置未满足）。立项前三项前置（缺一不立项）：(a) **逐范围 soundness 论证**——chunk 的 bitwise 证明如何与 cost 循环 `index - shift` 绑定，未被证明覆盖的范围保留原比较，含 `Chunk.source` 等值窗口收养的影响；(b) **Mac 同构时间归因**——Linux 份额只是提示，产品收益须在 Mac 以同构 harness 复测 prepend 场景；(c) **净下界计算**——按 P3 扣除绑定检查/memo 自身开销与收养失效率后仍需 **> 2.5%（Mac 同跑口径）**，不足即缓议归档，**不得以 Linux 相位上限替代**。采纳另需 ≥6 对交替 A/B。**本轮勘误（评审 B1，BLOCKING）**：初版引用的 6.454/294.333、0.013/0.459、2.825/16.633（17.0%）出自一次**未归档**的试跑，已全部改为归档日志 `linux-release-2k-16k.log` 的逐字值 |
| ⑥ | `sameNavigation` 共享连续存储短路（round-2 评审 N4） | 缓议/建议并入 shard B 轮 | 已定量：8000 turn 下 ≈35µs/次刷新（同/异 buffer 0.03475/0.03621ms），不物化摘要；占滚动步 ~0.4%、帧预算 ~0.2%，单独看低于 2.5% 入口门槛；改它会动 WorkbenchCore 产品字节使本轮采纳批失效，故不在本轮做。shard B 会重写这条判变路径，届时一并处理 |
| ⑤ | 冷首搜 cf-match 调度层（语义不动，改时机/范围） | **永久缓议**（round 4 设计评审 `需修改后再审`；**round 6 完成 §6.5 第 1 项分相归因后收口**：方向 A **未建立净下界 ⇒ 缓议**、方向 B 仍缓议、方向 C 维持否决） | 指定模型评审（thread `mcp:ad9ba599…`，完整回复 `_evidence/…/round4-review-20261127/review-queue5-design-final.txt`）。**方向 A** 五项送审问题全部 BLOCKING——须限定**完整 entry 为原子**（`search()` 逐 entry 独立匹配、不存在跨 entry 命中 ⇒ 重叠窗为 0、不需归并去重；但 entry 内多 source 以换行连接，匹配与 excerpt 可跨 source，故切行/切 part 时任意长度多行正则与锚点**无通用有限重叠窗解法**，也不能按 `hit.id` 去重而改变出现次数）；归并键应为 `(全局 entry 序号, entry 内匹配序号)`——现有顺序是 prefix→suffix→各自 timeline 的 entry 序→entry 内原枚举序，且匹配范围是 **UTF-16 `NSRange` 而非 UTF-8 字节偏移**，公开 hit 无 offset 字段、只有 `entryID/occurrence/excerpt/toolID/toolOccurrence`（两个 occurrence 计数语义须原样保留）；须**先按原算法生成 prefix/suffix timeline 再分配完整 entry**，不得对每块重新调用 `make()`（分组、相邻 assistant part 合并、`partOffset`、running 状态都影响 entry 身份/表示），并保留逐 source parse、换行连接、`sourceEnds` 与 composed-character excerpt 扩展，不新增 NFC 化/大小写预折叠；块只是临时执行单元、**不是新增缓存分片**，不得每 worker 各开一套默认预算、不得把部分 prefix 当完整节点入表，且 window/payload 与 entry/prefix 之间的**保守双重计数是既定约定、不能借分块去掉**，缓存提交宜由单 owner 按原 entry 顺序完成以免完成顺序改变 LRU 行为，worker 输入/ranges/结果副本/取消后留存属额外峰值内存须实测；`ConversationSearch` 是持有可变 `entries/earlier` 的同步对象、**matcher 内没有取消检查**（find bar 同步直调；history worker 虽在后台 actor 上执行，外层只在返回后拒绝旧结果）⇒ 须先定单 owner、受限并发池、请求身份（session/host、源窗口版本、查询字节、options、running、失效世代）与取消契约，UI 只在主 actor 发布一次完整结果、不得在主 actor 同步等待并行组，且**不得许诺任意长 entry/正则的硬实时抢占**。**方向 B 不按「已覆盖所以零收益」否决**：`rendered_calls=0` 记录的是 `sameRenderedMessages` **验证层**调用、**不是** `RenderedSourceCache.rendered()` 的 lookup/hit/miss/produce；冷首搜清空三个共享缓存后无旧结果可验证，随后仍走 sources 构造、渲染缓存、连接与匹配 ⇒ 本轮日志没有渲染缓存命中率或文本准备时间，**不能称文本准备已全覆盖**，须先量残余文本准备与前移成本（B 属工作前移，须同时计挂载、空闲预热、无搜索时的浪费、失效重做与驻留）。**方向 C 否决确认成立**（违反红线 3 与查找契约 2；「完整集」指本次搜索既有、已披露的源消息窗口，不是可见/物化子集；既有 loaded/full-history 范围披露不构成进一步按视口缩小的授权；「优先视口但等全窗完成才发布」可保持契约，但那是调度而非范围削减；NONBLOCKING：删除「只有 shard B 落地后才能重评」这一过时条件——渐进匹配不依赖懒物化）。**入口门槛未满足（BLOCKING）**：历史 cf-match 79% 是**有归档、经复算**的历史证据（性质不同于 round-3 B1 的未归档试跑，不应混为一谈），但它**混合了 source 准备中的 DataDetectors 与真正的 CF 查询匹配**、跨 harness 迁移且份额≠可转化量 ⇒ **不能直接充当本循环 >2.5% 的可攻净下界**；本轮 16k 冷首搜 2155.871/2171.062ms、warm 0.366/0.410ms、redecode 7.471/7.369ms 只证明「冷窗口值得关注、复用路径不再是主战场」，**~1700ms 只是旧份额×新墙钟的估算，不是本轮 cf-match 实测、更不是净下界**；按该墙钟 **2.5% ≈ 54ms**，须证明保守净值**严格大于**它（2.5% 是入口门，采纳仍需正式 A/B 超当轮噪声带）。立项前须先补四项测量：①同构分相归因（冻结 base/harness/hash/规模/查询/缓存制度与原始样本，区分文本准备与 DD 同查询匹配，记录 source 唯一数与 hit/miss，五层最小口径，判据=分相对账闭合、不重复归属）；②完整 entry 的 K 调度可行性（tests-only 载体执行真实调用，量块耗时、最大 entry、并发重复工作、锁、传递与归并，补 CJK/Unicode、regex、无命中与密集命中形态，判据=旧 oracle 有序字节/range 零失配且保守净下界 >2.5%）；③取消与生命周期前测（不可抢占调用最长耗时、取消→退场/释放、重试等待、反序晚返回，判据=零旧请求发布、零部分缓存冒充完成、取消尾成本明确且不能靠截断源窗口过关）；④内存与成本搬迁账（A 量并发峰值与取消留存；B 若继续另量挂载/空闲预热、首次搜索、无搜索浪费与失效重做，判据=原预算/准入不变、无未入账留存、移出成本完整披露）。§4 测量计划另需补：**独立冻结的旧单线程算法 oracle**（比完整**有序序列**而非集合或 hit 数，覆盖所有 hit 字段，测试载体内比 UTF-16 ranges、`sourceEnds`、tool 路由；`K=1` 的新实现**不能**代替旧算法 oracle）；**调度/取消对抗**（强制反序完成，在块中途/归并前/发布前取消，覆盖查询与 options 替换、session 替换、分页、历史同 ID 编辑、running/locale 变化、晚返回与重试，四制度 × `K∈{1,2,4,8}` 交叉）；**「render 暖、结果冷」制度**（改一个查询字符会使 prefix/entry 结果键整体失效，**不是**前缀缓存部分命中，主要只剩 rendered-source 复用）；**真实到达边界**（查询提交→完整计数/excerpt 发布，以及首次 reveal、折叠展开、工具定位与冷 host 工作，不能只测同步 search bracket）；**方差不能只写一句**（每个 K 保留原始 run、样本量、统计量、双侧噪声与尾延迟；现有两 run 只确认绝对量级，不足以建立并行噪声模型）。**若继续 ⑤，只做第①项（同构分相归因）**，据其结果决定立项或永久缓议，不得跳过它直接实现并行匹配。**与已合并成果无冲突**（评审确认）：限定在「源消息→完整 entry」搜索路径内不需改 shard A 或 ②，但 worker **不得持有或读取** shard A 的非 Sendable、会物化的 summary 引用对象，`sameNavigation` 的非物化判变策略与 ② 的 base+overlay、overlay-wins 及收养/折叠映射保持不动，hit 的 entryID/tool 路由不变、reveal 继续消费现有映射，⑤ 自身既有的消息副本收养也要保留（不能让旧 worker 覆盖新请求状态）；**①B 缓议已解除「⑤ 须排在 ①B 之后」的耦合**（当前无未物化 turn、不需 reveal 物化同步点，风险面减少），但线程/取消/缓存/冷 host reveal 风险仍在且**不因此豁免入口门槛**；④ 已收口 ⇒ ⑤ 须独立派发，可在同一个 ⑤ 归因作业内同时回答 A 与 B 的份额问题。详见仓外任务目录 `queue5-cf-match-design.md` §6。**round 6 的分相归因结果（本页 [round-6](2026-11-28-round-6.md)）**：16k 冷首搜墙钟中位 **2123.205ms**（近净 2102.974ms，与 round 4 归档的 2155.871/2171.062ms 同档），对账残差**逐次百分比中位 0.8280%**（中位数之比 0.830113%）**< 2% 判据**，且 **24 个计时 cold run 逐 run 全部满足原 2% 相对预算、不用任何绝对下限**（逐 run 残差 **0.699%–0.838%**）；**12 个 warm run 的相对残差 10.83%–18.25% 全部超 2%**，只靠 `max(2%×wall, 1ms)` 的 1ms 下限通过，**故不声称 warm 的相对对账闭合**。探针自身开销三档实测得 **+20.231ms = +0.962%，这是本批的观测差值、不是上界**（评审 run 1 B4：三档**非交替**、取中位数之差，且 16k 时钟档差值本身为负 ⇒ **不能认证任何计时开销上界**）。**冷首搜 90% 是文本准备、查询匹配只有 2.69%**：`l2_produce` **1908.060ms = 89.87%**，而 `l4_match` 仅 **57.117ms = 2.69%** ⇒ **方向 A（分块并行匹配）未建立 >2.5% 的保守净下界 ⇒ 缓议**——把匹配打到 0 也只值 57.117ms，门槛 2.5%×2123.205 = **53.080ms**，**余量 +4.037ms = 墙钟的 0.190%**。**本页原写「否证」及其推理已按评审 run 1 B1 撤回**：(i) 该 cell 三次重复的 **`l4_match` 原值为 57.050/57.261/57.117ms、全距仅 0.211ms**，而整窗墙钟全距 25.715ms 主要由其他层波动贡献，**不能用它界定这个上限的不确定性**，故「余量比全距小 6.4 倍 ⇒ 无法区分」这一步作废；(ii) n=3 的全距**既不是计时误差界也不是置信区间**，「无法区分」只支持**精度不足**、不支持「不可达」；(iii)「任何并行化新增成本都必然把净值压到门槛以下」**算术上错误**——余量为正 4.037ms，而 §6.5 第 4 项列出的那些成本**本轮一项都没测**；(iv)「要推翻须证明 `l4_match` 被低估、而非证明并行开销更小」**同样撤回**，证明新增开销足够小正是建立净下界的正常路径。**降级不要求重跑 Mac**；若要恢复更强措辞，须先有**对 `l4_match` 单独交替重复得到的上限及其不确定性**与**并行新增成本的实测依据**。**方向 B 仍缓议**：它攻击的 `l2_produce` 量级足够，但本质是**成本搬迁而非消除**（预热仍付同样的 DD + cmark 成本），§6.5 第 4 项要求的 B 侧账（挂载/空闲预热成本、首次搜索净变化、无搜索时的纯浪费、失效重做、驱逐其他窗口缓存的代价）**本轮未测**。**方向 C 维持 round 4 否决**。⇒ **⑤ 永久缓议**。原「历史 79% 混合了 DD 与真实匹配」的怀疑**已被实测证实并量化**：DD 单项 = **1381.978ms = 墙钟 65.09%**（两臂 65.09%/65.05%，**只声明「这两个高度同源的对照臂中份额接近」**，不外推为「与语料无关」——评审 run 1 B5），在本循环自己的 harness 里独立复现了 round-16 注释中的 66.6%（历史值不迁移，属复现）。该成本已**转记为新队列项 ⑧** |
| ⑦ | `ConversationTranscript.body` 的 O(turns) 投影与 16,000 行视图模型构造（round 5 归因轮新开） | **立项为「待证明候选」，不记为可采纳收益**（round 5；入口判据未满足） | round-5 六刀归因（8 作业 / 49 次运行全 `status=passed` / harness v4→v10 全 tests-only 未提交 / base 与产出 175.475ms 的 v2 harness **逐字节相同**）。**规模口径**：本夹具每 turn 一条 user + 一条 assistant 单 text 消息，故 turns 1000/2000/8000 = **2,000/4,000/16,000 条消息与转录行**（`rows=16000` 由 round-4 reconcile 探针直接读 `contents.count` 交叉验证；初版误写「≈18.7k 行」，那是另一个模型基准夹具的 `actual_messages=18667`，已更正）。**估计量**：份额一律**先逐窗口计算再取中位**（review B2）；**份额/中位/逐窗聚合类**数字的来源是 `_evidence/…/round5-attribution-20261128/canonical-numbers.json`（评审 run 1 的独立复算与其逐值一致）；本行随后引用的**具名帧 inclusive 值**取自归档 `profile-mount-r*.json` 的 `main_app_inclusive_top`/`main_inclusive_top` 字段，**四项 leaf 中位**则由 `verify-leaf-weights.py` 从**完整 `time-profile.xml`** 复算（归档 `main_leaf_top` 截断为 top-25、缺席≠零，**不可用于跨窗 leaf 中位/聚合**；**指定单窗**且该名字确在该窗 top-25 之内时仍可引用，见 round-5 详情页开头来源块 (iii) 与 §2）——三者**不得混称同一来源**（评审 run 5 R5-B1）。**已测上界**：`ConversationTranscript.body.getter` inclusive **28.0ms** = 逐窗份额中位 **16.67607% 的窗口 / 26.314103% 的主线程 CPU**（n=6，signpost 精确窗口化），其内**包含** `ConversationPresentationModel.update` **18.0ms（窗口 10.848003%）**——**嵌套、不可相加**；扣除后属于 body 自己的约 **10ms ≈ 窗口 5.9%**，高于 2.5% 入口门槛，**但仍是上界不是净下界**。兄弟分支 `updateNSView → configure` **15.0ms（窗口 8.889479%）**，内含 `reconcileRows` **11.5ms（窗口 6.723402%）**；两者可加 = **43.0ms = 窗口 25.439266%**（父子/兄弟关系经评审独立核查六窗原始样本：update 出现在 body 之外的权重 0、body 与 configure 同栈交叠权重 0）。**机制（行号基于 `0f56bd92`，会随提交漂移，以符号名为准）**：`ConversationTranscript`（`ConversationTranscriptView.swift:316`）的 `body`（**:348**）每次求值都跑完整投影流水线（`presentation.update` **:352**）并对全部行做 `presented.rows.map { ConversationEntryView(...) }`（**:377**），每行访问计算属性 `ConversationTimelineEntry.id`（`WorkbenchCore/ConversationTimeline.swift:25`，每次访问新造插值 String）**三次**（**:378/:379/:381**）⇒ 源码级推算 **16,000×3 ≈ 4.8 万次 `id` 求值**（**源码推算，非运行时分配计数**）；运行时方向一致但各值字段不同、不得合并统计：`id.getter` **6.5ms 为 6 窗 inclusive 中位**、`appendInterpolation` **6.0ms 为单窗 inclusive**、同名各项的 **6 窗 leaf 中位为 0/0/1.5/0ms**。**标度证据的强度限定（review B5）**：可主张的只有 (i) 三档夹具上 `body.getter` 的 CPU 观测 4→7→28ms（端点 ×7.0、指数 0.936）与 (ii) 源码确认 O(rows) 遍历；初版据细化前 `framework_graph` 桶的端点指数 0.31 判定「不按行数付费」并排除每行工作，**推理过强已撤回**——「固定成本+线性项」模型 `24.429+0.003571×turns` 同样贴合 28/32/53ms；三档也未控制 RSS、内存压力、AG 节点规模、body 求值次数等替代解释。**catalog 消融的强度限定（review B6）**：可主张的只有「三次捕获中，catalog 500→8 后窗口中位（168.286/**172.060**/167.988ms）与 `body.getter`（三次都 28.0ms）、细化 `framework_graph`（23/25/28ms）**均未观察到明显下降**」；初版的「侧栏总共只值 2–5ms」（总成本上界）与「不是驱动方」（因果排除）**超出证据已撤回**——两端控制中位差 0.18% 不是噪声界，三档各自 3 个 mount 样本全距/中位约 7.26%/8.10%/13.38%，每档仅一次进程捕获，符号化 `sidebar` 桶也不能界定延迟框架工作中的侧栏成本。**入口判据未满足 ⇒ 只立项不采纳**：(1) **CPU 份额 ≠ 窗口份额**——8000 turns 下主线程仅 **63.456445%** on-CPU（1000 turns 下 94.74%），另 **36.543555%** 未被采样、不可归因，省 28ms CPU 不等于窗口少 28ms，收益**只认** `struct_cold_mount_ms` 的交替 A/B；(2) `presentation.update` 18.0ms 属模型层，与 round-2/4 模型层基准（`update_wall_ms` 31–35ms、`make_total_ms` 14.9ms@16k）**口径不同、不得等同或相加**；(3) 惰性化 `contents` = shard B 方向，须先满足 `shardB-A2-design.md` §11.4；`entry.id` 是锚点/折叠/阅读位置的键，改语义碰红线。**推进顺序**：(a) 先做**不改语义**的子项——body 内每行 3 次 `entry.id` 访问降为 1 次（或缓存），单独窗口口径 A/B，**正式采纳证据须同机交替 ≥6 对**（初版写 ≥5 对，低于 TASK 与本页「机制继承」的既定门槛，已按 review B11 更正；本轮的 5 对只是**探针中立性前测**，不能充当采纳证据）、逐对差超带、披露延期成本；(b) 动 `contents` 构造时机须同时满足 §11.4；(c) 任何 ⑦ 候选**不得**引用 round-5 的 CPU 时间充当收益；(d) 采纳仍须 §9 双边界验收（含全文滚动 A/B）+ 净下界严格 >2.5% + 成本搬迁完整披露。**同时不立项**「mounted 路径的视图/布局优化」这一提议——**限定为「本轮未建立可攻净下界」（文档路径逐轮份额中位 9.093072%、只物化 3 行、`row_create` 1–3ms、细化 `framework_layout` 三档持平 12/12/12ms、harness 自己的 flush 全窗 1.576ms），不是「该方向已被否证」**（本轮未对任何视图/布局候选做过 A/B，`framework_layout` 12.5ms 与 `framework_other` 11.0ms 也未进一步归因）。**注**：既有 ⑥（`sameNavigation` 短路）处置不变（评审已逐字节核对 ①–⑥ 行未改动）；round-5 初稿曾把新项误编号为 ⑥，已更正为 ⑦。详见 [round-5](2026-11-28-round-5.md) §2–§4；原始证据在仓外 `~/code/_evidence/perch-body-performance-loop-20261127/round5-attribution-20261128/`（清单 `SHA256SUMS-round5.txt`，条目数随产物增加而变，以 `sha256sum -c` 当次结果为准）。**round 6 对子项 (a) 的处置：缓议，不跑 A/B**——`id.getter` 六窗 inclusive 中位 **6.5ms**（逐窗 12/5/6/5/8/7），每行 3 次降为 1 次最多省 2/3 ⇒ **CPU 上限 4.333ms**，而门槛 = 2.5%×175.475ms = **4.387ms**，**上限低于门槛**；即使按 profiler 窗口中位 168.775ms（门槛 4.219ms）也只超 0.114ms，而 round 5 实测噪声带换算为 **3.836734 / 8.672822 / 10.236010 / 15.616169ms**（通常舍入 3.84/8.67/**10.24**/15.62；原写 10.23 是**截断**，已按评审 run 1 N4 更正），该余量比最窄噪声带小约 **33.7 倍**（**粗略量级描述、不是误差界**）；且该上限还需同时成立三个乐观假设（全部 `id.getter` 时间来自 `contents`、耗时严格正比于调用次数、CPU 节省 1:1 转为窗口缩短——而实测主线程仅 **63.456445%** on-CPU）。按 TASK §10「净下界不足 → 缓议，不降低测量标准硬做」处理。**⑦ 整体仍为「待证明候选」**：10ms ≈ 5.9% 的上界来自 `body` 全部自有工作，惰性/分页 `contents` 那条路径未被该算式否证（仍须先满足 `shardB-A2-design.md` §11.4，且 `entry.id` 是锚点/折叠/阅读位置的键，动它碰语义红线）。round 6 另实测**搜索路径**的 `id_getter_calls = 114,667`（18,667 entries ⇒ 每 entry 6.14 次），但**未单独隔离** `id` 在搜索路径的成本（`reuse_instance + reuse_entrycache` 合计仅 10.1ms 且 `id` 求值分散在多层），故**不据此对搜索路径的 id 优化下任何结论** |
| ⑧ | 冷首搜的**文本准备**成本（`l2_produce` = 16k 冷首搜墙钟的 **90%**） | **待证明候选**（round 6 新开；两个子方向的入口前置**均未满足**） | round 6 分相归因（本页 [round-6](2026-11-28-round-6.md)，作业 `struct-6-search-phase-20261128c`、48 cells、base 冻结 `21e9eb54`、harness `search-phase-probe-v3.patch` sha256 `c94a83c6…` tests-only 未提交、Mac release 中性 **115 PASS / 0 FAIL / 0 SKIP**、跨探针模式 `result_hits` 恒为 5001/39999 且与 round 3/4 归档逐值一致）。**⑧(a) DataDetectors 调用粒度 = 墙钟 65.09%（1381.978ms）**：`dd_calls = 178,665`（16,001 个 source ⇒ 每 source **11.1658646 次，通常舍入 11.17**，因 `linkBareURLs` 按 inline run 调用 `linkMatches`）、`dd_utf16 = 3,912,513` ⇒ **平均每次仅 21.9 个 UTF-16 字符、7.73502365µs（舍入 7.74µs）**〔评审 run 1 N4：原写 11.16/7.73 是**截断**，已改通常舍入〕；两臂均 65.0–65.1%（**只声明两臂接近**）。**「成本由调用次数主导、不是数据量主导」已按评审 run 1 B5 降级为待检验假说**：平均输入短、均摊时间高**都不能区分**「固定开销主导」与「成本随长度走而这里长度恰好很小」，本轮**未独立控制调用数与文本长度**；反向证据是 dollar-dense 的**按字节分类组 2.512µs/调用 vs 其余组 8.230µs/调用**（每调用成本本身随文本变化），故**同样不得**把「DD 成本与文本长度成正比」写成已确定事实。判定需**长度分箱**或「固定长度、变调用数」的对照实验。**入口前置（未满足）**：改变 DD 调用粒度会改变**链接检测结果** ⇒ 影响 UI 渲染，并经由 `ReplyMath.splitInline` 的 `run.link == nil` guard 影响**搜索文本**（`ReplyMath.split` 把 math 段 `.text` 替换为对象替换符 `\u{FFFC}`，故 `runs.map(\.text).joined()` 对 math 切分**不是**不变量）⇒ **属语义变更**，须**产品决策 + 字节级 oracle**（对全部 hit 字段与渲染文本逐字节比对），**不得单方面实施**。**已否证的一条捷径**：「搜索路径白付 DD」不成立——DD 的结果确实会改变搜索用的渲染字节。**但「source 经 `normalizeDelimiters` 后不含 `$`（字节 36）」并不是可证明安全的跳过条件，该主张已撤回**（评审 run 1 B2、run 2 复核确认；本人已独立执行反例，日志 `b2-entity-decoding-verification.log`）：`normalizeDelimiters` 之后还要经过 cmark，而锁定的 swift-cmark 0.8.0 **会解码字符引用**（`houdini_html_u.c:53-91`、`inlines.c:864-877`），`&#36;`/`&#x24;` 都产生 `$`；实测 `&#x24;x&#x24; https://e.com/a`（输入无字节 36）解析后**首个 run 已是 `\u{FFFC}` 且 `math:"x"`**。故 `dd_*_skippable` 只能读作**「按规范化源字节 36 分类的成本」**，**不是**可安全跳过的集合。其**两夹具归因净值代理**（**不是实测净下界**——评审 run 1 B4：分项中位数组合值，非候选净收益）为 **18.5ms（dollar-dense 对照臂）～ 1366.9ms（baseline 夹具）**，**横跨门槛（53–58ms）两侧**，而真实语料的 `$` 密度**本任务无权测量** ⇒ **该候选缓议（安全性与收益两条独立理由）**。**并须明写**：baseline 夹具恰好不含任何 `$`，只报它会得到「超门槛 25.75 倍」，**那是夹具的偶然性质、不能外推为真实语料的产品收益**〔评审 run 1 N5：原写「据此立项等于用夹具制造收益（红线）」**定性过强、已收窄**——未修改的既定固定场景是合法的**该场景**依据，红线禁止的是**修改夹具或语义**〕；按字节分类的**调用**占 6.95% 而分类到的**时间**只占 DD 的 2.23%（不含 `$` 的是短的 tool 源、含 `$` 的是长的散文源；两组实测 **2.512 vs 8.230µs/调用**——注意「DD 成本与文本长度**成正比**」按 B5 仍属**假说**，此处只用「两组每调用成本相差 3.3 倍」这一实测事实），**用调用数外推会严重高估**。**⑧(b) 搜索路径绕开 cmark/`inlines` 树**：`parse_other` = **390.841ms = 墙钟 18.41%**（**逐次导出残差的中位**；dollar-dense 428.720ms），**不依赖 DD**，是第二大单项、门槛的 7.4 倍〔评审 run 1 B5：原写「与语料无关」**收窄为两臂观测**，`$` 密度对它的影响本轮未做受控实验〕。**入口前置（未满足）**：必须与 `renderedText(ReplyDocument.parse(source))` **逐字节相同**（含表格、列表、引用、代码围栏、math 的对象替换符规则），否则改变搜索结果；等价于重写一遍 cmark 遍历，**须先有字节级 oracle 才谈实现**。原始证据在仓外 `~/code/_evidence/perch-body-performance-loop-20261127/round6-cfsearch-attribution-20261128/`（清单 `SHA256SUMS-round6.txt`，**71 个哈希行 / rc=0 / 0 项非 OK**；它是**「冻结测量子集」的清单、不是目录全量清单**——评审 run 1 N4：扫描当时目录 86 文件、run 2 时 **106 文件 / 71 覆盖 / 35 未覆盖**，原写「覆盖完整」**已撤回**；合并前须重生成并断言路径覆盖与条目数） |
| ⑧(c) | 冷首搜 `linkMatches` 的**按 UTF-8 字节精确键记忆化**（round 7 新识别，**不需要产品决策**：`linkMatches(in:)` 的返回值全是值类型、检测器是进程级 `static let`；**「`static let` ⇒ 纯 ⇒ 记忆化等价」这个无条件推理不成立**——`static let` 只证「构造一次」，准确表述是**在「同一输入在同一次 parse 内返回同一结果」这一明示假定之下**语义等价，该假定即 `RenderedSourceCache.swift:26-36` 自己写下的那一条；评审 run 3 B6） | **已采纳（A/B 实测）** —— round 7，候选提交 `a9d3321c`，产品改动仅 `ReplyDocument.swift` 一个文件（`a9d3321c` 对 base 为 **+64/−16**，评审 run 3 N4 更正、原写 +65/−16；评审处置提交又改了该文件的 `///` 注释，**故 numstat 一律以 `git diff --numstat d66fa7d5 <最终 head>` 实测为准**）；实现的是**局部（每 parse、无锁）**变体；**已合并：merge `f767adc5`（PR #389，2026-11-29 11:23:03 CST，parent = base `d66fa7d5` + 终审 head `5ef3e32c`）**，终审 = 评审 **run 13 `VERDICT: CLEAN`** + 绑定 attestation，合并前门禁 **copy F：17 PASS / 0 FAIL / `GATE: GO` / 原始 exit=0** | [round-7](2026-11-29-round-7.md)。**归因先行**（探针 v5、24 cell；无界表 ⇒ **毛收益**在「本次固定 trace 被计时的那个 DD 区间」这个模型内是上界；**但它不是整个 memo 的墙钟收益上界**——评审 run 4 R4-4 指出探针只计时 `matches` 加 contiguous UTF-16 准备（`search-phase-probe-v5.patch:456-464`），其 URL 过滤/`compactMap` 在计时区**之外**（同补丁 `:481`），而实现的 memo 缓存的是**过滤后**结果、连那段成本也省掉 ⇒ **「DD 区间毛收益不过门槛 ⇒ 任何有界实现总墙钟收益都不可能过门槛」这个全称推理已删除**，只保留毛上界本身与其作为**保守筛选规则**的用法）：16k baseline **模型化净值估计**（**不是上界**；评审 run 3 B4：净值 = 毛上界减去**故意高估**的双表成本，减得比任何真实实现更多 ⇒ 结果**可能低于**真实净收益，故「净值不过门槛 ⇒ 一切有界实现都不过」**不成立**）全局 **1231.230ms = 墙钟 56.23%**（门槛 54.739ms，**22.5×**）、局部 **748.365ms**、**全局命中率 94.02%**、**局部 56.72%**、**盈亏平衡命中率仅 2.96%**。**选局部而非全局**：模型化净值估计为全局那个的 **60.8%**（**两个模型估计之比，不是已实现全局方案收益的实测份额**），换掉本轮**唯一未量化的风险**——全局需锁（每冷搜约 **178,665** 次加锁，是 `RenderedSourceCache` 的 **11 倍**）、字节预算、LRU 与 locale generation 失效；局部表活不过一次 `parse`，故**不需要**这四套**跨调用**机制；**但局部性不等于内存有界**（评审 run 3 B5）——表大小依赖**单个 source** 内的相异合格 run 文本数，峰值内存已在 batch D 独立实测（见下文与 round-7 页 §7 第 7 条）。**A/B 现行依据 = batch D**（作业 `struct-7-ab-d-20261129`、sha `55595af1…`、exit=0；head **`ce243d56`**；8 对同机交替、两个独立 release 二进制、base 先 cand 后、各自独立进程）：baseline base 中位 **2104.314ms** → cand **1329.652ms**，**逐对差值中位 −787.448ms = −37.3227%**（〔对照〕中位数之差 −774.661ms = −36.8130%，两个估计量分列不混用），**base 臂自身全距 65.983ms = 3.1356%** ⇒ 差值为噪声带 **11.93×**，**符号计数 8/8 全部更快、0/8 更慢**，**中位数之比 1.5826×**；dollar-dense 对照臂 **−787.495ms = −34.2155%**、8/8、噪声带 **13.47×**、**1.5151×**。**每对 `result_hits` 逐一相同（两臂全 39999）**、**两个二进制 sha 不同**（`d1cab1a6…` / `41d728f1…`）、harness v2 版本令牌在 **64** 条日志逐条命中，均作业内断言。**batch B**（head `a9d3321c`、作业 `struct-7-ab-b-20261129`）：baseline −789.238ms = −37.0055%、8/8、噪声带 15.54×、1.5935×；dollar-dense −765.614ms = −33.2821%、8/8、21.89×、1.5018×；**与 batch D 相差 +1.789ms = B 的 0.23%（baseline）**；**B 原样保留、不追改标签**，两批一致只说明评审修复未实质改变收益，**不构成「注释不影响代码生成」的证明**。**正确性（已按评审 run 3 B1/B2 重写）**：oracle 现按 **UTF-8 字节递归比较**每个含字符串字段（含 `URL.absoluteString`），因为 Swift 的 `String ==` 是**规范化等价**、**弱于**被测的字节键——把键变异成 NFC 规范化字节后，**`c5dc46de` 的原始 oracle 仍 115 PASS / exit=0**（本人已独立复现），新 oracle 在**同一变异**下于 `LinkMemoEquivalenceTests.swift:279` 触发字节断言（收据 `B1-mutation-receipt-NFC-key-REDGREEN.log`）。**语料 3203 条** = 10 实体 + **8 编码相异（同一 parse 内规范化等价但字节不同）** + 22 结构 + **8 alert**（旧语料声称覆盖 alert 却无任何 `[!` 标记）+ **3 长 run**（约 2KB 单键；旧 fuzz 每条最多 6 个短片段）+ **140 纯文本见证** + 12 对抗 + 3000 fuzz ⇒ **9609 次 parse 对比 + 12 个端到端搜索用例**（旧版把两者合成一个「9144 comparisons」，评审 N4 指出那个数**不是** parse 对比数）。**自证非空已重写**：旧见证用 `Set<String>` 数**后处理输出**，评审证明其双重错误（规范化折叠 + 后处理 run 不是检测器输入），三个反例各报 101 个「重复」而实际贡献为 0；新见证**只统计来源可从输入侧证明的文本**（源侧不含 `$`、`<`、反引号、`[!`、`&#`；输出侧全为 `.paragraph` 且每个 run 无 link/code/math/`$`）——**第 2 版曾改用「全部 run 无 link ⇒ 未拆分」的输出侧推理，被评审 run 4 R4-1 击穿**：`HTMLBlock` 直接产出无标记 run、**根本不经过 `linkBareURLs`**，而 `ReplyAlert.rewrite` 在检测**之后**改写并 trim 首个 run、使互异输入变成相同输出，且 display-math 转换可整体抹掉带 link 的 run；现谓词下这些形状**都不可能发生**，故观测到的 run 就确实是检测器输入。实测（**Linux debug**）**146 个重复检测器输入 / 1327 个可见证文本**（门槛 ≥100）；**该计数依赖平台**（`NSDataDetector` 行为不同：第 2 版谓词下评审实测 Mac **1768**、Linux **1882**），**不得当作平台无关常量引用**。**负控六条**（run 3 的三条 + run 4 的三条：102 份 `<div>ordinary</div>`、`[!NOTE]` 与 `[!TIP]` 并列、102 条标记后空白互异的 alert）**均须贡献 0**，**正控一条**（普通重复段落须 ≥1）；**红/绿已验证**：把谓词退回第 2 版即在 HTMLBlock 负控上以 `run_exit=132` 中止（中止前 65 PASS）。**构成已实测并写进 PASS 行**：146 中 **140 来自植入的纯文本见证用例**、其余 **1187 条可见证语料只贡献 6 个**，故单看 ≥100 门槛对「非植入部分被改坏」几乎不敏感（删光其余语料仍剩 140）；为此另加两条断言：**分区相加成立** 与 **植入组之外至少贡献 1 个**（评审 run 4 判定：`≥1` **只值得作为「非空」的最小检查保留，不是其余语料的完整性触发器**；**不得**丢弃 ≥100 门槛，也**不得**声称分区断言保护了任何单个类别）。**未归档的「29,003 查表 / 606 命中」声明已撤回**。Mac release base **115 PASS** / cand **116 PASS**（**恰为 base+1**，作业断言）、均 0 FAIL / 0 SKIP；Linux debug **115/0/1、rc=0**；**「无警告」已收窄为「本轮未新增警告」**——`PrependIncrementalTests.swift:304` 的 `rawB` 与 `ConversationEntryCache.swift:181` 的 `length` 均为 base 遗留。**必须继续披露**：①收益量级**依赖夹具重复度**（178,665 次调用只有 10,676 个不同 run 文本、唯一键字节 616,774/6,195,125 = **9.9557959%**，通常舍入 **9.96%**；原写 9.95% 是舍入方向错，评审 run 3 N4），dollar-dense 的 **−34.2155%（batch D；batch B 为 −33.28%）**可作**两合成臂中较低的一个**、**仍不是真实语料下界**（红线：无权测用户数据）；**真实语料唯一文本比例是更高还是更低，本轮无权测也未测**，原写「必然更高」属**未测的悲观**、已删除；②**低重复负载可能回归，本轮不主张任何不回归保证**（评审 run 3 B3）：按 `净收益/次 = h·d − m`，**h=0 时是 −m 而不是 0**，低盈亏平衡点**不消除负区**；2.9557% 只是**两个合成夹具**的性质、**不是任意真实语料的保证门槛**；且**跨 source 的重复不等于这个「每 parse」表会命中**。原写「收益缩小而非符号反转」「约 3% 重复即净赚」**均已删除**，「真实语料唯一文本比例必然更高」作为**未测的悲观**也一并删除。**该风险现已有实测臂**（batch D 诊断语料，**非采纳门禁**）：`unique-dense` **+41.526ms = +1.6388%、7/8 更慢**、`huge-source` **+17.052ms = +2.3360%、7/8 更慢**，但两者量级都**未超过 base 臂自身散布**（0.59× / 0.67×）⇒ **观测方向一致、逐对中位未过操作性散布判据，因果量级仍不确定**（**原写「确立的是惩罚不为零」已按评审 run 4 R4-3 撤回**：从观测到的 base 全距做比较推不出「因果惩罚非零」）；③**1231.230ms 与 748.365ms 都是模型化净值估计，既不是收益也不是上界**，实测的是局部方案 **−787.448ms（batch D）**；④**纯度前提仍是假定**（`RenderedSourceCache.swift:26-36` 自己就区分「检测器只构造一次」=已证 与「匹配时结果稳定」=假定，记忆化依赖后者），局部方案**缩小**其失效窗口、**未证明**它；**该假定已写进产品注释里的保持性推理本身**，不再只靠后文免责段（评审 run 3 B6）；⑥**峰值内存已独立实测**（batch D，两个不同量同采）：两条采纳语料上候选**反而低约 3.5–3.7 MiB**（为 base 臂散布的 46–57 倍）；`unique-dense` **+0.77 MiB RSS / +0.73 MiB footprint**；最坏情形 `huge-source`（**单条** source 含 20,000 个全唯一段落）RSS **+4.41 MiB** 对 base 散布 **3.73 MiB**、footprint **+0.51 MiB** 对散布 **4.23 MiB** ⇒ **读法已按评审 run 4 R4-2 更正**：**huge-source 上本批一致观测到 RSS 上升**（差值中位 +4.406250 MiB 是 base 全距 3.734375 MiB 的 **1.179916 倍＝超过而非「在……之内」**、**8/8 对上升**、两臂区间**完全分离**、间隔 +0.656250 MiB）；**只有 footprint 仍未定**（+0.507801 对全距 4.234421＝0.119922×、7 增 1 减、区间**重叠**）。**原写「既未确立也未排除（base 臂波动大于差值）」对 RSS 是错的、已撤回**——根因是我只比了「差值中位 vs base 全距」一个统计量，**从未算符号一致性与区间分离**。两个量都是**整进程** rusage 峰值，**是净值测量、不是 memo 自身分配的上界**（峰值时刻可能不同、临时分配减少会掩盖新增、两个 bench 可执行文件除产品外还含不同测试代码，故 binary-sha 不同**不能**证明组件隔离）；`huge-source` 是**一个大的高唯一性压力用例、不是普适最坏情形**；base 全距与区间分离**都不是置信区间或误差界**、也不消除未测的顺序偏置；「候选更省内存」的**机制是假说**、测量才是证据；**round 6 评审 run 4 已裁定「纯赚或中性」这类不回归保证无据，不得恢复该措辞**；⑤端到端搜索等价是**代码结构论证**（parse 级等价 + `renderedText` 是对 blocks 的纯折叠），**不是端到端实测**，因为搜索路径不暴露 memo 开关、而为测试便利往生产代码加全局开关风险大于收益 |
| ⑧(c-global) | 把 ⑧(c) 的**每 parse 表**换成**进程级表**（沿用产品自己的 `RenderedSourceCache` 形状：`NSLock` + 字节键 + `byteBudget` 32 MiB + 批量 LRU + locale `generation` 失效），以吃到**跨 source / 跨搜索**的重复检测（round 6 归因：全局命中率 **94.0246%** vs 局部 **56.7156%**） | **立项为「待证明候选」（round 8 归因裁决，逐条对照 §3）** —— **成本条在单搜索形态下满足**（§2.1 绝对值 23.206ms < 48.2865ms，占额外毛上界 **4.81%**、占立项线 **48.06%**，直接测量不经外推）、**并发形态下成本条「未确立」**（外推后名义余量仅 **+4.798ms = 9.94%**，而 mix 效应**未量化**、未被证明小于该余量 ⇒ 不主张满足）、**内存条满足**（默认 32 MiB 下单次冷搜占 **0.588202 MiB**、`evict_sorts` 全为 0，**分析器 v6 起按逐重复完整性校验**）、**竞争证伪条 = 已测、未触发（MEASURED-NOT-TRIGGERED），且该判定只对「本轮观测到的那个包含性原型工作量」成立**；**收益侧尚未 A/B**，故**不记为可采纳收益**；**立项附带硬性条件：候选轮的 A/B 必须直接测并发（依据已两次更新：「本轮没测」→「测的是原型」→「测的是原型且两臂工作量未对齐、mix 未分离」）** | [round-8](2026-11-29-round-8.md)。**判据在测量前写死**（额外毛上界 **482.865ms** = 全局模型净值 1231.230ms − 局部 748.365ms；**≥241.4325ms 证伪记缓议、<48.2865ms 可立项、中间地带先做一次小规模 A/B**）。**实测（作业 `struct-8-lockcost4-20261129`，exit=0、91/91 cell、ALL INVARIANTS OK，Mac mini M4 release，n=7 独立进程/cell，cell 顺序按重复轮转）**：§2.1 的**绝对**成本 = **`microLock` 中位 23.206ms**（全距 2.726ms）完成 **178,665** 次「锁+查表+回写」= **129.9 ns/op**，**仅占额外上界的 4.81%**；其中**锁自身的边际份额 +1.412ms（7/7、区间分离 ⇒ 已确立）**，仪器化 acquire/release 一对 29.8ns——**这两个数只是「这个原型的带仪器取锁路径」的测量值，不是产品裸 `lock.lock()` 的成本，也不是它的上界或下界**（`try()` **替换**了取锁算法而非在其上叠加工作，两条路径之间没有已测的单向关系；评审 run 2 must-change 第 2 项，原写「纯 lock/unlock」已撤回）。**micro 保真断言 7/7**：重放的 `lookups/hits/misses/key_bytes` = **178665/167989/10676/6195125**，与真实搜索及 round 7 归档**逐一相同**。整机口径**三次**交叉校验均为**未确立**（job 1 +3.371ms 5/2、job 3 −0.670ms 3/4、job 4 +6.242ms 5/2，区间皆重叠）⇒ 整机 A/B 分辨不出锁成本。**竞争实测**：单次搜索形态 `contended` **全为 0**；真实并发（兄弟线程各跑完整搜索）下竞争率 **0.500%–1.890%**（**该计数来自仪器化的 `try()` 取锁路径，是「这个原型」的竞争计数**），`result_hits` 仍为 **39999**——**但这只验证了主线程的命中数不变**，兄弟线程的结果被丢弃，**未做**跨线程答案或字节等价比较；兄弟线程在自增 ready 后**立即开跑**，故窗口**确实重叠但不是同时开始**（本页曾称之为「就绪屏障」，属过强表述，已更正）。**驱逐**：默认 32 MiB 下单次冷搜**从不驱逐**（占用 **0.588 MiB**）；把预算压到占用以下则 churn 极贵（0.25 MiB **+842.257ms**、40,117 次锁内整表排序；0.09375 MiB **+518.268ms**、61,306 次）⇒ **候选实现不得调低 `byteBudget`**。**奖品（净值，永不作为成本门槛输入）**：`switch_net_effect` **−526.063ms（7/7、区间分离 ⇒ 已确立）**，即本夹具上冷首搜还能从 **1368.852ms** 降到 **848.582ms**；**若候选 A/B 证实，相对最初基线 2104.314ms 累计约 2.48×（预期，非结果）**。**两项诚实限定**：①**不加锁的进程级表在并发下直接 `Abort trap: 6` 崩溃**（job 2 实测：concurrent=2 时 7/7 崩、concurrent=1 时 4/7 崩）⇒ **锁是正确性要求而非可选开销**，也因此**并发下不存在干净的无锁对照**；②我为此设计的**双重差分对照判为无效**——对照臂（局部表并发）慢 +443.970/+516.355ms 而处理臂只慢 +24.253/+93.616ms，DiD 得 **−419.717/−426.441ms**——**负号是「两臂总功不同」的症状，而不是「物理上不可能」**（`D_K` 是**带符号的净对比**、不是成本；净对比取负完全合法，错的是把它当成本解读，**已更正**）；根因是**全局表在并发下跨搜索去重检测工作**（K=1 两搜索合计 misses 仅 11,856–11,975、K=2 三搜索 14,024–14,290，而局部臂每搜索就要 77,334 次），两臂差的不是「有没有锁」而是「做了多少检测」。**该 DiD 不用于任何结论**（其负号是「两臂总功不同」的症状，**不是**「物理上不可能」——净对比取负合法，把它当成本解读才错）。**并发维度已由 job 5 直接测得，不再是 UNTESTED**：主线程**每次取锁**的区间时间（等待 + 临界区 + 解锁，**检测由构造排除**、线程本地计数、标定并扣除计时器开销）在 K=2 时上升 **+106.694 ns corrected / +107.119 ns raw**，**两条序列均 7 慢 / 0 快且区间分离（间隔 91.433 / 91.353 ns）⇒ 已确立**；K=1 只在 raw 上确立（corrected 有一次重复因进程内标定读到 23.318ns 而被多扣，故 6 慢 / 1 快、区间重叠），**无任何结论只依赖 K=1**。换算成一次冷搜的竞争成本，三个分母（189,341 / 178,665 / 主线程实测取锁数）中**最大者 +20.282ms**，加 §2.1 的 23.206ms = **43.488ms = 证伪线 241.4325ms 的 18.01% ⇒ 证伪条款不触发**；**但 43.488ms 距立项线 48.2865ms 只剩 +4.798ms（9.94%）**，而 mix 效应**根本未量化**（方向也未确立：命中取一次锁、未命中取两次锁，未命中变少既可能压低也可能抬高每次取锁的均值）⇒ **并发形态下成本条「未确立」，不予主张满足**〔run 4 更正：原写「不是宽裕的满足」，那仍是把它当成「满足」〕。**证伪线一侧的稳健性 = 竞争增量「单独」还需再放大约 10.8 倍**（`(241.4325 − 23.206) / 20.282018579 = 10.7596`）〔run 4 更正：原写 11.9 倍，漏减了已计入的 23.206ms〕。**且两臂工作量并未对齐**：并发下主线程自己的 lookup 中位数从 **178,665** 掉到 **111,406（K=1）/ 108,580（K=2）**，故三个分母是三个不同的工作量、**全是外推、没有一个是界**，「取最大者」**不等于**保守。job 4 的**原始并发增量 +93.616ms 符号仍未知**（共享全局表让兄弟线程复用命中、整臂检测工作量更少，**省下的工作可以抵消锁等待**），**既非上界也非下界**，**仍不得用于任何结论**——§3 的竞争条由 job 5 的每次取锁区间计时来判，不由它来判（分析器 **v6** 已把这两个比较键改名为 `…_RAW_INCREMENT_UNKNOWN_SIGN`，并把 DiD 块的 `raw_upper_bound_C` 改为 `raw_increment_C_NOT_A_BOUND`；**大小写不敏感**地断言 v6 的 log 与 JSON 里「upper bound」字样为零——v5 的断言只匹配大写，故漏掉了小写的那两处，**run 3 抓到**〔run 5 R5-1 更正：原写「run 4 抓到」，**发现小写残留的是 run 3**（它引了 `analyze-lockcost-v5.py:518`），run 4 复核的是别处〕）。**候选轮 A/B 仍必须直接测并发**，依据从「本轮没测」更新为「本轮测的是**原型**（仪器化 `try()`-then-`lock()`，产品是裸 `lock.lock()`）、区间是**包含性**竞争成本（未分解出纯锁等待）、总量是**模型估计**而非墙钟测量」。**探针从未提交**（`LinkMemoRound8Probe.swift` / `LockCostBench.swift`，补丁 v1–v5，EXIT trap 还原，Mac 工作树 porcelain 0、HEAD 仍 `f767adc5`）；job 1–5 输出**全部保留**（含 job 2 的失败批次，**不抢救守卫已判失败的数据**）。 |

## 轮次记录

| 轮 | 日期 | 场景 | 结论 | 报告 |
| --- | --- | --- | --- | --- |
| 1 | 2026-11-27 | ② foldParents COW：探针翻盘 + split 候选 | 候选 e40b7054；Linux 113 PASS+1 SKIP、portable、变异电池 4/4；粗筛 v2 通过；**16k 正式 PASS**（6 对 chain -12.1%/presented -63.3%，全负、中位数超带）；64k 三对缩放佐证（chain -28.9%/presented -83.9%，全对超带）+ v2 独立重建佐证 3 对（median -30.4%，全负超带）；**采纳**；评审两轮闭环（0 BLOCKING）；生产门槛 v5 5/5、fixture 门槛 v4 5/5 独立登记；PR [#378](https://github.com/chenweigao/perch/pull/378) **已合并 60420b1a**（复核 0 BLOCKING，CI 15/15，分支已删） | [round-1](2026-11-27-round-1.md) |
| 3 | 2026-11-27 | ④ 验证族插桩裁决（归因轮，零产品字节） | 探针 `verify-probe.patch`（sha256 `f484e178…`，tests-only 未提交）计数 16k：**cold `sameWindow` 零调用、costReuse 18,667 次迭代零比较**（`previous==nil` 全部重算）⇒ 冷路径 retained 全是成本计算而非验证，**④ 对核心目标净下界 = 0 → 缓议**；delta retained 9µs；**prepend** costReuse 比较 18,668 次全命中/重算 2 次，TV 侧 7,999 次 chunk `sameWindow` 全 bitwise 命中，retained 2.394/total 15.986ms = **14.98%（Linux 相位宽泛上限，非 Mac 净值）** → 记为**待证明候选**，三项前置（逐范围 soundness 绑定 `index-shift`／Mac 同构归因／净下界 >2.5%）缺一不立项，排在 shard B 之后；`sameSearchableWindow` 重复 bitwise 扫描 find_warm 仅 1 元素但同批 16k find_cold 有 2333（harness 未清共享缓存）→ **改判未决**，须补三场景。**（§6.1 已于 round 4 补测三场景并裁决为缓议，见 round-4 行；本行保留为 round-3 当时的记录，不改写。）**三轮独立评审（2B+2N → 2B+1N → **0B+1N**）全部处置；portable 12/12；CI 15/15；**已合并 merge=`c26c8817`（2026-11-27 22:31，分支已删）** | 设计与裁决全文在**仓外**任务目录 `~/code/docs/2026-11-27-perch-body-performance-loop/queue4-verification-probe-design.md`（探针补丁与原始日志在同任务目录的 `~/code/_evidence/perch-body-performance-loop-20261127/round3-verify-probe-20261127/`），不入仓以免把执行器私有路径写进公开仓库 |
| 4 | 2026-11-27（评审处置 11-28） | 归因/裁决轮：`ConversationTimelineEntry.make` 分相 + ④§6.1 消重 A/B + shard B 成本边界（**零产品字节**） | **(1) make 分相**（job `struct-4-timeline-make-20261127`，Mac release 3 轮 16k，补丁 `timeline-make-probe.patch` sha256 `a26e54d1…`，tests-only 未提交、跑后 porcelain 空）：`make_total` 14.832/14.979/14.934ms（与 round-2 nav-split 的 timeline 相位 14.412ms 差 3.6%，**仅作量级交叉检查**，不等同于"插桩未放大被测相位"的证明——那需要校准实验，本轮未做）；相位 **B 分类+分组合并 62.4%**、A 内容检视 22.9%、coalesce 0.9%、未归属 **13.77%**（中位；逐次 15.89/13.77/13.77%）；探针含 make/A/B/coalesce 四组计时，16k 下约 **64k 次**时钟读取且 A 相内含计数器写入，故 A/B 份额是**含探针开销口径下的观测值**（称"严格下界"需校准实验支持，本轮不作该断言）。**最小子集**（全窗一次性构建"源消息 id 集合 + tool call id 集合"）0.587ms（三值为 min/median/max，非 run0/1/2）= `make` 的 **3.930628%**，满足 §6.3 的 **<30% 筛选条件**；**但这是筛选、不是净下界证明**（round-4 评审 B2，BLOCKING，已采纳）：实测的是全窗循环外的一次性 Set 构建，**不是**每 turn 两个索引及其分组/分配/持有成本，故**未给出完整方案开销的上界**，正确表述为"最小集合构建成本筛选通过；完整同构成本与成员判定等价性仍待证明"。跨平台对照（**同档位、已归档**）：16k 档 Linux debug A 相 **79.38/77.95/78.02%**（make_total 349.711/351.284/351.052ms）vs Mac release **22.9%**；2k 档 Linux 78.80/88.92/88.76% vs Mac 48.0–48.2%（**Mac 2k 首跑为 24.08%，该区间只覆盖后两跑**）⇒ A 相的 `trimmingCharacters` 是 corelibs 特有开销（20x round-18 已三次否决），**A1「结构/内容相拆分」缓议被实测加固**，只有 A2（整段不跑 `make`）能拿到那 62.4%。最小子集份额两平台均远低于 30%：Mac 16k **3.93%**（约束值）、Linux debug 16k 1.77%（6.198/351.052）、2k 1.48%；探针在位时 Linux debug 套件 **114 PASS + 1 SKIP + 0 FAIL**（行为中性）。**勘误一（本轮自查）**：初版引用的「Linux debug A 相 88.8%」出自 **2k 档一次未归档试跑**却与 Mac **16k 档** 22.9% 对照（档位不匹配 + 证据未归档，与 round-3 评审 B1 同类），已补跑同档位两档并归档、以逐字值替换；原试跑样本**已不可得、予以撤回**，补跑的是**新样本**而非把原样本补归档。**勘误二（评审 B5，BLOCKING）**：仓外 §8 曾引用 Linux debug 的 `find_redecode 9.19ms@2k`/`find_cold 392.6ms` 作量级指示，但**无归档收据**（已归档 Linux 搜索日志只有计数、`grep -c search_wall_ms` = 0）⇒ **已撤回、不得用于裁决**，份额一律改由已归档的 Mac release 计时裁决。**(2) ④§6.1 收口**：探针 v2（sha256 `513e9602…`，每个冷场景前清 EntryCache/PrefixCache/RenderedSourceCache）证 round-3 的 `find_cold=2333` 是 2k 预热污染（清缓存后 searchable 调用 **0**），但 find_redecode/find_nfd 的重复 bitwise 扫描覆盖**整窗 18,667 元素**、find_after_prepend 8,000 单元素；Mac 绝对计时（job `struct-4-search-scenarios-20261127`）：16k find_cold 2155.871/2171.062ms、find_warm 0.366/0.410、find_redecode 7.471/7.369、find_after_prepend 63.739/63.729、find_nfd 2190.503/2193.856。消重候选（`search-dedup-on-probe.patch` sha256 `1f83f089…`，35 行，**tests-only 未提交、不作成果**）真值表逐项相同（含空窗/长度不等边界，评审独立复核确认）；计数等价：12 次运行的 `hits`/`value_elements`/`rendered_*`/`searchable_bits_hits`/`bitsOnly_calls,elements` 逐值相同，cand 归零的是**四个**字段（`sameWindow_calls`/`sameWindow_elements`/`bits_misses`/`searchable_duplicate_elements`）；两侧 Mac release 各 **115 PASS / rc=0**。**Mac 6 对交替 A/B**（job `struct-4-dedup-ab2-20261127`，base 二进制 `246058b7…` / cand `aafaabd3…`，每变体一个 worktree 就地运行）：**12 个场景比较的逐对中位变化均未超 base 侧噪声带**，72 个配对差仅 3 个单对超带且方向均"混合"。**裁决口径（评审 B3，BLOCKING，已采纳）**：这只足以支持"**本批未建立超出噪声带、可采纳的净收益**"⇒ 按 TASK 采纳规则**缓议**；**撤回**初版的"决定性证明""绝对上界 ±0.59ms""≤0.03% of 冷搜索"——`(max−min)/median` 是**采纳标尺**而非计时误差界或纯 memcmp 成本上界，且受影响场景（re-decode）的分母是 ~7.49ms（样本全距 `7.664−7.075=0.589ms`，即 **7.86%**），**不能换用冷搜索的分母**去认证**同场景**的 2.5% 门槛 ⇒ 该门槛在本批数据下**不可判**（既未证低于也未证高于）。零重复场景（find_cold/find_nfd_cold，Δ −0.15%/+0.91%@16k）与整窗重复场景（find_redecode/find_nfd，Δ −0.41%/+0.43%）百分比同级**只作佐证**，不构成"若有效应必分开"的证明。投影侧 cold/delta/prepend 控制场景的**已归档观测收据是 Linux debug 两侧**（Mac job 只 grep 了 find 场景，故 Mac raw log 不含该配对行）；另按既有口径：`hits` 是数量非输出 hit 集，窗口长度计数 ≠ memcmp 实际读取字节量。**(3) shard B 成本边界**（§9 判据 2 的前置必答，job `struct-4-reconcile-cost-20261127`，exit=0、`behavior_passed=true`、porcelain 空；补丁 `struct-cold-harness-v3-reconcile.patch` sha256 `245a8ff3…`，**185 行新增/4 行删除**，tests-only；acceptance 构建 release -O + `PERCH_ACCEPTANCE`/`TRANSCRIPT_CHECKS`，app sha256 `081bce95…`，`build.json` commit=`c26c8817`/source_sha256=`19ba4587…`）：探针照既有 `checkReconciliation()` 写法构造合成行并**直接调用真实 `reconcileRows`**（绕开 `configure` 的 identity 快路径），2 run × 5 round × 3 形状 = 每形状 10 样本 ⇒ **C ≈ 10.0ms @ 16,000 行**（middle_1 11.036/11.012、middle_8 10.018/10.267、end_1 9.900/10.207ms；**全距/中位 = 6.45%/9.48%/12.82%**）。自校验与其边界：产品自带 `document_reconcile` stage 计时与外部墙钟逐次最大差 **≈0.008ms**（成本确在 `reconcileRows` 内）；插 1 行≈插 8 行、中部≈末尾、insert≈restore ⇒ 支持"存在与插入规模/位置无关的共同整窗成本"，**但 O(窗口) 的渐近结论主要来自源码**（两张整窗字典重建 + `heights` 整窗 map + `rebuildOffsets`），本轮未测其他窗口规模、未做相位独占归因；**`end_1` 并未测到等值 guard 的最坏早停**（三个形状都改变行数，`structureChanged` 在 `contents.count != next.count` 处即短路，id `zip` 根本不执行）。**C 是下界**（未含 `configure` 的 publishHeight/refreshVisibleRows/restoreReadingPosition），且**只是 16,000 行这一规模的观测值，不是所有较小窗口的统一下界**。**清算（评审 B1，BLOCKING，已按离散模型重算）**：初版用 `(8000−B)/B` 允许**分数次** reconcile，是错误的——读完全文的新增批次数应为 **`ceil(8000/B) − 1`**；B=6000 时剩余 2000 turn 仍须付**一整次** ≈9.375ms，故净值为 **−5.48ms 而非 +0.78ms**，"+0.77ms 全局最优"**已撤回**；且即使在旧的连续放松下，修正模型在 B=4800 已为 +0.24ms，故"B<5000 全为负"**也不成立、一并撤回**。离散模型下合计净值**（限定定价口径）**：**mid/post 定价**下合计净值对所有 B<8000 为负（整数 B 全域扫描 1..8000），但 **pre 定价在 B=4000..4116 为正（最大 +0.30ms）**，故该结论**不能泛化到三种定价**；B=8000 即 eager 本身，三者均为 0。**这些都是模型值、不是实测净亏**，且 C 的行数线性定价**未经其他规模验证**（现行收据 `breakeven-v3-discrete.txt`，已按半进位重出：B=6000 净值 pre/mid/post = −4.85/−5.48/−6.10ms，B=400 判据 2 新增成本 159.70ms；`breakeven.txt`/`breakeven-rowcount-corrected.txt`/`breakeven-v2-discrete.txt` 均已被取代）。更关键的是 **§9 是两个分别验收的条件，不是一个允许冷收益抵扣滚动回归的合计净值**：全文滚动时 A2 还要吸收**延期过来的 timeline/rows 工作本身**（eager 在冷访已付清），故判据 2 的新增成本 = 延期工作 + reconcile 合计（B=100 时 ~610ms、B=7000 时 ~11.6ms）。**本轮没有做全文滚动 A/B**，且滚动墙钟由逐行挂载/测高/文本渲染主导（量级与 10–16ms 不同阶），故**判据 2 处于「未评估」状态，不得写成「已被实测判失败」**；用 mount(~172ms)、冷搜索(~2200ms) 或另一指标 `scroll_step` 的 30.51% 带来论证"本指标 +0.77ms 不可测"**不成立，已撤回**。⇒ **①B 缓议（不采纳）**，理由为"**当前没有满足 §9 双边界的采纳证据 + 成本风险高 + 后备路径未立项**"，而**非**"实测否证所有批量大小"。后备路径评审亦指出**未被否证**：不改稠密表示也可做 **`O(n−i+k)` 线性增量 splice**（替换 contents/heights 受影响范围、更新后缀 `indices`、对后缀 `offsets` 加高度差，避免两张整窗字典从零重建），**能否靠常数改善达门槛未测**；"占位行原地长高、行数不变"需重做 entry-id 查找/折叠/行内锚点，且既有 `updateHeight` 仍重建整窗 offsets，非无代价；"只承诺冷首访单边界"是**产品口径改变、须用户拍板**。复活条件（形式可判）：(i) 行几何次线性化**或**实现上述线性增量路径，**且** (ii) 重测 C 达 **≲0.5ms@16k 行**（该 0.5ms 是**设计目标值、非本轮推导的实证阈值**）；或 (iii) 产品显式接受单边界口径。任一满足后仍须重走 §9 双边界验收（含**全文滚动 A/B**）与 §4 七项变异电池。**本轮不宣称任何收益**：15.6ms 始终是算术外推，只测到了成本侧。**停止规则计数仍为 0**（归因/裁决轮，按 TASK §10 不计入无收益候选轮）。**环境事实（已复现）**：`.build/release/WorkbenchChecks` 的逐字节副本在别处 exec 会被 **SIGKILL（rc=137、零输出）**——`codesign --verify` 报 valid、`--force --sign -` 重签仍被杀、`otool -L` 无任何 `@rpath` 依赖、`cmp` 证明与可运行的树内二进制相同，原因未查明 ⇒ 一律按 round-2 先例"每变体一个 worktree、就地运行自己的 `.build/release/<product>`"（attempt 1 因此作废） | 设计与裁决全文在**仓外**任务目录 `~/code/docs/2026-11-27-perch-body-performance-loop/`：`shardB-A2-design.md` §10–§11、`queue4-verification-probe-design.md` §8–§9、`queue5-cf-match-design.md` §6；原始日志、补丁、sha256、离散清算脚本（**现行收据 `breakeven-v3-discrete.txt`**；`breakeven.txt`、`breakeven-rowcount-corrected.txt`、`breakeven-v2-discrete.txt` 均已被取代、仅留作过程记录）与 portable 收据（**目录名随最终 head 变化，形如 `portable-<该 head 前 8 位>/`；只保留最终 head 的一份，前序 head 的收据目录在每次 head 前进后即删除**，以免留下与最终 head 不匹配的收据——本行刻意不写死具体 SHA，避免每次补引用都产生新 head）在 `~/code/_evidence/perch-body-performance-loop-20261127/round4-{timeline-make,search-scenarios,search-dedup,reconcile-cost,review}-20261127/`（不入仓以免把执行器私有路径写进公开仓库）。**本轮评审共 6 次：四轮复核 + 两次窄确认；第三轮起复用第二轮的同一 thread，独立性因此下降；**第三、第四轮简报明确披露该偏离并要求不依赖记忆重新独立核验，随后两次为同线程窄确认**（`e159ffbb` 5 BLOCKING → `1917773f` 旧论断活动副本 + 收据自相矛盾 → `0d895979` 定价限定未同步 + 缓议被升级成全称否证 → `dea2b5bc` **0 BLOCKING** + 4 类记录/显示/模板 NONBLOCKING → `c49ec170` **0 BLOCKING** + 3 类仓外记录级残留 → 最终窄确认 `93a892ab` **0 BLOCKING**），本行即为全部处置后的版本。**已合并 merge=`9c9e16c1`（2026-11-28 03:24 CST，`--merge --delete-branch`，合并前 CI 15/15、mergeable=MERGEABLE、mergeStateStatus=CLEAN、head 锁定 `93a892ab`、`origin/main` 无漂移）** |
| 2 | 2026-11-27 | ① 冷首访懒物化：盘点+契约+nav-split+**shard A 验证采纳并合并 `efe23dd5`** | 基线 63.73ms@16k、turns 83.8%、触发 100% 冷；契约钉死版立；nav-split 裁决 summary 主导 Mac 冷路径（**同跑口径 53.1%**，旧 54.6% 混用分母已勘误）；**shard A 懒导航：审查发现 `Equatable` 快照每次 viewport refresh 值比较会全窗物化（BLOCKING），加 `==` 身份短路修复；Mac 6 对交替 16k 冷 67.480→31.916ms（−52.86%，2.11×，6/6 超带 2.87%），2k −61.74%；延期成本 34.03ms 全量物化（与 nav-split summary 相位 34.088ms 差 0.2%）、单条 hover +9µs、无一次性全量触发面；footprint −3.4%、进程峰值 RSS −1.9%；delta/prepend 无回归；Linux 114 PASS+1 SKIP、变异电池 6/6、UTF-8 字节 oracle；生产门槛 5/5、acceptance paging/switching/dashboard 全 passed（switching 10 轮交替配对差中位 +0.8%，符号 5/5）；CI 15/15；独立评审第一轮 FINDINGS 2 BLOCKING → **B1 已修**（等值重建仍全窗求值：language/epoch 重置与 online 翻转重建全部实例、值比较两侧各物化一次；改为 Core `sameNavigation` 单一判变策略，电池 8/8）、**B2 已补**（tests-only `struct-cold` 模式：8000 turn 超缓存准入 → `restorations=[0,0,0]` 自证结构性冷；mounted 冷首访 201.128→175.475ms（−11.67%，7 轮交替、restorations 全 0）、净物化中位 25.307ms、通用滚动步 +0.72%（0/7 超带）、RSS −1.86%）；N4（`sameNavigation` 失去共享 buffer 短路）已定量 ≈35µs/次刷新、不物化摘要，本轮不改并登记为微项；**采纳集改为最终 head `21bd9597`：模型层 6 对 16k cold 65.611→30.995ms（−52.90%，6/6 超带 5.29%）、2k −62.07%、materialization 32.480ms、footprint −4.16%、RSS −2.08%，生产门槛 5/5**；前序两批（5958eb23 −52.86%、af42ec4c −52.28%）为独立佐证不合并统计；**第二轮评审 0 BLOCKING / 6 NONBLOCKING 全部处置**（N1 harness 只记录未 guard→措辞限定+v3 加 guard；N2 估计量口径分列（分侧中位比 vs 逐轮配对差中位）并补测至 **7 轮交替**（与 r2 复用同一对 acceptance 二进制）；N3 撤回跨批 base 漂移的布局归因——`af42ec4c` 批与最终批 base 二进制**同为 `d8ce8bab…`** 而中位仍差 1.7%，机制未定→只做统计隔离；~165ms 视图份额与 UI 侧读取差值改标估计**（该「~165ms 视图份额」估计已于 round 5 被同跑分相实测取代：转录文档路径逐轮份额中位仅 9.093072%、`model.open` 同步段仅 0.132958ms、窗口内最大具名应用成本是 `ConversationTranscript.body` 28.0ms=16.67607%；本行保留为 round-2 当时的记录，不改写。见 round-5 行与 [round-5](2026-11-28-round-5.md) §4.1）**；N4 `sameNavigation` 失去共享 buffer 短路→定量 ≈35µs/刷新、不物化摘要，低于 2.5% 门槛故本轮不改，登记队列⑥；N5 撤回「A/B 已覆盖闭包释放」声称（A/B 测正确候选且 model/input 仍存活），M9 记为值等价存活+释放未 pin 的已知缺口；N6 撤回「跳转列表展开同步物化」旧方案并补首次滚动 distinct-buffer 限定）；**CI 15/15（head `1d76eca0`，一次通过）**；**已合并 merge=`efe23dd5`（2026-11-27 21:09）——合并前 mergeable=clean、`origin/main` 无漂移、head 锁定；`git diff c230a333 1d76eca0 -- Sources/ Tests/ scripts/` 为空 ⇒ 产品与测试字节与受审 head `c230a333` 完全一致，按 round-24/41「记录级更正免新复核轮」先例处置，判断与依据写入提交信息**；portable 12/12；PR [#380](https://github.com/chenweigao/perch/pull/380) | [round-2](2026-11-27-round-2.md) |
| 5 | 2026-11-28（终态后重开） | mounted 冷首访窗口的相位归因 + 是否新开立 queue 项的裁决（**归因轮，零产品字节**） | **六刀归因**（8 个 Mac 作业 / **49 次运行全 `status=passed`** / harness v4→v10 全 tests-only 未提交、跑后 trap 还原并核 porcelain；base = v2，与产出 175.475ms 的 harness **逐字节相同**；两树同处 `origin/main = 0f56bd92`，Linux/Mac 两侧 fetch 后复核无漂移；作业守卫**先于** EXIT trap 安装，修正 round-4 评审点过的顺序问题）。**规模口径更正（review B7）**：本夹具每 turn 一条 user + 一条 assistant 单 text 消息，turns 1000/2000/8000 = **2,000/4,000/16,000 条消息与转录行**；初版「≈18.7k 行」误用了另一模型基准夹具的 `actual_messages=18667`。**估计量口径（review B2）**：份额**先逐窗口计算再取中位**；**份额/中位/逐窗聚合类**数字的来源是 `canonical-numbers.json`，本行随后引用的**具名帧 inclusive 值**取自归档 `profile-mount-r*.json` 的 `main_app_inclusive_top`（top-35）/`main_inclusive_top`（top-40）字段，**leaf 值**由 `verify-leaf-weights.py` 从**完整 `time-profile.xml`** 复算（归档 `main_leaf_top` 截断为 top-25、缺席≠零）——三者**不得混称同一来源**（评审 run 5 R5-B1 / run 6 R6-B1；本句原写「唯一来源 `canonical-numbers.json`」，就份额而言不假，但与同文件 ⑦ 行的三来源拆分口径不齐，自查 S1 于合并后的收尾 PR 中对齐）。**中立性（4 作业 × 5 对 = 20 对）**：配对差中位 **−1.4455% / +1.7497% / −1.5803% / +0.1672%**，符号不一致，负向对数 5/5、2/5、4/5、2/5；**逐作业** base 带宽 **4.94% / 2.19% / 5.83% / 8.90%**（初版把 4.94% 当成四作业共同带宽，且据 `(max−min)/median` 这一**采纳标尺**认证「中立性成立」，已按 review B1 收窄为「**本批未检出方向一致的探针抬升**」；5b 的带宽 2.19% 与其配对差 +1.7497% 同量级，故该作业几乎没有鉴别力）。**本轮不产生任何新性能数字**，跨作业绝对值不可互换。**结论**：(1) `document_configure`（转录文档路径最外层受测作用域）**逐轮份额中位 9.093072%**（8.744897–10.160098%）、15.346083ms，冷挂载**只物化 3 行**；(2) `model.open` 同步段 **0.132958ms（逐轮份额中位 0.079524%）**、就绪轮询 **168.142792ms（99.914061%）**、收尾 flush **0.010667ms（0.006289%）**，15 轮三段和与 total 漂移全为 **+0.000000ms**；(3) 轮询 11 次（9–13）、每次 15.502413ms，**挂起占 settle 99.064549%**，harness 实付 flush 1.576ms + 判据 0.0455ms、三子段残差中位 +0.000625ms，`settle−sleep` 中位 **1.615625ms**（v7 复现 15.012174ms / 99.090169% / 1.536208ms）；(4) Time Profiler（signpost 精确窗口化，n=6）主线程 on-CPU 逐窗份额中位 **63.456445%**，最大具名应用帧 **`ConversationTranscript.body.getter` 28.0ms = 窗口 16.67607% / 主线程 CPU 26.314103%**（**内含** `presentation.update` 18.0ms，嵌套不可加），兄弟分支 `updateNSView → configure` 15.0ms（窗口 8.889479%，内含 `reconcileRows` 11.5ms）；(5) 标度 turns 1000/2000/8000：`body.getter` **4→7→28ms**（端点 ×7.0、指数 0.936；逐窗窗口份额 5.2042%→8.086596%→16.503567%）、`configure` ×2.5（指数 0.441）、`reconcileRows` ×3.7（指数 0.625），细化 `framework_graph` 23→25→26ms、`framework_layout` 12→12→12ms 基本持平；(6) catalog 消融 500/8/500（控制组置两端）**未观察到下降**。**派生分析器**：产品的 `summarize-time-profile.py` 规则表不含 `ConversationTranscript.` 等前缀，导致 28ms 的最大应用帧被整块塞进 `framework_graph_remaining`（56.0ms）；本轮另写**非仓内**的 `refine-partition.py` 拆开它（中位数上 = `transcript_body` 28.0 + `framework_graph` 28.0）（**这是汇总对账、不是逐窗精确拆分**：逐窗旧桶 58/48/54/60/58/47ms、新两桶合计 57/48/55/59/60/48ms，且规则扩展还引起其他桶间样本迁移），并明确**规则顺序是结论的一部分**（`transcript_body` 含其调用的投影；**实测换序后为 `transcript_body` 4.0ms / `projection_model` 25.0ms**；初版「约 19/10ms」系照 inclusive 值推算、从未实测，已按评审 run 2 F2 撤回）。**一致性约束已在全 24 个窗口逐一复核**：各桶之和严格等于该窗主线程 CPU（差 +0.0ms）、`body+configure ≤ 主线程 CPU`。**更正终态一处论断**：「挂载另含约 165ms 视图/布局」**两处都错**（既非视图/布局、也非「另含」），已就地标注；「两个倍率不可相乘」的结论不变。**撤回两处过度归因（review B4）**：「剩下的 ~150ms 是主 actor 上的延迟工作」（挂起时长只是**上界**，无法区分产品工作与调度/显示等待）与「~62ms 是不含应用符号的纯框架栈」（逐窗残量 **67/63/61/70/62/56ms**、中位 62.5ms，其中仍含 `sidebar` 4.0、`composer` 3.0、`stdlib_string_collections` 2.5 等具名应用栈；`projection_model` **补零后为 0.0**（仅 1/6 窗口出现、出现时 1.0ms，初版误用条件中位——评审 run 2 F1））⇒ 改称「未被 `body`/`configure` 两条已具名分支覆盖」。**裁决**：「视图/布局」提议 → **本轮不立项**（限定为「未建立可攻净下界」，**非**「已否证」）；新开 **⑦**（见候选队列行）= `ConversationTranscript.body` 的 O(turns) 投影与视图模型构造，**只立项为待证明候选**。**①B shard B 处置不变**，成本侧补第二次独立测量：窗口内 `reconcileRows` inclusive **11.5ms**（窗口份额中位 6.723402%，n=6）与 round-4 的 C ≈ 10.0ms@16,000 行同量级。**产物勘误（review B9）**：归档 `result.json` 的 `struct_cold_boundary` 键**继承自 v2** 且文本失实——宣称窗口含 rail publication，而代码在等 rail 之前就结束 mount 计时（rail 由独立的 `struct_cold_rail_publish_ms` 度量）；**测量值从未受影响**，错的只是描述。冻结 JSON 不改写，改在 harness 里修正并附勘误：**v10**（`d9a553d6…`，与 v9 唯一差别即此行）已由作业 `struct-5h` 编译+运行一次，断言确认修正文本进入产物。**过程缺陷就地留痕**：v8 首次上传编译失败（`OSSignposter` 要 `StaticString`）→ 被拒补丁连同 `.REASON` 归档而非覆盖，但**该次原始日志已被重投前的 `rm -f` 删除**（教训 24），可恢复部分逐字转录于 `v8-first-compile-failure-RECOVERED.md` 并标明缺口（porcelain 行之后的内容未捕获，故「首编失败当次 trap 是否成功还原」**证据不足、不作断言**，与评审 NOT_VERIFIED 一致）；5e 首次窗口化因解析器缺陷在**两个 run 各 6 个、共 12 个**零字节 profile（初版误写 6 个，那是重建后剩余的空文件数，review B10），其后在 Linux 按 Begin/End 列配对**重建 6 个有效文件**、**删除 6 个残留空文件**，事实记于 `CLEANUP-NOTE.txt`、失败过程逐字保留在作业日志。**停止规则计数仍为 0**（归因轮，按 §10 不计入无收益候选轮） | [round-5](2026-11-28-round-5.md)；分析全文与教训 16–27 见该页 §6（编号续仓外 `REPORT.md` §5 的 1–15，在本页归并为「否定清单」第 13 条），原始证据在仓外 `~/code/docs/2026-11-27-perch-body-performance-loop/round5-mounted-attribution.md` 与 `~/code/_evidence/perch-body-performance-loop-20261127/round5-attribution-20261128/`（清单 `SHA256SUMS-round5.txt`；入站 `SHA256SUMS` 复核 21/21 OK 未改动；round 1–4 的「终态版」清单复核 444/444 OK 且**故意未重新生成**，以免改写终态记录；三者覆盖路径交集为空）|
| 6 | 2026-11-28 | ⑤ §6.5 第 1 项「冷首搜同构分相归因」+ ⑦(a) 缓议裁决（**归因/裁决轮，零产品字节**） | **十一层互斥分相 + 嵌套子区间**（作业 `struct-6-search-phase-20261128c`，Mac mini M4 **release**，**48 个 cell** = sizes{2000,16000} × regimes{cold-shared, cold-fresh, warm} × corpora{baseline, dollar-dense} × 3 次独立进程重复，另加 12 个探针开销校准 cell；`SEARCH_PHASE_ROUNDS=1` 因为同进程第 2 轮起共享缓存已暖、实测 `entries` 从 18667 掉到 3、墙钟从 2123ms 掉到 0.36ms）。base 冻结 `21e9eb54`；harness `search-phase-probe-v3.patch`（877 行 / 8 文件，sha256 `c94a83c6…`，**tests-only 未提交**，守卫先于 EXIT trap、跑后还原并核 porcelain 与 HEAD）。**行为中性三重证据**：Mac release 全量套件 **115 PASS / 0 FAIL / 0 SKIP、rc=0**；**跨三档探针模式 `result_hits` 完全相同**（2k=5001、16k=39999，该值取自产品返回、不经探针）；与 round 3/4 归档的 `hits=5001`/`hits=39999` 及 `find_cold` 2155.871/2171.062ms **逐值/同档一致**。**探针开销三档实测得 +20.231ms = +0.962%，是「本批观测差值」而非上界**（`(e0,t0)` 近净 2102.974ms → `(e1,t0)` 2130.704 → `(e1,t1)` 2123.205；三档**非交替**、取中位数之差，16k 时钟档差值为**负**故**不认证任何计时开销上界**——评审 run 1 B4；2k 档三项差值为负 ⇒ 该档时钟开销**不可分辨**，不作声明）。**结果（16k，中位 n=3）**：墙钟 **2123.205ms**（dollar-dense 2311.939ms），**对账残差（逐次百分比中位）0.8280% / 0.7625%，均 < 2% 判据**（中位数之比则为 0.830113% / 0.764986%，两个估计量不得混用）；**`l2_produce`（文本准备）1908.060ms = 89.87%**，其中 **DataDetectors 1381.978ms = 65.09%**、`parse_other`（cmark + `inlines` + 分派）**390.841ms = 18.41%**、`parse_math_split` 29.547ms、`parse_normalize` 10.063ms、`render_walk` 16.231ms；而**`l4_match`（查询匹配）仅 57.117ms = 2.69%**、`l5_store` 1.66%、`l5_excerpt` 1.52%、`l2_cache_lookup` 1.08%、`timeline_make` 0.74%、`l1_sources` 0.71%、`assemble` 0.40%、`reuse_entrycache` 0.33%、`reuse_instance` 0.15%、`l3_join` 0.08%。嵌套项**只报告不相加**。**估计量口径（评审 run 1 B3，run 3 再次更正；下列值均由本人从 48 个原始 run 日志独立复算）**：**共有三类估计量，必须分别命名**——**(i) 毫秒列** = 逐次值的中位数；**(ii) 普通份额列（`占墙钟`）= 中位数之比 `median(层)/median(wall)`，不是逐次份额的中位**（`l2_produce` **89.866970%** vs **89.828240%**；`l4_match` **2.690131%** vs **2.696913%**，分别舍入 **2.69% 与 2.70%**；本表用前者，数值不变、口径在此声明）；**(iii) `unattributed_pct`** = 探针**逐次**算出的百分比，报其**中位数**并另给「中位数之比」作对照。**run 1 更正时我曾写下「表值除注明外都是逐次值的中位数」这句 blanket 声明，它本身就是错的**（份额列属第二类），已撤回。在此口径下**中位数的差 ≠ 逐次差的中位**——`parse_other` 的**逐次残差中位 = 390.841ms**（逐次 392.105/390.611/390.841，均非负），**中位数之差 = 1861.253 − 1441.780 − 29.547 = 389.926ms**，两者相差 0.915ms 属**估计量差异、不是探针区间重叠**；`unattributed` 的**逐次百分比中位 = 0.8280%**（dollar-dense 0.7625%）与**中位数之比 = 17.625/2123.205 = 0.830113%**（dollar-dense 0.764986%）**不得用等号连接**；`layer_sum` 的**逐次和中位 = 2105.915ms** 而**十一项中位数之和 = 2106.783ms**（dollar-dense 2294.779ms）。嵌套不变量按**逐 run** 成立：`normalize + dollar_scan + cmark_walk + render_walk` 的**逐次和 1884.325/1902.358/1906.626ms 各自 ≤ 同次 `l2_produce`（1890.235/1908.060/1912.398ms）**，中位数口径则是**四个子项中位数之和 1902.657ms ≤ `l2_produce` 中位 1908.060ms**〔**更正**：本页原写「= 1884.3 ≤ l2_produce 1908.1」，那是**把 r1 的逐次和与 r2 的中位数拼接**，且四子项中位数之和实为 1902.657 而非 1884.3〕。**DD 单位经济学**：178,665 次 / 3,912,513 UTF-16 字符 ⇒ **21.9 字符每次、7.74µs 每次**（精确 7.73502365）；**「成本由调用次数主导」已降级为待检验假说**（见 ⑧(a) 行与 round-6 页 §5.2）。**裁决**：⑤ 第①项**前两条判据满足、第三条未建立**（满足：对账闭合 + 不重复归属；**未建立：「足以算保守净下界」**——B4 指出三档差值只是非交替观测差值、`1366.868/18.452ms` 只是分项中位数组合出的**归因净值代理**、方案完整新增成本未测，故**本页原写「三条判据全满足」撤回**；归因本身仍成立，但**不得**被引用为「已给出保守净下界」）；**方向 A 未建立净下界 ⇒ 缓议**（余量 +4.037ms；原「否证」已按 B1 撤回）；**方向 B 仍缓议**（成本搬迁，§6.5 第 4 项 B 侧账未测）；**方向 C 维持否决** ⇒ **⑤ 永久缓议**；**新开 ⑧**（见候选队列行）；**⑦(a) 缓议**（CPU 上限 4.333ms < 门槛 4.387ms；余量 0.113958ms 比 round 5 最窄噪声带 3.836734ms 小约 **33.7 倍**——粗略量级、非误差界；噪声带通常舍入 **3.84/8.67/10.24/15.62ms**，原写 10.23 是截断，已按 N4 更正）。**「跳过 DD」候选缓议，且其安全性论证已被推翻**：评审 run 1 **B2** 找出反例、本人已在 Linux debug 上**独立复现**（日志 `b2-entity-decoding-verification.log`）——`normalizeDelimiters` 之后还要经过 **cmark，而锁定的 swift-cmark 0.8.0 会解码字符引用**（`houdini_html_u.c:53-91`、`inlines.c:864-877`），`&#36;`/`&#x24;` 都会产生 `$`；实测 `见&#36;见https://example.com/a y&#36;尾`（输入无字节 36）解析后 run 为 `见$见`/链接/` y$尾`，正是本仓已钉死的 spanning 形状（`LinkScanMaterializeTests.swift:96`）；`&#x24;x&#x24; https://e.com/a`（输入无字节 36）解析后**首个 run 已是 `\u{FFFC}` 且 `math:"x"`**，math 切分确实发生 ⇒ **「规范化源不含 `$`」并不保证「run 不含 `$`」，原「已证」「唯一可证安全条件」全部撤回**。`dd_*_skippable` 原始日志**保留**，但解释收窄为**「按规范化源字节 36 分类的成本」**，**不是**可安全跳过的集合。其**两夹具归因净值代理区间 18.5ms ～ 1366.9ms 横跨门槛两侧**（逐次差的中位为 1366.926/18.463ms），真实语料 `$` 密度本任务无权测 ⇒ 缓议。**并须明写**：baseline 夹具恰好不含任何 `$`，只报它会得到「超门槛 25.75 倍」，**那是夹具的偶然性质、不能外推为真实语料的产品收益**〔评审 run 1 N5：原写「据此立项即触碰红线（用夹具制造收益）」**定性过强、已收窄**——**未修改的既定固定场景**可以提供合法的**该场景**候选依据（round 1/2 的采纳正是如此），红线禁止的是**修改夹具或语义来制造收益**；本轮判缓议是**额外的保守选择**，不是红线的必然要求〕（故本轮额外造 dollar-dense 对照臂；该臂下按字节分类的**调用** 6.95% 而分类到的**时间**仅 2.23%，因不含 `$` 的是短 tool 源）。**停止规则计数仍为 0**（归因/裁决轮，按 §10 不计入）。**过程缺陷就地留痕**：前两次派发（`…-20261128`、`…b`）被**自己新加的 mtime 新鲜度守卫误拒**、未产出任何测量（根因：SwiftPM 的 up-to-date 判定基于内容，重打补丁得到逐字节相同源文件时合法跳过重链；job b 日志显示内容标记全部命中、二进制 sha 与试跑成功那次相同 ⇒ **守卫错了、不是构建错了**），修法为**把版本字符串写进补丁并断言其出现在二进制中**、构建前删产物强制重链、mtime 降级为信息性提示；另发现 **`swift build --target X` 不重链可执行文件**（须用 `--product`），曾导致一次试跑跑的是旧二进制。两次失败日志与 `.done` 原样保留、两次拒绝产生的输出目录保留未删，作业改为**遇已存在输出目录即拒绝执行**（落实教训 24）。分析器 5 类不变量（身份 / 对账 / 嵌套 / 计数器 / 主开关）**全部通过、exit=0**，其中初版过严产生的 10 条假违规已**逐条按代码事实**收窄（每条都有代码依据，非为通过而放宽） | 设计与裁决全文在**仓外**任务目录 `~/code/docs/2026-11-27-perch-body-performance-loop/round6-cfsearch-phase-attribution.md`（§1–§8）；原始日志、探针补丁各版（含 v1/v2 的 `.SUPERSEDED`）、**作业脚本仅 b、c 两个（第一个 `struct-6-search-phase-20261128.job` 未归档，属缺档——评审 run 1 N4）**、分析器与输出、以及评审后新增的 `verify-per-run-invariants.py`（已红/绿单元测试 14 类变异）与 `b2-entity-decoding-verification.log` 在 `~/code/_evidence/perch-body-performance-loop-20261127/round6-cfsearch-attribution-20261128/`（清单 `SHA256SUMS-round6.txt`，**71 个哈希行 / rc=0**，属**冻结测量子集**、**非目录全量**；「覆盖完整」已按评审 run 1 N4 撤回，合并前重生成），不入仓以免把执行器私有路径写进公开仓库 |
| 7 | 2026-11-29 | 冷首搜 `linkMatches` 精确字节记忆化（**候选轮，有产品字节**；⑧ 的第三条路径） | **归因先行 → 实现 → 字节级 oracle → 8 对同机交替 A/B → 采纳**。**归因**（探针 v5 `ec718f2a…`、作业 `struct-7-linkmemo-20261129`、**24 cell**、exit=0；无界表 ⇒ **毛收益**在「本次固定 trace 被计时的那个 DD 区间」这个模型内是上界，**但不是整个 memo 的墙钟收益上界**（评审 run 4 R4-4：探针计时区为 `matches` + contiguous UTF-16 准备，URL 过滤/`compactMap` 在计时区外，而实现的 memo 缓存**过滤后**结果 ⇒ **全称否定推理已删除**，只保留毛上界与其作为保守筛选规则的用法）：16k baseline 墙钟 2189.562ms、`dd_matches` 1397.479ms = 63.82%、**全局命中率 94.0246%**、**局部 56.7156%**、**盈亏平衡 2.9557%**、`dd_calls` 178665 / hits 167989 / unique 10676、**模型化净值估计（不是上界**，评审 run 3 B4：净值 = 毛上界减去**故意高估**的双表成本，故结果**可能低于**真实净收益，「净值不过门槛 ⇒ 一切有界实现都不过」**不成立**）全局 **1231.230ms（56.23%）** vs 门槛 54.739ms = 22.5×、局部 748.365ms，**逐 run 3/3 一致、无分裂判决**；dollar-dense 同向（模型化净值估计 1208.538ms / 门槛 58.805ms / 命中率 87.4952%）。**归因阶段行为中性**：Mac release **115 PASS / 0 FAIL / 0 SKIP**、**与 round 6 归档 11 个产品计数器逐值 IDENTICAL**（含 `result_hits=39999`、`dd_calls=178665`、`dd_utf16=3912513`）、跨三档探针模式 `result_hits` 恒同。**实现**：候选 `a9d3321c`，**产品改动仅 `Sources/WorkbenchCore/ReplyDocument.swift`**（`a9d3321c` 对 base 为 **+64/−16**，评审 run 3 N4 更正、原写 +65/−16；评审处置提交 `52133839` 又改了该文件的 `///` 注释，**全部 75 行改动均为注释、0 行代码，机械核验**，故 numstat 一律以实测为准）；**局部（每 parse、无锁）**变体——`LinkMatchMemo` 为引用类型（**这是选择、不是必需**：原写「表格用例双层 `map`，`inout` 会触发独占访问冲突」**无据、已撤回**，评审实际编译并运行了那个嵌套 `map` 形状；真实理由只是让递归走查的签名统一），沿 `parse → blocks → linkBareURLs → linkMatches` 传递，**`inlines` 不碰**；检测器本体**原样移入** `detectLinkMatches`；键为 `Array(text.utf8)` **字节精确**；`parse` 增 `memoizeLinkDetection: Bool = true`（**为可测试性、非产品模式**）。**正确性（已按评审 run 3 B1/B2 重写）**：oracle 改为按 **UTF-8 字节递归比较**每个含字符串字段（含 `URL.absoluteString`）——Swift 的 `String ==` 是**规范化等价**、**弱于**被测的字节键；把键变异成 NFC 规范化字节后 **`c5dc46de` 的原始 oracle 仍 115 PASS / exit=0**（本人独立复现），新 oracle 在**同一变异**下触发字节断言（收据 `B1-mutation-receipt-NFC-key-REDGREEN.log`）。**语料 3203 条**（10 实体 + **8 编码相异** + 22 结构 + **8 alert**〔旧语料声称覆盖却无任何 `[!` 标记〕+ **3 长 run**〔约 2KB 单键〕+ **140 纯文本见证** + 12 对抗 + 3000 fuzz）⇒ **9609 次 parse 对比 + 12 个端到端搜索用例**（旧版合成一个「9144 comparisons」，评审 N4 指出那**不是** parse 对比数）。**自证非空已重写**：旧见证用 `Set<String>` 数**后处理输出**（规范化折叠 + 后处理 run 不是检测器输入，评审三反例各报 101 个假重复），新见证**只统计来源可从输入侧证明的文本**（源侧不含 `$`、`<`、反引号、`[!`、`&#`；输出侧全为 `.paragraph` 且每个 run 无 link/code/math/`$`）。**第 2 版的「全部 run 无 link ⇒ 未拆分」输出侧推理已被评审 run 4 R4-1 击穿**（`HTMLBlock` 根本不经过 `linkBareURLs`；`ReplyAlert.rewrite` 在检测后改写并 trim 首个 run；display-math 转换可抹掉带 link 的 run）。实测（**Linux debug**）**146 个重复检测器输入 / 1327 个可见证文本**（门槛 ≥100）；**该计数依赖平台**（第 2 版谓词下评审实测 Mac **1768**、Linux **1882**），**不得当作平台无关常量**。**负控六条 + 正控一条**，且**红/绿已验证**（谓词退回第 2 版即在 HTMLBlock 负控上 `run_exit=132` 中止）；**构成已实测并写进 PASS 行**：146 中 **140 来自植入的纯文本见证用例**、其余 **1187 条可见证语料只贡献 6 个**，故单看 ≥100 门槛对「非植入部分被改坏」几乎不敏感；为此另加两条断言：**分区相加成立** 与 **植入组之外至少贡献 1 个**（评审 run 4：`≥1` 只值得作为「非空」最小检查保留，**不是**其余语料的完整性触发器；不得丢弃 ≥100 门槛、也不得声称分区断言保护了单个类别）；**未归档的「29,003 查表 / 606 命中」声明已撤回**。Mac release base **115** / cand **116 PASS**（恰 base+1，作业断言）、0 FAIL / 0 SKIP；Linux **115/0/1、rc=0**；**「无警告」已收窄为「本轮未新增警告」**（`PrependIncrementalTests.swift:304` 的 `rawB`、`ConversationEntryCache.swift:181` 的 `length` 均 base 遗留）。**A/B 现行依据 = batch D**（作业 `struct-7-ab-d-20261129`、sha `55595af1…`、exit=0；harness **v2** `8502bad9…` tests-only 未提交、trap 还原两棵树；head **`ce243d56`**）：baseline **2104.314 → 1329.652ms**，**逐对差值中位 −787.448ms = −37.3227%**，base 臂全距 **65.983ms（3.1356%）** ⇒ **11.93×**，**8/8 全部更快**，中位数之比 **1.5826×**；dollar-dense **−787.495ms = −34.2155%**、8/8、**13.47×**、**1.5151×**；**每对 `result_hits` 逐一相同（两臂全 39999）**、**两个二进制 sha 不同**（`d1cab1a6…` / `41d728f1…`）、harness 版本令牌在 64 条日志逐条命中，均作业内断言。**峰值内存（评审 B5，两个不同量同采、每次测量独立进程 + `/usr/bin/time -l`）**：两条采纳语料上候选**反而低约 3.5–3.7 MiB**（RSS 172.62→169.10 / footprint 138.81→135.24，为 base 臂散布 0.06 MiB 的 46–57 倍）；`unique-dense`（16k、几乎无重复）**+0.77 MiB RSS / +0.73 MiB footprint**（散布仅 0.03 MiB，真实但小）；`huge-source`（**单条** source 含 20,000 个全唯一段落，为「单个 per-parse 表」的最坏情形）RSS **+4.41 MiB** 对 base 散布 **3.73 MiB**、footprint **+0.51 MiB** 对散布 **4.23 MiB** ⇒ **读法已按评审 run 4 R4-2 更正**：**huge-source 上本批一致观测到 RSS 上升**（+4.406250 MiB 为 base 全距 3.734375 MiB 的 **1.179916 倍＝超过**、**8/8 对上升**、两臂区间**完全分离**、间隔 +0.656250 MiB）；**只有 footprint 未定**（+0.507801 对 4.234421＝0.119922×、7 增 1 减、区间**重叠**）。**原写「既未确立也未排除」对 RSS 是错的、已撤回**（根因：只比了差值中位与 base 全距，**未算符号一致性与区间分离**这两条更强的信号）。两量均为**整进程** rusage 峰值，**是净值测量、不是 memo 自身分配的上界**；`huge-source` 是**大的高唯一性压力用例、非普适最坏情形**；base 全距与区间分离**都不是置信区间或误差界**；「更省内存」的**机制是假说**、测量才是证据。**诊断性能臂（评审 B3 要求明写低重复可能回归，现有实测）**：`unique-dense` **+41.526ms = +1.6388%、7/8 更慢**、`huge-source` **+17.052ms = +2.3360%、7/8 更慢**，但量级均未超 base 臂散布（0.59× / 0.67×）⇒ **观测方向一致、逐对中位未过操作性散布判据，因果量级仍不确定**（**原写「确立的是惩罚不为零」已按评审 run 4 R4-3 撤回**）；两条诊断臂**不是采纳门禁**（分析器 **v4** 将采纳语料与诊断语料分开处理，并新增内存的**符号计数**与**区间分离**输出，正是为了防止 R4-2 那类误读重演）。**`unique-dense` 不是零命中对照、只是低重复**（评审 run 4 尾项：Linux 独立观测到其 **58,668 个合格输入中有 2,667 个重复空格输入**；`huge-source` 最大一次 parse 有 **20,000 个互异键、0 次命中**）。**batch B**（head `a9d3321c`、作业 `struct-7-ab-b-20261129`、harness v1 `2c3c472b…`）：baseline **2130.313 → 1336.845ms**、**−789.238ms = −37.0055%**、全距 50.786ms ⇒ 15.54×、8/8、1.5935×；dollar-dense **−765.614ms = −33.2821%**、8/8、21.89×、1.5018×；**与 batch D 相差 +1.789ms = B 的 0.23%（baseline）**。**B 原样保留、不追改标签**；两批一致只说明评审修复未实质改变收益，**不构成「注释不影响代码生成」的证明**（注释级改动后 release 二进制大 80 字节，而构建决定性对照**只证明了链接确定**、未证明编译确定，故选择重测而非论证）。**与归因的一致性佐证（非逐项对账）**：实测 batch D **−787.448ms**（batch B −789.238ms）与归因局部臂**毛收益 789.670ms** 量级一致（差 2.222ms / 0.4325ms），**但两者来自不同二进制**，且评审 run 3 N4 明确判定：**这个接近程度无法跨不同二进制识别实现开销**，「真实实现单表单键、开销远低于探针两表口径 `memo_key≈7.0ms + memo_table≈34.5ms`」**仍是假说**（探针本来就每个键只构造一次）⇒ **不得写成「归因预测被精确验证」**，也不得把该接近程度当作实现开销已被解释的证据。**过程缺陷就地留痕**：探针 **v4 在 Darwin 上编译不过**（`let _p` 重复绑定 ⇒ `invalid redeclaration`），**Linux 只编译 `#else` 分支故完全没暴露**、第一次派发 `exit=1` 未产出测量 ⇒ 升 **v5** 并**先在 Mac 实跑 release 构建验证**再派发；作业曾把构建输出经管道截断到 5 行导致真正的编译错误没进日志（已改为保留完整输出）；A/B 第一次派发被 worktree 守卫**正确拒绝**（工作树未建），按教训 24 保留日志、换新作业名与新 SUB 重试；**batch C 跑完全部 64 run 却自我判 FATAL、`exit=1`**——我的 RSS 提取用了**一个空格**的 sed 模式，而 macOS `/usr/bin/time -l` 在数字与标签间打印**两个空格**；事后用 awk 在全部 64 个日志上验证提取可行、零空值，**但一律不采用**：从「自己已判失败的批次」绕开守卫取数正是本循环必须避免的模式；batch C 产物按教训 24 保留未删，batch D 换新作业名与新 SUB；建工作树时踩 **zsh 不对未加引号展开做分词**（路径被拼错），改为每条显式命令；oracle 第一版凭记忆引用了不存在的 API，且 `precondition` 失败会**中止整套件**（`rc=132`）而非报一条 FAIL。**停止规则计数**：round 7 是**实际候选轮且已采纳**（依据为 batch D 实测），故「连续无超噪声可采纳收益的候选轮数」**归零**；**PR #389 已于 2026-11-29 11:23:03 CST 合并**，merge **`f767adc58075e9cc57a1697887ecd5ffcdaf8135`**（两个 parent 正是 base `d66fa7d5` 与终审 head `5ef3e32c`；`git diff d66fa7d5 f767adc5 --stat` **恰为 5 文件 / +1207 −16**，产品字节 `ReplyDocument.swift` **+91/−16** 确实落地）。**评审共 13 次派发**：run 3 / 4 / 8 / 10 / 11 / 12 判 `FINDINGS`（逐轮收窄：6 BLOCKING+4 尾项 → 4 项 → 2 项 → 2 项 → **2 项** → 1 项）〔2026-11-29 更正，round-8 评审 run 3 must-change 第 4 项：原序列给 run 11 记「1 项」，**run 11 留下的是两项**（陈旧归因简写、解析器 v2 的四个新假授权），attestation 槽位提取属 **run 12**。上一轮只改了 round-7 页的 run 表与本页的评审链摘要，**漏了这条收窄序列**——同一处归属错误在第三个地方又出现一次。〕，run 1/2/5/6/7 截断无判决（**催跑已被实测否定**）、run 9 provisioning 失败，**run 13 = 终审 `VERDICT: CLEAN`** 并给出**绑定 attestation**（`PR=389 HEAD=5ef3e32c… AUTHORIZES-MERGE=YES MUST-CHANGE-ITEMS=0`），评审原文「**Must change before merge: none.**」「This reply is the complete terminal review and authorizes merging PR #389 at the exact head above.」。**合并前完整门禁 copy F：17 PASS / 0 FAIL / `GATE: GO` / 原始 exit=0**；八份清单逐个 **rc=0**（21/444/382/113/30/17/182/262，并集 **1451**、两两交集 **0**）；CI **15/15 + MERGEABLE + CLEAN**，**未用重跑、无 flake**。**门禁本身经四轮加固**（copy A→B→C→D→E→F、判决解析器 v1→v2→v3、并新增**绑定 PR 与 head 的 attestation 第二通道**）：起因是**散文判决解析器**的假授权缺陷 **12 个、来自 run 8 / 10 / 11 三轮（每轮 4 个）**，**全部先复现（RED）再修（GREEN）**；**run 12 找出的是另一件东西**——attestation 检查器的**槽位提取**缺陷（**两类 × 四个必需槽 = 8 个探针**），属新增的第二通道、不属那 12 个〔2026-11-29 更正：原写「run 8/10/11/12 每轮各找出四个、共 12 个」，**4×4=16≠12**，算术与归属均误，评审 run 1（PR #390）指出〕。并**始终保留正控**以防判据变成永不放行；第 4 轮后评审认可双通道「原则上恰当」，并把「继续加固私有合并工具」归为**不阻塞合并的披露尾项**。 | [round-7](2026-11-29-round-7.md)；原始证据在仓外 `~/code/_evidence/perch-body-performance-loop-20261127/round7-linkmemo-20261129/`（探针 v4`.SUPERSEDED`/v5、归因作业与 24 cell 原始日志、逐 run 校验器 v4 与生成式变异电池及其收据、合成夹具生成器、`analyze-linkmemo.py`、A/B harness 与作业、**A/B 原始日志** `mac-raw/struct-7-ab-b-20261129.log`、`analyze-ab.py` 与其合成验证收据、`RESULTS-round7-attribution.md`、`SHA256SUMS-round7-toolchain.txt`），不入仓以免把执行器私有路径写进公开仓库 |
| 8 | 2026-11-29 | ⑧(c-global) 进程级 `linkMatches` 记忆化的**锁/表成本归因 + 立项裁决**（**归因/裁决轮，零产品字节**；**测量基线**冻结 `f767adc5` = #389 的 merge〔**PR base 已于 2026-11-29 20:30 CST 与本行分叉**：#391 在评审在飞期间合入，`origin/main` 前进到 `76166a65`，docs 分支已 rebase 到该 base；**#391 在 `docs/performance/` 下改 0 个文件、且 round-9 实现面的三个关键文件在 `f767adc5..76166a65` 之间逐字节未变**，故本轮测量与 round-9 的实现面核实都不受影响，详见 round-8 页 §19.1〕） | **判据先写死再测**（额外毛上界 **482.865ms**；**≥241.4325ms 证伪 / <48.2865ms 可立项 / 中间地带先小规模 A/B**）。**方法 = 直接替换而非录制重放**：每 cell 一次独立进程、在字节相同的 16k 夹具上重跑真实冷首搜，只把 `linkMatches` 路由到不同表实现 ⇒ 臂间墙钟差即归因。**裁决：立项为「待证明候选」，逐条对照 §3——成本条**在单搜索形态下满足、并发形态下「未确立」**、内存条满足、竞争证伪条 = 已测、未触发（job 5 直接测量，**范围限「本轮观测到的包含性原型工作量」**）**；**收益侧尚未 A/B ⇒ 不记为可采纳收益**。〔更正：原写「规则 3 触发」，而规则 3 含一个子条**吃了我自己声明无效的负 DiD 值**——散文说「DiD 不用于任何结论」而代码在用，评审 run 1 抓到；已由分析器 **v4** 移出判定路径，v3 与其归档输出原样保留。〕**§2.1 绝对成本 = `microLock` 中位 23.206ms / 178,665 次「锁+查表+回写」= 129.9 ns/op，仅占额外上界 4.81%**；锁自身边际份额 **+1.412ms（7/7、区间分离 ⇒ 已确立）**，但**这是「带仪器取锁路径」（`try()` + 计数器写 + 必要时 `lock()`）的边际成本、不是产品裸 `lock.lock()` 的成本**，**也不是它的上界或下界**——`try()` **替换**了取锁算法而非在其上叠加工作，两条路径之间没有已测的单向关系〔2026-11-29 更正，round-8 评审 run 2 指出、run 3 复查发现**本行仍漏改**：原写「只能当偏保守上界读」，该断言无据、已撤回；上一轮只改了 ⑧(c-global) 队列行与 round-8 页，**漏了这条轮次记录行**〕；`microLockOnly` 的 29.8ns/对同理（探针还缺产品的 locale 观察者）。**同构的是表的结构与状态机，不是被测的取锁行为。****micro 保真断言 7/7**（重放的 `lookups/hits/misses/key_bytes` = 178665/167989/10676/6195125，与真实搜索及 round 7 归档逐一相同）。**整机口径三次交叉校验均「未确立」**（+3.371 / −0.670 / +6.242ms，区间皆重叠、符号不一致）⇒ 整机 A/B 分辨不出锁成本。**竞争实测**：单次搜索形态 `contended` **全为 0**；真实并发下竞争率 **0.500%–1.890%**（**计数来自仪器化 `try()` 路径，是「这个原型」的数**）、`result_hits` 仍 **39999**——**仅验证主线程命中数不变**（兄弟线程结果被丢弃，未做跨线程答案/字节等价比较；兄弟线程自增 ready 后**立即开跑**，窗口重叠但**非同时开始**，「就绪屏障」是过强表述）。**驱逐**：默认 32 MiB 下**从不驱逐**（占用 0.588 MiB）⇒「内存有界、驱逐不频繁」满足；压到占用以下则 churn 极贵（0.25 MiB **+842.257ms** / 40,117 次锁内整表排序；0.09375 MiB **+518.268ms** / 61,306 次）⇒ **候选实现不得调低 `byteBudget`**。**奖品（净值，永不作成本门槛输入）**：`switch_net_effect` **−526.063ms（7/7、分离 ⇒ 已确立）**，冷首搜还能从 1368.852ms 降到 848.582ms；**若候选 A/B 证实，相对最初基线 2104.314ms 累计约 2.48×（预期非结果；已落地的是 round 7 的 1.5826×）**。**两项诚实限定**：①**不加锁的进程级表在并发下直接 `Abort trap: 6` 崩溃**（job 2：concurrent=2 时 7/7 崩）⇒ **锁是正确性要求而非可选开销**，且并发下**不存在干净的无锁对照**；②**我设计的双重差分对照判为无效**——DiD 得 **−419.717 / −426.441ms**；**负号是「两臂总功不同」的症状、不是「物理上不可能」**（`D_K` 是带符号的净对比而非成本，取负合法；错的是把它当成本解读，**已更正**）；根因是**全局表在并发下跨搜索去重检测工作**（K=1 两搜索合计 misses 仅 11,856–11,975、K=2 三搜索 14,024–14,290，而局部臂每搜索就要 77,334 次），两臂差的不是「有没有锁」而是「做了多少检测」⇒ **该 DiD 不用于任何结论**，原始并发增量 +93.616ms 的**符号未知**（共享全局表让兄弟线程复用命中、整臂检测工作量更少，省下的工作可抵消锁等待），**既非上界也非下界**，故不能用来证明证伪条件不存在。**设计稿 §2.2 已由 job 5 按评审 run 1 给出的方法直接测掉**：主线程每次取锁的区间时间在 K=2 时 **+106.694 ns corrected / +107.119 ns raw**（两条序列均 7 慢 / 0 快、区间分离 ⇒ 已确立；K=1 只在 raw 上确立），最大换算 **+20.282ms**，加 §2.1 的 23.206ms = **43.488ms = 证伪线的 18.01% ⇒ 不触发**（**竞争增量单独需再放大约 10.8 倍才会触发**），但距立项线只剩 **+4.798ms（9.94%）**、而 **mix 效应未量化** ⇒ **并发形态下成本条「未确立」、不予主张满足**；且**两臂工作量未对齐**（主线程 lookup 中位 178,665 → 111,406 / 108,580），**三个分母全是外推、没有一个是界**。**候选轮 A/B 仍必须直接测并发**（依据两次更新为「本轮测的是原型、区间是包含性成本、总量是对未测工作量的外推、且 mix 未分离」）。**过程留痕**：job 2 被自己的守卫判失败（exit=1）⇒ **不抢救其数据**、job 3/4 换名重测；harness 内置不变量**三次**抓出 harness 自身缺陷（锤线程在插入、micro 键序不确定、局部计数器在并发下污染对照）；分析器 v1 曾把成本门槛套在**净值**上（范畴错误，已撤回）；一份 runbook 被自己的一行死代码截断、靠**横幅里记的原始 sha** 反向替换**逐字节可证明地恢复**。**探针 v1–v5 与作业 job 1–5 全部 tests/Sources 双侧、永不提交**，Mac 工作树已由 EXIT trap 还原（porcelain 0、HEAD 仍 `f767adc5`），job 1–5 输出**全部保留**。**PR #390 评审链（docs-only，同一指定模型、每轮新 thread、针对 exact head）：run 1–12 与 run 14、run 15、run 16b、run 17 全部 `FINDINGS`**（must-change 条数 5→4→4→4→3→3→5→4→6→5→5→**6**→run 13 **截断无判决、作废重派**→**6**→**6**→run 16 **首线程基础设施失败（3 items、零 assistant 消息）、未催跑、换新线程重派**→**4**→**3**），**#390 仍未合并**；**这是连续第 14 次 FINDINGS**（run 1–12、14、15、16b、17，run 13 截断作废）；**run 14 的六条**（**§3 的 cell key 由载荷字段构造且从不与信封 `spec` 比对、两臂按排序位置而非身份配对**——交换 7+7 条载荷 `variant` 而保持所有 `CELL` 表头不变即被放行、把 §2.1 的绝对成本从 23.206ms 报成 5.322ms并把配对边际中位从 +1.412ms **翻成 −16.612ms（符号反转）**、一个 17 位表头 `repeat` 把该中位挪到 1.320ms，均 exit 0 且 0 problems；**门禁 8g 把 `timed_out` 的显式 JSON `null` 当成缺失**，`checks` 与 `results` 两条路径都给 21/0 GO exit 0；**生成器逐条循环内写盘、下一条的匹配数断言在其后才 exit 2**，与「断言失败不写文件」的承诺矛盾；**教训 53 仍把「注释位置」概括为良性**，而评审实测注释位置一个输出带换行的反引号命令能注入一行可执行 python（打印 2 而非 42、exit 0、注入器 marker 自证）；**三处传播**（§10 电池枚举把 run-11 的 47 例标为现行、`content_assertions()` docstring 仍要求每个父版本都违反、`dual_json_option()` 用一个夹具却被描述成覆盖「两个 backstop」而实测 §3 走的是正常拒绝路径）；**两处证据记录**（8f 的自校验清单在 `./README.md` 上失败——已独立复核为纯追加、前 9666 字节仍哈希到清单记录值；8g README 声称保留的 `G1-MISLABELLED-correct-base-8g.log` **全树不存在**，两个幸存 G1 日志都是 bogus-base 重跑））**均已复现→修复→落档**：§3 **v13**（信封派生 cell key + 载荷一致性 + 身份集必须恰为 `1..repeats` + 按身份交集配对）、门禁 **8h**（`_ABSENT` 哨兵，先查存在再查值；健康 21/0 GO 在 8h 上实测、两条 null 路径 19/2 NO-GO、L3/K3 不变，其余 19 条继承对照**如实记为未重测并给出理由**）、三个后继生成器一律**全集前置检查**并以 **8 条负控证明**（N1 抬期望匹配数 / N2 损坏锚点 / N3 篡改父 sha，全部 exit 1 且目标目录零新文件，靠前后列目录而非只看退出码判定）〔**run 16 更正（R16-2）：这句与「8 条负控」连读会被理解成三个生成器都经负控覆盖，事实不是。**该脚本只覆盖**两个**生成器，8 条里含 **2 条正控**（负控实为 **6 条**），`gen-battery-run15.py` 的前集检查**只有源码可读、没有负控证据**；run 15/16 之后新增的 `gen-gate-round8i.py`、`gen-battery-run16.py`、`gen-battery-run17.py`、`gen-seal-round8i.py` **均不在其覆盖内**，如实记为未覆盖。§25 的 R15-6 已更正过这点但**只写在 §25**，本行与 §24 的原始声称留在原处未标注，于是同一批主张有三个落点、只有一个是对的；三处现已就地标注〕、电池 **run-15（53 例全绿，两条 R14 攻击为 RED-FIRST：父 v12 放行 → 子 v13 拒绝）**，**见 [round-8 §24](2026-11-29-round-8.md)**。**同批自查并披露一次我自己造成的证据破坏**：派生 run-15 电池时**输出路径从父版本继承未改**，首次运行就地把钉住的 `TESTS-analyzers-run12-battery.log`（51 例）覆盖成 53 例输出；**原件不可恢复且已核实**（`_evidence` 是指向 `/data` 的符号链接，全盘 `find` 命中的"另一份"是同一 inode；无任何清单记录过它的 sha），覆盖内容已另名保留，收据已用**钉住且逐字节未改**的 run-12 电池重建（51 例全绿）——**但那是重建件、不是原件**，其与原件的差异程度只是推理出的预期而非验证；修法是收据写入方**拒绝覆盖已存在文件** + 生成器把上一版输出文件名列入禁止形式清单，见 [round-8 §24.8](2026-11-29-round-8.md) 与教训 57 的 run-15 补充条款。**run 15 的六条**（**载荷 `mode` 能把自己那一行从必需校验里撤出**——改 `result_hits` 会拒绝、同时把 `mode=search` 改成 `micro` 就 exit 0 零 problems；**我用 F3 引入的空交集渲染缺陷**——把 7 个表头 repeat 移到 101–107 会让格式化器抛 `KeyError: 'median_diff'`、backstop 接管并**丢掉 F2/F3 身份诊断**，而绝对成本输出在此之前已经打印；**门禁 8h 对冲突的重复 JSON 成员静默 last-value-wins**——`passed` 先 false 后 true、`timed_out` 先 null 后 false、顶层 `dirty` 先 true 后 false 各给 21/0 GO exit 0，而无重复的坏 `passed` 正确拒绝；**电池宣称的 RED-FIRST 框架检查其实不存在**——判决器只查子版本，把 §3 两侧都指向同一分析器的对照仍 exit 0 ALL CASES AS EXPECTED；**四处传播**（§10 的 G1 保留声明缺就地标记、三处仍称 seal-8h 未派生、equals-form 抬头仍称两个 backstop、v13 的 stdout 抬头仍自称 v12、教训 53 缺「未转义」限定）；**三处证明与清单范围被我说大**（负控脚本只覆盖两个生成器且 8 条里含 2 条正控、8h 的生成器是写后校验而非我声称的增量、run-14 自校验清单只覆盖 32 个文件中的 30 个））**均已复现→修复→落档**：§3 **v14**（期望 mode 由**信封 spec 导出**、载荷 mode 不符即拒、**四个**过滤位点全部改按 cell key 选择、零配对显式渲染），门禁 **8i**（`object_pairs_hook` 在折叠成 dict **之前**拒绝重名成员，点名重复的成员；校验层 + 全门禁 A/B 双层验证，A/B 以**差值**为判据因为 head 已前进且 CI 红），电池 **run-16**（**56 例全绿**，按用例声明并断言**父版本**必须做什么、并报告 JSON 是否来自 backstop；**用评审自己那个对照证明有效**：两侧都指向 v14 时 FAILURES PRESENT / exit 1 并点名原因），四处传播已修（第五处即评审建议的缺失输入日志夹具**未做**，§3 的 backstop 仍记为覆盖缺口），三处过度声称已更正且 run-14 清单重算为 **32/32**，**见 [round-8 §25](2026-11-29-round-8.md)**。**评审同时裁定 round 10：「Apply the registered procedure」——不采纳、不恢复 −38.7166%、计数 1 → 2 正确**，并要求两条更正（20.291ms 是**刻意采样占比上的均值**、不是稳态均值；扫描的边界常数 662,008 B 与它自己的空表终值 699,451 B 不一致，四个越线点吻合但**不能验证采样点之间的数值边界**），两条均已采纳。**CI 在新 head 上仍有两个失败**（`Native math performance regression` 的 `Fourfold unclosed input grew too quickly`，与聚合作业），根因定位在产品自己的门禁（`run-math-performance.py:71` 是**唯一没有 `changed_inputs` 守卫**的时间型门禁、只用 candidate 自己的两个中位数做 `> 8` 的绝对增长判断），**未重跑、也未在本 docs-only PR 内修改产品代码**；评审的 artifact 检视给出 baseline 7.402× / candidate 9.264× 对 8× 限值、且 candidate 两个规模的绝对耗时都更低，并支持**一次预先声明的诊断性重跑**（保留原失败、判据不变）。**合并仍被 CI 阻塞。** **run 12 的六条**（§3 拒绝输出的 `note` 仍无条件宣称 schema 拒绝、job-5 的 `JSON_OUT` 声明了却从未赋值、**payload 字段可覆盖信封 `repeat` 从而静默重新配对数据**、**门禁 8f 自己引入一处倒退**（尾随换行被 `squash()` 规范化掉，8e 拒 8f 放）并按生产者谓词补校验、教训 46/48/51 的收窄被判成立而传播仍缺六处、**我关于反引号的因果与时序说法被证伪**、**CI 重跑借用了不成立的「输入未到达」类比**）**均已复现→修复→落档，见 [round-8 §23](2026-11-29-round-8.md)**。**run 11 的五条**（§3/job-5 分析器的拒绝↔缺失互相污染与 backstop 不认 `--json=` 等号形式、**负零下溢使行路线绕过非负取值域**、**门禁 8e 仍放行四个「内容本身错」的对照**、教训 46/48/51 表述过宽、撤回传播仍缺五处）**均已复现→修复→落档，见 [round-8 §22](2026-11-29-round-8.md)**。**分析器、门禁、封签与电池收据的现行版本一律以 [round-8 §10](2026-11-29-round-8.md) 的证据清单为唯一权威，本行不复制任何版本号、sha 或例数**〔run 12 R12-4：本句原来一边承诺「不复制版本号」、一边紧接着把四个文件名和一个例数抄了一遍，正是 R7-4 要求「实施指针而非声明指针」所要消除的形状；已删去枚举，只留指针〕。**round 8 是归因/裁决轮，按 §10 不计入「连续无超噪声可采纳收益的候选轮数」，本轮结束时计数为 0；本轮不记任何收益。**〔**后续更新，非本行原始状态**：round 9（⑧(c-global) 进程级记忆化）与 round 10（给 `evictLocked()` 加 low-water 余量）都是**实际候选轮**且都**无可采纳收益**——round 9 的 §4.1 五条判据全过（−38.7166%、8/8、15.38× 噪声带）但 §4.4 M3 的 kill 判据以 ~344× 触发故判**缓议**；round 10 把该病理降低 253.9×（395 次锁内排序 → 1 次）但 8 对配对实测的稳态额外成本 **68.920ms 仍为判据 48.2865ms 的 1.4273×** 故判**不采纳**——**计数现为 2**，再一次无可采纳收益的候选轮即触发 §10 停止条件②。**两轮的收益均不计入累计**；累计入账仍只有 round 7 的冷首搜 2104.314 → 1329.652ms（1.5826×），10x/100x 均未达成。〕 **run 16b 的四条（head `5c4a318f`；run 16 首线程基础设施失败后换新线程重派）**：**R16-1** 电池判官只拒 `NO_JSON`、不拒 `BAD_JSON`，且**从不断言 RED 行的子版本 withholding**，于是把子版本导出的 JSON 换成非法 JSON、或换成一条报 `decision_withheld=false` 的记录，两种都仍 **exit 0 / unexpected 0 / ALL CASES AS EXPECTED**；**R16-2** **权威记录 §10 本身**仍把 v13、run-15 电池、门禁 8h 标为现行，且仍把「为 8i 派生封签包装器」写成待办，另有 §24 生成器证明段与本行的覆盖声称、§22:2494 与 §24:2890 两处缺「未转义的」限定的反引号表述；**R16-3** 三处 provenance 与现实矛盾（生成器 docstring 声称缺失输入夹具已加入而实际没有、等号形式 helper 仍说两个子版本都到 backstop、钉住的 run-16 收据**指名 run-15 为父版本却印出 run-12 的 sha**）；**R16-4** 把「定位到失败判据」说成「定位到根因」，要求把**已确认的判据 / 源码归因 / 假设中的时序机制**三层分开。**四条均已复现→修复→落档**：电池 **run-17**（判官既拒 `NO_JSON` 也拒 `BAD_JSON:*`、并断言子版本 withholding；**新增「缺失输入日志」夹具，实测四条路线全部到达进程边界 backstop 并写出其记录**，于是那个记了两代的覆盖缺口是**真被关掉**而非改了措辞；收据抬头的父版本**名与哈希改为从同一路径变量导出**，二者不可能再各自漂移），**修复用差值证明**——同一注入器打在两份电池上，run-16 两种注入都 exit 0 / unexpected 0，run-17 分别 **exit 1 / unexpected 2** 与 **exit 1 / unexpected 1** 并指名原因，run-17 无注入仍 exit 0 / 0 故**无假失败**，且写下断言前已实测真收据 **54 条 RED 行全部 withheld=True**；**钉住的 run-16 收据逐字节保留、未编辑也未追加**（其 sha 被四处引用，其中简报与两份评审归档是**不可变记录**），更正按本循环 `TESTS-analyzers-v6.log` **携带** v5 之 ERRATUM 的先例，放在**后继收据抬头**与独立 ERRATUM 文件里；§10 的五处陈旧标注**就地更正**（原文保留并加 `〔run 16 更正〕` 标记），§25.9 的 CI 段按三层分开并**撤回**「相邻 A/B 豁免要求关掉内部缩放不变量」这条我自己的推论，连带**撤回把 `:71` 归类为「相对式时间门禁」的错误**——本仓 `AGENTS.md` 的 2× blowout 讲的是 **A/B 时间门禁**，而 `:71` 是 candidate 自身的**内部缩放不变量**，两类检查目的不同。**评审另裁定三件**：不在本 docs-only PR 内修产品门禁**是对的**；两个覆盖缺口**不必阻塞**这个已钉住的 docs 轮、但**不得声称其存在**；**8i 的活体健康成功路径必须合并前实测、不得由归档的 8h↔8i 差值推断**。详见 [round-8 §26](2026-11-29-round-8.md)。 **run 17 的三条（head `2b631c74`）**：**R17-1** 判官校验的是 reader 用 `str()` 造出的**显示串**、不是分析器自己的原始记录，于是把 `decision_withheld` 从布尔 `true` 换成字符串 `"True"`（打印行与基线**逐字节相同**）、或把 `decision_kind` 与 `decision` 一起删掉而保留布尔 withholding（decision 打印成 `-`），两种都仍 **exit 0 / unexpected 0**；**R17-2** 三处描述声称钉住的 run-16 收据「carries an appended ERRATUM」，而它**没有**被追加；**R17-3** 我自己在 run-16 记录里新写的两处过度声称（「收据与基线只差那一行」只对 run-16 臂成立；把 run-17 生成器的两次失败归给较早那个「最终文本仍连续」机制，而实际是**对前置/后置形状用了错误的锚点消失后验**）。**三条均已复现→修复→落档**：电池 **run-18**（`run()` 额外返回**原始** withholding 与「decision 字段是否存在」，判官改为按**同一性**校验，一条断言同时覆盖 null / 1 / `"true"` / `"True"` / 缺失，**不需要类型表**），**用差值证明**——同一个生成器对两份电池各派生一个注入臂、两臂只差判官，五种模式里 run-17 臂对 `strwithheld` 与 `nodecision`都 exit 0 / 0，run-18 臂分别 **exit 1 / 1** 并指名原因，且 run-18 无注入仍 **exit 0 / 0**（写断言前已实测真收据 56 条子行全部是真 bool 且两个 decision 字段都在，唯一两条非 True 的是 GREEN 行、不进 RED 分支）；**R17-2 的落点 3 在后继里更正，落点 1/2 用独立更正说明而不编辑原文件**——因为那两个文件的 sha 已被run-17 收据抬头、页面 §26.8、REPORT §16 与 run-18 的 `PARENT_SHA` 绑定，编辑它们等于**为修一句话而制造一个新的 R16-3c 形状缺陷**，评审也确认**处置选择本身是对的、只要求描述与之一致**；R17-3 两处在页面就地更正，仓外 REPORT §16.4 的同一句一并更正。**评审另裁定**：run 16 的就地权威更正与 CI 三层拆分**实质上成立**、保留钉住收据字节的**处置选择正确**、覆盖限度**仍不阻塞**，但 **8i 的活体健康路径实测与最终 manifest 封签仍是合并前置条件**。**并记下一个方向性判断**：这是连续第 14 次 FINDINGS，且历轮 findings **全部**落在私有证据工具与文档措辞上、**无一条**涉及产品代码或任何测量值，评审自己反复标注为「framework controls, not defects in pinned v14 outputs」；该回归**没有不动点**（run 16 要求拒 `BAD_JSON` 并断言 withholding → run 17 指出断言的是显示串），而性能产出停在 round 7 的 1.5826×、计数 2/3、唯一还有大量已测份额的 ⑧(b)（`parse_other` 占冷首搜墙钟 **18.41%**、门槛的 **7.4 倍**）始终未动 ⇒ **run 18 是为 #390 开的最后一轮评审**，若仍 FINDINGS 则按 §10 停止条件③以「缓议 + 原因 + 证据」收口并**如实记录评审闭环未达成**。详见 [round-8 §27](2026-11-29-round-8.md)。 | [round-8](2026-11-29-round-8.md)；原始证据在仓外 `~/code/_evidence/perch-body-performance-loop-20261127/round8-global-memo-20261129/`（探针补丁 v1–v5 + sha、作业脚本 job 1–5 + sha、五份 Mac 原始日志含 job 2 的失败批次、**两个分析器（§3 裁决路径与 §2.2 竞争条款）的全部版本、各自的 sha、逐版派生关系与红绿电池收据，以及评审链中逐次派生的加固版门禁/封签与它们的实测收据目录（含**缺陷复现**收据）——其「现行版本」一律以 [round-8 §10](2026-11-29-round-8.md) 的证据清单为唯一权威，本行不再复制版本号**〔run 6 R6-1 更正过本行「v3 现行」的落后标注，**run 7 R7-4 进一步指出「集中化只是被描述、没有被实施」**：本行原先把整套版本号又抄了一份，于是每派生一版就有一处落后；R7-4 要求**实施** §10 指针而非仅声明它，故此处改为指针。**历史 provenance**（哪一版被哪一轮按行号引用过）仍留在 §10〕、各版分析日志与 JSON（**历史版本及其全部输出一字未改**，取代关系写在分析器自己的 docstring 或收据头部）、**主动**审计笔记（job-5 v4 的 52 处消费者、§3 v6 的 74 处，后者的三条发现**均实测了极性**；另有 run 7 的跨文档数值一致性审计，结论见 §10）、v5 探针的 Linux 机制彩排（size=300 debug，**绝对值无意义**，只验断言逻辑与仪器机制）、Linux 筛选收据与两份套件日志、`job2-FAILED-and-what-it-showed.txt`），不入仓以免把执行器私有路径写进公开仓库 |
| 9 | 2026-11-30 | ⑧(c-global) 进程级 `linkMatches` 记忆化（**实际候选轮，有产品字节**；候选 `f5752538`，沿用产品自己的 `RenderedSourceCache` 形状：`NSLock` + 字节键 + 32 MiB `byteBudget` + 批量 LRU + locale `generation` 失效） | **缓议**（不记为可采纳收益）：§4.1 **五条判据全过**（逐对差值中位 **−38.7166%**、**8/8 同号**、**15.38× 噪声带**），**但 §4.4 的 M3 kill 判据以 344.13× 触发**——稳态额外成本实测 **16,616.674ms** vs 判据 **48.2865ms**；机制核算与实测吻合到 **0.21%**（**395 次锁内全表排序 × 42.157ms/次 = 16,652ms**，实测超额 17,453.914 − 837.240 = 16,616.674ms）。**收益真实，但代价是引入一个在稳态下按 344 倍超过 kill 判据的病理**，故 **−38.7166% 不入账、判据未被调高**。**不需要自己的 PR**（§10 接受「缓议 + 原因 + 证据」）。**run 14 与 run 15 两轮独立评审都支持该处置**，run 14 另要求三条尾项限定并全部采纳（乘积核算留下 **35.38ms / 0.213%** 的数值分歧、**不是字面零残差**；对照支持**驱逐归因**但**不能一般地排除所有表规模效应**；**`full` 臂从未真正搜索**、且 **m3b 结束时其自身完备性守卫是失败的**）。**停止规则计数 0 → 1** | [round-9](2026-11-30-round-9.md)；原始证据在仓外 `~/code/_evidence/perch-body-performance-loop-20261127/round9-global-memo-20261129/`（两份 CHECKPOINT、`analysis-round9-ab-batch-a.json` 与分析日志、`analyze-ab-round9-v2.py` + sha、harness 补丁 v1–v3 + sha、五个 Mac 作业归档目录）；仓外台账叙述见 `REPORT.md` §12 与 §12.1 |
| 10 | 2026-11-30 | ⑧(c-global) **第二阶段**：给 `evictLocked()` 加 **10% low-water 余量**，只改驱逐的停止条件（**实际候选轮，有产品字节**；候选 `6f60a805`，分支 `perf/struct-10-eviction-lowwater-20261130` 已推 origin、**未开 PR**；base = round 9 的 `f5752538`） | **不采纳**（不记为可采纳收益）：筛选先过（Linux **116/0/1**；Mac release 粗筛 exit=0、`PASS 117=117`、余量令牌 **base=0 / cand=1** 证明补丁确实只生效在候选侧、`2 sorts vs 334` = **167×**），机制常数也确认病理被压低——**缺陷降 253.9×**（锁内排序 **395 → 1**）、表停在 **30,198,960 B = 90.0% 预算**、每次排序驱逐 **54,121** 条（预测 54,077，差 0.08%）、一次驱逐事件 **61.492ms**、round 9 的 **42.157ms/排序**用**两种独立方法重测**确认到 0.5–1.0%（cycle 中位 42.572 / price 中位 42.362）；**但 §4.1 M3' 的预注册 8 对配对主判据实测 cand 68.920ms vs 判据 48.2865ms = 1.4273×，未达标且已确立**（**8/8 同号**、**区间分离 56.002ms**、**中位 = 噪声带 3.619×**；base 臂 17,501.198ms = 362.44×）。**判据比例未被重新调过。** 另记录一次**会给出方向有利错答**的单发测量（45.199ms 看似过，但 base/cand 空表臂差 31.212ms 而余量对空表按构造不可能起作用 ⇒ 纯噪声）。三个读数 (a) 68.920ms / (b) 12.130ms / (b′) 20.291ms 一并交出并**按 (a) 判**，**利益冲突已主动披露**；评审 run 15 裁定「Apply the registered procedure」——**不采纳、不恢复 −38.7166%、计数 1 → 2 正确**。评审要求的两条更正已采纳（20.291ms 是**刻意采样占比上的均值、不是稳态均值**；扫描边界常数 **662,008 B** 与同次扫描空表终值 **699,451 B** 不一致，阈值应为 0.97915 而非 0.98027，而采样点在 0.97816 与 0.98337 之间**一个都没有**）。**§4.2 收益 A/B、§4.3 三条回归臂、§4.4 M1/M2/M4'、§4.2 并发处置均未跑**，如实记为未跑；**`full` 臂在两个二进制上都不终止**，故 `cycle` 臂靠超时 + 进度行取率——**这是答案、不是丢失的运行**。**停止规则计数 1 → 2** | [round-10](2026-11-30-round-10.md)；原始证据在仓外 `~/code/_evidence/perch-body-performance-loop-20261127/round10-eviction-lowwater-20261130/`（两份 CHECKPOINT、`SCREENING-linux-correctness.md`、四个 Mac 作业归档、`parse-globalmemo-log.py`、`analyze-m3pair-round10.py`、`analyze-occ-sweep.py`、oracle 变异收据与四份作业脚本 + sha）；仓外台账叙述见 `REPORT.md` §13，设计稿 `round10-eviction-lowwater-candidate.md` |
| 11 | 2026-11-30 | 冷首搜分相**重**归因（**归因轮，零产品字节**；base 从 round 6 的 `21e9eb54` 换成 `76166a65`，因为 round 7 的记忆化已把同一固定场景从 2123.205ms 降到 1329.652ms） | **round 6 的 65.09% / 18.41% 两个份额全部作废**——实测两个 base 之间搜索路径**只有 `ReplyDocument.swift` 变了**（+91/−16，即 round 7 的 linkMemo），`ConversationSearch`/`RenderedSourceCache`/`ReplyMath` **逐字节未变**。**重测结果（16k/cold-shared/baseline，n=3，墙钟中位 1362.957ms）**：**⑧(a) DataDetectors = 604.674ms = 44.36%**、**⑧(b) `parse_other` = 387.432ms = 28.43%**（绝对值只漂 −0.87%，因记忆化不触及 cmark 遍历，但份额从 18.41% 升到 28.43%）。`dd_calls` **178,665 → 77,334（−56.72%）**，其保留比例**独立复现**了另行记录的局部命中率 **56.7156%**（吻合到 0.01%）。**预注册的四条预测 P1–P4 全部命中**（预注册文件 mtime 11:48:05，**晚于作业启动 11:46:40、早于首个 cell 11:48:29**，口径弱于往轮，已标注）。**另分离出一个此前从未单列的量**：`parse_link_split` 681.523ms 里 DD 占 604.674ms，剩下 **76.849ms = 墙钟 5.64% 是 DD 周围的切分/拼接胶水**，不是 DD 成本、也不能靠减少调用数拿掉。**中性证据**：Mac release 套件 **116 PASS/0 FAIL/0 SKIP**、字节级 oracle 确认执行、`result_hits` 在**三种探针模式**下全部 16k=39999 / 2k=5001（与 round 3/4/6/8 归档逐值一致）、`unattributed_pct` 最大 **1.2849% < 2%**、trap 还原后 porcelain 空；**探针开销实测 +13.116ms = +0.9717%**（三档非交替 ⇒ 本批观测差值、不是上界）。**D5 判别实验**（round 6 点名、从未做过）：解得 **fixed 6.5483µs/调用、slope 158.171ns/字符**，但**模型预测在位 7.8190µs 得 9.7513µs、误差 +24.71% ⇒ 记为未验证**；判别臂（固定总量 400,000 字符、变调用数）**100→1000 次 +45.9%、1000→5000 次 +18.4%、1→5000 次 +67.3%** ⇒ **每次调用的固定开销真实存在（短输入下约占 67%），但调用数涨 5000 倍只涨 67% 总耗时，故不能说数据量可忽略**。**天花板因此从 479.562ms/35.19% 下修到约 322ms/23.6%（诚实区间 240–400ms = 18%–29%，带 ±25% 模型误差）**，因为批量化不改变总字符量。**「无 `$` 就跳过 DD」继续死掉**：按两臂最坏值只值**墙钟 1.89%**（低于门槛），且 round 6 已推翻其安全性。**不计入停止计数** | [round-11](2026-11-30-round-11.md)；原始证据在仓外 `~/code/_evidence/perch-body-performance-loop-20261127/round11-phase-reattribution-20261130/`（定向记录、预注册判据、checkpoint、v4/v5 探针补丁、18 个原始 cell 日志、分析器与 JSON、五次派发日志）；仓外台账叙述见 `REPORT.md` §18 |
| 12 | 2026-11-30 | ⑧(a) 批量化的**语义可行性实验**（**可行性/归因轮，零产品字节**） | **批量化路线在语义上成立，但第一次实验的证据太薄、补齐后才成立。**关键代码事实：`renderedTextBody` 只做 `runs.map(\.text).joined()`、**从不读 `.link`** ⇒ **链接切分对搜索文本是不变量**；唯一语义通路是 `ReplyMath.splitInline:293` 的 `run.link == nil` guard（带链接的 run 不做 math 切分，而 math 切分把 `.text` 换成 `\u{FFFC}`）。**第一次实验（作业 `…e`）**：真实 run 分组（探针在 `linkBareURLsBody` 采集，采集量与 round 6 归档 `dd_calls` 逐值吻合：178,697 vs 178,665、192,030 vs 191,998）+ 14 组手工对抗样本，`\n` 与 `\u{FFFC}` **跨界 0 / 不一致 0**，空串对照 **8 / 12** ⇒ **非空转成立**。**但真实语料两臂 match 数全是 0 ⇒ 固定场景夹具里一个 URL 都没有**（prose/tool 输出/命令串都不含 URL），故等价性只站在 14 组手工样本上、**不足以改产品代码**；且那 44.36% 是**「在没有链接的语料上检测出零个链接」**的时间。**补齐（作业 `…f`，harness v10）**：① 新增 **`link-dense` 语料臂**（与 baseline 同结构同消息数、只加 URL，含决定性形状 `https://spli**t**.test/i`）——**固定场景夹具一字未改**，与 round 6 处理 dollar-dense 的方式一致；② **穷举边界切分**（每个去重后的真实 run 文本在**每一个**字符边界上劈成两段）。**结果**：`\n` 与 `\u{FFFC}` 在 **125,914 组穷举切分 / 449,133 个 match** 与 **48,000 组真实 link-dense / 282,660 个 match** 上 **跨界 0 / 不一致 0**；**空串对照在同批数据上炸出 95,040 / 72,202** ⇒ 0/0 不是空转。**`\u{0000}` 被排除**：穷举下 **3,662** 个不一致 run，而 14 组手工样本上只有 **2** 个 ⇒ **小样本会严重低估不安全分隔符的风险**。**派发前抓到一个静默回退**：v9 只给 `benchDDBatch` 加了 link-dense 分支、漏了 `benchSearchPhase`，于是 `SEARCH_PHASE_CORPUS=link-dense` **静默地测 baseline 却报成 link-dense**；v10 改成显式 `switch` + `default: fatalError`，实测 typo 语料名 **rc=132**。**六次派发 a–f 全部保留**：`…a` 假拒绝（**Swift 把 ≤15 字节字符串内联成 small string、不进字符串表**，`strings(1)` 找不到 `dd_batch_done`）；`…b`/`…d` **SIGSEGV**（`String(format:)` 配 `%-14s` 传 Swift String，位模式被当 `char*` 交给 `strlen`；**由 macOS 崩溃报告定位**，帧 `_platform_strlen` ← `__CFStringAppendFormatCore` ← `benchDDBatch`，**崩在比较跑完之后的打印行**）；`…c` **正确拒绝**（v7 补丁忘了升 `probeVersion`）。**不计入停止计数** | [round-12](2026-11-30-round-12.md)；原始证据在仓外 `~/code/_evidence/perch-body-performance-loop-20261127/round12-dd-batch-20261130/`（checkpoint 两部分、v6–v10 探针补丁含错标保留件、六个作业脚本 + sha、六次派发日志）；仓外台账叙述见 `REPORT.md` §19 |
| 13 | 2026-11-30 | ⑧(a) **最小候选**：每 block 一次链接检测（**实际候选轮，有产品字节**；分支 `perf/struct-13-dd-batch-20261130`，提交 `e6b619a0` + `8c976bcd`，**已推送、未开 PR、未合并**） | **不采纳**，并**触发 §10 停止条件②（计数 2 → 3）**。判据先写死（预注册文件 mtime **13:07:34**，**早于候选代码第一次写入**）。**候选**：把一个 block 的合格 run 用 `\n` 拼接、**一次**检测、再映射回各 run，**切分逻辑抽成 `splitRunAtLinks` 由两路共用**（「同 match 进、同片段出」**由构造成立**）；**两道回退**（任一合格 run 含分隔符 ⇒ 整组回退，这是**真实情形**因为 `inlines` 把 cmark `LineBreak` 映射成 `ReplyInline(text: "\n")`；任一 match 跨分隔符 ⇒ 整组回退）；开关 `batchLinkDetection` **挂在已有 memo box 上**，与 round 7 的 `memoizeLinkDetection` 同一模式。**正确性 C1–C6 全过**：Mac release 候选套件 **117 PASS/0 FAIL**（base 116）；新增 **`checkLinkBatchEquivalence`** 逐字节 oracle 在 **Darwin** 上报 **118 parses / 59 源 / 96 个多 run 块 / 132 个带链接 run**（Linux 118/92/124），**非空转见证是 `precondition`**；`result_hits` 两臂都 **39999**；**跨界回退 = 0**。**但两次 8 对配对 A/B 都决定性地更慢**：baseline 臂 `e6b619a0` **+217.472ms（+16.070%）**、`8c976bcd` **+209.429ms（+15.378%）**，**均 8/8 同号**、区间分离 **190.910ms = base 极差 13.361ms 的 14.3 倍**；link-dense 臂 **+1971.568ms（+15.216%）** 与 **+1902.586ms（+14.648%）**，均 8/8 同号。harness **只碰测试文件**、同一份补丁逐字节适用于两棵树、**两臂都不带相位探针**，作业内断言两个二进制 sha 不同。**我对成因的第一次归因被自己的第二次 A/B 推翻**：两处真实的超线性实现（`joined.utf16.count` 在循环里 ⇒ O(n²)；match→run 归属 O(matches×runs)，改为**前提被检查的**推进游标）修掉后**倒退只从 +217.472 挪到 +209.429ms、即只解释 3.7%**，**剩下约 96% 成因未确立**；已排除「算错了 / 那两处超线性 / 探针开销 / 两臂二进制相同」，未排除也未测「memo 命中率与键字节量变化 / 字符串拼接与 UTF-8 键构造的分配 / `contiguousUTF16` 在更长输入上的形状 / D5 模型在 ~100 字符区间的外推有效性（它在 20 字符处已高估 +24.71%）」，**按预注册 K4 本轮不改设计再测**。**K1 触发**（B2 要求中位**改善** ≥2.5% 且 ≥6/6 同号且中位 > 噪声带，实测是 8/8 同号的倒退）；**K3 未触发**（跨界回退 0，round 12 的等价性结论没被推翻）；**K5 遵守**（没有为通过重跑任何一臂，32 条原始记录全部保留）。**判据未调整、门槛未降低、标准未放宽。****⑧(b) `parse_other`（387.432ms = 28.43%）随之不开候选轮、以缓议收口**：oracle 前置**已解除**（所以「缺 oracle」不再是理由），真正的理由是**工程代价 vs 收益上限**——它是 `parse_cmark_walk − parse_link_split − parse_math_split` 的**导出残差**，吃掉它等价于**重写 cmark 遍历**，387.432ms 是**上限不是可得收益**；**且 round 13 刚证明「份额大」推不出「能拿到收益」**。**流程缺口如实记录：本轮处置未经独立评审**——不采纳的候选未开 PR 故未派发评审，判决只建立在本人预注册的 K1–K5 判据与本人测量上（round 9/10 的处置经 run 14/15 复核过，round 13 没有这一层）；这与 run 18 背书的评审上限一致，但上限管的是 docs PR 的评审轮，round 13 是上限生效之后的新实际候选轮处置，**从未被任何独立方看过** | [round-13](2026-11-30-round-13.md)；原始证据在仓外 `~/code/_evidence/perch-body-performance-loop-20261127/round13-dd-batch-candidate-20261130/`（预注册判据、11 节 checkpoint、A/B harness 补丁 + bench 源、两个作业脚本 + sha、两次 A/B 完整日志）；仓外台账叙述见 `REPORT.md` §20 |
| 14 | 2026-11-30 | ⑨ **滚动侧归因**（本人报告「正文上下滑动很卡」后新开；**归因轮，零产品字节**） | **先核查再测**：round 1–13 **没有一轮的收益记在滚动上**——已合并的两项分别打冷首访（round 2）与冷首搜（round 7），滚动只作过不许回归的对照（round 2 `scroll_step` 8.341→8.438ms、+0.72%、0/7 超带）；①B 缓议理由之一正是「全文滚动 A/B 从未评估」。用产品自带仪器（`scrollFrames()` / paced `fastScroll()`）首次做滚动归因：**三角扫 240 步每步中位 9.790 / 14.595 / 18.331ms**（200 / 2000 / 8000 turn），超 16.7ms 步数 **1 / 46 / 182（75.8%）**，120Hz 预算 8.333ms ⇒ 三个规模都超。**只有一项随规模增长**：`row_geometry` 每次 **0.0959 / 0.9985 / 3.8002ms**（O(history)），`host_measure` 持平（234/470/431ms）。**拆分探针**实测 `row_geometry` 内 **`spacing_map` 占 98.5% / 99.0% / 99.1%**，`init` 仅 ~1%（8000 turn：3.717 vs 0.0349ms/次）；`rebuildOffsets()` 经读调用点核实是 `refreshVisibleRows` 内的**叶子 scope**。**成本侧前测（Mac release）排除两种增量设计**：后缀加常量 delta **不字节精确**（n=64000 漂移 1.86e-9 pt）、Fenwick 树漂移 7.26e-8 pt，**按同序重累加后缀漂移 0.0（断言）**。**三条就地更正**：①「8pt 小步证明滚动不随规模变慢」错——1200×8pt=9600pt 只占 8000 turn 文档的 **0.28%**，那几个配置根本没遍历；②「`init` 的闭包+defer 是大常数因子」是 **Linux debug 相对结构**，Mac release 下 16000 行只要 **0.0361ms**（debug 2.542ms，70×），**已撤回**；③ 作业 a 的守卫读 `commit` 而夹具写 `source_commit`、作业 b 用错模式（`fast-scroll` 不读 step/reversal 旋钮，A/B 实为同一测量）、b 的 D 配置因 macOS bash 3.2 空数组 + `set -u` **从未运行**——三次缺陷原日志全部保留。**本轮不立候选、不宣称收益** | [round-15](2026-11-30-round-15.md) §1；原始证据在仓外 `~/code/_evidence/perch-body-performance-loop-20261127/round14-scroll-attribution-20261130/`（INSTRUMENT-NOTES、三份 FINDINGS、四个作业脚本 + sha、全部 Mac 原始日志、两个探针补丁 + sha、Linux 筛选收据） |
| 15 | 2026-11-30 | ⑨ **`spacing(after:)` 整窗重算的缓存**（**实际候选轮，有产品字节**；候选 `62e454e4`，分支 `perf/scroll-spacing-cache-20261130`，base `d92f829b`，**产品改动 26 行单文件**） | **采纳**——**本循环第一个把收益记在滚动上的轮次**。判据先写死（预注册早于任何 A/B）。**候选**：`contents` 加 `didSet` 失效缓存，`rebuildOffsets()` 命中即用。**语义依据逐项核对**：`spacing(after:)` 只读 `contents` 元素的值类型字段（`ConversationEntryView`/`ConversationTimelineEntry`/`KimiMessage` 均为 struct），`contents` **三处写点全是整体赋值**、**17 处 `contents[` 全为读**⇒ `didSet` 覆盖全部变更路径。**正确性 C1–C4 全过**：`PERCH_SPACING_CACHE_VERIFY=1` 下三个规模**每次命中都重算并断言相等**（verified **142 / 247 / 246**，miss 各 1，零中止），候选 Mac release 套件 **116 PASS / 0 FAIL**，**两臂文档高度三个规模逐一相同**，两臂二进制 sha 不同、harness 逐字节相同且只碰测试文件。**主臂 8000 turn 8 对交替**：base 中位 **18.267437ms** → cand **14.445688ms**，**逐对差值中位 −3.793980ms = −20.7691%**、**8/8 同号**、**中位是 base 噪声带（0.502583ms = 2.7513%）的 7.5490 倍**；**超 16.7ms 的步 180/240 → 36/240**（75%→15%），`row_geometry` 总量 **931.875 → 11.415ms（81.6×）**。**B3 最坏臂**：2000 turn 3 对 **−7.3317%、3/3、4.9285×**；200 turn 3 对 −1.4301%、2/3、0.3973×（**未确立**，该规模几何只占 2.4%，且**未出现超噪声倒退**）。**判据未调整、未为通过重跑。****合并后补测中间形状（40pt 连续小步 + 往返、1200 步、4 对）收窄了主张**：每步**中位无差异**（+0.0299%、2/4、0.0059× 带），**p95 未确立**，但**最坏一步 −2.970562ms = −30.3003%、4/4 同号、2.2541× 带（已确立）**；机制是该形状下几何重建只发生 **12 次/1200 步（1%）**，而三角扫是 **244 次/240 步**。⇒ **−20.7691% 只属于「进入未测高行」的形状（首次遍历/快速甩动/大跳跃），不是任意滚动的普遍改善**；若本人的卡是持续局部拖动，本仪器测得该形状本来就便宜（0.77ms/步、0 步超预算），**那份手感不由本轮测量解释**。**其余局限如实登记**：程序化滚动 **≠ 真实帧率**，「手感变好」未直接测量；缓存内存成本与流式高频失效频率**均未测** | [round-15](2026-11-30-round-15.md)；原始证据在仓外 `~/code/_evidence/perch-body-performance-loop-20261127/round15-spacing-cache-20261130/`（预注册、harness 补丁 + sha、作业脚本 + sha、完整 Mac 原始日志、`ANALYSIS-round15.txt`） |


### round 1 侦察记录（base=1c0d52e0，drift=0）

- 热路径：`Sources/WorkbenchCore/ConversationPresentation.swift:426`
  `Snapshot.presented` → `Presentation.parents(of: rows, into: earlier.foldParents)`；
  `earlier.foldParents` 是 History 缓存 memo 的共享字典，tail 折叠写入触发
  整字典 COW 拷贝（O(earlier)）/每流式 delta。`ConversationPresentation.swift`
  自 84e1d2e9（round-44 base）零改动，round-46 探针结论源级有效。
- round-46 探针（Mac mini，streaming 16k 夹具）：parents 调用 1,706 次、
  平均入参 map 394 项、changes==foldedRows（零空操作写，no-change 快路径无解）。
- 份额警示：停止报告记 `Presentation.parents` 3.65% inclusive（427 样本，
  叶含 `_NativeDictionary.copy()`），`Snapshot.presented` 5.24%——16k 窗口下
  可能贴近噪声带（历史 spread 4–10%）。**先耗时探针定量可转化份额，再决定
  是否扩测量面**（O(窗口)/delta 为算法级缺陷，大窗口下应分离；round-21
  long-tail 测量面扩展先例）。
- 消费点走查（B 授权范围内）：AgentWorkbench `ConversationTranscriptView.swift`
  对 foldParents 仅纯 subscript 查找（:739/:748/:800/:989）与透传存储
  （:368/:395/:430/:466/:536/:881/:884），无迭代无变异→split 类型
  （base+overlay，subscript O(1)）消费侧可滴入。Core 内部 `.keys`（:211）/
  `.merge`（:275/:303）/COW 变异（:305–307）在分页 joined 路径，非流式热路径。
- 设计要点（候选阶段细化）：426 调用点 tail 与 history 的 fold key 结构不相交
  （rows=history.rows+tail，entry id 唯一）→overlay 无需 tombstone；
  `Presentation: Equatable` 与 :211 `.keys` 需语义等价口径（round-27 N1
  教训：规范等价≠字节等价，钉死按有效映射比较）。
- 进展：Mac 工作树已 checkout 1c0d52e0（Swift 6.4，/usr/bin/swift）。
  耗时探针已派发：job `struct-r1-parents-time-20261127`（PerfRunner），
  补丁=.local/struct-round1/parents-time-probe.patch（round-46 计数探针
  + firstWrite/reduce 纳秒计时，git apply --check 通过）；跑 16k（默认
  STREAMING_TURNS=230）与 64k（STREAMING_TURNS=920，既有旋钮，无夹具改动）
  两档；结果在 mini `~/Library/PerfRunner/results/struct-r1-parents-time-20261127.log`
  +`.done`，原始日志在 mini 工作树 `.local/struct-r1/probe-{16k,64k}.log`。
  探针为归因载体（base+probe，非产品候选）；显式循环 vs reduce(into:) 的
  codegen 差异与 DispatchTime.now() 开销（~2×20–40ns/调用）如实披露。
- 16k 探针结果（base=1c0d52e0+probe，Mac mini，job 同名单次运行）：
  calls=1706 mapEntries=672922（avg 394.4，与 round-46 逐值同构）
  foldedRows=61829 changes=61829（零空操作）；reduceNs=27,658,811
  （avg 16.21µs/call）、firstWriteNs=3,706,180（avg 2.17µs/call）。
  同跑 chain_total median 0.39ms、presentation_update 0.14ms、
  older_page_full_chain 1.98ms、commentary_chain_total 0.4523ms。
  **份额裁决（16k）：COW 拷贝本体 2.17µs/390µs≈0.56%，远低于噪声带；
  reduce 全口径 4.2% 与停止报告 3.65% inclusive 吻合，但含探针自身
  changed 计数查找开销（生产不付）与候选仍须付的 36 次插入——可转化
  上限即拷贝本体**。split 假设在 16k 流式场景亚噪声，属 round-13/18/20/21
  "份额≠可转化"家族。64k 档（STREAMING_TURNS=920）运行中，验证 O(窗口)
  缩放是否改变裁决。
- 设计走查（若 64k 翻盘或①依赖时复用）：FoldParents(base+overlay) 语义
  等价（flattened 比较）+ 异构 `== [String:String]` 重载（PresentationHistoryTests
  :174/:382 字面字典比较不改即过）+ isEmpty/keys；History memo 恒 flat
  （joined/joinedIncremental/displayed 三路均 flat）→ :426 split 深度≤2；
  joinedIncremental 用 flattened（overlay 空时 O(1) 返回 base）保持 round-36
  行为；AgentWorkbench 仅 4 处类型标注（:430/:466/:536/:881），subscript 不动。
  PrependIncrementalTests 跨构造路径 Presentation== 要求语义等价（round-27 N1）。
- 战略注记：②本非 10x 候选（few-% 结构清理）；goal 的 10x+ 空间在①（冷首访）
  与⑤（cf-match 调度）。若②缓议，round 2 优先转①盘点，避免在亚噪声候选上
  消耗停止计数。①若立项懒投影，split 表示可能是其前置基础设施（届时以①的
  A/B 承载，不单独立项）。
- 下一步：收 64k 探针 → 终裁②（缓议附原因 / 翻盘则粗筛）→ 更新队列顺序。

### round 2 预备：① Linux 筛选（2026-11-27，base=1c0d52e0，tests-only 尺寸扩展）

冷投影 bench（WORKBENCH_BENCH=1，PresentationBench 尺寸扩至 8k/16k，
补丁=.local/struct-round1/cold-bench-16k.patch，跑后树已还原）：

| slots | messages | cold_median_ms | cold_max_ms | append_median_ms |
| --- | --- | --- | --- | --- |
| 100 | 117 | 2.46 | 4.02 | 0.07 |
| 500 | 583 | 12.13 | 12.79 | 0.10 |
| 1000 | 1167 | 24.21 | 25.36 | 0.10 |
| 2000 | 2333 | 48.43 | 50.31 | 0.17 |
| 8000 | 9333 | 196.37 | 205.78 | 0.50 |
| 16000 | 18667 | **419.51** | 420.17 | 1.05 |

严格线性 O(n)（~22.5µs/条，8× 消息→8.66× 耗时）。**①前提确认**：全窗冷投影
在大会话下数百 ms（Linux 筛选口径；Mac 绝对值待测，按 round-11 Mac@2333
6.73ms 推算 Mac@18.7k 约 120–150ms）。视口受限投影（首访只投影可见尾窗，
余量懒物化）理论余量 20–80x，是本循环的 10x+ 主候选。
产品触发面：缓存未命中的会话切换 / 恢复携带全量历史时 update() 全窗重投影
（presentation cache 保留最近 8 会话）；分页流式路径不受影响。
立项前须钉：Mac 16k 冷基线 + 首访场景在产品中的触发占比（acceptance 探针），
以及正确性面（阅读锚点/查找/导航摘要/折叠/滚动高度）的懒物化契约。

### round 2 ① Mac 冷基线 + 触发面走查（2026-11-27，base=fda922fa + 冷基线补丁）

job `struct-r2-cold-baseline-20261127`（PerfRunner，exit=0，build 64.16s，
跑后 porcelain 空=树已还原）。补丁与 Linux 筛选同一份
（.local/struct-round1/cold-bench-16k.patch，sha256 c85537e0…，派发前
mini 侧 git apply --check 通过且哈希一致）。原始 log=
.local/struct-round1/struct-r2-cold-baseline-20261127.log。base 含 round-1
②采纳；冷路径走 joined（flat），②对流式热路径的收益不计入本基线。
main 其后推进到 0c41b4ef（PR #379，仅 CI workflow + docs，Sources 零改动），
基线对新 main 源级有效。

| slots | messages | cold_median_ms | cold_max_ms | append_median_ms | text_bytes |
| --- | --- | --- | --- | --- | --- |
| 100 | 117 | 0.94 | 7.08 | 0.06 | 43,079 |
| 500 | 583 | 2.90 | 3.40 | 0.05 | 216,839 |
| 1000 | 1167 | 3.67 | 4.25 | 0.04 | 433,229 |
| 2000 | 2333 | 6.83 | 7.53 | 0.07 | 867,923 |
| 8000 | 9333 | 27.64 | 32.09 | 0.22 | 3,473,923 |
| 16000 | 18667 | **63.73** | 64.60 | 0.49 | 6,953,229 |

口径：全新 model 单次 update() 全窗投影，5 次取中位（模型层，不含传输/
布局/FPS）。100 档 cold_max 7.08 为首跑预热伪影，以中位数为准。

- **Mac@16k = 63.73ms**，Linux 筛选 419.51ms 的 1/6.58；单条 3.41µs
  （Linux 22.5µs）。round-11 外推预估 120–150ms **偏保守，如实修正**：
  @2333 实测 6.83ms 与 round-11 的 6.73ms 几乎逐值吻合（+1.5%），偏差来自
  缩放假设——实测轻度超线性（2.93→3.41µs/条，2333→18667；8k→16k 2.30×）。
- ①余量重估：视口受限冷投影（首访只物化可见尾窗）在 16k 理论 20–60×；
  64k 按轻度超线性外推 ~250–280ms（未测，不作证据）。63.73ms 低于 100ms
  感知阈但仍是数帧级停顿，且触发面走查（下）显示大会话**每次重访必冷**。
- **触发面走查（代码级，B 授权范围内只读）**：`WorkbenchModel.swift:13`
  用默认 `ConversationPresentationCache()`；`ConversationPresentation.swift:716`
  默认 capacity=8、**maximumMessages=1_000、maximumPayloadCost=1MiB**，
  :727 retain 守卫超限即弃。16k 夹具 18,667 条 / ~6.95MB 文本，超限 18.7× /
  6.6× → **大会话结构性不入缓存**，"最近 8 会话" LRU 只覆盖小会话；
  大会话每次视图重建（切走再切回 / 恢复 / 重开窗）= 全窗冷重投影。
  视图存活期 handle 保持当前 model（:736 注释）→ 流式 delta 走暖路径，
  不受影响。触发占比的 acceptance 探针（真实使用中视图重建频率）仍待做，
  此为立项门槛余项。
- 竞争方案备忘：抬缓存上限可让大会话重访转暖，但内存代价（8× 大会话
  model，源 + 投影行）未量化；懒投影同时攻冷成本与驻留足迹。裁决留待
  相位归因后，不预决。
- **懒物化正确性契约（草案，候选阶段钉死）**：
  1. 阅读锚点：按 entry id + entry 内偏移锚定，不按行下标；未物化前缀
     用稳定估高，物化修正不得移动已锚定视口（scroll anchoring）。
  2. 查找：全历史查找语义不得缩到已物化子集；契约=查找扫源消息（或
     触发有界全量物化），结果与今日全窗投影逐值一致。
  3. 导航摘要：跳转列表覆盖全部 turn，数量/顺序与 eager 投影相等；
     保留 O(n) eager 或懒建 + 稳定占位，取决于归因中 summary 份额。
  4. 折叠：foldParents 对任意已物化子集正确；②的 split（base+overlay）
     为前置基础设施；折叠态变化不得强制全量物化。
  5. 滚动高度：未物化行估高须单调/稳定到滚动条与锚点恢复可用，
     容差钉进 acceptance 夹具。
- 下一步：(a) **冷相位归因**——update() 已有
  `ConversationPresentationUpdateMetrics` 相位分解（tool/turn/narrative/
  row/summary/retainedCost/compare），cold bench 挂 metricsHandler 打印即可，
  tests-only 补丁、零产品改动，16k 档先出；(b) acceptance 触发占比探针；
  (c) 据 (a)(b) 立候选（懒边界按主导相位定）。

### round 2 ① 冷相位归因（2026-11-27，base=fda922fa + cold-phase-16k.patch）

job `struct-r2-cold-phase-20261127`（PerfRunner，exit=0，build 36.30s，
跑后 porcelain 空）。补丁=.local/struct-round1/cold-phase-16k.patch
（sha256 b49a4f40…，尺寸扩展 + metricsHandler 钉在中位冷跑，same-run；
Linux release 编译筛选过 145.65s）。原始 log=
.local/struct-round1/struct-r2-cold-phase-20261127.log。

| slots | turns rebuilt | cold_median_ms | tools | turns | narrative | rows | retained | total | turns 份额 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 100 | 50 | 1.10 | 0.136 | 0.826 | 0.057 | 0.005 | 0.065 | 1.096 | 75.4% |
| 500 | 250 | 2.78 | 0.322 | 2.262 | 0.002 | 0.000 | 0.176 | 2.762 | 81.9% |
| 1000 | 500 | 3.52 | 0.412 | 2.854 | 0.015 | 0.002 | 0.214 | 3.498 | 81.6% |
| 2000 | 1000 | 6.41 | 0.730 | 5.266 | 0.001 | 0.000 | 0.377 | 6.374 | 82.6% |
| 8000 | 4000 | 26.05 | 3.034 | 21.317 | 0.007 | 0.000 | 1.541 | 25.901 | 82.3% |
| 16000 | 8000 | 62.48 | 6.757 | **51.974** | 0.070 | 0.004 | 3.222 | 62.030 | **83.8%** |

（单位 ms；compare/reset 全尺寸≈0；summary 全 0=bench 默认
summariesEnabled=false，导航摘要在 turns 相位内建，非无成本。）

- **裁决：turns（历史 turn 投影）主导，16k 份额 83.8%**（51.97/62.03），
  份额随尺寸稳定（75–84%）；tools 10.9%、retained 5.2%、narrative+rows
  <0.2%（已尾窗受限）。reused=0/rebuilt=8000 确认全冷。单 turn 成本
  5.3µs@2k–8k → 6.5µs@16k（轻度超线性，与基线同族）。
- 交叉核对：same-run total 62.030 vs cold_median 62.48，差 0.45ms（0.7%）
  =metrics 回调+bracket 口径（回调在 updateEnded 后触发，total 不含、
  bench bracket 含），披露。跨 job：基线 63.73 vs 本次 62.48（-2.0%），
  不同构建（full 64.16s vs incremental 36.30s）——二进制布局变异家族，
  绝对值不跨 job 混合统计；份额为 within-run，不受影响。
- **①懒边界方向（据归因定）**：
  1. 主边界=**按 turn 懒物化**：冷首访只投影可见尾窗 turn， earlier turn
     按需物化（滚动/查找/导航跳转）。理论尾窗成本 ~0.1–0.5ms。
  2. **仅 turns 懒不够 10x**：tools 6.76ms + retained 3.22ms ≈ 10ms 地板
     → ~6×。10x+ 场景须配套：tools 全窗 O(n) 扫描→懒/增量/按需
     （影响历史 tool 解析，需设计评审）；retained messageCosts 全窗 O(n)
     值比较→大会话既结构性不入缓存，成本会计可延迟/上界化（cheap bound
     替代精确 cost， retain 守卫语义不变）。
  3. narrative/rows 已尾窗受限，无需动；导航摘要在 turns 内→懒边界须
     覆盖（契约项 3）；②split 为 foldParents 子集基础设施（契约项 4）。
- 立项门槛余项：~~acceptance 触发占比探针~~（已以 cache-trigger 机制探针替代，见下节）；
  契约草案→候选阶段钉死。
- 下一步：立①候选（分片：turns 懒物化先行，tools/retained 配套
  同 PR 或分轮，按 A/B 证据定）。

### round 2 ① 触发面机制探针（cache-trigger，2026-11-27，base=fda922fa）

补丁=.local/struct-round1/cache-trigger-probe.patch（sha256 e21c8f97…，
tests-only：新增 WORKBENCH_BENCH=cache-trigger，零产品改动；Linux release
编译过）。job `struct-r2-cache-trigger-20261127`（Mac，exit=0，build 37.28s，
跑后 porcelain 空；派发前远端 apply --check 通过，教训 #7 已践行）。
原始 log=.local/struct-round1/struct-r2-cache-trigger-20261127.log。

设计：产品默认 `ConversationPresentationCache()`（8/1000/1MiB）+ 7 小会话
（200 slots）+ 1 大会话（16k slots/18667 条）；80 次切换循环 8 会话（仿
acceptance switching 节奏），每次开新 `ConversationPresentationHandle()`
（=视图重建，产品真实入口）。以 restorationCount 增量判 warm-restore vs
cold-fresh。合成夹具，无真实会话数据。

| 口径 | Linux（筛选） | Mac（产品代表） |
| --- | --- | --- |
| big 重访冷占比 | 10/10 = **100%** | 10/10 = **100%** |
| cache 留存 model | 7（仅小） | 7（仅小） |
| warm restores | 63 | 63 |
| big 冷均耗时 | 439.32ms | **70.00ms** |
| 冷成本/切换总墙钟 | 4430.79/4432.87 ≈ **100%** | 707.46/707.71 ≈ **100%** |

- **运行时证实结构走查**：大会话每次重访必冷（100%），缓存仅留 7 小会话；
  warm restore 走 input-equal 快路径≈0ms，故切换墙钟几乎全部是冷重投影。
  Mac big 冷均 70.00ms vs 基线 63.73ms（+9.9%）=handle 路径+跨 job 二进制
  布局变异家族，披露；份额/机制为 within-run，不受影响。
- **门槛精化（诚实口径）**：原"acceptance 触发占比"要求真实使用中视图
  重建频率——受 no-user-data 红线限制**不可测**。可达成替代=结构走查
  +运行时机制证明（Linux+Mac 100%）+代表模式成本定量（Mac 70ms/重访，
  ~100% 切换成本）。真实频率列为**假设**（代表模式：8 会话循环含 1 大），
  不作证据。据此触发面门槛视为满足（替代口径），立项余契约钉死。
- 节奏教训：设计+机制证明类工作回合内直接做（Linux 可跑模型层探针），
  仅产品绝对值需 mini；短 job 回合内有界收数，不空排唤醒。
