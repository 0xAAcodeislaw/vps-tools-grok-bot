# Changelog

## 2.0.0 - vps-tools-grok-bot

基于上游 [0xAAcodeislaw/vps-tools](https://github.com/0xAAcodeislaw/vps-tools) `f1a1783` 的独立维护版本。功能菜单保持兼容，同时完成安全与可靠性重写。

### 结构

- 将单文件 `vps.sh` 拆分为 `lib/` 与 `modules/`，并提供 `scripts/bundle.sh` 生成单文件 `dist/vt`。
- 新增 `scripts/install.sh`，安装到 `/usr/local/lib/vps-tools` 与 `/usr/local/bin/vt`。

### 行为改进

- 第三方测试脚本改为 HTTPS 下载到临时文件，确认后再执行，不再直接 `curl | bash`。
- Docker 官方安装脚本改为先下载再执行。
- `daemon.json` 使用 `jq` 合并，避免覆盖已有配置。
- SSH 端口/认证优先写入 `/etc/ssh/sshd_config.d/99-vps-tools.conf`，修改前备份并用 `sshd -t` 校验。
- 关闭密码登录前要求 `authorized_keys` 至少有一把有效公钥。
- DNS 在 systemd-resolved 环境下写入 drop-in，避免直接覆盖会被还原的 `resolv.conf`。
- 防火墙、Hosts、包名、主机名、时区、公钥 URL 等输入增加校验。
- `/tmp` 清理仅删除超过 7 天的普通文件，不再无差别 `-delete`。
- 不再自动删除 dpkg lock 文件。
- 系统清理不再执行 `pacman -Scc` 与 `rm -rf /var/cache/apk/*`。
- 自动更新改为调用已安装的 `vt upgrade --yes`，不再用 cron 直接覆盖二进制。
- 支持 `--yes` / `--no-clear` / `--no-color` / `version`。

### 兼容性

- 交互菜单编号、回车返回上一级、CLI 子命令与上游保持一致。
- 需要 Bash 4+。
- 默认自更新地址为 `https://raw.githubusercontent.com/0xAAcodeislaw/vps-tools-grok-bot/main`，可通过 `VPS_RAW_BASE` 覆盖。

## 2.0.1 - live-test fixes

- `scripts/lint.sh` 在缺少 `shellcheck` 时默认警告并继续；`--strict` 或 `LINT_STRICT=1` 时仍失败。
- 拥塞算法 / qdisc 优先读取 `/proc/sys`，非 root 且 PATH 不含 `/usr/sbin` 时也能显示真实值。
- 系统更新、系统清理、基础工具批量安装增加确认；打开防火墙菜单不再自动安装 `iptables`。
- Docker 镜像 / 网络 / 卷子菜单与容器子菜单一样显示安装与运行状态。
