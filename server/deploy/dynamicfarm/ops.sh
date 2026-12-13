#!/usr/bin/env bash
# 动态农场正式服运维脚本（C-96）。放在主机的部署目录里运行，同目录有 compose.yml 和 .env（0600），备份写到 backups/。
# 每一步单独运行，出错即停，不自动回滚。步骤和顺序见 README.md。
#
#   ops.sh check                              核对 .env 和 compose 配置
#   ops.sh load <镜像包.tar.gz> <sha256>       核对镜像包哈希后 docker load，打印镜像 ID
#   ops.sh deploy <完整提交号> <镜像ID>         核对镜像 → 有数据先备份 → 建表（空库建库、已有库补齐）→ 起 app → 健康检查
#   ops.sh init-db                            只建表：起数据库并执行当前镜像里的 schema.sql（可重复执行）
#   ops.sh rollback [<提交号>] [--restore <备份>]  换回上一版（或指定版本）镜像；带 --restore 时先把库恢复到那份备份
#   ops.sh backup [标签]                       备份：pg_dump → 在临时库里试恢复并记下行数和指纹 → 用 AGE_RECIPIENT 加密
#   ops.sh restore <备份> --confirm-drop       停 app → 先备份现库 → 删库重建 → 恢复 → 核对行数和指纹 → 起 app
#   ops.sh invites <create|list|reset|disable> ...  邀请账号；create / reset 的输出必须重定向到受控存储
#   ops.sh guests plan                        预演：列出会删的游客号和它们的地块、进度的条数，不改数据（C-146）
#   ops.sh guests purge --confirm-delete      删除游客号：先整库备份，再单独备份游客数据并核对条数，和库里逐字节相同才删
#   ops.sh guests restore <游客备份.age> --confirm-restore  把删掉的游客号原样插回（AGE_IDENTITY 解密）
#   ops.sh farm-wipe plan                     演练：老存档清档受影响的账号、各类数据条数和衣柜件数，不写库（C-751，R49）
#   ops.sh farm-wipe run --operator <执行人> --confirm-wipe  清档：先整库备份，再备份地块存档并核对、加密，和库里逐字节相同才清
#   ops.sh farm-wipe restore <清档备份.age> --operator <执行人> --confirm-restore [--skip-conflicts]  恢复到清档前
#   ops.sh farm-wipe prune | runs             删掉过了保留天数的清档备份 | 列出清档、恢复的运行记录
#   ops.sh reports <export|count> [--days N|--since YYYY-MM-DD]  导出房间里的举报（C-330，只读）；export 的输出必须重定向到受控存储
#   ops.sh chat mute <玩家或账号编号> <小时数> <原因…> --by <缩写>  聊天禁言，马上生效（C-521）；chat unmute <编号> 解除
#   ops.sh chat list [--all]                  还在禁言中的人；输出含账号编号和昵称，必须重定向到受控存储
#   ops.sh voice ban <玩家或账号编号> <小时数> <原因…> --by <缩写>  禁语音，5 秒内收回语音证（SEN-C-541）；voice unban <编号> 解除
#   ops.sh voice list [--all]                 还在禁语音中的人；输出含账号编号和昵称，必须重定向到受控存储
#   ops.sh smoke [--invite] [<入口地址>]        冒烟（只读，不建号、不认领地块）；带 --invite 时从标准输入读一行 email,password 核对登录
#   ops.sh city3d-claims                      已认领地块的编号，一行 JSON 数组（SEN-C-725，只读；全城 3D 楼定时重生成用）
#   ops.sh voice-check                        用 .env 的 DF_LIVEKIT_* 调一次 US-voice 的管理接口，核对内网和密钥（SEN-C-556，只读）
#   ops.sh gate show                          动态农场最低版本门：现在生效的最低版本、下载地址和最近的改动（SEN-C-749，只读）
#   ops.sh gate min-version <版本号> [<下载地址>] --by <缩写>  改最低版本（0 为关），不重启；记进 gate.log，等服务端读到新值
#   ops.sh status                             容器、健康检查、最近的发布和备份
set -euo pipefail
umask 077
# cron 的 PATH 只有 /usr/bin:/bin，docker 和 age 常装在 /usr/local/bin 或 /snap/bin：补上常见路径，调用方原有的排在前面。
PATH="${PATH:+$PATH:}/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"; export PATH

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$DIR/.env"
RELEASES="$DIR/releases.log"
DB=sensen_dynamicfarm
DB_USER=dynamicfarm
VERIFY_DB=sensen_dynamicfarm_verify
IMAGE_REPO=dynamicfarm-server

die() { echo "✗ $*" >&2; exit 1; }
# 退出时（含失败）删掉解密出的明文和写了一半的备份，释放锁。
RESTORE_PLAIN=""; BACKUP_PART=""; GUEST_PLAIN=""; WIPE_PLAIN=""; LOCKED=""
on_exit() {
  rm -f "${RESTORE_PLAIN}" "${BACKUP_PART}" "${BACKUP_PART:+$BACKUP_PART.age}" "${GUEST_PLAIN}" "${WIPE_PLAIN}"
  [ -z "$LOCKED" ] || rmdir "$DIR/.ops.lock" 2>/dev/null || true
}
trap on_exit EXIT
# 会改东西的步骤互斥（定时备份可能撞上手工部署或恢复）。被 kill -9 留下的锁，确认没有 ops.sh 在跑后手工 rmdir。
lock() { mkdir "$DIR/.ops.lock" 2>/dev/null || die "另一个 ops.sh 步骤正在运行（$DIR/.ops.lock）"; LOCKED=1; }
say() { echo "== $*" >&2; }
envget() { local line; line=$(grep -E "^$1=" "$ENV_FILE" 2>/dev/null | tail -n1 || true); printf '%s' "${line#*=}"; }
# 首次部署前 .env 里还没有 APP_IMAGE / GIT_SHA，compose 解析整份文件会报缺；先给占位值（不存在的镜像，起不来 app）。
dc() {
  local img sha; img=$(envget APP_IMAGE); sha=$(envget GIT_SHA)
  APP_IMAGE="${img:-$IMAGE_REPO:unset}" GIT_SHA="${sha:-unset}" docker compose -f "$DIR/compose.yml" --env-file "$ENV_FILE" "$@"
}
# 原子改写 .env 的一行，保持 0600。
envset() {
  local tmp; tmp=$(mktemp "$DIR/.env.XXXXXX")
  { grep -vE "^$1=" "$ENV_FILE" || true; printf '%s=%s\n' "$1" "$2"; } > "$tmp"
  chmod 600 "$tmp"; mv "$tmp" "$ENV_FILE"
}
port() { local p; p=$(envget DF_HOST_PORT); printf '%s' "${p:-3160}"; }
backup_dir() { local d; d=$(envget DF_BACKUP_DIR); printf '%s' "${d:-$DIR/backups}"; }
psql_in() { local db="$1"; shift; dc exec -T postgres psql -v ON_ERROR_STOP=1 -X -q -U "$DB_USER" -d "$db" "$@"; }
q() { psql_in "$DB" -tA -c "$1"; }
# 连不上库时报错退出，不当成“库不存在”（否则部署前备份会被悄悄跳过）。
db_exists() {
  local n; n=$(psql_in postgres -tA -c "SELECT count(*) FROM pg_database WHERE datname = '$DB'") || die "连不上数据库"
  [ "$n" = 1 ]
}
user_tables() { q "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public'"; }

