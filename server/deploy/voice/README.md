# 动态农场语音：美西专用机 US-voice（LiveKit）

**状态：只准备部署包，未部署。** 合入后由主机操作员照本文在 US-voice 上部署、生成密钥，再把密钥放进动态农场的 `.env`。语音开关 `DF_VOICE` 保持关，开语音要另行批准。

所有者在 SEN-Q-854 选了美西新买一台小机器专跑语音，在 SEN-Q-855 批了 2 核 2G 月付。机器由主机操作员开通（SEN-C-539#54）。原来的香港语音机已经释放，本目录不再用于它。

## 机器

| 项 | 值 |
|---|---|
| 实例 | `i-rj99qn4lsfos29vdo2av`，名字 US-voice，硅谷 us-west-1a，ecs.u1-c1m1.large（2 核 2G），Ubuntu 24.04，40G 系统盘 |
| 地址 | 公网 `43.110.161.102`，内网 `10.94.1.6`；和动态农场正式服 US-p0（内网 `10.94.1.5`）同一个 VPC |
| 安全组 | `sg-rj984xaq1vtlfdyj1ijt`，只开下表“端口”里的端口 |
| 管理方式 | 不开 SSH，用阿里云云助手执行命令（以 root 运行） |
| 域名 | `df-voice.prismoworks.com`（正式）、`df-voice-dev.prismoworks.com`（测试），都解析到公网 IP |

## 两套环境和端口

正式、测试是两个容器，密钥、配置、房间命名空间各自独立，端口和中继段互不重叠。两套共用一台机器，这台机出问题两套一起不可用，不是高可用部署。

| | 正式 | 测试 |
|---|---|---|
| 手机连接地址 | `wss://df-voice.prismoworks.com` | `wss://df-voice-dev.prismoworks.com` |
| 信令和管理接口（TCP，只听回环和内网） | 7880 | 17880 |
| ICE TCP / UDP | 7881 / 7882 | 17881 / 17882 |
| TURN UDP | 443 | 3478 |
| 中继 UDP | 30000–30299 | 30300–30399 |
| 房间命名空间 | `df-prod` | `df-dev` |
| 资源上限 | 1.2 核 / 768 MiB | 0.4 核 / 320 MiB |

Caddy 占 TCP 80、443，上限 0.25 核 / 128 MiB。三项合计 1.85 核、1.2 GiB，留约 0.6 GiB 给系统、dockerd 和云助手。

和安全组一一对应：

| 方向 | 端口 | 给谁 |
|---|---|---|
| 公网 TCP | 80、443 | Caddy：申请证书、转发信令 |
| 公网 TCP | 7881、17881 | ICE/TCP |
| 公网 UDP | 7882、17882 | ICE/UDP |
| 公网 UDP | 443、3478 | TURN（正式、测试） |
| 公网 UDP | 30000–30399 | TURN 中继 |
| 只对 US-p0 内网 `10.94.1.5/32` 的 TCP | 7880、17880 | 管理接口 |

改任何端口，三处一起改：`prod.yaml.template` / `dev.yaml.template`、安全组、本文这两张表。

其它约定：

- **管理接口只走内网**：LiveKit 的信令和管理接口只听 `127.0.0.1`（给本机 Caddy）和 `10.94.1.6`（给 US-p0）。公网域名上，Caddy 对管理路径 `/twirp/*` 一律回 404。
- **不记访问日志**：Caddyfile 里没有 `log`，Caddy 不记访问日志，连接地址里的短期 token 不会落盘。
- **不开 HTTP/3**：Caddy 默认会占 UDP 443，这台机的 UDP 443 要留给正式 TURN，所以 Caddy 只开 HTTP/1.1 和 HTTP/2。
- **只有 TURN/UDP**：没有 TURN/TLS（TCP 443 归 Caddy）。只放行 TCP 443 的网络（部分企业网）可能连不上语音。
- 没有录音服务。LiveKit 是 Apache-2.0 开源软件，不另收软件费。

## 本目录的文件

| 文件 | 用途 |
|---|---|
| `compose.yml` | 三个容器：`livekit-prod`、`livekit-dev`（固定 LiveKit v1.13.7）、`caddy`（固定 2.10.2）；都用主机网络，自动重启，限制资源和日志大小 |
| `prod.yaml.template`、`dev.yaml.template` | LiveKit 配置模板，密钥是占位符 `__API_KEY__` / `__API_SECRET__`。不要手改占位符，用 `voice.sh keys` 生成 |
| `Caddyfile` | 两个域名的证书和信令转发 |
| `voice.sh` | 生成密钥、核对、健康检查、看状态。不打印任何密钥 |

