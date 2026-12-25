# 安如磐石（ChargeLimit）

面向一加 / OPPO / 真我（`oplus_chg_v2` 充电框架）的 Magisk / KernelSU / APatch 模块，用于**限制超级闪充的充电功率**，在不换充电器的前提下保护电池。


> 本项目仅为个人设备充电控制学习与自用整理，按「现状」提供；档位与瓦数为驱动表估算，实际以页面「实测功率」为准，不保证适用于其他机型或系统版本。

已实测两台平台：

- **一加 10T / Ace Pro（PGP110，SM8475，Android 13 / ColorOS 13.1，Magisk 31.1，双电芯）** — v1.0 起即可用。
- **一加 PLR110（OP6117L1，SM8850 / `canoe`，Android 16 / ColorOS 16.0.3，KernelSU 3.3.2，单电芯 8300mAh，100W）** — v1.4.0 起适配，v1.5.1 完成 100W 档位表与输入电流显示修正，v1.6.0 新增预估充电时间，v1.7.0 新增 COOL_DOWN 强制锁定（见「平台适配说明」）。

---

## 一、原理

一加 / OPPO 超级闪充的电流不是由 AP 侧直接设定的，而是充电器 MCU 通过 VOOC / UFCS 等协议向内核询问「当前用第几档电流」。内核 `oplus_chg` 驱动里：

- `/sys/class/oplus_chg/battery/cool_down`：限流档位。**档位数值越大功率越高，0 = 不限（内核默认，SVOOC 回 0xF 满速）**。不同平台档位表不同（v1.5.0 起按平台自动选择）：
  - 150W 双电芯（旧平台）：15 档，约 10W/档，`15` 为满速，`3` ≈ 30W。
  - 100W 单电芯（SM8850）：按内核 `SVOOC_1_0` 表，11 档封顶（`1-3 档≈20W / 4 档≈30W / 5 档≈40W … 10 档≈90W / 11 档≈100W`）。
- `/sys/class/oplus_chg/battery/mmi_charging_enable`：写 `0` 物理停止充电，写 `1` 恢复（用于可选的充电上限）。

模块做的事情：

1. 开机后拉起一个轻量守护进程（约每 2 秒一轮），充电时把 `cool_down` 维持在你设定的档位；系统或温控把它改回 0 时自动重写。
2. 如果检测到**外部（系统温控）施加了比目标更严格的限流**（`cool_down` 档位比目标**小** — 数值越小功率越低，例如目标是 5 而系统给 2），尊重系统值，不强行放宽；系统放宽或撤票后自动恢复目标档位。反之若系统把档位**放宽**（数值更大、功率更高），模块会重新收紧到目标（v1.7.0 起，有 COOL_DOWN 投票器的平台通过 `force_active=1` 直接锁死档位，系统 / 内核无法再放宽；无投票器的旧版框架则每轮轮询立即重写收紧）。
3. 电池温度 ≥ 45℃ 或 ≤ 0℃ 时暂停干预，交还原厂温控。
4. 可选：电量达到设定上限时用 `mmi_charging_enable=0` 停止充电，回落到「上限 − 3%」自动恢复；拔线自动复位。
5. 动态更新模块描述栏，显示目标功率、实测功率、电量、温度。
6. 关闭模块 / 卸载时还原所有写过的节点。

> 档位与瓦数的换算来自驱动源码的档位-电流表（150W 双电芯约 10W/档；100W 单电芯按 `SVOOC_1_0` 表以 10V 适配器电压估算）。不同充电器、不同电量阶段的实际功率会有差异，**以模块显示的「实测功率」为准**；若偏差较大可用 `chargelimit level <档位>` 手动校准。

### 1.1 平台适配说明（v1.4.0 新增）

模块启动时读取 `ro.board.platform` 自动选择平台档案，两台机器共用同一套文件：