check_env() {
  [ -f "$ENV_FILE" ] || die "缺少 ${ENV_FILE}（照 env.example 建，chmod 600）"
  [ -n "$(find "$ENV_FILE" -maxdepth 0 -perm 600)" ] || die ".env 权限必须是 600"
  local k
  for k in POSTGRES_PASSWORD TOKEN_PEPPER TRUSTED_PROXIES INVITE_EMAIL_DOMAIN PG_IMAGE AGE_RECIPIENT; do
    [ -n "$(envget "$k")" ] || die ".env 缺少 $k"
  done
  [[ "$(envget POSTGRES_PASSWORD)" =~ ^[A-Za-z0-9]{24,}$ ]] || die "POSTGRES_PASSWORD 要 24 位以上字母数字（它会拼进连接串）"
  local pepper; pepper=$(envget TOKEN_PEPPER); [ "${#pepper}" -ge 32 ] || die "TOKEN_PEPPER 至少 32 个字符"
  [[ "$(envget PG_IMAGE)" == *@sha256:* ]] || die "PG_IMAGE 要按 digest 引用"
  [[ "$(envget TRUSTED_PROXIES)" != *0.0.0.0* ]] || die "TRUSTED_PROXIES 不能是 0.0.0.0/0"
  # 这些开关由 compose.yml 写死；.env 里出现说明有人想改正式配置，先停下来问。
  for k in ACCOUNT_SIGNUP GUEST_ACCOUNTS GUEST_WRITES PARCEL_GUEST_WRITES DYNAMIC_FARM_RESELECT DYNAMIC_FARM_DEBUG_COINS QA_EMAIL_DOMAIN QA_EMAIL_CODE QA_PLAYER_IDS GOOGLE_CLIENT_IDS APPLE_BUNDLE_IDS; do
    ! grep -qE "^$k=" "$ENV_FILE" || die ".env 里不要写 ${k}：正式配置写死在 compose.yml"
  done
  # Journey 的邀请码组队语音不经过好友、年龄门和禁语音，动态农场正式服关着（SEN-C-536，compose.yml 钉成空值）。
  # 前面带空格或 export、等号前有空格、值为空的写法一样拒绝：出现就说明有人想开语音，先停下来问。
  for k in LIVEKIT_URL LIVEKIT_API_KEY LIVEKIT_API_SECRET LIVEKIT_ADMIN_URL LIVEKIT_MODE VOICE_NAMESPACE; do
    ! grep -qE "^[[:space:]]*(export[[:space:]]+)?$k[[:space:]]*=" "$ENV_FILE" ||
      die ".env 里不要写 ${k}：动态农场正式服不开 Journey 的组队语音（SEN-C-536，见 README）"
  done
}
# 动态农场自己的语音（SEN-C-556）：US-voice 上的正式 LiveKit。五项要么都不填，要么都填对；值不打印。
# 开关 DF_VOICE（所有者 SEN-C-697#19 批准开，SEN-C-739）：只认一行 DF_VOICE=1。开着时五项、PARCEL_FRIENDS=1、房间、条款版本和
# https 条款地址缺一项就拒绝，免得 deploy 备份、换了镜像后 app 才拒绝启动。不写 DF_VOICE 时只核对五项。
# 同发信配置，只在 check、deploy 和 voice-check 时核对：备份（cron）、回滚和恢复不因为语音配置而停。
DF_VOICE_KEYS="DF_LIVEKIT_URL DF_LIVEKIT_ADMIN_URL DF_LIVEKIT_API_KEY DF_LIVEKIT_API_SECRET DF_VOICE_NAMESPACE"
# 这一项最多一行，写成 k=值（行首不加空格或 export，等号两边不加空格）：envget 只认这种写法。
env_one() {
  if grep -qE "^[[:space:]]*(export[[:space:]]+)?$1[[:space:]]*=" "$ENV_FILE" && ! grep -qE "^$1=" "$ENV_FILE"; then
    die ".env 的 $1 要写成 $1=值（行首不加空格或 export，等号两边不加空格）"
  fi
  [ "$(grep -cE "^$1=" "$ENV_FILE" || true)" -le 1 ] || die ".env 的 $1 写了不止一行：留一行"
}
check_df_voice() {
  local k n=0 missing=""
  for k in $DF_VOICE_KEYS; do
    env_one "$k"
    if [ -n "$(envget "$k")" ]; then n=$((n + 1)); else missing="$missing $k"; fi
  done
  if [ "$n" != 0 ]; then
    [ "$n" = 5 ] || die "语音配置 $DF_VOICE_KEYS 要么都填，要么都不填（缺${missing}）"
    [[ "$(envget DF_LIVEKIT_URL)" =~ ^wss://[a-z0-9.-]+$ && "$(envget DF_LIVEKIT_URL)" != *-dev.* ]] ||
      die "DF_LIVEKIT_URL 要是正式语音的 wss://<域名>（如 wss://df-voice.prismoworks.com），不能是测试的"
    [[ "$(envget DF_LIVEKIT_ADMIN_URL)" =~ ^http://10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}:[0-9]{2,5}$ ]] ||
      die "DF_LIVEKIT_ADMIN_URL 要走 US-voice 的内网地址（如 http://10.94.1.6:7880），不走公网"
    [ "$(envget DF_VOICE_NAMESPACE)" = df-prod ] || die "正式服的 DF_VOICE_NAMESPACE 要是 df-prod"
    [[ "$(envget DF_LIVEKIT_API_KEY)" =~ ^[A-Za-z0-9]{3,64}$ ]] || die "DF_LIVEKIT_API_KEY 只能是字母数字"
    local secret; secret=$(envget DF_LIVEKIT_API_SECRET)
    [[ "$secret" =~ ^[A-Za-z0-9]{32,}$ ]] || die "DF_LIVEKIT_API_SECRET 要 32 位以上字母数字"
  fi
  grep -qE "^[[:space:]]*(export[[:space:]]+)?DF_VOICE[[:space:]]*=" "$ENV_FILE" || return 0
  [ "$(grep -cE "^[[:space:]]*(export[[:space:]]+)?DF_VOICE[[:space:]]*=" "$ENV_FILE")" = 1 ] && grep -qxE "DF_VOICE=1" "$ENV_FILE" ||
    die ".env 的 DF_VOICE 只能写一行 DF_VOICE=1（行首不加空格或 export，等号两边不加空格）；不开语音就删掉这一行"
  for k in PARCEL_FRIENDS PARCEL_ONLINE REALTIME_ENABLED CHAT_TERMS_VERSION CHAT_TERMS_URL; do env_one "$k"; done
  # 缺的项一次列全，不打印值。
  local lack=""
  [ "$n" = 5 ] || lack="${lack}；语音配置$missing"
  [ "$(envget PARCEL_FRIENDS)" = 1 ] || lack="${lack}；PARCEL_FRIENDS=1（组队只在好友之间）"
  case "$(envget PARCEL_ONLINE)" in ''|1) ;; *) lack="${lack}；房间：PARCEL_ONLINE 不写或写 1" ;; esac
  case "$(envget REALTIME_ENABLED)" in ''|1) ;; *) lack="${lack}；房间：REALTIME_ENABLED 不写或写 1" ;; esac
  case "$(envget CHAT_TERMS_VERSION)" in ''|2) ;; *) lack="${lack}；聊天条款第 2 版：CHAT_TERMS_VERSION 写 2 或不写" ;; esac
  local url; url=$(envget CHAT_TERMS_URL)
  [[ "$url" =~ ^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[^[:space:]]*)?$ && "${#url}" -le 512 ]] ||
    lack="${lack}；CHAT_TERMS_URL 要是 https:// 条款页面地址"
  [ -z "$lack" ] || die "开语音（DF_VOICE=1）还缺：${lack#；}"
}
# 开放注册（C-101）后，验证邮箱、找回密码和站外删号的验证码都要真的发出去。只在 check 和 deploy 时核对：
# 备份（cron）、回滚和恢复不因为缺发信配置而停。SMTP_URL 里有发信密码，只核对格式，不打印。
check_mail() {
  local k
  for k in SMTP_URL MAIL_FROM; do [ -n "$(envget "$k")" ] || die ".env 缺少 ${k}（开放注册后必填，见 env.example）"; done
  [[ "$(envget SMTP_URL)" =~ ^smtps?:// ]] || die "SMTP_URL 要以 smtp:// 或 smtps:// 开头"
}
check_release_env() {
  [[ "$(envget GIT_SHA)" =~ ^[0-9a-f]{40}$ ]] || die ".env 的 GIT_SHA 不是完整提交号"
  [ "$(envget APP_IMAGE)" = "$IMAGE_REPO:$(envget GIT_SHA)" ] || die "APP_IMAGE 要是 $IMAGE_REPO:<GIT_SHA>"
  local id; id=$(docker image inspect --format '{{.Id}}' "$(envget APP_IMAGE)" 2>/dev/null) || die "主机上没有镜像 $(envget APP_IMAGE)"
  [ "$id" = "$(envget APP_IMAGE_ID)" ] || die "镜像 ID 不符：主机上是 ${id}，.env 记的是 $(envget APP_IMAGE_ID)"
}

wait_pg() {
  dc up -d postgres >/dev/null
  local i
  # 走 TCP：postgres 镜像首次初始化时的临时服务只听 unix 套接字，用套接字检查会在初始化完成前就报就绪。
  for i in $(seq 60); do dc exec -T postgres pg_isready -h 127.0.0.1 -U "$DB_USER" -d postgres >/dev/null 2>&1 && return 0; sleep 2; done
  die "数据库 2 分钟内没有就绪"
}
health() {
  local want i body=""; want=$(envget GIT_SHA)
  for i in $(seq 45); do
    body=$(curl --noproxy '*' -fsS "http://127.0.0.1:$(port)/v1/healthz" 2>/dev/null || true)
    if [[ "$body" == *'"ok":true'* && "$body" == *"\"git_sha\":\"$want\""* ]]; then say "健康检查通过：$want"; return 0; fi
    sleep 2
  done
  die "健康检查 90 秒内没有通过（期望 git_sha=${want}）。看日志：docker compose -f $DIR/compose.yml logs --tail 100 app"
}

# 当前库的行数和指纹；备份和恢复都用它核对。
FINGERPRINT_SQL="
SELECT 'users', count(*)::text FROM users
UNION ALL SELECT 'user_identities', count(*)::text FROM user_identities
UNION ALL SELECT 'players', count(*)::text FROM players
UNION ALL SELECT 'parcel_claims', count(*)::text FROM parcel_claims
UNION ALL SELECT 'users_md5', md5(coalesce(string_agg(id::text || '|' || coalesce(email, '') || '|' || coalesce(password_hash, '') || '|' || coalesce(display_name, ''), ',' ORDER BY id), '')) FROM users
UNION ALL SELECT 'parcel_claims_md5', md5(coalesce(string_agg(community_id || '|' || layer || '|' || parcel_id || '|' || player_id || '|' || farm_version || '|' || farm_state::text, ',' ORDER BY community_id, layer, parcel_id), '')) FROM parcel_claims;"
fingerprint() { psql_in "$1" -tA -F ' ' -c "$FINGERPRINT_SQL"; }

do_init_db() {
  check_env; check_release_env; wait_pg
  db_exists || die "库 $DB 不存在（postgres 容器首次启动时按 POSTGRES_DB 建；被删了就用 restore）"
  say "建表前 public 下有 $(user_tables) 张表"
  # 用即将运行的镜像里的 schema.sql：全是 IF NOT EXISTS / ADD COLUMN IF NOT EXISTS，可重复执行；app 启动时也会再执行一遍。
  { echo "SET client_min_messages = warning;"; dc run --rm --no-deps -T --entrypoint cat app src/db/schema.sql; } | psql_in "$DB"
  local t
  for t in players tokens users user_identities parcel_claims; do
    [ "$(q "SELECT to_regclass('public.$t') IS NOT NULL")" = t ] || die "建表后缺少 $t"
  done
  say "建表完成：public 下 $(user_tables) 张表"
}

do_backup() {
  local label="${1:-}"
  [[ -z "$label" || "$label" =~ ^[a-z0-9-]{1,40}$ ]] || die "备份标签只能用小写字母、数字和 -"
  check_env; wait_pg
  local dir; dir=$(backup_dir); mkdir -p "$dir"; chmod 700 "$dir"
  local base; base="$dir/dynamicfarm-$(date -u +%Y%m%dT%H%M%SZ)${label:+-$label}"
  # 先写 .part，核对完才改名：失败的那次不会留下一个看起来像备份的文件（退出时删掉）。
  BACKUP_PART="$base.dump.part"
  dc exec -T postgres pg_dump -U "$DB_USER" -d "$DB" -Fc > "$BACKUP_PART" || die "pg_dump 失败"
  [ -s "$BACKUP_PART" ] || die "备份是空文件"
  # 在同一个数据库实例的临时库里真恢复一遍，行数和指纹从恢复出来的库算：记下的就是这份备份里的内容。
  psql_in postgres -c "DROP DATABASE IF EXISTS $VERIFY_DB" -c "CREATE DATABASE $VERIFY_DB OWNER $DB_USER"
  if ! dc exec -T postgres pg_restore -U "$DB_USER" -d "$VERIFY_DB" --no-owner --exit-on-error < "$BACKUP_PART"; then
    psql_in postgres -c "DROP DATABASE IF EXISTS $VERIFY_DB"; die "备份试恢复失败"
  fi
  local counts; counts=$(fingerprint "$VERIFY_DB") || die "算行数和指纹失败"
  psql_in postgres -c "DROP DATABASE IF EXISTS $VERIFY_DB"
  # 备份里有邮箱和密码哈希：一律用 age 公钥加密，明文不留下（私钥不在服务器上）。
  age -r "$(envget AGE_RECIPIENT)" -o "$BACKUP_PART.age" "$BACKUP_PART" || die "age 加密失败"
  printf '%s\n' "$counts" > "$base.counts"
  mv "$BACKUP_PART.age" "$base.dump.age"; rm -f "$BACKUP_PART"; BACKUP_PART=""
  local out="$base.dump.age"
  chmod 600 "$out" "$base.counts"
  # 不带标签的（定时备份）本机保留最近 DF_BACKUP_KEEP 份（默认 14）；异地副本由主机的备份方案负责，见 README。
  # 带标签的（部署前 pre-<提交号>、恢复前 pre-restore、手工标签）不轮换，回滚要用，确认不再需要后手工删。
  # 恢复时（NO_PRUNE=1）整个不轮换，免得删掉正要恢复的备份。
  if [ "${NO_PRUNE:-}" != 1 ]; then
    local keep; keep=$(envget DF_BACKUP_KEEP); keep=${keep:-14}
    { ls -1t "$dir"/dynamicfarm-*.dump.age 2>/dev/null || true; } | { grep -E '/dynamicfarm-[0-9]{8}T[0-9]{6}Z\.dump\.age$' || true; } \
      | tail -n +"$((keep + 1))" | while read -r old; do
      rm -f "$old" "${old%.dump.age}.counts"
    done
  fi
  say "备份完成：${out}（$(wc -c < "$out" | tr -d ' ') 字节）；$(tr '\n' ' ' < "$base.counts")"
  printf '%s\n' "$out"
}

do_restore() {
  local file="${1:-}" confirm="${2:-}"
  [ -n "$file" ] && [ -f "$file" ] || die "用法：ops.sh restore <备份文件> --confirm-drop"
  [ "$confirm" = --confirm-drop ] || die "恢复会删掉现在的 $DB 再重建；确认后加 --confirm-drop"
  check_env; wait_pg
  local counts="${file%.dump*}.counts" want
  [ -f "$counts" ] || die "缺少 ${counts}（备份时记下的行数和指纹），不知道恢复得对不对"
  want=$(cat "$counts")
  [[ "$file" == *.dump.age ]] || die "只恢复 ops.sh backup 产出的 .dump.age"
  [ -n "${AGE_IDENTITY:-}" ] && [ -f "$AGE_IDENTITY" ] || die "加密备份要用 AGE_IDENTITY=<私钥文件> 解密（私钥不放在服务器上，用完即删）"
  # 先解密到 0700 的备份目录里（退出时含失败都删掉），再做恢复前备份：备份轮换动不到这份。
  mkdir -p "$(backup_dir)"; chmod 700 "$(backup_dir)"
  RESTORE_PLAIN=$(mktemp "$(backup_dir)/restore.XXXXXX")
  age -d -i "$AGE_IDENTITY" -o "$RESTORE_PLAIN" "$file"
  say "停 app"
  dc stop app >/dev/null 2>&1 || true
  if db_exists && [ "$(user_tables)" != 0 ]; then
    say "先备份现在的库（标签 pre-restore），恢复错了还能回来"
    NO_PRUNE=1 do_backup pre-restore >/dev/null
  fi
  psql_in postgres -c "DROP DATABASE IF EXISTS $DB WITH (FORCE)" -c "CREATE DATABASE $DB OWNER $DB_USER"
  dc exec -T postgres pg_restore -U "$DB_USER" -d "$DB" --no-owner --exit-on-error < "$RESTORE_PLAIN" || die "pg_restore 失败；库现在是半恢复状态，app 保持停止"
  local got; got=$(fingerprint "$DB")
  if [ "$got" != "$want" ]; then
    echo "期望：$(printf '%s' "$want" | tr '\n' ' ')" >&2; echo "实际：$(printf '%s' "$got" | tr '\n' ' ')" >&2
    die "恢复后的行数或指纹和备份时记下的不一致；app 保持停止"
  fi
  say "恢复核对通过：$(printf '%s' "$got" | tr '\n' ' ')"
}

record_release() { printf '%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "$3" >> "$RELEASES"; }
# gate/ 先建好（755），免得 docker 替挂载点建一个 root 的目录，之后 ops.sh gate 写不进去（SEN-C-749）。
start_app() { install -d -m 755 "$DIR/gate"; dc up -d --no-deps app >/dev/null; health; }

do_deploy() {
  local sha="${1:-}" id="${2:-}"
  [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || die "用法：ops.sh deploy <完整提交号> <镜像ID sha256:...>"
  [[ "$id" =~ ^sha256:[0-9a-f]{64}$ ]] || die "镜像 ID 要写完整的 sha256:<64 位>"
  check_env; check_mail; check_df_voice
  local got; got=$(docker image inspect --format '{{.Id}}' "$IMAGE_REPO:$sha" 2>/dev/null) || die "主机上没有 $IMAGE_REPO:${sha}（先 ops.sh load）"
  [ "$got" = "$id" ] || die "镜像 ID 不符：主机上是 ${got}，要部署的是 $id"
  wait_pg
  if db_exists && [ "$(user_tables)" != 0 ]; then
    say "库里已有数据，部署前先备份（标签 pre-${sha:0:12}）"
    do_backup "pre-${sha:0:12}" >/dev/null
  fi
  envset APP_IMAGE "$IMAGE_REPO:$sha"; envset APP_IMAGE_ID "$id"; envset GIT_SHA "$sha"
  record_release deploy "$sha" "$id"
  do_init_db
  start_app
}

do_rollback() {
  local target="" restore=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --restore) restore="${2:-}"; [ -n "$restore" ] || die "--restore 后面要跟备份文件"; shift 2 ;;
      *) [[ "$1" =~ ^[0-9a-f]{40}$ ]] || die "要回到的版本写完整提交号"; target="$1"; shift ;;
    esac
  done
  check_env
  [ -f "$RELEASES" ] || die "没有 releases.log，不知道上一版是什么"
  local current line; current=$(envget GIT_SHA)
  if [ -z "$target" ]; then
    # 上一版 = 部署当前版本那一刻正在跑的版本：发布记录里每条记的是“从此开始跑的版本”（deploy 和 rollback 都算），
    # 所以取当前版本最后一次 deploy 之前、最近一条不是当前版本的记录。最后一条已是回滚时不猜，要写明版本。
    [ "$(tail -n1 "$RELEASES" | cut -f2,3)" = "deploy	$current" ] || die "最后一条发布记录不是当前版本的 deploy（之前回滚过）：请写明要回到的提交号"
    target=$(awk -F '\t' -v cur="$current" '{ a[NR] = $2; s[NR] = $3 } END {
      n = 0; for (i = NR; i >= 1; i--) if (a[i] == "deploy" && s[i] == cur) { n = i; break }
      for (i = n - 1; i >= 1; i--) if (s[i] != cur) { print s[i]; exit } }' "$RELEASES")
    [ -n "$target" ] || die "发布记录里没有比当前更早的其它版本"
  fi
  line=$(awk -F '\t' -v t="$target" '$3 == t { l = $0 } END { print l }' "$RELEASES")
  [ -n "$line" ] || die "发布记录里没有 $target"
  local id; id=$(printf '%s' "$line" | cut -f4)
  local got; got=$(docker image inspect --format '{{.Id}}' "$IMAGE_REPO:$target" 2>/dev/null) || die "主机上已经没有 $IMAGE_REPO:$target"
  [ "$got" = "$id" ] || die "镜像 ID 不符：主机上是 ${got}，记录的是 $id"
  say "回滚：$current → $target"
  [ -z "$restore" ] || do_restore "$restore" --confirm-drop
  envset APP_IMAGE "$IMAGE_REPO:$target"; envset APP_IMAGE_ID "$id"; envset GIT_SHA "$target"
  record_release rollback "$target" "$id"
  start_app
}

do_load() {
  local file="${1:-}" sum="${2:-}"
  [ -f "$file" ] && [[ "$sum" =~ ^[0-9a-f]{64}$ ]] || die "用法：ops.sh load <镜像包.tar.gz> <sha256>"
  local got; got=$( (sha256sum "$file" 2>/dev/null || shasum -a 256 "$file") | cut -d' ' -f1)
  [ "$got" = "$sum" ] || die "镜像包哈希不符：$got"
  local out; out=$(docker load -i "$file") || die "docker load 失败"
  printf '%s\n' "$out" >&2
  grep -q "Loaded image: $IMAGE_REPO:" <<< "$out" || die "镜像包里没有 $IMAGE_REPO:<提交号>"
  docker image ls --no-trunc --format '{{.Repository}}:{{.Tag}} {{.ID}}' "$IMAGE_REPO" >&2
}

do_invites() {
  local sub="${1:-}" extra=()
  case "$sub" in
    create|reset)
      # 密码只写到重定向的地方（受控存储）；不往终端打，也不留在服务器上。
      [ ! -t 1 ] || die "invites $sub 的输出含密码：请重定向到受控存储，例如 ssh 主机 '…/ops.sh invites create …' > 本机受控目录/xxx.csv"
      extra=(--out -) ;;
    list|disable) ;;
    *) die "用法：ops.sh invites <create|list|reset|disable> ..." ;;
  esac
  check_env; check_release_env
  dc exec -T app ./node_modules/.bin/tsx tools/invite_accounts.ts "$@" ${extra[@]+"${extra[@]}"}
}

