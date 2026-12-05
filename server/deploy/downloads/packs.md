# 美国下载机的按需资源包目录 `/farm/packs/`（SEN-C-426）

需求来源：所有者 SEN-C-416，方案 SEN-C-419 第 7 节第 6 张；Q-685 定了资源包放在现有美国下载机
`download-us.sensenjoy.cn`。包由出包工具（SEN-C-424，`tools/android/resource_packs.py`）生成，客户端下载模块是 SEN-C-425。

本目录的文件：

| 文件 | 作用 |
|---|---|
| [Caddyfile](Caddyfile) | 下载机 `/etc/caddy/Caddyfile` 的源码：`/farm/releases/` 不变，新增 `/farm/packs/`，默认日志不存 IP |
| [packs.py](packs.py) | `setup` 建目录、`publish` 发布一批签好的包、`server-check` 查 Caddy 配置、`check` 从公网地址回读核对 |
| [pack-signing-public.pem](pack-signing-public.pem) | 资源包清单的验签公钥（RSA 3072，DER SHA-256 `f31976aa90f69439619106f9bd774bf7ec8440aa1acca6b92ed8e6506a59992d`，张良在 SEN-C-425#7 贴出）。只有公钥，私钥不在任何仓库里 |
| [test_packs.py](test_packs.py) | 本地测试：`python3 -m unittest discover -s server/deploy/downloads -p test_packs.py -v`；设 `CADDY=<caddy 可执行文件>` 时再起一个本机 Caddy 实测 |

## 目录和缓存规则

下载机上 `/srv/sensen-downloads/farm/packs/android/`，公网地址 `https://download-us.sensenjoy.cn:8443/farm/packs/android/`：

| 文件 | 内容 | 缓存 |
|---|---|---|
| `<包名>-<SHA-256 前 12 位>.pck` | 资源包。内容一变文件名就变；同样内容的包被多个内容版本共用 | `public, max-age=31536000, immutable`，`application/octet-stream` |
| `manifests/<内容版本>/manifest.json`、`manifest.json.sig` | 这一版的清单和签名 | 同上（`.sig` 为 `application/octet-stream`，清单为 `application/json`） |
| `latest.json` | `{"content_version": N, "manifest": "manifests/N/manifest.json", "signature": "manifests/N/manifest.json.sig"}`，唯一会变的文件 | `no-cache`：每次回源，用 ETag 返回 304 |

- **不可变**：`publish` 不覆盖、不删除已发布的文件。同名文件内容不同、同一内容版本清单不同、内容版本低于当前 `latest.json`，都拒绝，而且一个文件都不写。要回退内容，把旧包用更高的内容版本重新出包发布（客户端也拒绝回退的内容版本，见 SEN-C-425）。旧包保留到没有在用的 App 版本为止，删除另行批准。
- **发布顺序**：先写包，再写清单和签名，最后改 `latest.json`；每个文件先写成 `.part` 再改名。客户端看到新版本时，它列的文件都已经在了。
- **只放行三种文件名**：其它路径（目录、`.part`、`build.json`、`.publish.lock`）一律 404，不列目录。
- **断点续传**：Caddy `file_server` 支持 Range，返回 206 和 `Content-Range`；`/farm/packs/` 不加 `encode`（压缩会让 Range 的字节和原文件对不上）。
- **访问日志不存 IP**：隐私政策（`docs/legal/dynamic-farm-privacy.md`）写了“不保存 IP 地址”。站点里不写 `log`，Caddy 不记访问日志；Caddy 默认日志（systemd 日志里那份）的错误记录会带请求信息，全局 `log default` 用 `filter` 删掉 `remote_ip`、`remote_port`、`client_ip` 和全部请求头（含 `X-Forwarded-For`）；日志级别保持 INFO（DEBUG 级会记带客户端地址的 TLS 握手错误）。`packs.py server-check` 逐条核对这几点。
- 请求不带账号、令牌或设备编号，下载的是公开、不可变的文件；隐私政策和 Play 数据安全表单不用改（SEN-C-419 4.2）。

本地实测（`test_packs.py`，Caddy v2.6.4 和 v2.11.9 各跑一遍）：发布后用 `packs.py check` 回读、Range 206、`latest.json` 带 ETag 返回 304、各种不该放行的路径 404、`/farm/releases/` 的 APK 照旧；DEBUG 级下 404 的错误记录里没有 IP、端口和请求头（带了 `X-Forwarded-For: 203.0.113.9` 也没有），没有访问日志。

## 一、启用（本卡合并后，主机操作员做一次）

两台机器：