| 项目 | 旧机 PGP110（legacy 档案） | 新机 PLR110 / `canoe`（sm8850 档案） |
|---|---|---|
| Root | Magisk 31.1 | KernelSU 3.3.2（uapi 7） |
| 电芯 | 双电芯（power = 电池电流 × 电压 × 2） | **单电芯**（`aging_ffc_data` 第 2 字段 = 1，`battery_type=silicon_x25`，power × 1） |
| `cool_down` 写入 | 直接改 `chip->cool_down` | 经 `CHG_COMM` 的 **`COOL_DOWN` 投票器**（`USER_VOTER`，类型 Min）投票；写 `0` = 撤票交还 SMART_CHG（内核随即写回 `normal_cool_down=9` 等） |
| 内核投票约束 | 外部改回 0 时重写目标 | SMART_CHG / USB_VOTER 可投出**更严格**（数值更小）的值，min 投票生效；模块读回比目标小时记 `kernel_cap` 并尊重，不每 2 秒反复抢写 |
| 私有 SVOOC 档位 | 15 档（0xF 满速）回传 MCU，约 10W/档 | 单电芯走内核 `SVOOC_1_0` 表（1-3→2A、4→3A、5→4A … 11→10A … 14→12.6A），按本机 **100W 封顶为 11 档**（1 档≈20W、4 档≈30W、6 档≈50W、9 档≈80W、11 档≈100W），页面/预设/滑块自动变为 20–100W |
| 非私有协议档位 | 效果依内核表而定 | 实测内核 `cool_down_icl`：**1 档 1.2A / 2 档 1.5A / 3 档及以上 2.0A**；界面直接显示输入电流上限，不套用 10W/档 |
| 电流读数 | `battery/current_now`、`usb/current_now` 均有值 | 电池侧 `current_now` 正常（取绝对值）；UFCS/PPS 下 `usb/current_now`、`battery_log.wired_ibus_ma`、UCSI 均为 0（内核不提供输入电流），此时页面显示「充电器输入 ≈ 功率（V × ≤限流上限，按限流上限估算）」而不是误导性的 0.0A；`current_now` 为 0 时自动回退 `battery_log_content` 的 `ibat_ma` |
| 外部强制 | 无 | 检测 `/proc/oplus-votable/COOL_DOWN/force_active`，若为 1 则以 `force_val` 为准并提示（如其它模块强制接管） |
| 网页控制台 | WebUI X + busybox httpd | 本机 busybox httpd（`/data/adb/ksu/bin/busybox`，含 `httpd`/`setsid`）；装了 WebUI X 也可直接用 `webroot/` |

**与 `cvchg`（恒压充电控制 v2.2.0）共存**：该模块只在 UFCS / PPS 恒压阶段调流，SVOOC 激活时自动旁路；本模块只写 `cool_down` 与 `mmi_charging_enable`，不碰 `UFCS_CURR` / `PPS_CURR` / `PLC_FORCE_BUCK` 等投票器。SVOOC 下本模块限功率正常生效；UFCS / PPS 下两者都是限流上限，实际取更严者。检测到 `cvchg` 进程运行时，状态页与网页会给出提示；若它强制了 `COOL_DOWN`，本模块会让出并提示。

---

## 二、安装

1. 把 `ChargeLimit-v1.7.0.zip` 放到手机，在 Magisk / KernelSU / APatch 里「从本地安装」（模块显示名：**安如磐石**）。KernelSU 也可用 `ksud module install <zip>`；**升级后需重启一次**（KernelSU 会把新文件放在 `modules_update` 并提示「模块已更新」）。
2. 重启手机。重启后 `service.sh` 会自动拉起守护进程并生效（无需手动操作）。
3. 默认配置：**限制 30W**（150W 平台 = 档位 3；100W 单电芯平台 = 档位 4），充电上限关闭。

要求：已 root（Magisk / KernelSU / APatch），系统为 ColorOS / OxygenOS / realme UI（存在 `/sys/class/oplus_chg/battery/cool_down`）。

---

## 三、使用

### 1. Magisk / KernelSU 模块页「执行」按钮

