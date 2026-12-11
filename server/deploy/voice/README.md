# 动态农场语音：美西专用机 US-voice（LiveKit）

**状态：只准备部署包，未部署。** 合入后由主机操作员照本文在 US-voice 上部署、生成密钥，再把密钥放进动态农场的 `.env`。语音开关 `DF_VOICE` 怎么开见 [动态农场 README](../dynamicfarm/README.md)“好友组队语音”（SEN-C-739）。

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

- **管理接口不对公网明文开放**：LiveKit 的信令和管理接口只听 `127.0.0.1`（给本机 Caddy）和 `10.94.1.6`（给 US-p0）。公网域名上，Caddy 对管理路径 `/twirp/*` 回 404；唯一的例外是测试域名对上海隔离测试服的公网出口 `106.15.155.120` 经 HTTPS 转发测试实例的管理接口，见下文“测试服接语音”。正式域名没有例外。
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
4. **核对**：`./voice.sh check`。核对文件齐全、权限 600、占位符已替换、两套密钥不同、两份 `.env` 的管理地址对，`docker compose config` 和 Caddyfile 能解析。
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
| `DF_LIVEKIT_ADMIN_URL`（只给服务端） | `http://10.94.1.6:7880`（内网） | `https://df-voice-dev.prismoworks.com`（见下文“测试服接语音”） |
| `DF_LIVEKIT_API_KEY` | `private/df-prod.env` 里的值 | `private/df-dev.env` 里的值 |
| `DF_LIVEKIT_API_SECRET` | `private/df-prod.env` 里的值 | `private/df-dev.env` 里的值 |
| `DF_VOICE_NAMESPACE` | `df-prod` | `df-dev` |

`voice.sh keys` 生成的 `private/df-prod.env`、`private/df-dev.env` 就是这五行，原样放进去即可。

- **语音开关 `DF_VOICE` 不在这五行里**：正式服开语音时另写一行 `DF_VOICE=1`，`ops.sh check` 只认这种写法，还要好友、房间和条款几项配套，见 [动态农场 README](../dynamicfarm/README.md)“好友组队语音”（SEN-C-739）。
- **不写不带 `DF_` 前缀的 LiveKit 变量**：那是 Journey 邀请码组队语音的配置，动态农场正式服把它钉成空值，`ops.sh check` 也会拒绝（SEN-C-536）。
- **密钥怎么搬**：`private/df-*.env` 的内容是密钥。搬到动态农场主机时用一次性的云助手操作，不贴进卡片、仓库或聊天。云助手的命令和输出会留在阿里云账号的调用记录里，这和动态农场 `.env` 里其它密钥的放法一样，按主机操作员平时的凭据做法处理。

**正式服**（US-p0，部署目录 `/srv/migration-data/services/dynamicfarm`）：

1. 把 `private/df-prod.env` 的五行加进 `.env`，`.env` 保持 0600。`.env` 里已有这五项的空行时，把空行换成这五行，每项只留一行（写了两行 `ops.sh check` 会拒绝）。
2. `./ops.sh check`：五项要么都不填，要么都要填对。地址要是正式的 `wss://` 域名，管理地址要是内网 `http://10.x.x.x:端口`，命名空间要是 `df-prod`，密钥要 32 位以上字母数字。不打印值。
3. `./ops.sh voice-check`：用当前镜像起一个一次性容器，拿这五项调一次管理接口列房间。通过时打印“语音管理接口和密钥可用”。只读，不重启 app。
4. 不用重启 app：语音开关没开，服务端不发语音凭证。

**测试服**：见下一节。

## 测试服接语音（SEN-C-558）

测试服是上海的隔离测试服（SEN-C-38）：机器 zili-plane-prod（`i-uf64jim5ggag71liivo2`，cn-shanghai-f，公网 `106.15.155.120`，同机还跑着 Plane 正式环境），部署目录 `/opt/sensen-journey-test`，compose 项目 `sensen-journey-test`（SEN-C-556#9）。它和 US-voice 不在一个 VPC，没有内网，只能走公网。

**做法**：测试服经 HTTPS 连测试域名上的管理接口，`DF_LIVEKIT_ADMIN_URL=https://df-voice-dev.prismoworks.com`。US-voice 的 Caddy 只在测试域名上、只对来源 `106.15.155.120` 把 `/twirp/*` 转给测试实例（`127.0.0.1:17880`），其它来源仍回 404。来源按 TCP 连接的地址判断，伪造 `X-Forwarded-For` 之类的请求头没用。

**为什么这样选**：