- **操作机**：能用 SSH 别名 `dmit-crs2ddcugh` 登录下载机、有本仓库 `integration/dynamicfarm`（已含本卡）检出的机器。命令在仓库根目录执行。
- **下载机**：DMIT 洛杉矶 `179.255.151.51`（`ssh dmit-crs2ddcugh`），系统 Caddy 服务。

1. 操作机：把三个文件传到下载机的临时目录。

   ```sh
   ssh dmit-crs2ddcugh 'mkdir -p ~/sensen-packs-setup'
   scp server/deploy/downloads/Caddyfile server/deploy/downloads/packs.py \
     server/deploy/downloads/pack-signing-public.pem dmit-crs2ddcugh:sensen-packs-setup/
   ```

   预期：没有报错。

2. 下载机：看工具版本。

   ```sh
   caddy version; python3 --version; openssl version
   ```

   预期：Caddy v2.6 或更新（v2.6.4、v2.11.9 实测过），Python 3.7 或更新，有 OpenSSL。缺哪个就停下，在卡上回帖。

3. 下载机：先核对新配置，不动线上。

   ```sh
   diff /etc/caddy/Caddyfile ~/sensen-packs-setup/Caddyfile
   caddy validate --config ~/sensen-packs-setup/Caddyfile --adapter caddyfile
   python3 ~/sensen-packs-setup/packs.py server-check --caddyfile ~/sensen-packs-setup/Caddyfile
   ```

   预期：`diff` 只多出开头的 `log default { … }` 一段和 `/farm/packs/` 一段（和本卡提交里 Caddyfile 的改动一样）；
   如果还有别的差异，说明线上配置被改过，先停下回帖，不要覆盖。`validate` 最后一行是 `Valid configuration`。
   `server-check` 输出一行：
   `{"access_logs": "off", "default_log": "drops request>remote_ip, request>remote_port, request>client_ip, request>headers", "servers": 2}`。

4. 下载机：装脚本和公钥，备份旧配置，启用新配置，建目录。

   ```sh
   sudo install -d -o root -g root -m 0755 /opt/sensen-downloads /var/backups/sensen-downloads
   sudo install -o root -g root -m 0755 ~/sensen-packs-setup/packs.py /opt/sensen-downloads/packs.py
   sudo install -o root -g root -m 0644 ~/sensen-packs-setup/pack-signing-public.pem /opt/sensen-downloads/pack-signing-public.pem
   openssl pkey -pubin -in /opt/sensen-downloads/pack-signing-public.pem -outform DER | sha256sum
   sudo cp -p /etc/caddy/Caddyfile /var/backups/sensen-downloads/Caddyfile.before-packs-$(date +%Y%m%d)
   sudo install -o root -g root -m 0644 ~/sensen-packs-setup/Caddyfile /etc/caddy/Caddyfile
   sudo systemctl reload caddy
   systemctl is-active caddy
   python3 /opt/sensen-downloads/packs.py server-check
   sudo python3 /opt/sensen-downloads/packs.py setup
   rm -rf ~/sensen-packs-setup
   ```

   预期：`sha256sum` 输出 `f31976aa90f69439619106f9bd774bf7ec8440aa1acca6b92ed8e6506a59992d  -`；`is-active` 输出 `active`；
   `server-check` 输出同第 3 步；`setup` 输出 `ready: /srv/sensen-downloads/farm/packs/android`。
   `reload` 失败时 Caddy 继续用旧配置，回帖贴 `sudo journalctl -u caddy -n 50 --no-pager` 的输出。

5. 下载机：确认没有地方在存 IP。

   ```sh
   sudo journalctl -u caddy --since "-15 min" -o cat | grep -v '"logger":"admin.api"' | grep -cE '"(remote_ip|client_ip|remote_port)"'
   sudo ls -la /var/log/caddy 2>&1
   sudo nft list ruleset | grep -cw log
   ```

   预期：第一条 `0`（`admin.api` 是第 4 步本机 reload 自己的记录，地址是 127.0.0.1，先排除；不是 0 时看命中行的时间，
   早于第 4 步 reload 的是旧配置留下的，回帖说明）；第二条报
   “No such file or directory”或目录里没有访问日志文件；第三条 `0`（防火墙规则不记日志）。
   任何一条不符，把输出回帖，不要删日志文件（删数据要另行批准）。

