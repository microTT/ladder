# AWS 私有 WireGuard 出口节点（面向 Clash Verge / mihomo）实现设计文档

版本：v1.1  
状态：可直接交给 Codex CLI 实现  
目标读者：Codex CLI、应用开发工程师、基础设施实现者

---

## 1. 这次优化后的目标

本次不再假设“新建一台专用 EC2”是唯一方案，而是同时支持两种模式：

### 模式 A：独立 EC2（推荐，风险最低）
- Terraform 新建一台专用 AWS EC2
- 在该实例上部署 WireGuard
- 适合长期使用、最不容易影响现有业务

### 模式 B：已有 EC2 原地部署（本次重点）
- Codex CLI 通过你放在仓库中的 `.pem` 文件 SSH 登录现有 AWS Linux 服务器
- 在现有服务器上**尽量以 Docker Compose 容器化方式**部署 WireGuard 出口服务
- 尽量不碰现有应用，不改业务容器，不改已有 Nginx/Node/数据库配置

> 关键纠偏：
> “在已有业务服务器上加一个代理/隧道出口”**不可能做到绝对零侵入**。因为它本质上仍然涉及 UDP 端口、网络转发、容器网络或主机内核能力。我们能做的是**把影响范围限制到最小**，而不是承诺“完全不动环境”。

---

## 2. 最终建议

### 2.1 最稳妥建议
如果你允许额外开一台小规格 EC2，**优先选模式 A**。

原因很直接：
- 网络类服务天然更容易碰到主机网络栈
- 你当前服务器已经跑着其他应用
- 把代理能力塞进现有业务机，会引入“网络侧变更影响业务”的额外风险

### 2.2 如果必须使用现有服务器
则采用下面的策略：

1. **Codex 只通过 SSH 远程执行**，不要求在云机上手工操作。
2. **部署单独目录**，例如 `/opt/private-wg-proxy`。
3. **使用 Docker Compose 管理服务**，不要把 WireGuard 直接装成宿主机 systemd 主服务。
4. **优先使用 userspace WireGuard（wireguard-go）容器方案**，减少对宿主机内核模块和系统服务的侵入。
5. **不修改现有 Docker 项目**，不复用现有 compose 文件，不改现有网络。
6. **只开放一个新的 UDP 端口**，默认 `51820/udp`。
7. **所有变更必须幂等**，可重复执行，可回滚，可独立停止。

---

## 3. 本次实现范围

### In Scope
- Codex CLI 读取仓库内的部署文档和脚本
- 使用 `.pem` 文件 SSH 到远程 EC2
- 远程部署一个独立的 Docker Compose 项目
- 通过容器运行 WireGuard 服务端
- 为单个客户端生成 Clash Verge / mihomo 配置
- 提供预检查、部署、校验、回滚、卸载脚本

### Out of Scope
- 多用户、多客户端注册平台
- HTTP/SOCKS 开放代理
- 混淆协议
- 面板化管理后台
- 与现有业务容器做强耦合整合
- 自动修改你现有业务防火墙策略之外的大范围系统重构

---

## 4. Codex CLI 的工作方式

Codex CLI 运行在你的本地终端里，能读取和修改当前目录代码，并执行命令。项目级 `AGENTS.md` 会在它开工前被读取，因此本项目要把所有“不要碰现有业务环境”的约束写进 `AGENTS.md`。官方文档也建议用 `AGENTS.md` 给 Codex 提供项目级规则。  

### 4.1 SSH 约定

你会把 `.pem` 文件放在仓库目录下。推荐固定位置：

```text
.secrets/ssh/aws-server.pem
```

并确保：

```text
.secrets/
out/
.terraform/
*.tfstate*
```

都被 `.gitignore` 忽略。

### 4.2 Codex 远程执行原则

Codex 不应直接“随意连服务器后探索式操作”，而应只通过仓库内脚本操作：

- `scripts/remote_preflight.sh`
- `scripts/remote_deploy.sh`
- `scripts/remote_status.sh`
- `scripts/remote_render_client.sh`
- `scripts/remote_rollback.sh`
- `scripts/remote_uninstall.sh`

也就是说：

**Codex 改仓库文件 -> 运行本地脚本 -> 脚本通过 SSH 执行远程动作**

而不是：