每点一次按当前平台的预设循环切换：

- 150W 平台：`10W → 20W → 30W → 50W → 80W → 关闭（原厂满速） → 10W …`
- 100W 单电芯平台：`20W → 30W → 50W → 80W → 100W → 关闭（原厂满速 100W） → 20W …`

执行后会打印当前状态与实测功率。

### 2. 命令行（Termux / adb shell / 任意 root 终端）

```sh
su
CL=/data/adb/modules/chargelimit/bin/chargelimit
sh $CL                  # 状态
sh $CL set 30           # 目标 30W（150W 平台→档位 3；100W 单电芯→档位 4）
sh $CL set 50           # 目标 50W（档位 6）
sh $CL level 4          # 手动固定档位 4（跳过瓦数换算；100W 单电芯档位范围 1-11）
sh $CL level auto       # 回到按瓦数自动换算
sh $CL off              # 关闭限制，恢复原厂满速
sh $CL on               # 重新开启
sh $CL soc 80           # 可选：充到 80% 停止，回落到 77% 恢复
sh $CL soc off          # 关闭充电上限
sh $CL presets          # 档位与估算功率对照
sh $CL json             # 输出 JSON 状态（网页控制台同款数据）
sh $CL serve            # 启动本机网页控制台（默认 http://127.0.0.1:8899/）
sh $CL ui               # 启动网页控制台并用系统浏览器打开
sh $CL raw              # 打印原始节点值（排障）
sh $CL log 30           # 最近 30 条日志
sh $CL restore          # 关闭并还原所有节点
```

也可以把 `chargelimit` 复制/软链到 `/data/adb/magisk/` 之外任意 PATH 目录，或直接写全路径。

### 3. 配置文件

`/data/adb/chargelimit/config.conf`（改完 1–2 秒内自动生效）：

```ini
ENABLED=1          # 1=启用功率限制，0=关闭（原厂满速）
LIMIT_W=30         # 目标功率（瓦）：150W 平台 5–150；100W 单电芯平台 20–100
LEVEL=             # 手动档位：150W 平台 1–15；100W 单电芯 1–11；留空=按 LIMIT_W 自动
SOC_LIMIT=0        # 充电上限百分比，0=关闭；如 80
SOC_RESUME_GAP=3   # 停充后回落到 (SOC_LIMIT - 3)% 恢复
POLL=2             # 轮询间隔（秒）
APPLY_BCC=0        # 实验性：额外写 bcc_current 限流，默认关
BCC_MA=0           # APPLY_BCC=1 时的目标电流（mA）
HTTP_PORT=8899     # 本机网页控制台端口（仅监听 127.0.0.1），0=关闭
```

### 3.1 网页控制台

同一套界面有两种打开方式，任选其一：

**方式 A：WebUI X（推荐，v1.2.0 新增）**

- 模块自带 `webroot/` 目录（`index.html` + `config.json`），安装 WebUI X（`com.dergoogler.mmrl.wx`）后打开即可在列表里看到「安如磐石」，点进去就是控制台。
- WebUI X 版通过 `ksu.exec` 以 root 直接执行 `bin/chargelimit json` 和对应子命令（每 2 秒刷新），**不依赖 busybox httpd、不占端口、不需要浏览器**。
- 如果页面提示「读取失败 / 无法通过 WebUI 桥读取状态」，确认是从 WebUI X 中打开本模块并已授予 Root。

**方式 B：本机浏览器（busybox httpd + CGI）**

守护进程会自动用 root 管理器自带的 busybox `httpd`（Magisk `/data/adb/magisk/busybox`、KernelSU `/data/adb/ksu/bin/busybox`、APatch `/data/adb/ap/bin/busybox`）在 `127.0.0.1:8899` 启动一个本机网页控制台（**只监听回环地址，局域网/外网无法访问**）。新机未安装 WebUI X 时可直接用这种方式：

