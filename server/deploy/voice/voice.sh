#!/usr/bin/env bash
# 美西语音专用机 US-voice 的运维脚本（SEN-C-556）。放在部署目录 /opt/sensen-voice，和 compose.yml、Caddyfile、两份模板放在一起。
# 每一步单独运行，出错即停。步骤和顺序见 README.md。不打印任何密钥（云助手会保存命令输出）。
#
#   voice.sh keys      正式、测试各生成一对新密钥：写 prod.yaml / dev.yaml 和 private/df-prod.env / df-dev.env（都是 0600）；已有的不覆盖
#   voice.sh check     核对文件、权限、密钥已填且两套不同、两份 .env 的管理地址，docker compose config 和 Caddyfile 能解析
#   voice.sh health    本机健康检查：容器在跑、LiveKit 回 OK、端口在听、证书和信令转发可用、公网域名上管理接口不通
#   voice.sh status    容器、资源占用、镜像摘要
set -euo pipefail
umask 077
PATH="${PATH:+$PATH:}/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"; export PATH

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# 本机内网地址：两套 LiveKit 的信令和管理接口只听回环和它；安全组只对 US-p0 内网（10.94.1.5）放行管理端口。
PRIVATE_IP=10.94.1.6
# 环境：域名 信令和管理端口 ICE/TCP ICE/UDP TURN/UDP 命名空间
ENVS="prod dev"
spec() {
  case "$1" in
    prod) echo "df-voice.prismoworks.com 7880 7881 7882 443 df-prod" ;;
    dev) echo "df-voice-dev.prismoworks.com 17880 17881 17882 3478 df-dev" ;;
  esac
}

# 服务端连管理接口的地址：正式服在 US-p0，走内网；测试服在上海、和这台机没有内网（SEN-C-558），
# 走测试域名的 HTTPS，Caddy 只对它的公网出口转发管理接口（见 Caddyfile）。
admin_url() {
  case "$1" in
    prod) echo "http://$PRIVATE_IP:$3" ;;
    dev) echo "https://$2" ;;
  esac
}

die() { echo "✗ $*" >&2; exit 1; }
say() { echo "== $*" >&2; }
dc() { docker compose -f "$DIR/compose.yml" "$@"; }
mode600() { [ -n "$(find "$1" -maxdepth 0 -perm 600)" ]; }
# 配置里唯一一对密钥的名字（keys: 下面一行“名字: 密钥”）。
key_of() { awk '/^keys:/ { k = 1; next } k && /^[^ ]/ { k = 0 } k && NF { sub(/^ +/, ""); sub(/:.*/, ""); print }' "$1"; }

do_keys() {
  command -v openssl >/dev/null || die "缺少 openssl"
  mkdir -p "$DIR/private"; chmod 700 "$DIR/private"
  local env host port ns key secret tmp
  for env in $ENVS; do
    read -r host port _ _ _ ns <<< "$(spec "$env")"
    if [ -e "$DIR/$env.yaml" ] || [ -e "$DIR/private/df-$env.env" ]; then
      say "$env.yaml 或 private/df-$env.env 已存在，不覆盖（换密钥见 README“换密钥”）"; continue
    fi
    [ -f "$DIR/$env.yaml.template" ] || die "缺少 $env.yaml.template"
    # 只用字母数字：sed 替换和 .env 里都不用转义。LiveKit 要求密钥至少 32 个字符。
    key="APIdf${env}$(openssl rand -hex 6)"; secret="$(openssl rand -hex 32)"
    tmp=$(mktemp "$DIR/.$env.yaml.XXXXXX")
    sed -e "s/^  __API_KEY__: __API_SECRET__\$/  $key: $secret/" "$DIR/$env.yaml.template" > "$tmp"
    grep -qx "  $key: $secret" "$tmp" || { rm -f "$tmp"; die "$env.yaml.template 的 keys 下要正好是一行“__API_KEY__: __API_SECRET__”"; }
    chmod 600 "$tmp"; mv "$tmp" "$DIR/$env.yaml"
    tmp=$(mktemp "$DIR/private/.df-$env.env.XXXXXX")
    printf '%s\n' "DF_LIVEKIT_URL=wss://$host" "DF_LIVEKIT_ADMIN_URL=$(admin_url "$env" "$host" "$port")" \
      "DF_LIVEKIT_API_KEY=$key" "DF_LIVEKIT_API_SECRET=$secret" "DF_VOICE_NAMESPACE=$ns" > "$tmp"
    chmod 600 "$tmp"; mv "$tmp" "$DIR/private/df-$env.env"
    say "${env}：已写 $env.yaml 和 private/df-$env.env（密钥名 ${key}，密钥不打印）"
  done
}