**Codex 手写一堆临时 SSH 命令直接上生产机乱改**

---

## 5. 为什么这次改成 Docker Compose 方案

Docker 官方文档说明，Docker bridge 网络本身会创建用于端口发布、隔离和 NAT 的防火墙规则；同时 Docker 也支持把数据持久化到 volume 或 bind mount。用 Compose 可以把这组部署收敛为一个独立项目，更容易独立启动、停止、删除。  

但是必须说清楚：

- **容器化 ≠ 完全不碰主机网络**
- Docker 在 Linux 上本来就会处理自己的防火墙/NAT 规则
- 网络服务即使用容器运行，也仍然会占用宿主机端口

因此，容器化在这里的价值主要是：

1. **隔离应用文件和运行时依赖**
2. **用一个独立 compose 项目管理生命周期**
3. **降低对宿主机包管理和 systemd 的侵入**
4. **方便回滚和清理**

而不是“完全隔离网络影响”。

---

## 6. 最小侵入架构（模式 B）

```text
本地仓库
├─ Codex CLI
├─ .secrets/ssh/aws-server.pem
├─ scripts/*.sh
├─ docker/wireguard-go/
└─ out/
        │
        │ ssh -i .secrets/ssh/aws-server.pem
        ▼
现有 AWS EC2
├─ 现有业务应用（不改）
├─ Docker Engine / Docker Compose
└─ /opt/private-wg-proxy/
   ├─ compose.yaml
   ├─ .env
   ├─ config/
   │  ├─ server_private.key
   │  ├─ server_public.key
   │  └─ wg0.conf
   ├─ state/
   └─ logs/
        │
        ▼
WireGuard 容器（独立项目）
  - userspace wireguard-go
  - /dev/net/tun
  - CAP_NET_ADMIN
  - UDP 51820 published
  - 单客户端 peer
```

### 6.1 为什么优先 userspace WireGuard

WireGuard 官方文档说明，除了 Linux 内核实现外，也可以使用 `wireguard-go` 这样的 userspace 实现；当文档中原本写 `ip link add wg0 type wireguard` 时，在 userspace 实现里可以改为 `wireguard-go wg0`。  

本项目优先 userspace 方案的原因：
- 尽量减少对宿主机“必须安装 WireGuard 内核工具链”的要求
- 尽量避免把 WireGuard 直接作为宿主机 systemd 服务安装
- 更适合封装进专用容器

代价：
- 性能通常不如内核态 WireGuard
- 实现复杂度略高

对于“个人自用出口节点”通常是可接受的。

---

## 7. 远程主机最小变更清单

模式 B 下，**允许的宿主机变更**仅限以下内容：

1. 安装 Docker Engine / Docker Compose（若缺失）
2. 创建部署目录 `/opt/private-wg-proxy`
3. 新增一个 compose 项目
4. 暴露一个 UDP 端口，例如 `51820/udp`
5. 挂载 `/dev/net/tun`
6. 使用 Docker volume 或受控 bind mount 持久化配置
7. 必要时创建一个非常有限的 systemd unit，用于 `docker compose up -d` 自启动（可选）

**禁止的默认动作：**
- 修改现有应用的 compose 文件
- 修改现有应用容器网络
- 重启整台服务器
- 升级系统所有包
- 关闭宿主机防火墙
- 替换已有 Nginx / iptables 主策略
- 修改 SSH 主配置
- 改动现有业务目录权限

---

## 8. 部署前置检查（Codex 必须先做）

在任何远程变更前，Codex 必须先执行只读预检查。

### 8.1 必查项

1. SSH 能否登录
2. 当前用户是否具备 `sudo` 权限
3. Docker 是否已安装
4. Compose v2 是否可用
5. `51820/udp` 是否已被占用
6. `/dev/net/tun` 是否存在
7. 服务器可用磁盘空间是否足够
8. 服务器是否已经运行其他 Docker 项目
9. 当前外网网卡名
10. 当前公网 IP
11. 是否存在宿主机级 UFW / nftables / iptables 限制

### 8.2 预检查输出

必须生成：

```text
out/remote-preflight-report.txt
```

至少包含：
- 主机名
- 系统版本
- Docker/Compose 状态
- 端口占用结果
- 风险提示
- 是否允许进入部署阶段

---

## 9. 目录设计