# 删除游客号（C-146，所有者在 Q-265 选了 delete）。工具 tools/guest_purge.ts 在 app 容器里只连本库；
# 游客数据的备份在这台主机上落盘、核对、用 AGE_RECIPIENT 加密后，才把同一份备份交给工具删：工具在锁表的事务里重新取一遍，
# 和备份逐字节相同才删，删完核对条数，不对就整体回滚。明文备份退出时（含失败）删掉，只留 .age。
guest_tool() { dc exec -T app ./node_modules/.bin/tsx tools/guest_purge.ts "$@"; }
do_guests() {
  local sub="${1:-}"; [ $# -gt 0 ] && shift
  case "$sub" in
    plan) check_env; check_release_env; guest_tool plan ;;
    purge)
      [ "${1:-}" = --confirm-delete ] || die "删除游客号不可撤销（只能用备份恢复）；先跑 ops.sh guests plan 看条数，确认后加 --confirm-delete"
      lock; check_env; check_release_env; wait_pg
      say "先整库备份（标签 pre-guest-purge）"
      NO_PRUNE=1 do_backup pre-guest-purge >/dev/null
      local dir; dir=$(backup_dir); mkdir -p "$dir"; chmod 700 "$dir"
      local base; base="$dir/dynamicfarm-guests-$(date -u +%Y%m%dT%H%M%SZ)"
      GUEST_PLAIN="$base.txt.part"
      guest_tool backup --out - > "$GUEST_PLAIN" || die "游客数据备份失败，什么都没删"
      [ -s "$GUEST_PLAIN" ] || die "游客数据备份是空文件，什么都没删"
      guest_tool verify --backup - < "$GUEST_PLAIN" >&2 || die "游客数据备份核对失败，什么都没删"
      age -r "$(envget AGE_RECIPIENT)" -o "$base.txt.age" "$GUEST_PLAIN" || die "age 加密失败，什么都没删"
      chmod 600 "$base.txt.age"
      guest_tool purge --backup - --confirm-database "$DB" < "$GUEST_PLAIN" >&2 || die "删除没有完成，已整体回滚（游客备份留在 $base.txt.age）"
      say "游客号已删除；游客备份 $base.txt.age，整库备份见上一行 pre-guest-purge"
      printf '%s\n' "$base.txt.age" ;;
    restore)
      local file="${1:-}"
      [ -n "$file" ] && [ -f "$file" ] && [[ "$file" == *.txt.age ]] || die "用法：ops.sh guests restore <ops.sh guests purge 产出的 .txt.age> --confirm-restore"
      [ "${2:-}" = --confirm-restore ] || die "恢复会把备份里的游客号插回本库；确认后加 --confirm-restore"
      [ -n "${AGE_IDENTITY:-}" ] && [ -f "$AGE_IDENTITY" ] || die "加密备份要用 AGE_IDENTITY=<私钥文件> 解密（私钥不放在服务器上，用完即删）"
      lock; check_env; check_release_env; wait_pg
      mkdir -p "$(backup_dir)"; chmod 700 "$(backup_dir)"
      GUEST_PLAIN=$(mktemp "$(backup_dir)/guests-restore.XXXXXX")
      age -d -i "$AGE_IDENTITY" -o "$GUEST_PLAIN" "$file" || die "解密失败"
      guest_tool restore --backup - --confirm-database "$DB" < "$GUEST_PLAIN" >&2 || die "恢复没有完成，已整体回滚" ;;
    *) die "用法：ops.sh guests <plan|purge --confirm-delete|restore <备份> --confirm-restore>" ;;
  esac
}