- 给安全组按 `106.15.155.120` 放行 17880：管理请求走公网明文 HTTP，请求里的令牌（用测试密钥签的短期令牌，带房间管理权限）和房间列表在路上都看得到，有效期内能被重放。不选。
- 经 Caddy 走 HTTPS（本做法）：全程 TLS，证书就是测试域名现成的那张；TCP 443 本来就对公网开着，**安全组不用改**；放行后仍要测试密钥才能调用。
- 在 US-voice 装 Tailscale 走 tailnet，或给管理接口加客户端证书：更严，但两边都要多装、多管一样东西（Tailscale 在测试服那台机上出过 DNS 故障，SEN-C-38#46），对一个只管测试房间的接口不划算。不选。

**放行范围**：只有 `df-voice-dev.prismoworks.com` 上的 `/twirp/*`，只对来源 `106.15.155.120`。正式域名、正式实例（7880）、正式密钥都不变；安全组不变，内网 7880 / 17880 仍只对 US-p0（`10.94.1.5`）放行。`106.15.155.120` 是整台测试服机器的出口，这台机上的其它程序也能连到测试实例的管理接口，但没有测试密钥调不动；测试实例只管 `df-dev` 的测试房间。

服务端（SEN-C-541）读 `DF_LIVEKIT_ADMIN_URL` 时要接受这个 `https://` 地址；正式服的 `ops.sh check` 仍只认内网 `http://10.x.x.x:端口`。

### 一、US-voice：更新 Caddy

在 US-voice 上用云助手执行。用的是合入本节那个提交（或之后的提交）里本目录的文件。

1. 留旧文件（回滚用）：
   ```sh
   cd /opt/sensen-voice
   d=$(date -u +%Y%m%d%H%M); echo "$d"
   cp -p Caddyfile Caddyfile.bak-$d && cp -p voice.sh voice.sh.bak-$d && cp -p REVISION REVISION.bak-$d
   ```
   记下打印出来的时间，回滚要用。
2. 用云助手的“发送文件”把新的 `Caddyfile`、`voice.sh` 放进 `/opt/sensen-voice`，覆盖旧的。然后：
   ```sh
   chmod 700 voice.sh && echo <完整提交号> > REVISION
   ```
3. 已经跑过 `voice.sh keys` 的（`private/df-dev.env` 已存在），把测试那份的管理地址改成 HTTPS。只改这一行，不打印密钥：
   ```sh
   sed -i 's#^DF_LIVEKIT_ADMIN_URL=http://10\.94\.1\.6:17880$#DF_LIVEKIT_ADMIN_URL=https://df-voice-dev.prismoworks.com#' private/df-dev.env
   grep -c '^DF_LIVEKIT_ADMIN_URL=https://df-voice-dev\.prismoworks\.com$' private/df-dev.env   # 回 1
   ```
   还没生成过密钥的，照“首次部署”做，新的 `voice.sh keys` 直接写 HTTPS 地址，跳过这一步。
4. `./voice.sh check`。它会核对 `private/df-dev.env` 的管理地址是 `https://df-voice-dev.prismoworks.com`、`private/df-prod.env` 的是 `http://10.94.1.6:7880`，并用 Caddy 校验 Caddyfile。
5. 让 Caddy 用新配置：
   ```sh
   docker compose up -d --force-recreate caddy
   docker compose exec -T caddy grep -c 'not remote_ip 106.15.155.120' /etc/caddy/Caddyfile   # 回 1
   ./voice.sh health
   ```
   重建 Caddy 会让正在连着的信令断开几秒后重连。语音开关没开时玩家感觉不到；语音已经开着就安排在低峰。证书留在 `caddy/`，不会重新申请。`health` 从本机核对，本机不在放行范围内，测试域名上的管理接口照样回 404。

### 二、连通核对

在测试服上执行（还没放密钥也能做）：

```sh
u=/twirp/livekit.RoomService/ListRooms
curl -sS -m 10 -o /dev/null -w '%{http_code}\n' -X POST -H 'Content-Type: application/json' -d '{}' https://df-voice-dev.prismoworks.com$u   # 回 401：放行了，要密钥
curl -sS -m 10 -o /dev/null -w '%{http_code}\n' -X POST -H 'Content-Type: application/json' -d '{}' https://df-voice.prismoworks.com$u       # 回 404：正式不放行
curl -sS -m 10 -o /dev/null -w '%{http_code}\n' http://df-voice-dev.prismoworks.com$u                                                       # 回 308：明文 HTTP 只跳转到 HTTPS，不转发
curl -fsS -m 10 https://df-voice-dev.prismoworks.com/                                                                                         # 回 OK
```

第一条回 404 说明测试服的出口地址不是 `106.15.155.120`，先停下回报，不要扩大放行范围。

在 US-p0（不在放行范围内）上核对别处连不上：