6. 操作机：公网核对。

   ```sh
   curl -sS -o /dev/null -w '%{http_code}\n' https://download-us.sensenjoy.cn:8443/farm/packs/android/latest.json
   curl -sS -o /dev/null -w '%{http_code}\n' https://download-us.sensenjoy.cn:8443/farm/packs/
   curl -sSI https://download-us.sensenjoy.cn:8443/farm/releases/farm-home-20260925-9c53f5335566/sensen-journey-farm-home-0.16.42.apk | head -1
   ```

   预期：`404`（还没发布内容）、`404`、`HTTP/2 200`（或 `HTTP/1.1 200`；现有 APK 下载不受影响）。

7. 在卡上回帖：第 3 步 `diff` 的结果、第 4 步各条的输出、第 5 和第 6 步的输出。

**回退**（只在新配置出问题时）：下载机上
`sudo install -o root -g root -m 0644 /var/backups/sensen-downloads/Caddyfile.before-packs-<日期> /etc/caddy/Caddyfile && sudo systemctl reload caddy`。
已发布的包文件不用动（旧配置不放行 `/farm/packs/`，返回 404）。

## 二、每次发布一批包

第一次是 SEN-C-427 出第一批内容时。内容版本 `N` 每次发布加一。

1. 出包（Agent，mac-mini）：`bash tools/android/build_resource_packs.sh --unsigned --content-version N <新输出目录> <包目录>...`，
   在卡上写明输出目录和源提交。整批里有要付费原文件的包（如 skin30，见 `tools/android/private_files.json`）时还要带
   `--private-dir /Users/cg_sensen/.local/share/sensen-godot/private-assets`；不带时这些包里只有占位图，`build.json` 的
   `private_files` 记下每个这样的包要几件、换进了几件（`originals` 小于 `files`），下一步 `sign` 会拒签（SEN-C-462）。
2. 签名（张良，mac-mini，受管签名账号，按 SEN-C-425#7）。签名账号要能写输出目录（`sign` 在里面写
   `manifest.json.sig` 并改 `build.json`），也要能读执行命令的那份仓库；私钥路径写绝对路径（zsh 不展开
   `=~cg_android_sign` 这种写法，签名会因找不到私钥被拒，C-427#6）：

   ```sh
   sudo chown -R cg_android_sign <输出目录>
   sudo -u cg_android_sign env SENSEN_PACK_SIGNING_KEY=/Users/cg_android_sign/signing-packs/sensen-pack-v1.pem \
     python3 tools/android/resource_packs.py sign <输出目录>
   python3 tools/android/resource_packs.py verify <输出目录> --public-key server/deploy/downloads/pack-signing-public.pem
   ```

   预期：`verify` 输出 `{"content_version": N, "packs": <包数>}`。
   `sign` 报 `cannot sign: built with placeholders…` 或 `…does not record whether the licensed originals were put back…`
   时没有生成签名：把原样输出贴到卡上，由开发带 `--private-dir` 重新出包（同一内容版本号）后再签。
3. 操作机：只传清单、签名和包。

   ```sh
   ssh dmit-crs2ddcugh 'mkdir -p ~/sensen-packs-staging/N'
   scp <输出目录>/manifest.json <输出目录>/manifest.json.sig <输出目录>/*.pck dmit-crs2ddcugh:sensen-packs-staging/N/
   ```

4. 下载机：发布，然后删掉临时目录。

   ```sh
   sudo python3 /opt/sensen-downloads/packs.py publish ~/sensen-packs-staging/N
   rm -rf ~/sensen-packs-staging/N
   ```

   预期一行：`{"content_version": N, "latest": N, "latest_updated": true, "manifest": "new", "new_packs": <新包数>, "packs": <包数>, "platform": "android"}`。
   被拒时输出以 `✗` 开头的原因，退出码 1，下载目录里什么都没写；把原因回帖，不要手工改下载目录。
   同一批重复发布是安全的：输出 `"new_packs": 0, "manifest": "already published"`。
5. 操作机：从公网完整回读。`packs.py check` 用系统的 CA 证书验 HTTPS：操作机的 Python 如果是 python.org 的安装包装的，
   先运行一次它自带的 `/Applications/Python 3.x/Install Certificates.command`，否则会报 `CERTIFICATE_VERIFY_FAILED`。

   ```sh
   python3 server/deploy/downloads/packs.py check https://download-us.sensenjoy.cn:8443
   ```

   预期：每个包一行 `<文件名>: <字节数> bytes, SHA-256 OK, Range 206 OK`，最后一行 `OK content_version=N packs=<包数> bytes=<总字节数>`。
6. 在卡上回帖第 4、5 步的输出。

`packs.py` 以后有改动时，重做第一部分第 1 步和第 4 步里安装 `packs.py` 那一行。