# 老存档清档（C-751，R49；规则见 src/ops/farm_wipe.ts）。工具 tools/farm_wipe.ts 在 app 容器里只连本库。运维开关从 .env 读、原样交给工具：
# PARCEL_WIPE_BACKUP（1 备份 / 0 不备份）、PARCEL_WIPE_BACKUP_DAYS（备份留几天）、PARCEL_WIPE_WARDROBE（keep 衣柜留着 / coins 折成金币），
# 不写按默认（备份、留 30 天、衣柜留着）。备份同 guests：先整库备份（标签 pre-farm-wipe），地块存档备份落盘、核对、用 AGE_RECIPIENT 加密后，
# 把同一份交给工具：工具锁表后重新取一遍，和备份逐字节相同才清。清档备份的文件名带保留天数，到期由 farm-wipe prune 删（每次清档后也跑一次）；
# 整库备份照 ops.sh backup 的规矩留着。PARCEL_WIPE_BACKUP=0 时两份备份都不做，直接清（运行记录里记着没备份）。
wipe_tool() {
  local k v envs=()
  for k in PARCEL_WIPE_BACKUP PARCEL_WIPE_BACKUP_DAYS PARCEL_WIPE_WARDROBE; do v=$(envget "$k"); [ -z "$v" ] || envs+=(-e "$k=$v"); done
  dc exec -T ${envs[@]+"${envs[@]}"} app ./node_modules/.bin/tsx tools/farm_wipe.ts "$@"
}
wipe_days() {
  local d; d=$(envget PARCEL_WIPE_BACKUP_DAYS); d=${d:-30}
  [[ $d =~ ^[1-9][0-9]{0,3}$ ]] && [ "$d" -le 3650 ] || die "PARCEL_WIPE_BACKUP_DAYS 是 1–3650 的整数天，现在是 $d"
  printf '%s' "$d"
}
# 过了保留天数的清档备份（文件名 dynamicfarm-farm-wipe-<UTC 时间>-keep<天>d.txt.age）删掉；别的文件不碰。
prune_wipe_backups() {
  local dir f name ts days at now; dir=$(backup_dir); now=$(date -u +%s)
  for f in "$dir"/dynamicfarm-farm-wipe-*-keep*d.txt.age; do
    [ -f "$f" ] || continue
    name=$(basename "$f")
    [[ $name =~ ^dynamicfarm-farm-wipe-([0-9]{8})T([0-9]{2})([0-9]{2})([0-9]{2})Z-keep([0-9]{1,4})d\.txt\.age$ ]] || continue
    ts="${BASH_REMATCH[1]} ${BASH_REMATCH[2]}:${BASH_REMATCH[3]}:${BASH_REMATCH[4]}"; days=${BASH_REMATCH[5]}
    at=$(date -u -d "$ts" +%s) || continue
    if [ $((at + days * 86400)) -lt "$now" ]; then rm -f "$f"; say "清档备份过了 $days 天，已删：$name"; fi
  done
}
do_farm_wipe() {
  local sub="${1:-}"; [ $# -gt 0 ] && shift
  local operator="" confirm="" skip="" file=""
  case "$sub" in
    plan) check_env; check_release_env; wipe_tool plan ;;
    runs) check_env; check_release_env; wipe_tool runs ;;
    prune) lock; check_env; prune_wipe_backups ;;
    run)
      while [ $# -gt 0 ]; do case "$1" in --operator) operator="${2:-}"; shift 2 || shift ;; --confirm-wipe) confirm=1; shift ;; *) die "用法：ops.sh farm-wipe run --operator <执行人> --confirm-wipe" ;; esac; done
      [ -n "$operator" ] || die "要写 --operator <执行人>（记进运行记录）"
      [ -n "$confirm" ] || die "清档会把所有农场换成新档（只能用备份恢复）；先跑 ops.sh farm-wipe plan 看条数，确认后加 --confirm-wipe"
      lock; check_env; check_release_env; wait_pg
      if [ "$(envget PARCEL_WIPE_BACKUP)" = 0 ]; then
        say "PARCEL_WIPE_BACKUP=0：不备份，直接清档"
        wipe_tool wipe --no-backup --confirm-database "$DB" --operator "$operator" >&2 || die "清档没有完成，已整体回滚"
        return
      fi
      local days; days=$(wipe_days)
      say "先整库备份（标签 pre-farm-wipe）"
      NO_PRUNE=1 do_backup pre-farm-wipe >/dev/null
      local dir; dir=$(backup_dir); mkdir -p "$dir"; chmod 700 "$dir"
      local base; base="$dir/dynamicfarm-farm-wipe-$(date -u +%Y%m%dT%H%M%SZ)-keep${days}d"
      WIPE_PLAIN="$base.txt.part"
      wipe_tool backup --out - > "$WIPE_PLAIN" || die "地块存档备份失败，什么都没清"
      [ -s "$WIPE_PLAIN" ] || die "地块存档备份是空文件，什么都没清"
      wipe_tool verify --backup - < "$WIPE_PLAIN" >&2 || die "地块存档备份核对失败，什么都没清"
      age -r "$(envget AGE_RECIPIENT)" -o "$base.txt.age" "$WIPE_PLAIN" || die "age 加密失败，什么都没清"
      chmod 600 "$base.txt.age"
      wipe_tool wipe --backup - --confirm-database "$DB" --operator "$operator" < "$WIPE_PLAIN" >&2 || die "清档没有完成，已整体回滚（地块存档备份留在 $base.txt.age）"
      prune_wipe_backups
      say "已清档；地块存档备份 $base.txt.age（留 $days 天），整库备份见上一行 pre-farm-wipe"
      printf '%s\n' "$base.txt.age" ;;
    restore)
      file="${1:-}"; [ $# -gt 0 ] && shift
      [ -n "$file" ] && [ -f "$file" ] && [[ "$file" == *.txt.age ]] || die "用法：ops.sh farm-wipe restore <ops.sh farm-wipe run 产出的 .txt.age> --operator <执行人> --confirm-restore [--skip-conflicts]"
      while [ $# -gt 0 ]; do case "$1" in --operator) operator="${2:-}"; shift 2 || shift ;; --confirm-restore) confirm=1; shift ;; --skip-conflicts) skip=1; shift ;; *) die "不认识的参数 $1" ;; esac; done
      [ -n "$operator" ] || die "要写 --operator <执行人>（记进运行记录）"
      [ -n "$confirm" ] || die "恢复会把备份里的农场存档写回本库（清档后玩的进度没了）；确认后加 --confirm-restore"
      [ -n "${AGE_IDENTITY:-}" ] && [ -f "$AGE_IDENTITY" ] || die "加密备份要用 AGE_IDENTITY=<私钥文件> 解密（私钥不放在服务器上，用完即删）"
      lock; check_env; check_release_env; wait_pg
      mkdir -p "$(backup_dir)"; chmod 700 "$(backup_dir)"
      WIPE_PLAIN=$(mktemp "$(backup_dir)/farm-wipe-restore.XXXXXX")
      age -d -i "$AGE_IDENTITY" -o "$WIPE_PLAIN" "$file" || die "解密失败"
      wipe_tool restore --backup - --confirm-database "$DB" --operator "$operator" ${skip:+--skip-conflicts} < "$WIPE_PLAIN" >&2 || die "恢复没有完成，已整体回滚" ;;
    *) die "用法：ops.sh farm-wipe <plan|run --operator <执行人> --confirm-wipe|restore <备份> --operator <执行人> --confirm-restore|prune|runs>" ;;
  esac
}

