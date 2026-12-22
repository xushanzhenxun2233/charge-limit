#!/system/bin/sh
# Magisk / KernelSU 模块页「执行」按钮: 每点一次按预设循环切换功率档位
MODDIR=${0%/*}
[ -f "$MODDIR/module.prop" ] || MODDIR=/data/adb/modules/chargelimit
BIN="$MODDIR/bin/chargelimit"

sh "$BIN" ensure-daemon >/dev/null 2>&1
sh "$BIN" cycle
echo
sh "$BIN" status
echo
echo "（再点一次「执行」切换到下一档: 10W → 20W → 30W → 50W → 80W → 关闭）"