```text
repo/
├─ AGENTS.md
├─ README.md
├─ .gitignore
├─ docs/
│  └─ aws-wireguard-clash-design.md
├─ .secrets/
│  └─ ssh/
│     └─ aws-server.pem
├─ config/
│  ├─ deploy.env.example
│  └─ client.env.example
├─ docker/
│  └─ wireguard-go/
│     ├─ Dockerfile
│     ├─ entrypoint.sh
│     └─ healthcheck.sh
├─ scripts/
│  ├─ local_generate_client_keys.sh
│  ├─ remote_preflight.sh
│  ├─ remote_install_docker.sh
│  ├─ remote_deploy.sh
│  ├─ remote_status.sh
│  ├─ remote_fetch_server_pubkey.sh
│  ├─ render_clash_yaml.py
│  ├─ remote_rollback.sh
│  └─ remote_uninstall.sh
├─ remote/
│  ├─ compose.yaml.tmpl
│  ├─ wg0.conf.tmpl
│  ├─ env.tmpl
│  └─ install/
│     └─ bootstrap.sh
├─ out/
│  ├─ remote-preflight-report.txt
│  ├─ clash-node.yaml
│  ├─ clash-full.yaml
│  └─ server-info.txt
└─ Makefile
```

---

## 10. 配置设计

### 10.1 本地部署配置 `config/deploy.env`

```dotenv
SSH_HOST=1.2.3.4
SSH_PORT=22
SSH_USER=ubuntu
SSH_KEY_PATH=.secrets/ssh/aws-server.pem
REMOTE_APP_DIR=/opt/private-wg-proxy
WG_LISTEN_PORT=51820
WG_TUNNEL_CIDR=10.66.66.0/24
WG_SERVER_IP=10.66.66.1/24
WG_CLIENT_IP=10.66.66.2/32
WG_CLIENT_ALLOWED_IPS=0.0.0.0/0
WG_PERSISTENT_KEEPALIVE=25
CLIENT_NAME=default-client
DOCKER_IMAGE_NAME=private/wireguard-go-server
DOCKER_IMAGE_TAG=latest
```

### 10.2 远程 `.env`

```dotenv
WG_LISTEN_PORT=51820
WG_INTERFACE=wg0
WG_SERVER_ADDR=10.66.66.1/24
WG_CLIENT_ALLOWED_IP=10.66.66.2/32
```

---

## 11. 容器设计

### 11.1 容器运行方式

默认使用单独的 Compose 项目：

```yaml
services:
  wireguard:
    image: private/wireguard-go-server:latest
    container_name: private-wg-proxy
    restart: unless-stopped
    cap_add:
      - NET_ADMIN
    devices:
      - /dev/net/tun:/dev/net/tun
    ports:
      - "51820:51820/udp"
    volumes:
      - ./config:/app/config
      - ./state:/app/state
      - ./logs:/app/logs
    env_file:
      - .env
```

### 11.2 设计要点

- 不使用 host network
- 只发布 1 个 UDP 端口
- 只挂载需要的目录
- 不挂整个宿主机根目录
- 不给 privileged
- 只加 `NET_ADMIN`
- 仅在必须时考虑额外 capability

### 11.3 NAT 处理策略

优先在**容器内**完成从 WireGuard 隧道网段到容器出口网卡的 NAT，使宿主机只看到来自容器 bridge 网络的普通流量。这样可以尽量减少手写宿主机 iptables 规则。

若该路径因宿主机策略失败，再退回到“明确受控的宿主机 NAT 规则”模式，但该模式必须：
- 单独记录
- 单独回滚
- 不修改现有自定义链

---

## 12. 客户端密钥与配置生成

### 原则
- 客户端私钥只在本地生成
- 不上传到远程主机
- 不写入日志
- 不写入 git

### 流程
1. 本地生成 `client_private.key` / `client_public.key`
2. 将 `client_public.key` 渲染到远程 `wg0.conf`
3. 远程部署容器并启动
4. 拉取 `server_public.key`
5. 本地渲染 Clash YAML

### 输出文件
- `out/clash-node.yaml`
- `out/clash-full.yaml`
- `out/server-info.txt`

---

## 13. Codex 必须遵守的远程安全规则