- 手机端：`su -c 'sh /data/adb/modules/chargelimit/bin/chargelimit ui'` 会直接调起系统浏览器打开。
- 电脑端（USB 调试）：`adb forward tcp:8899 tcp:8899`，然后在电脑浏览器打开 `http://127.0.0.1:8899/`。
- 页面每 1.5 秒自动刷新，通过 `www/cgi-bin/api`（CGI）读写状态，底层仍是 `bin/chargelimit` 子命令。

两种方式都可查看：电池侧实测功率、充电器输入功率/电压/电流、电量、温度、电池电压电流、**预估充电时间**、**充电协议/工作模式**、USB 端口类型与支持列表、**充电器档位/能力**、当前 `cool_down` 档位与目标档位；可直接操作开关、预设功率、滑块调功率、手动档位、充电上限、循环切换和还原。

### 3.2 电池健康与充电循环

页面（WebUI X 与浏览器版）和 `chargelimit status` 都会显示电池健康信息，数据全部来自系统/内核节点，不做估算：

| 显示项 | 数据来源 | 本机实测示例 | 说明 |
|---|---|---|---|
| 健康度 SOH | `/sys/class/oplus_chg/battery/battery_soh` | 97% | oplus 电量计给出的电池健康度（老化模型口径） |
| 充电循环 | `/sys/class/oplus_chg/battery/battery_cc` | 28 次 | oplus 电量计累计的充放电循环次数（内核日志 `batt_cc` 同源） |
| 满充容量 | `/sys/class/oplus_chg/battery/battery_fcc` | 4292 mAh | 当前电池实际满充容量 |
| 设计容量 | `/sys/class/oplus_chg/battery/design_capacity` | 4800 mAh | 出厂额定容量 |
| 容量保持率 | `battery_fcc ÷ design_capacity` | 89.4% | 实际可用容量占设计容量的比例 |
| 系统读数 | `/sys/class/power_supply/battery/cycle_count`、`health` | 5 次 / Good | Android 标准 power_supply 节点，计数口径与电量计不同，仅作参考 |

> SOH（97%）与容量保持率（89.4%）口径不同：前者是电量计的老化/健康模型输出，后者是当前满充容量与设计容量的直接比值，两者都列出供参考。
>
> 新机 PLR110 实测：SOH 100% · `battery_cc` 266 次 · `battery_fcc` 8300 mAh / `design_capacity` 8300 mAh（保持率 100%）· 系统 `cycle_count` 266 / `health=Good` — 口径一致，说明单电芯机型的电量计与系统读数同源。

### 3.3 充电协议与档位显示说明

| 显示项 | 数据来源 | 说明 |
|---|---|---|
| 充电协议/工作模式 | `oplus_chg/usb/fast_chg_type`（枚举：1 VOOC、2 SuperVOOC、3 PD、4 QC、5 PPS、6 UFCS、7 PE+2.0）、`ppschg_ing`、`voocchg_ing`，再回退到 `power_supply/usb/usb_type` 的方括号当前值 | 私有协议（VOOC / SuperVOOC）、公共协议（PD / PPS / QC / UFCS / PE+）、标准 USB（SDP / DCP / CDP） |
| USB 端口类型 | `/sys/class/power_supply/usb/usb_type`（方括号内为当前类型，其余为端口支持列表）、`ucsi-source-psy-*/usb_type` | 例如 `SDP/DCP/CDP/ACA/C/PD/PD_DRP/PD_PPS/BrickID` |
| 充电器档位/能力 | 私有闪充：驱动 `cool_down` 档位（150W 15 档 / 100W 单电芯 11 档，按平台显示估算功率）；公共/标准协议：`usb/voltage_max` × `usb/current_max` 协商上限 + UCSI 支持类型 | 内核未向用户态暴露完整 PDO 列表（无 `/sys/class/usb_power_delivery`），因此 PD/PPS 充电器只能显示当前协商上限，无法逐条列出 5V/9V/15V/20V 各档 |

