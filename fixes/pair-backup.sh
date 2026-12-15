#!/system/bin/sh
# pair-backup.sh —— 成对快照的前置校验 + metadata 备份 + 清单（在 TWRP 里跑）
# 用法: pair-backup.sh [DEST]      DEST 默认 /tmp/pairback
# 设计依据（本机实测）：
#   /data 的 CE 密钥组在 /data/misc/vold/user_keys、/data/system_de/0/spblob、/data/misc/keystore
#   metadata 加密密钥在 /metadata/vold/metadata_encryption/key
#   两者必须"同源"；任意一组单独回滚 = CE 解不开 = 看不到 0 用户
set -u
AREC=/system/bin/arec
DEST=${1:-/tmp/pairback}
mkdir -p "$DEST" || exit 1
TS=$(date +%Y%m%d-%H%M%S)
FAIL=0

echo "== 1) 前提检查"
[ -x "$AREC" ] || { echo "FATAL: 缺少 $AREC"; exit 2; }

CE_OK=0
if [ -d /data/media/0 ] && [ -r /data/media/0 ]; then CE_OK=1; fi
echo "   CE(user0) 可见: $CE_OK   （0 = /data/media/0 读不到，说明没解开 CE，此时备份 /data 只会有 DE 部分）"
grep -q ' /data ' /proc/self/mounts || { echo "FATAL: /data 未挂载"; FAIL=1; }
grep -q ' /metadata ' /proc/self/mounts || echo "   WARN: /metadata 未挂载（有些版本按需挂载）"

echo "== 2) 记录三组密钥的指纹（还原后必须逐项比对）"
M="$DEST/keys-$TS.txt"
{
  echo "# ts=$TS  ce_visible=$CE_OK"
  echo "## 设备组 /metadata/vold/metadata_encryption/key"
  for f in encrypted_key keymaster_key_blob secdiscardable version; do
    p=/metadata/vold/metadata_encryption/key/$f
    [ -f "$p" ] && echo "meta/$f $(stat -c %s $p) $(sha256sum $p | cut -d' ' -f1)"
  done
  echo "## 用户组 user 0 (de/ce)"
  for t in de ce; do
    for f in /data/misc/vold/user_keys/$t/0/*/*; do
      [ -f "$f" ] && echo "uk/$t/0/$(basename $(dirname $f))/$(basename $f) $(stat -c %s $f) $(sha256sum $f | cut -d' ' -f1)"
    done
  done
  echo "## 凭据组 spblob"
  for f in /data/system_de/0/spblob/*; do
    [ -f "$f" ] && echo "spblob/$(basename $f) $(stat -c %s $f) $(sha256sum $f | cut -d' ' -f1)"
  done
  echo "## keystore"
  for f in /data/misc/keystore/*; do
    [ -f "$f" ] && echo "keystore/$(basename $f) $(stat -c %s $f) $(sha256sum $f | cut -d' ' -f1)"
  done
  echo "## metadata 分区整块"
  echo "meta_partition $(blockdev --getsize64 /dev/block/by-name/metadata) $(sha256sum /dev/block/by-name/metadata | cut -d' ' -f1)"
} > "$M" 2>/dev/null
echo "   指纹写入 $M （$(wc -l < $M) 行）"

echo "== 3) 备份 metadata 分区（32MB，几秒；必须和 /data 同一时刻）"
"$AREC" dump metadata "$DEST/metadata.img.gz" --level 1 --manifest "$DEST/manifest.txt" >/dev/null 2>&1
[ -f "$DEST/metadata.img.gz" ] && echo "   metadata.img.gz $(stat -c %s $DEST/metadata.img.gz) bytes" || { echo "   FATAL: metadata 备份失败"; FAIL=1; }

echo "== 4) userdata 的处理方式（不能在本机落盘，226GiB 放不进自己）"
echo "   请用 host 端流式拉取（USB 实测 ~175MB/s）："
echo "   adb exec-out $AREC dump userdata - --raw --manifest /tmp/u.man > userdata.img"
echo "   adb pull /tmp/u.man ."
echo "   或用 TWRP 界面备份 Data（但请确认本版已排除密钥组，见 TW_BACKUP_EXCLUSIONS）"

echo "== 5) 结论"
[ "$CE_OK" = "1" ] || { echo "REFUSE: CE 未解开，此时做 /data 备份会丢 CE 数据，先解决解密再备"; FAIL=1; }
[ "$FAIL" = "0" ] && echo "OK 对(metadata) 已就绪；data 侧请按上面第 4 步成对采集" || echo "FAIL"
exit $FAIL