```sh
curl -sS -m 10 -o /dev/null -w '%{http_code}\n' -X POST -H 'Content-Type: application/json' -d '{}' https://df-voice-dev.prismoworks.com/twirp/livekit.RoomService/ListRooms   # 回 404
```

### 三、测试服：放密钥

在测试服上用云助手执行：

1. 留旧文件，确认 `.env` 里还没有语音配置：
   ```sh
   cd /opt/sensen-journey-test
   d=$(date -u +%Y%m%d%H%M); echo "$d"
   cp -p .env .env.bak-$d
   grep -cE '^[[:space:]]*(export[[:space:]]+)?DF_(LIVEKIT_|VOICE)' .env   # 回 0；不是 0 先回报，不要叠着写
   ```
2. 用一次性的云助手操作，把 US-voice 上 `private/df-dev.env` 的五行原样追加进 `/opt/sensen-journey-test/.env`，`chmod 600 .env`。密钥的搬法同上文“密钥怎么搬”，不贴进卡片、仓库或聊天。不写语音开关 `DF_VOICE`：测试服什么时候开语音跟着 SEN-C-541 走。
3. 核对 compose 会把这五项传进 app 容器（只打印个数，不打印值）：
   ```sh
   docker compose config journey-app | grep -cE '^ +DF_(LIVEKIT_(URL|ADMIN_URL|API_KEY|API_SECRET)|VOICE_NAMESPACE):'   # 回 5
   ```
   app 的服务名以这台机上的 compose 为准（SEN-C-38#46 记的是 `journey-app`）。回 0 说明 compose 是逐项列 `environment:` 的，给 app 加上这五行再核对一次：`DF_LIVEKIT_URL: ${DF_LIVEKIT_URL:-}`，其余四项同样写法。
4. 核对密钥：用当前镜像起一个一次性容器，拿这五项调一次管理接口列房间（和正式服的 `ops.sh voice-check` 是同一段脚本）。只读，不重启 app，不打印密钥：
   ```sh
   js="import { RoomServiceClient } from 'livekit-server-sdk';
   const e = process.env;
   try {
     const rooms = await new RoomServiceClient(e.DF_LIVEKIT_ADMIN_URL, e.DF_LIVEKIT_API_KEY, e.DF_LIVEKIT_API_SECRET, { requestTimeout: 5 }).listRooms();
     console.log('语音管理接口和密钥可用：' + e.DF_LIVEKIT_ADMIN_URL + '，' + e.DF_VOICE_NAMESPACE + ' 下 ' + rooms.filter(r => r.name.startsWith(e.DF_VOICE_NAMESPACE + '-')).length + ' 个房间');
   } catch (err) { console.error('语音管理接口不可用：' + (err && err.message)); process.exit(1); }"
   docker compose run --rm --no-deps -T journey-app node --input-type=module -e "$js"
   ```
   通过时打印“语音管理接口和密钥可用：https://df-voice-dev.prismoworks.com，df-dev 下 N 个房间”。
5. 不用重启 app：读这五项的服务端代码（SEN-C-541）还没合入。以后测试服部署含 SEN-C-541 的版本时，app 重建后自然读到。

### 回滚

- **测试服**：`cd /opt/sensen-journey-test && cp -p .env.bak-<时间> .env`。之后 app 已经重建过的，再 `docker compose up -d --no-deps --force-recreate journey-app`。
- **US-voice**：
  ```sh
  cd /opt/sensen-voice
  cp -p Caddyfile.bak-<时间> Caddyfile && cp -p voice.sh.bak-<时间> voice.sh && cp -p REVISION.bak-<时间> REVISION
  sed -i 's#^DF_LIVEKIT_ADMIN_URL=https://df-voice-dev\.prismoworks\.com$#DF_LIVEKIT_ADMIN_URL=http://10.94.1.6:17880#' private/df-dev.env
  ./voice.sh check
  docker compose up -d --force-recreate caddy
  ./voice.sh health
  ```
  回滚后两个域名上的管理接口对所有来源都回 404，测试服再调会失败。怀疑测试密钥泄露时，按上文“换密钥”只换测试那一套，测试服 `.env` 一起换。
- **测试服的公网出口变了**：测试服上第一条核对回 404。不要临时放宽：开卡改仓库里 `Caddyfile` 的那一个地址，合入后按本节第一部分重新部署。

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
4. 按上文把新的五行换进正式服 `.env`，`./ops.sh check`、`./ops.sh voice-check`。语音已经开着时，再重启 app 让它读新密钥：`docker compose -f compose.yml --env-file .env up -d --no-deps --force-recreate app`。测试服按“测试服接语音”第三部分换 `.env` 和核对。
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