> 说明：`cool_down` 的档位回传只在私有闪充（VOOC / SuperVOOC）协商时直接决定充电器输出功率；在 PD / QC / 电脑 USB 等模式下，SM8850 内核把档位映射为输入电流上限（1→1.2A / 2→1.5A / 3+→2.0A，已用内核日志 `oplus_wired_current_set: cool_down_icl=...` 实测确认），其它平台取决于驱动与充电器，**请以页面上的实测功率为准**。v1.4.0 起浏览器/WebUI X 页面会显示平台型号、电芯数、内核上限（`kernel_cap`）、外部强制（`voteforce`/`forced`）和 `cvchg` 运行状态。

### 3.4 预估充电时间（v1.6.0 新增）

页面主卡片底部和 `chargelimit status` 会显示**充到 80%**、**充满 100%**（开启充电上限时改为显示**充到上限 X%**）的预估剩余时间和预计到达时刻（`HH:MM`，跨天显示「次日 HH:MM」）。

- **算法**：`剩余时间 = (目标电量% × 满充容量 − 当前剩余容量) ÷ 平均充电电流`。
  - 满充容量取 `oplus_chg/battery/battery_fcc`（取不到时用 `design_capacity`），目标电量与当前电量用系统显示电量 `capacity`（`需补电量 = (目标% − 当前%) × 满充容量`）。不使用 `battery_rm`：SM8850 上 `battery_rm` 与 `battery_fcc` 量纲不一致（电量计内部满充容量约 7772mAh，sysfs `battery_fcc` 为 8300mAh），混用会高估约 15%。
  - 平均充电电流由守护进程对电池侧 `current_now`（取绝对值）做约 45 秒的指数滑动平均（EMA），每 `POLL` 秒更新一次，平滑 UFCS / PPS 下的电流波动；守护进程未运行时退回瞬时电流。结果写入状态文件 `ema_ibat / ema_ts`，`raw` 命令的 `[eta]` 段可查看。
  - 已经达到目标电量时显示「已到达」（JSON 中为 `-1`）；未在充电或无电流读数时显示 `—`（JSON 中为 `0`）。
- **JSON 字段**：`avg_ma`（平均电流）、`eta_80_min / eta_80_at`、`eta_100_min / eta_100_at`、`eta_soc_limit / eta_soc_min / eta_soc_at`。
- **局限**：这是**线性估算**。快充后段（尤其 80% 以后）会进入恒压阶段，电流逐渐下降，实际充满时间通常会比线性估算略长；温度变化、亮屏使用、系统温控降档也会让估算值跳动。仅供参考，请勿当作精确倒计时。

### 3.5 强制锁定 cool_down（v1.7.0 新增）

**背景**：SM8850 / ColorOS 16 上，内核的 SMART_CHG（原厂智能充电）会周期性重新设置 `normal_cool_down`（常见 7 / 9 / 12），把 `cool_down` 从模块写入的目标档位放宽回原厂档位，模块随后再收紧，表现为页面「当前 cool_down 档位」偶尔跳到 7、提示里出现「更严格的 cool_down=7」之类的误报（v1.6.0 及以前）。

**做法**：模块现在通过内核投票器的强制开关把 `cool_down` 锁死在目标档位：

- 读取 `/proc/oplus-votable/COOL_DOWN/force_val` 与 `force_active`：先写 `force_val=目标档位`，再写 `force_active=1`。内核 `oplus_chg_voter.c` 在 `force_active=1` 时 `get_effective_result()` 直接返回 `force_val`，其它投票者（SMART_CHG 的 `normal_cool_down` 等）的投票不再改变实际 `cool_down`（`vote()` 里 `!votable->force_active` 时才会调用回调）。
- 同时仍写入 `battery/cool_down`（USER_VOTER）作为解锁后的回退值；关闭限制、`restore`、卸载、电池温度超出 0–45℃ 时自动释放 `force_active=0`，交还原厂温控。
- 若检测到其它模块改写了 `force_val`（如 cvchg 接管），本模块会释放自己的锁并让出，不与其争抢；`json` 新增 `locked`、`our_force`，`status` 新增「锁定状态」行，页面提示修正为「已强制锁定…系统 / 内核无法再放宽」。
- 兼容性：没有 `/proc/oplus-votable/COOL_DOWN` 的旧平台自动退回原来的直接写 `battery/cool_down` 方式。

