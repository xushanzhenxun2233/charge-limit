#!/system/bin/sh
# 卸载时: 停守护进程并还原所有写过的节点
MODDIR=${0%/*}
[ -f "$MODDIR/module.prop" ] || MODDIR=/data/adb/modules/chargelimit
BIN="$MODDIR/bin/chargelimit"

# 先记下本模块是否持有 COOL_DOWN 强制锁（restore 会把它清零）
OF=$(sed -n 's/^our_force=//p' /data/adb/chargelimit/state 2>/dev/null | tail -n 1)

if [ -f "$BIN" ]; then
	sh "$BIN" restore >/dev/null 2>&1
	sh "$BIN" stop >/dev/null 2>&1
fi

# 兜底释放本模块设置的 COOL_DOWN 强制锁（只释放自己的，不动其它模块的）
VOTEFORCE_DIR=/proc/oplus-votable/COOL_DOWN
if [ -n "$OF" ] && [ "$OF" != 0 ] && [ -e "$VOTEFORCE_DIR/force_active" ]; then
	echo 0 >"$VOTEFORCE_DIR/force_active" 2>/dev/null
fi

# 兜底还原
COOL=/sys/class/oplus_chg/battery/cool_down
MMI=/sys/class/oplus_chg/battery/mmi_charging_enable
[ -e "$COOL" ] && echo 0 >"$COOL" 2>/dev/null
[ -e "$MMI" ] && echo 1 >"$MMI" 2>/dev/null

rm -rf /data/adb/chargelimit