do_check() {
  local f env keys=""
  for f in compose.yml Caddyfile prod.yaml dev.yaml private/df-prod.env private/df-dev.env; do
    [ -f "$DIR/$f" ] || die "缺少 ${f}（先 ./voice.sh keys）"
  done
  for f in prod.yaml dev.yaml private/df-prod.env private/df-dev.env; do mode600 "$DIR/$f" || die "$f 的权限必须是 600"; done
  for env in $ENVS; do
    ! grep -q '__API_' "$DIR/$env.yaml" || die "$env.yaml 里还有占位符"
    local key; key=$(key_of "$DIR/$env.yaml")
    [ "$(printf '%s\n' "$key" | grep -c .)" = 1 ] || die "$env.yaml 的 keys 下要正好一对密钥"
    grep -qx "DF_LIVEKIT_API_KEY=$key" "$DIR/private/df-$env.env" || die "private/df-$env.env 的密钥名和 $env.yaml 不一致"
    local host port admin; read -r host port _ <<< "$(spec "$env")"; admin=$(admin_url "$env" "$host" "$port")
    grep -qxF "DF_LIVEKIT_ADMIN_URL=$admin" "$DIR/private/df-$env.env" ||
      die "private/df-$env.env 的 DF_LIVEKIT_ADMIN_URL 要是 ${admin}（见 README“测试服接语音”）"
    keys="$keys $key"
  done
  # shellcheck disable=SC2086
  [ "$(printf '%s\n' $keys | sort -u | grep -c .)" = 2 ] || die "正式和测试用了同一对密钥"
  dc config -q
  dc run --rm --no-deps -T caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null 2>&1 || die "Caddyfile 校验不通过"
  say "文件、权限、密钥和 compose、Caddy 配置通过"
}

do_health() {
  local env host port tcp udp turn ns svc running code
  running=$(dc ps --status running --services)
  for svc in livekit-prod livekit-dev caddy; do
    grep -qx "$svc" <<< "$running" || die "$svc 没在运行：docker compose -f $DIR/compose.yml logs --tail 50 $svc"
  done
  for env in $ENVS; do
    read -r host port tcp udp turn ns <<< "$(spec "$env")"
    [ "$(curl --noproxy '*' -fsS -m 5 "http://127.0.0.1:$port/")" = OK ] || die "${env}：127.0.0.1:$port 没回 OK"
    [ "$(curl --noproxy '*' -fsS -m 5 "http://$PRIVATE_IP:$port/")" = OK ] || die "${env}：内网 $PRIVATE_IP:$port 没回 OK"
    # 不带凭据调管理接口：回 401 说明管理接口在内网可达、且要密钥。
    code=$(curl --noproxy '*' -sS -m 5 -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' -d '{}' \
      "http://$PRIVATE_IP:$port/twirp/livekit.RoomService/ListRooms" || true)
    [ "$code" = 401 ] || die "${env}：内网管理接口不带凭据应回 401，实际 $code"
    ss -Hltn "sport = :$tcp" | grep -q . || die "${env}：TCP ${tcp}（ICE/TCP）没在听"
    ss -Hlun "sport = :$udp" | grep -q . || die "${env}：UDP ${udp}（ICE/UDP）没在听"
    ss -Hlun "sport = :$turn" | grep -q . || die "${env}：UDP ${turn}（TURN）没在听"
    # 经本机 Caddy 走 HTTPS（核对证书已签好、信令转发通），不绕公网。
    [ "$(curl --noproxy '*' -fsS -m 10 --resolve "$host:443:127.0.0.1" "https://$host/")" = OK ] || die "${env}：https://$host/ 不通（证书没签好或转发不对，看 caddy 日志）"
    code=$(curl --noproxy '*' -sS -m 10 --resolve "$host:443:127.0.0.1" -o /dev/null -w '%{http_code}' -X POST \
      -H 'Content-Type: application/json' -d '{}' "https://$host/twirp/livekit.RoomService/ListRooms" || true)
    [ "$code" = 404 ] || die "${env}：公网域名上的管理接口应回 404，实际 $code"
    say "$env 通过：${host}（信令 ${port}、ICE TCP $tcp / UDP ${udp}、TURN UDP ${turn}、命名空间 ${ns}）"
  done
}

do_status() {
  dc ps
  # shellcheck disable=SC2046
  docker stats --no-stream $(dc ps -q) || true
  # 镜像摘要：升级前记下来，回滚时核对（见 README“回滚”）。
  # shellcheck disable=SC2046
  docker image inspect --format '{{index .RepoTags 0}} {{index .RepoDigests 0}}' $(sed -n 's/^ *image: //p' "$DIR/compose.yml" | sort -u) || true
}

cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
  keys) do_keys ;;
  check) do_check ;;
  health) do_health ;;
  status) do_status ;;
  *) sed -n '2,8p' "$0" >&2; exit 2 ;;
esac