### 4. 档位对照（估算）

**150W 双电芯平台（旧机 PGP110）**

| cool_down | 估算功率 | 说明 |
|---|---|---|
| 0 | 150W | 不限（内核默认回 0xF） |
| 1 | 10W | 约等于 ColorOS「仅 10W 充电」 |
| 2 | 20W | |
| 3 | 30W | 默认 |
| 4 | 40W | |
| 5 | 50W | |
| 6–14 | 60–140W | 每档约 +10W |
| 15 | 150W | 满速上限 |

**100W 单电芯平台（PLR110 / SM8850，按内核 `SVOOC_1_0` 表 × 10V 估算）**

| cool_down | 适配器电流 | 估算功率 | 说明 |
|---|---|---|---|
| 0 | 默认 0xF | 100W | 不限（原厂满速） |
| 1–3 | 2.0A | 20W | 最低档 |
| 4 | 3.0A | 30W | 默认（目标 30W） |
| 5 | 4.0A | 40W | |
| 6 | 5.0A | 50W | |
| 7 | 6.0A | 60W | |
| 8 | 7.0A | 70W | |
| 9 | 8.0A | 80W | |
| 10 | 9.0A | 90W | |
| 11 | 10.0A | 100W | 本机满速上限 |

非 SuperVOOC 充电器（PD / PPS / UFCS / QC / 电脑 USB）下，`cool_down` 通过驱动内的 `cool_down_current_limit_*` 表限制输入电流：SM8850（`canoe`）实测为 **1 档 1.2A / 2 档 1.5A / 3 档及以上 2.0A**（9V 时约 10.8W / 13.5W / 18W，20V 时约 24W / 30W / 40W）。因此「目标 30W → 档位 4」在非私有协议下受 2.0A 输入限流，实际功率以页面实测为准。

> **关于输入电流显示为 0**：SM8850 在 UFCS / PPS 快充下，内核只通过 `usb` power_supply 提供输入电压，`current_now`、`battery_log.wired_ibus_ma`、UCSI `current_now` 均为 0（驱动层没有把输入电流暴露到 sysfs）。v1.5.1 起页面会把这种情况显示为 `7.9V × ≤2.0A（按限流上限估算）` 并标注估算，电池侧功率/电流仍为实测值（`battery/current_now`，取绝对值）。

---

## 四、验证与排障

- 插原装充电器（150W / 100W），观察模块描述栏 / `chargelimit status` 的「实测功率」。目标 30W 档应稳定在 25–32W 左右（电池侧读数）。
- 如果实测明显高于/低于预期：用 `chargelimit level N` 微调，找到体感合适的档位后写进 `LEVEL=`。
- 若发现限制未生效：先 `chargelimit raw` 看 `[votable/COOL_DOWN]` 段（`status`、`force_active`、`force_val`）与 `cool_down` 是否等于目标值。新机上写 `0` 后内核 SMART_CHG 会重新投票（dmesg 出现 `oplus_comm_cool_down_vote_callback: cool_down=-22`、`set normal_cool_down=9`），这是「撤票还原」的正常表现，不是写入失败。若 `force_active=1`，说明其它模块（如 cvchg）正在强制接管，本模块会让出。
- 想临时恢复满速：`chargelimit off`（或把 `ENABLED=0`）。
- 日志：`/data/adb/chargelimit/log`。

---

## 五、卸载

在 Magisk / KernelSU 里移除模块并重启即可。卸载脚本会先停止守护进程并把 `cool_down` 写回 0（KernelSU 上等于撤回 `USER_VOTER`，内核 SMART_CHG 自动接管）、`mmi_charging_enable` 写回 1，然后删除 `/data/adb/chargelimit`。可再执行 `ksud module uninstall chargelimit`（KernelSU）或 `ksud module undo-uninstall chargelimit` 撤销卸载标记。

