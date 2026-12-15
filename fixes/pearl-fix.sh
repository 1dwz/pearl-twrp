#!/bin/bash
# pearl-fix.sh —— 在 cloud build 的 device tree 上打"备份/还原正确性"补丁#
# 修什么（每条都是实机踩过或用 crypt-diag 取证过的）：
#   1. TW_BACKUP_EXCLUSIONS 排除"密钥组"：/data/misc/vold/user_keys、/data/misc/keystore、
#      /data/system_de/0/spblob。原因：这组文件跨快照混用 = CE 解不开 = 还原后看不到 user 0。
#      排除后，TWRP 还原 /data 时用"当前"凭据重新加密写入，自洽可解。
#   2. 内置 arec（静态引擎）+ pair-backup/pair-restore/crypt-diag 到 recovery ramdisk，
#      让成对快照与取证在设备上一条命令可跑。
#   3. 断言 crypto 相关 flag 与 metadata backup=1 都在（缺了就失败，不产出坏包）。
#
# 用法: pearl-fix.sh <device_path> [repo_root]
set -euo pipefail
export LC_ALL=C   # 字节级处理，避免 python/awk 按 GBK 解码 UTF-8 的 BoardConfig

TREE="${1:?需要 device tree 路径，例如 device/xiaomi/pearl}"
ROOT="${2:-$(pwd)}"
FIXES="$ROOT/fixes"

echo "=== pearl-fix: tree=$TREE fixes=$FIXES"

# ---------- 1) BoardConfig：排除密钥组 ----------
BC="$TREE/BoardConfig.mk"
[ -f "$BC" ] || { echo "FATAL: 找不到 $BC"; exit 1; }

EXCL='/data/fonts /data/misc/vold/user_keys /data/misc/keystore /data/system_de/0/spblob'
if grep -q '^TW_BACKUP_EXCLUSIONS' "$BC"; then
  echo "--- 现有 TW_BACKUP_EXCLUSIONS:"
  grep '^TW_BACKUP_EXCLUSIONS' "$BC"
  # 只补缺失项，避免重复
  CUR=$(grep '^TW_BACKUP_EXCLUSIONS' "$BC" | head -1 | sed 's/^TW_BACKUP_EXCLUSIONS[[:space:]]*:*=[[:space:]]*//')
  NEW="$CUR"
  for p in /data/misc/vold/user_keys /data/misc/keystore /data/system_de/0/spblob; do
    case " $NEW " in *" $p "*) ;; *) NEW="$NEW $p";; esac
  done
  if [ "$NEW" != "$CUR" ]; then
    awk -v new="$NEW" '/^TW_BACKUP_EXCLUSIONS/ && !done { print "TW_BACKUP_EXCLUSIONS := " new; done=1; next } { print }' "$BC" > "$BC.pearlfix" && mv "$BC.pearlfix" "$BC"
    echo "+++ 已扩展为: $(grep '^TW_BACKUP_EXCLUSIONS' "$BC")"
  else
    echo "=== 已包含全部密钥组，无需修改"
  fi
else
  printf '\n# 备份时排除密钥组：跨快照混用会导致 CE 解不开（pearl-fix）\nTW_BACKUP_EXCLUSIONS := %s\n' "$EXCL" >> "$BC"
  echo "+++ 新增: $(grep '^TW_BACKUP_EXCLUSIONS' "$BC" | tail -1)"
fi

# ---------- 2) 断言 crypto flag 存在 ----------
echo "--- crypto flag 断言"
need_crypto=0
for f in TW_INCLUDE_CRYPTO TW_INCLUDE_CRYPTO_FBE TW_INCLUDE_FBE_METADATA_DECRYPT BOARD_USES_METADATA_PARTITION; do
  if grep -qE "^${f}[[:space:]]*:*=" "$BC"; then
    echo "  OK  $f"
  else
    echo "  MISSING $f -> 追加"
    printf '%s := true\n' "$f" >> "$BC"
    need_crypto=1
  fi
done
echo "  (crypto patch applied=$need_crypto)"

# ---------- 3) 断言 twrp.flags ----------
TF="$TREE/recovery/root/system/etc/twrp.flags"
if [ -f "$TF" ]; then
  if grep -E '^/metadata' "$TF" | grep -q 'backup=1'; then
    echo "  OK  twrp.flags: /metadata 带 backup=1"
  else
    echo "  FATAL: twrp.flags 的 /metadata 缺 backup=1（metadata 与 data 不成对 → 还原后解不开）"
    exit 1
  fi
  if grep -E '^/data' "$TF" | grep -q 'keydirectory='; then
    echo "  OK  twrp.flags: /data 带 keydirectory"
  else
    echo "  WARN: twrp.flags 的 /data 没有 keydirectory，FBE 解密可能失败"
  fi
else
  echo "  WARN: 没有 $TF"
fi

# ---------- 4) 内置 arec + 脚本 ----------
BIN="$TREE/recovery/root/system/bin"
mkdir -p "$BIN"
for f in arec pair-backup.sh pair-restore.sh crypt-diag.sh; do
  [ -f "$FIXES/$f" ] || { echo "FATAL: 缺 fixes/$f"; exit 1; }
  cp -f "$FIXES/$f" "$BIN/$f"
  chmod 755 "$BIN/$f"
  echo "  + $BIN/$f  ($(stat -c %s "$BIN/$f") bytes, sha256=$(sha256sum "$BIN/$f" | cut -c1-16))"
done

# TWRP 的 /system/bin 在 ramdisk 里，PATH 已包含，因此直接 arec 可调用
echo "=== pearl-fix 完成"