# 房间里的举报（C-330）：只读导出，每行一条 JSON。含双方的账号编号和昵称，export 只能重定向到受控存储，不往终端打。
do_reports() {
  local sub="${1:-}"
  case "$sub" in
    export) [ ! -t 1 ] || die "reports export 的输出含账号编号和昵称：请重定向到受控存储，例如 ssh 主机 '…/ops.sh reports export' > 本机受控目录/reports.jsonl" ;;
    count) ;;
    *) die "用法：ops.sh reports <export|count> [--days <天数>|--since <YYYY-MM-DD>]" ;;
  esac
  check_env; check_release_env
  dc exec -T app ./node_modules/.bin/tsx tools/parcel_reports.ts "$@"
}

# 聊天禁言（C-521）：mute / unmute 直接写库，服务端下一条发言就按新的算。list 含账号编号和昵称，只能重定向到受控存储。
do_chat() {
  local sub="${1:-}"
  case "$sub" in
    mute|unmute) ;;
    list) [ ! -t 1 ] || die "chat list 的输出含账号编号和昵称：请重定向到受控存储，例如 ssh 主机 '…/ops.sh chat list' > 本机受控目录/mutes.jsonl" ;;
    *) die "用法：ops.sh chat <mute <编号> <小时数> <原因…> --by <缩写>|unmute <编号>|list [--all]>" ;;
  esac
  check_env; check_release_env
  dc exec -T app ./node_modules/.bin/tsx tools/chat_mutes.ts "$@"
}