---

## 六、风险提示

- 本模块只写入内核已公开的充电控制节点，不修改分区、不刷内核，风险低；但任何改动充电行为的工具都可能因系统版本差异而失效或表现不同。
- 不要同时使用多个会写 `cool_down` / `mmi_charging_enable` 的模块，可能互相覆盖。
- 长期使用低功率充电会明显延长充电时间；建议按需选择档位（日常 30W 左右，急用再切高）。
- **新机当前为「伪回锁」状态**：本模块不刷机、不解锁/回锁、不刷内核、不触发 fastboot，只写 sysfs 节点与 `/data/adb` 模块目录，不影响该状态。**不要在这台机器上做 OTA 或刷写操作**，否则可能导致 root 丢失或启动异常；如确需升级，请先完整备份并确认 KernelSU 的注入方案可恢复。OTA 后也不要想当然地认为模块仍生效，先看 `chargelimit status` 的实测功率。

---

## 七、常见问题

<details>
<summary><b>Q1：为什么页面显示的「实测功率」和目标瓦数不一致？</b></summary>

A：档位与瓦数的换算来自驱动档位-电流表（150W 双电芯约 10W/档；100W 单电芯按 `SVOOC_1_0` 表 × 10V 估算），不同充电器、电量阶段与协议（VOOC / UFCS / PPS / PD）下实际功率会不同，且后段恒压会自然降流。请以页面「实测功率」为准；偏差较大时可用 `chargelimit level <档位>` 手动校准并写入 `LEVEL=`。

</details>

<details>
<summary><b>Q2：SM8850 上为什么 UFCS / PPS 充电时输入电流显示 0？</b></summary>

A：该平台内核未把输入电流暴露到 sysfs（`usb/current_now`、`battery_log.wired_ibus_ma`、UCSI 均为 0）。v1.5.1 起页面显示 `电压 × ≤限流上限（按限流上限估算）` 并标注估算，电池侧 `current_now` 仍为实测值。

</details>

<details>
<summary><b>Q3：cool_down 档位偶尔跳回 7 / 9 / 12 是写入失败吗？</b></summary>

A：不是。v1.7.0 起在有 `COOL_DOWN` 投票器的平台通过 `force_val` + `force_active=1` 直接锁死档位，系统 SMART_CHG 无法再放宽；旧平台或检测不到投票器时退回每轮轮询重写。若 `force_active=1`，可能是其它模块（如 cvchg）强制接管，本模块会让出并提示，可用 `chargelimit raw` 查看 `[votable/COOL_DOWN]` 段。

</details>

<details>
<summary><b>Q4：预估充满时间准吗？</b></summary>

A：这是基于约 45 秒指数滑动平均电流的**线性估算**，未建模 80% 后的恒压降流阶段，实际充满通常略长；温度变化、亮屏使用与系统温控降档也会让估算跳动，仅供参考。

</details>

<details>
<summary><b>Q5：可以同时用其它充电控制 / 恒压限流模块吗？</b></summary>

A：本模块只写 `cool_down` 与 `mmi_charging_enable`，不碰 `UFCS_CURR` / `PPS_CURR` 等投票器。与 `cvchg` 共存时 SVOOC 下本模块生效、UFCS/PPS 下两者取更严者；但不要叠加多个同时写 `cool_down` 的模块，以免互相覆盖。

</details>

<details>
<summary><b>Q6：怎么临时恢复原厂满速或彻底卸载？</b></summary>

A：临时恢复执行 `chargelimit off`（或 `ENABLED=0`）；彻底卸载在 Magisk / KernelSU 中移除模块并重启，`uninstall.sh` 会还原 `cool_down=0`、`mmi_charging_enable=1` 并删除 `/data/adb/chargelimit`。

</details>
