#!/system/bin/sh
# Magisk / KernelSU late_start service: 等开机完成后拉起守护进程
MODDIR=${0%/*}
[ -f "$MODDIR/module.prop" ] || MODDIR=/data/adb/modules/chargelimit

# KernelSU 安装器先跑 customize.sh 再解压文件，权限可能没设上，这里补一次
chmod 755 "$MODDIR/bin/chargelimit" "$MODDIR/www/cgi-bin/api" 2>/dev/null
chmod 755 "$MODDIR/service.sh" "$MODDIR/action.sh" "$MODDIR/uninstall.sh" 2>/dev/null

# 等待开机完成（最多约 4 分钟）
i=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$i" -lt 120 ]; do
	sleep 2
	i=$((i + 1))
done
sleep 3

if command -v setsid >/dev/null 2>&1; then
	setsid sh "$MODDIR/bin/chargelimit" daemon >/dev/null 2>&1 </dev/null &
else
	(sh "$MODDIR/bin/chargelimit" daemon >/dev/null 2>&1 </dev/null &)
fi