主机上的部署目录是 `/opt/sensen-voice`（0700）。`voice.sh keys` 在里面生成 `prod.yaml`、`dev.yaml` 和 `private/df-prod.env`、`private/df-dev.env`，都是 0600，只在这台机上，不进仓库、不进卡片。`caddy/` 存证书。

## 首次部署

在 US-voice 上用云助手执行，每一步看到成功再做下一步。

1. **装 Docker**（用 Ubuntu 自带的软件源）：
   ```sh
   apt-get update && apt-get install -y docker.io docker-compose-v2 openssl curl iproute2
   systemctl enable --now docker
   docker compose version
   ```
2. **放部署包**：
   ```sh
   mkdir -p /opt/sensen-voice && chmod 700 /opt/sensen-voice
   ```
   用云助手的“发送文件”，把要部署的提交里本目录的 `compose.yml`、`Caddyfile`、`prod.yaml.template`、`dev.yaml.template`、`voice.sh` 放进 `/opt/sensen-voice`。然后：
   ```sh
   cd /opt/sensen-voice && chmod 700 voice.sh && echo <完整提交号> > REVISION
   ```
3. **生成密钥**：`./voice.sh keys`。正式、测试各生成一对新密钥（密钥名形如 `APIdfprod…`，密钥 64 位十六进制），输出只有密钥名，不打印密钥。已有的文件不覆盖。
4. **核对**：`./voice.sh check`。核对文件齐全、权限 600、占位符已替换、两套密钥不同，`docker compose config` 和 Caddyfile 能解析。
5. **启动**：
   ```sh
   docker compose pull
   docker compose up -d
   ```
   拉不到镜像时停下回报，不要改成别的版本或 `latest`。
6. **健康检查**：`./voice.sh health`。核对三个容器在跑；两套 LiveKit 在回环和内网都回 `OK`；内网管理接口不带凭据回 401；ICE、TURN 端口在听；经本机 Caddy 的 HTTPS 证书和转发可用；公网域名上的管理接口回 404。Caddy 第一次签证书要几十秒，没通过就等一分钟再跑一次。
7. **记下版本**：`./voice.sh status`，把最后两行（镜像和摘要）连同 `REVISION` 回帖，回滚时要用。不含密钥。
8. **从外面核对**（在 US-p0 上执行）：
   ```sh
   curl -fsS https://df-voice.prismoworks.com/        # 回 OK
   curl -fsS https://df-voice-dev.prismoworks.com/    # 回 OK
   curl -sS -o /dev/null -w '%{http_code}\n' -X POST -H 'Content-Type: application/json' -d '{}' http://10.94.1.6:7880/twirp/livekit.RoomService/ListRooms   # 回 401
   ```

## 动态农场的 `.env`

动态农场服务端读这几项连语音（服务端代码见 SEN-C-541，合入前不读）。正式服和测试服各放各的：

| 变量 | 正式服 | 测试服 |
|---|---|---|
| `DF_LIVEKIT_URL`（返回给手机） | `wss://df-voice.prismoworks.com` | `wss://df-voice-dev.prismoworks.com` |
| `DF_LIVEKIT_ADMIN_URL`（只给服务端，走内网） | `http://10.94.1.6:7880` | `http://10.94.1.6:17880` |
| `DF_LIVEKIT_API_KEY` | `private/df-prod.env` 里的值 | `private/df-dev.env` 里的值 |
| `DF_LIVEKIT_API_SECRET` | `private/df-prod.env` 里的值 | `private/df-dev.env` 里的值 |
| `DF_VOICE_NAMESPACE` | `df-prod` | `df-dev` |

`voice.sh keys` 生成的 `private/df-prod.env`、`private/df-dev.env` 就是这五行，原样放进去即可。

- **不写 `DF_VOICE`**：语音开关保持关。正式服的 `ops.sh check` 见到这一项（不论值是什么）会拒绝。
- **不写不带 `DF_` 前缀的 LiveKit 变量**：那是 Journey 邀请码组队语音的配置，动态农场正式服把它钉成空值，`ops.sh check` 也会拒绝（SEN-C-536）。
- **密钥怎么搬**：`private/df-*.env` 的内容是密钥。搬到动态农场主机时用一次性的云助手操作，不贴进卡片、仓库或聊天。云助手的命令和输出会留在阿里云账号的调用记录里，这和动态农场 `.env` 里其它密钥的放法一样，按主机操作员平时的凭据做法处理。