1. **先预检查，再部署**
2. **所有远程写操作都必须通过仓库脚本**
3. **不允许直接手写 ad-hoc 远程命令修改生产环境**
4. **不允许删除与 `/opt/private-wg-proxy` 无关的路径**
5. **不允许停止现有非本项目容器**
6. **不允许执行系统升级类命令**，例如 `apt upgrade -y`
7. **不允许重启主机**
8. **任何失败都必须留下状态报告**
9. **所有回滚动作仅回滚本项目创建的资源**

---

## 14. 脚本职责

### `scripts/remote_preflight.sh`
只读检查，输出报告。

### `scripts/remote_install_docker.sh`
仅在 Docker 缺失时使用；已存在则不重复安装。

### `scripts/local_generate_client_keys.sh`
本地生成客户端密钥到 `.secrets/client/`。

### `scripts/remote_deploy.sh`
把模板文件渲染后上传到远程目录，再执行：

```bash
docker compose pull || true
docker compose build
docker compose up -d
```

### `scripts/remote_status.sh`
输出：
- compose 状态
- 容器日志尾部
- 监听端口
- 容器内 wg 状态

### `scripts/remote_fetch_server_pubkey.sh`
通过 SSH 读取远程 server public key 到本地 `out/`。

### `scripts/render_clash_yaml.py`
根据本地客户端私钥和远程 server public key 渲染 Clash 配置。

### `scripts/remote_rollback.sh`
仅回滚最近一次未完成部署产生的中间文件与 compose 状态。

### `scripts/remote_uninstall.sh`
只删除：
- `/opt/private-wg-proxy`
- 本项目 compose 容器
- 本项目 volume（如果有）

不触碰其他项目。

---

## 15. Makefile 目标

```Makefile
preflight
install-docker
gen-client-keys
deploy
status
fetch-server-pubkey
render-client
rollback
uninstall
all
```

推荐顺序：

```bash
make preflight
make gen-client-keys
make deploy
make status
make fetch-server-pubkey
make render-client
```

---

## 16. 验收标准

### 本地侧
- `out/clash-node.yaml` 生成成功
- `out/clash-full.yaml` 生成成功
- 本地私钥未进入 git 状态

### 远程侧
- `docker compose ps` 显示服务正常
- `ss -lunp` 能看到 `51820/udp`
- 容器可读取配置并启动

### 联通性
- Clash Verge 导入配置无语法错误
- 客户端连接后，服务端可观察到握手
- 客户端出口 IP 变成该 EC2 的公网 IP

### 环境保护
- 现有业务容器列表不发生减少
- 现有业务端口不被占用
- 未改动非项目目录

---

## 17. 风险与回退

### 风险 1：Docker 不存在
处理：预检查发现后，显式询问是否允许安装；若不允许，则停止。

### 风险 2：`/dev/net/tun` 不可用
处理：停止部署，输出失败报告，不做强装。

### 风险 3：端口冲突
处理：允许修改 `WG_LISTEN_PORT`，重新部署。

### 风险 4：宿主机安全策略阻止容器 UDP/NAT
处理：输出报告，切换到“专用 EC2 模式”作为首选替代。

### 风险 5：容器方案性能不足
处理：后续可升级到“专用 EC2 + 内核态 WireGuard”。

---

## 18. 分阶段实现顺序（给 Codex）

### Phase 1：仓库骨架
- 建立目录结构
- 写 `.gitignore`
- 写 `README.md`
- 写 `AGENTS.md`

### Phase 2：本地与远程脚本框架
- SSH 封装
- 预检查脚本
- 状态脚本
- 本地密钥脚本

### Phase 3：容器化实现
- Dockerfile
- entrypoint
- Compose 模板
- WireGuard 配置模板

### Phase 4：配置渲染
- server public key 拉取
- Clash YAML 生成
- 输出文件整理

### Phase 5：回滚与卸载
- rollback
- uninstall
- README 验收流程

---

## 19. 明确给 Codex 的一句话任务定义

> 在不影响现有业务应用的前提下，使用仓库内 `.pem` 通过 SSH 连接现有 AWS EC2，把一个独立的、可回滚的 Docker Compose WireGuard 服务部署到 `/opt/private-wg-proxy`，并在本地生成 Clash Verge 可导入的客户端 YAML；所有动作必须脚本化、幂等、可审计，且不得修改现有业务项目。