# 禁语音（SEN-C-541）：ban / unban 直接写库，服务端下一次发证、邀请或语音心跳（5 秒一次）就按新的算。list 同 chat list。
do_voice() {
  local sub="${1:-}"
  case "$sub" in
    ban|unban) ;;
    list) [ ! -t 1 ] || die "voice list 的输出含账号编号和昵称：请重定向到受控存储，例如 ssh 主机 '…/ops.sh voice list' > 本机受控目录/voice-bans.jsonl" ;;
    *) die "用法：ops.sh voice <ban <编号> <小时数> <原因…> --by <缩写>|unban <编号>|list [--all]>" ;;
  esac
  check_env; check_release_env
  dc exec -T app ./node_modules/.bin/tsx tools/voice_bans.ts "$@"
}

# 已认领地块的编号（SEN-C-725）：生成全城 3D 楼的主机定时取（docs/plans/C-725.md）。只读，只有地块编号，不含玩家信息。
do_city3d_claims() {
  [ $# -eq 0 ] || die "用法：ops.sh city3d-claims"
  check_env; check_release_env
  dc exec -T app ./node_modules/.bin/tsx tools/city3d_claims.ts
}

do_smoke() {
  check_env; check_release_env
  # 默认在 app 容器里打它自己的 3000 端口；给了入口地址（如 https://…/dynamicfarm/v1）就走入口。
  # Google 登录由冒烟工具按 app 容器里的 GOOGLE_CLIENT_IDS 判断（C-259）：空着就核对它关着（503 GOOGLE_UNAVAILABLE），开着照旧核对。
  # 不另加参数，回滚到旧镜像时旧工具照样能跑。
  local invite=""; [ "${1:-}" != --invite ] || { invite=1; shift; }
  local base="${1:-http://127.0.0.1:3000/v1}" args
  args=(--base "$base" --git-sha "$(envget GIT_SHA)")
  [ -z "$invite" ] || args+=(--invite-stdin)
  dc exec -T app ./node_modules/.bin/tsx tools/dynamicfarm_smoke.ts "${args[@]}"
}

# 语音密钥核对（SEN-C-556）：用当前镜像起一个一次性 app 容器（读同一份 .env），拿 DF_LIVEKIT_* 调一次管理接口列房间。
# 只读，不改 app、不重启；不打印密钥。
VOICE_CHECK_JS="import { RoomServiceClient } from 'livekit-server-sdk';
const e = process.env;
try {
  const rooms = await new RoomServiceClient(e.DF_LIVEKIT_ADMIN_URL, e.DF_LIVEKIT_API_KEY, e.DF_LIVEKIT_API_SECRET, { requestTimeout: 5 }).listRooms();
  console.log('语音管理接口和密钥可用：' + e.DF_LIVEKIT_ADMIN_URL + '，' + e.DF_VOICE_NAMESPACE + ' 下 ' + rooms.filter(r => r.name.startsWith(e.DF_VOICE_NAMESPACE + '-')).length + ' 个房间');
} catch (err) { console.error('语音管理接口不可用：' + (err && err.message)); process.exit(1); }"
do_voice_check() {
  check_env; check_df_voice; check_release_env
  [ -n "$(envget DF_LIVEKIT_URL)" ] || die ".env 里还没有 DF_LIVEKIT_*（见 README“动态农场语音”）"
  dc run --rm --no-deps -T app node --input-type=module -e "$VOICE_CHECK_JS"
}

# 最低版本门（SEN-C-749，server/src/parcels/version_gate.ts）：部署目录的 gate/gate.json 只读挂进 app 容器（compose.yml，
# DF_GATE_FILE），服务端发现文件改了就在 2 秒内重读，不重启。格式同 P0 的 gate.json：{"min_version": N, "update_url": "…"}。
# .env 的 DF_MIN_VERSION / DF_UPDATE_URL 是下限：文件只能调高最低版本；文件里没有下载地址时用 .env 的。
# 没有下载地址时最低版本不生效（玩家被挡住却没处下载）。每次改动在 gate.log 记一行：时间、谁、改前、改后。
GATE_DIR="$DIR/gate"
GATE_FILE="$GATE_DIR/gate.json"
GATE_LOG="$DIR/gate.log"
# 文件里的一项（min_version / update_url），没有为空。只认 ops.sh 自己写的那种单行格式。
gate_get() {
  [ -f "$GATE_FILE" ] || return 0
  case "$1" in
    min_version) sed -nE 's/.*"min_version": *([0-9]+).*/\1/p' "$GATE_FILE" | head -n1 ;;
    update_url) sed -nE 's/.*"update_url": *"([^"]*)".*/\1/p' "$GATE_FILE" | head -n1 ;;
  esac
}
# 服务端现在生效的最低版本和下载地址（健康检查的 df_min_version、df_update_url，最低版本 0 为关），一行“版本 地址”；连不上为空。
gate_live() {
  local h; h=$(curl --noproxy '*' -fsS --max-time 3 "http://127.0.0.1:$(port)/v1/healthz" 2>/dev/null) || return 0
  printf '%s %s' "$(sed -nE 's/.*"df_min_version":([0-9]+).*/\1/p' <<<"$h")" "$(sed -nE 's/.*"df_update_url":"([^"]*)".*/\1/p' <<<"$h")"
}
gate_show() {
  [ $# -eq 0 ] || die "用法：ops.sh gate show"
  local live; live=$(gate_live)
  echo "生效中：${live:-（健康检查不通）}（最低版本 0 为关）"
  echo ".env 下限：DF_MIN_VERSION=$(envget DF_MIN_VERSION) DF_UPDATE_URL=$(envget DF_UPDATE_URL)"
  echo "运行时文件：min_version=$(gate_get min_version) update_url=$(gate_get update_url)"
  [ ! -f "$GATE_LOG" ] || { echo "最近的改动："; tail -n 5 "$GATE_LOG"; }
}
gate_set() {
  local usage="用法：ops.sh gate min-version <版本号> [<下载地址>] --by <缩写>（版本号 0 为关；不给下载地址就沿用原来的）"
  local version="" url="" by="" have_url=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --by) [ $# -ge 2 ] || die "$usage"; by=$2; shift 2 ;;
      *) if [ -z "$version" ]; then version=$1; elif [ -z "$have_url" ]; then url=$1; have_url=1; else die "$usage"; fi; shift ;;
    esac
  done
  [[ "$version" =~ ^(0|[1-9][0-9]{0,9})$ ]] || die "$usage"
  [[ "$by" =~ ^[A-Za-z0-9._-]{1,32}$ ]] || die "要写 --by <缩写>（字母数字，记进 gate.log）"
  if [ -n "$have_url" ]; then
    # 只收简单的 https 地址：它原样进 JSON 和玩家的浏览器
    [[ "$url" =~ ^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[A-Za-z0-9._~%/+=-]*)?$ && "${#url}" -le 512 ]] ||
      die "下载地址要是 https:// 开头的简单地址（不带引号、空格、问号）"
  else
    url=$(gate_get update_url)
  fi
  if [ "$version" != 0 ] && [ -z "$url" ] && [ -z "$(envget DF_UPDATE_URL)" ]; then
    die "开最低版本要有下载地址：命令里给，或 .env 写 DF_UPDATE_URL（没有地址时服务端不生效，玩家被挡住也没处下载）"
  fi
  local floor; floor=$(envget DF_MIN_VERSION)
  if [[ "$floor" =~ ^[0-9]+$ ]] && [ "$version" -lt "$floor" ]; then
    say "注意：.env 的 DF_MIN_VERSION=$floor 比 $version 高，生效的仍是 ${floor}（文件只能调高）"
  fi
  local before="min_version=$(gate_get min_version) update_url=$(gate_get update_url)"
  local body="{\"min_version\": $version${url:+, \"update_url\": \"$url\"}}"
  # 容器里的服务端用别的用户读：目录 755、文件 644（只有版本号和下载地址，不是秘密）
  install -d -m 755 "$GATE_DIR"
  local tmp; tmp=$(mktemp "$GATE_DIR/.gate.XXXXXX")
  printf '%s\n' "$body" > "$tmp"; chmod 644 "$tmp"; mv "$tmp" "$GATE_FILE"
  printf '%s\tby=%s\tfrom: %s\tto: min_version=%s update_url=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$by" "$before" "$version" "$url" >> "$GATE_LOG"
  say "已写 ${GATE_FILE}：$body"
  # 等服务端读到（它 2 秒内重读）；没有下载地址或低于 .env 下限时，生效值以健康检查为准
  local want=0 want_url=${url:-$(envget DF_UPDATE_URL)}
  if [ -n "$want_url" ]; then
    want=$version
    if [[ "$floor" =~ ^[0-9]+$ ]] && [ "$want" -lt "$floor" ]; then want=$floor; fi
  fi
  local i live=""
  for i in $(seq 1 10); do
    live=$(gate_live)
    [ "$live" != "$want $want_url" ] || { say "服务端已生效：最低版本 ${want}（0 为关），下载地址 ${want_url:-无}"; return 0; }
    sleep 1
  done
  die "文件已写、已记进 gate.log，但服务端 10 秒内没报出“$want ${want_url}”（健康检查报的是 ${live:-连不上}）：看 docker logs 里的 df_gate 行"
}
do_gate() {
  local sub="${1:-}"; [ $# -gt 0 ] && shift
  case "$sub" in
    show) gate_show "$@" ;;
    min-version) lock; gate_set "$@" ;;
    *) die "用法：ops.sh gate show | gate min-version <版本号> [<下载地址>] --by <缩写>" ;;
  esac
}