**正式服**（US-p0，部署目录 `/srv/migration-data/services/dynamicfarm`）：

1. 把 `private/df-prod.env` 的五行加进 `.env`，`.env` 保持 0600。`.env` 里已有这五项的空行时，把空行换成这五行，每项只留一行（写了两行 `ops.sh check` 会拒绝）。
2. `./ops.sh check`：五项要么都不填，要么都要填对。地址要是正式的 `wss://` 域名，管理地址要是内网 `http://10.x.x.x:端口`，命名空间要是 `df-prod`，密钥要 32 位以上字母数字。不打印值。
3. `./ops.sh voice-check`：用当前镜像起一个一次性容器，拿这五项调一次管理接口列房间。通过时打印“语音管理接口和密钥可用”。只读，不重启 app。
4. 不用重启 app：语音开关没开，服务端不发语音凭证。

**测试服**：把 `private/df-dev.env` 的五行加进测试服的 `.env`。注意管理接口 `http://10.94.1.6:17880` 只有 US-p0 的内网能连（安全组只放行 `10.94.1.5`）。测试服后端不在 US-p0 上时，它连不到管理接口，语音发证会失败。这种情况先回报 PM，由 PM 另定做法（例如给测试服的出口地址单独放行 17880），不要把管理端口对公网打开。

## 日常检查

```sh
cd /opt/sensen-voice
./voice.sh health
./voice.sh status
docker compose logs --tail 50 livekit-prod
```

只重启测试：`docker compose up -d --force-recreate livekit-dev`。重启正式会让正在通话的队伍断开重连，安排在低峰。

## 换密钥

以正式为例，测试把 `prod` 换成 `dev`，端口和 `.env` 换成测试服的：

1. 留旧文件（回滚用）：
   ```sh
   cd /opt/sensen-voice
   d=$(date -u +%Y%m%d%H%M)
   mv prod.yaml prod.yaml.old-$d && mv private/df-prod.env private/df-prod.env.old-$d
   ```
2. `./voice.sh keys`（只补缺的那一套），`./voice.sh check`。
3. `docker compose up -d --force-recreate livekit-prod`，`./voice.sh health`。旧密钥从这时起失效。
4. 按上文把新的五行换进正式服 `.env`，`./ops.sh check`、`./ops.sh voice-check`。语音已经开着时，再重启 app 让它读新密钥：`docker compose -f compose.yml --env-file .env up -d --no-deps --force-recreate app`。
5. 确认没问题后删掉 `.old-*` 文件。

## 升级 LiveKit 或 Caddy

1. `./voice.sh status` 记下当前镜像摘要；`cp compose.yml compose.yml.bak-$(date -u +%Y%m%d)`。
2. 用新提交的 `compose.yml` 替换，`./voice.sh check`，`docker compose pull`。
3. 先升测试：`docker compose up -d livekit-dev`，`./voice.sh health`，用测试服实际通一次话。
4. 低峰再升正式和 Caddy：`docker compose up -d`，`./voice.sh health`。

## 回滚

- **配置或密钥改坏了**：把 `.old-*` 文件改回原名，`docker compose up -d --force-recreate <服务>`，`./voice.sh health`；`.env` 里的五行也换回旧的。
- **新版本有问题**：把 `compose.yml.bak-*` 改回 `compose.yml`，`docker compose up -d`，`./voice.sh health`。旧镜像还在本机，不需要重新拉；升级后确认稳定之前不要 `docker image prune`。旧镜像已被清掉时，把 `compose.yml` 里的 `image:` 写成升级前记下的摘要（`livekit/livekit-server@sha256:…`）再拉。
- **整体停掉**：`docker compose down`。证书留在 `caddy/`，再 `docker compose up -d` 即可恢复。`DF_VOICE` 关着时玩家感觉不到；语音开着时，先在动态农场关掉语音再停。

## 费用与容量

- 机器：2 核 2G 月付 218.01 元/月，自动续费（SEN-Q-855）。
- 流量：公网按流量计费，出流量 0.5 元/GB，出方向上限 100 Mbps。全局 32 个语音席位全满、24 小时有人说话的理论上限约 435 GB/月，即每月合计最多约 436 元；席位上限由动态农场服务端控制（`DF_VOICE_MAX_TOTAL`，默认 32，见 SEN-C-534 第 3 节）。
- 容量没有压测过。32 席纯语音对这台机很轻，扩席位之前先压测。
