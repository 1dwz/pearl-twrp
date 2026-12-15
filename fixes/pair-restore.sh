#!/system/bin/sh
# pair-restore.sh —— 成对还原，带"密钥组"策略（在 TWRP 里跑）
# 用法:
#   pair-restore.sh <dir> [--with-keys] [--force]
#     <dir> 里要有 metadata.img.gz 与 manifest.txt（pair-backup.sh 产物）
#   默认：只还原 metadata + userdata 的数据部分，**不碰密钥组**、不动 999
#   --with-keys：连密钥组一起还原（必须在 /metadata 同为该快照时才用，否则必定解不开）
# 为什么这样默认：密钥组跨快照混用 = CE 解不开 = 0 用户消失，这是实机踩过的真凶
set -u
AREC=/system/bin/arec
DIR=${1:?用法: pair-restore.sh <dir> [--with-keys] [--force]}
WITH_KEYS=0; FORCE=0
for a in "$@"; do [ "$a" = "--with-keys" ] && WITH_KEYS=1; [ "$a" = "--force" ] && FORCE=1; done
MAN="$DIR/manifest.txt"
[ -f "$MAN" ] || { echo "FATAL: 缺 $MAN"; exit 2; }
META_LINE=$(grep '^metadata|' "$MAN" | head -1)
[ -n "$META_LINE" ] || { echo "FATAL: manifest 里没有 metadata 行"; exit 2; }
MB=$(echo "$META_LINE" | cut -d'|' -f2)
MS=$(echo "$META_LINE" | cut -d'|' -f3)
echo "metadata: bytes=$MB sha256=$MS"

echo "== 1) 前置：确认 /data 与 /metadata 当前挂载状态"
MOUNTED=$(grep -c ' /data ' /proc/self/mounts)
echo "   /data mounted=$MOUNTED（在 TWRP 里建议先 umount /data /metadata 再写，避免写到缓存层）"

echo "== 2) 还原 metadata（先 metadata，后 data：让 dm-crypt 层先就位）"
"$AREC" restore metadata "$DIR/metadata.img.gz" "$MS" $([ "$FORCE" = 1 ] && echo --force) || { echo "FATAL: metadata 还原失败"; exit 3; }

echo "== 3) 还原 userdata"
if [ -f "$DIR/userdata.img" ]; then
  U_LINE=$(grep '^userdata|' "$MAN" | head -1)
  UB=$(echo "$U_LINE" | cut -d'|' -f2); US=$(echo "$U_LINE" | cut -d'|' -f3)
  "$AREC" restore userdata "$DIR/userdata.img" "$US" $([ "$FORCE" = 1 ] && echo --force) || { echo "FATAL: userdata 还原失败"; exit 4; }
elif [ -f "$DIR/userdata.img.gz" ]; then
  U_LINE=$(grep '^userdata|' "$MAN" | head -1)
  UB=$(echo "$U_LINE" | cut -d'|' -f2); US=$(echo "$U_LINE" | cut -d'|' -f3)
  "$AREC" restore userdata "$DIR/userdata.img.gz" "$US" $([ "$FORCE" = 1 ] && echo --force) || { echo "FATAL: userdata 还原失败"; exit 4; }
else
  echo "   SKIP: 目录里没有 userdata.img（只还原了 metadata）"
fi

echo "== 4) 密钥组策略"
if [ "$WITH_KEYS" = "1" ]; then
  echo "   --with-keys：用备份里的密钥组覆盖当前（风险自负，且 archive 里必须有这些路径）"
  echo "   注意：本步用 tar/文件级还原，需你自己把 pair-keys.tar.gz 解到 /data 根"
  [ -f "$DIR/pair-keys.tar.gz" ] && tar -xzf "$DIR/pair-keys.tar.gz" -C /data && echo "   keys restored" || echo "   WARN: 没有 pair-keys.tar.gz，跳过"
else
  echo "   默认不碰密钥组：保持当前 /data 内的 CE/DE 包裹 + 当前 /metadata 密钥，"
  echo "   因此还原后仍能解 CE、仍能看到 user 0（代价：回到旧快照的『凭据』做不到）"
fi

echo "== 5) 999（分身）残留清理：不同源时会让 vold 解锁整条链失败"
if [ -f /data/system/users/999.xml ] || [ -f /data/system/users/999.xml.fallback ]; then
  if [ "$WITH_KEYS" != "1" ]; then
    echo "   检测到 999 用户表，但没有同源的 999 密钥 → 演出/分身会解锁失败；"
    echo "   建议：mv /data/system/users/999.xml* /data/system/users/999.xml.disabled"
  fi
else
  echo "   无 999 用户表"
fi

echo "== 6) 还原后必做：不要在 TWRP 里继续挂 /data 写东西"
echo "   直接 reboot，让 Android 的 vold 走完整解锁流程；起不来时跑 crypt-diag.sh 取证"
echo "DONE"