do_status() {
  dc ps
  curl --noproxy '*' -fsS "http://127.0.0.1:$(port)/v1/healthz" || echo "健康检查不通" >&2
  echo; [ -f "$RELEASES" ] && tail -n 5 "$RELEASES"
  ls -lt "$(backup_dir)" 2>/dev/null | head -n 8 || true
}

cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
  check) check_env; check_mail; check_df_voice; dc config -q; say ".env 和 compose 配置通过" ;;
  load) lock; do_load "$@" ;;
  deploy) lock; do_deploy "$@" ;;
  init-db) lock; do_init_db ;;
  rollback) lock; do_rollback "$@" ;;
  backup) lock; do_backup "$@" ;;
  restore) lock; do_restore "$@"; start_app ;;
  invites) do_invites "$@" ;;
  guests) do_guests "$@" ;;
  farm-wipe) do_farm_wipe "$@" ;;
  reports) do_reports "$@" ;;
  chat) do_chat "$@" ;;
  voice) do_voice "$@" ;;
  smoke) do_smoke "$@" ;;
  city3d-claims) do_city3d_claims "$@" ;;
  voice-check) do_voice_check ;;
  gate) do_gate "$@" ;;
  status) do_status ;;
  *) sed -n '2,30p' "$0" >&2; exit 2 ;;
esac
