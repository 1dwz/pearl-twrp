#!/system/bin/sh
# crypt-diag.sh —— FBE/metadata 加密链取证（在 TWRP 里跑）
echo "===== 1) crypto 属性"
getprop | grep -iE 'ro.crypto|vold.decrypt|ro.boot.force' | sort

echo "===== 2) /data 与 /metadata 挂载状态"
mount | grep -E ' /data | /metadata | /data_mirror '
echo "-- df:"; df -h /data 2>&1 | tail -1

echo "===== 3) 用户表（决定 TWRP 列不列用户 0/999）"
echo "-- userlist.xml:"; cat /data/system/users/userlist.xml 2>&1
echo "-- users/ 目录:"; ls -l /data/system/users/ 2>&1
echo "-- 999/0 的 xml 是否存在:"; ls -l /data/system/users/0.xml /data/system/users/999.xml 2>&1

echo "===== 4) vold 的密钥包裹（CE/DE key，keymaster 包裹）"
for u in 0 999; do
  for t in ce de; do
    echo "-- user_keys/$t/$u:"; ls -l /data/misc/vold/user_keys/$t/$u/ 2>&1
  done
done

echo "===== 5) metadata 加密的 keyblob"
ls -l /metadata/vold/metadata_encryption/key/ 2>&1
for f in encrypted_key keymaster_key_blob secdiscardable version; do
  p=/metadata/vold/metadata_encryption/key/$f
  [ -f "$p" ] && echo "  $f: $(stat -c %s $p) bytes  sha256=$(sha256sum $p | cut -d' ' -f1)"
done

echo "===== 6) gatekeeper / spblob（用户凭据 ↔ CE 密钥的绑定点）"
ls -l /data/system/gatekeeper* 2>&1
ls -l /data/system_de/0/spblob/ 2>&1
ls -l /data/misc/keystore/ 2>&1 | head -5

echo "===== 7) CE 存储是否可见（这决定“看不到 0 用户”）"
echo "-- /data/media:"; ls -l /data/media/ 2>&1
echo "-- /data/media/0 前几项:"; ls /data/media/0 2>&1 | head -5
echo "-- /data/user:"; ls -l /data/user/ 2>&1
echo "-- /data/data 前几项:"; ls /data/data 2>&1 | head -5

echo "===== 8) metadata 分区本身与 TEE 状态"
echo "-- metadata 分区 sha256（与备份里的比，必须一致）:"
sha256sum /dev/block/by-name/metadata 2>&1
echo "-- 分区尺寸:"; blockdev --getsize64 /dev/block/by-name/metadata
echo "-- keymaster 相关进程:"; ps -A 2>/dev/null | grep -iE 'keymaster|gatekeeper|teesim|keystore' | head

echo "===== 9) TWRP 自己的解密日志（关键行）"
grep -iE 'decrypt|crypto|keymaster|gatekeeper|metadata|/data' /tmp/recovery.log 2>/dev/null | tail -40

echo "===== 10) 内核侧"
dmesg 2>/dev/null | grep -iE 'keymaster|gatekeeper|dm-crypt|fscrypt|ice|inline' | tail -20
