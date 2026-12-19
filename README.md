# vps-tools-grok-bot (vt)

轻量级 Linux VPS 运维工具箱。本仓库是 [0xAAcodeislaw/vps-tools](https://github.com/0xAAcodeislaw/vps-tools) 的独立维护版本，发布于 [0xAAcodeislaw/vps-tools-grok-bot](https://github.com/0xAAcodeislaw/vps-tools-grok-bot)：保留原工具箱的核心能力与中文交互菜单，并针对安全性、可靠性和可维护性做了全面审计与重写。

借鉴自 [kejilion/sh](https://github.com/kejilion/sh)，去除了广告、数据统计上报及过重的建站/面板/游戏服务等功能，保留最常用、最核心的 VPS 日常管理能力。

## 特点

- **轻量完整**：覆盖系统信息、更新清理、常用工具、BBR、Docker、测试脚本与系统工具，零广告、零埋点上报。
- **快捷返回**：每一层子菜单均支持 **直接按回车** 返回上一级菜单（无需输入 `0`）。
- **多发行版兼容**：自动识别 `apt` (Debian/Ubuntu)、`dnf`/`yum` (RHEL/CentOS/Rocky/Alma)、`apk` (Alpine)、`pacman` (Arch)、`zypper` (openSUSE)。
- **支持 CLI 子命令**：除交互式菜单外，支持 `vt info`、`vt update`、`vt clean` 等直达命令。
- **更安全的默认行为**：输入校验、临时文件清理、SSH 配置备份与 `sshd -t` 回滚、第三方脚本先下载确认再执行。
- **模块化源码 + 单文件发行版**：日常开发使用 `lib/` 与 `modules/`，远程安装可使用 `dist/vt`。

## 快速开始

需要 **Bash 4+** 与 root 权限（查询类功能除外）。

### 从本仓库安装（推荐）

```bash
git clone https://github.com/0xAAcodeislaw/vps-tools-grok-bot.git
cd vps-tools-grok-bot
sudo bash scripts/install.sh
vt
```

安装后：

- 命令：`/usr/local/bin/vt`
- 库文件：`/usr/local/lib/vps-tools`

### 单文件运行

```bash
sudo bash dist/vt
```

首次以 `root` 运行源码树时，会尝试调用 `scripts/install.sh` 安装快捷命令 `vt`。

### 远程安装说明

上游仓库提供了 `curl | bash` 风格的一键命令。本版本默认改为更稳妥的本地/单文件安装。远程自更新默认从本仓库拉取：

```bash
export VPS_RAW_BASE="https://raw.githubusercontent.com/0xAAcodeislaw/vps-tools-grok-bot/main"
```

也可下载单文件发行版后运行：

```bash
curl -fsSL https://raw.githubusercontent.com/0xAAcodeislaw/vps-tools-grok-bot/main/dist/vt -o /tmp/vt
sudo bash /tmp/vt
```

脚本更新菜单会从 `${VPS_RAW_BASE}/dist/vt` 拉取新版本，并在 `bash -n` 校验通过后替换 `/usr/local/bin/vt`。

## 功能列表

1. **系统信息查询**：主机名、系统/内核版本、虚拟化类型、CPU 型号与实时占用、内存/Swap/磁盘、TCP/UDP 连接数、网卡累计流量、BBR 状态、公网 IPv4/IPv6、地理位置、DNS、时区与运行时长。
2. **系统更新**：一键更新全系统软件包。
3. **系统清理**：清理包管理器缓存、孤立依赖、systemd 日志及 `/tmp` 下超过 7 天的普通文件，并汇报释放空间。
4. **基础工具**：可视化展示常用工具（`curl`、`wget`、`sudo`、`socat`、`htop`、`iftop`、`tmux`、`btop`、`ncdu`、`fzf`、`vim`、`nano`、`git`、`jq`、`mtr`、`lsof` 等）安装状态，支持单个安装、一键装必备、全部安装与卸载。
5. **BBR 管理**：开启原版 BBR (`fq` / `fq_pie`)、关闭 BBR、Debian/Ubuntu x86_64 一键管理 XanMod BBRv3 内核、Linux 内核网络参数场景调优（高性能 / Web 高并发 / 均衡 / 还原）。
6. **Docker 管理**：自动区分国内/海外安装 Docker、全局状态查看、容器/镜像/网络/卷子菜单管理、清理无用资源、配置国内镜像加速源、编辑 `daemon.json`、开启/关闭 IPv6、彻底卸载。
7. **测试脚本合集**：集成 IP 质量体检 (`IP.Check.Place`)、流媒体与 ChatGPT 解锁检测、NetQuality、NextTrace 回程路由、backtrace、Speedtest、YABS、GB5、Bench.sh、融合怪 ECS、NodeQuality 等常用测试。执行前会提示来源并要求确认。
8. **系统工具**：自定义启动快捷键、修改密码、修改 SSH 端口、SSH 密钥/密码登录管理（支持 GitHub/URL 导入公钥）、DNS 优化、IPv4/IPv6 优先级切换、端口占用查看、Swap 管理、时区调整、iptables 防火墙管理、主机名、crontab 定时任务、Hosts 解析、Fail2ban SSH 防护、随机密码/UUID 生成器、命令历史、重启与卸载。
9. **脚本更新**：检测最新版本并校验语法后更新，支持开启/关闭每日自动更新。

## 命令行直达

```bash
vt                      # 打开交互式主菜单
vt info                 # 直接输出系统信息
vt update               # 执行系统更新
vt update --yes         # 非交互系统更新
vt clean                # 执行系统清理
vt tools                # 进入基础工具管理
vt bbr                  # 进入 BBR 管理
vt docker               # 进入 Docker 管理
vt test                 # 进入测试脚本合集
vt sys                  # 进入系统工具
vt upgrade              # 进入脚本更新
vt version              # 查看版本
vt --help               # 查看帮助
```

全局选项：`--yes` / `-y`、`--no-clear`、`--no-color`、`--noninteractive`。

## 目录结构

```text
vps.sh                 源码树入口
lib/                   公共库（日志、校验、包管理、网络）
modules/               功能模块
scripts/install.sh     安装到 /usr/local
scripts/bundle.sh      生成单文件 dist/vt
scripts/lint.sh        bash -n + shellcheck
tests/                 单元测试与冒烟测试
dist/vt                单文件发行版
CHANGELOG.md           相对上游的行为变化
```

## 开发与验证

```bash
bash scripts/bundle.sh
bash scripts/lint.sh
# 缺少 shellcheck 时默认警告并继续；CI 可用：
# bash scripts/lint.sh --strict
# LINT_STRICT=1 bash scripts/lint.sh
bash tests/unit_test.sh
bash tests/smoke_test.sh
# 或一次性执行：
bash tests/run.sh
```

测试不会改动系统软件包、防火墙或 SSH 配置。

## 相对上游的主要改进

详见 [CHANGELOG.md](CHANGELOG.md)。摘要如下：

- 修复未 quoting、危险 `eval`、盲目删除 dpkg lock、过宽的 `/tmp` 删除等安全与可靠性问题。
- SSH / DNS / Docker / 防火墙操作增加校验、备份与失败回滚。
- 第三方脚本改为下载、确认、再执行。
- 抽出共享库，避免 2000+ 行单文件难以维护。

## 注意

- 修改 SSH、防火墙、内核与 Docker 属于高风险操作，请在有带外控制台或备用登录方式时使用。
- 关闭 SSH 密码登录前，请确认密钥可以登录。
- 清空 iptables 可能影响 Docker 网络。
- LXC / OpenVZ 等受限虚拟化环境可能无法启用 BBR 或 Swap，脚本会给出提示而不是强行失败退出。
- Alpine 等默认没有 Bash 的系统，请先安装 `bash`。
