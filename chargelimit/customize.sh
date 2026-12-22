#!/system/bin/sh
# 安如磐石 安装脚本 (Magisk / KernelSU / APatch 通用)
MODDIR=${0%/*}
[ -f "$MODDIR/module.prop" ] || MODDIR=/data/adb/modules/chargelimit

ui_print "- 安如磐石 v1.7.0（一加/OPPO 充电功率限制 · 双平台适配）"
ui_print "- 设备: $(getprop ro.product.brand 2>/dev/null) $(getprop ro.product.model 2>/dev/null) / $(getprop ro.board.platform 2>/dev/null) / Android $(getprop ro.build.version.release 2>/dev/null)"

# 权限
chmod 755 "$MODDIR/bin/chargelimit" 2>/dev/null
chmod 755 "$MODDIR/service.sh" "$MODDIR/action.sh" "$MODDIR/uninstall.sh" 2>/dev/null
chmod 644 "$MODDIR/module.prop" "$MODDIR/README.md" 2>/dev/null
chmod 755 "$MODDIR/bin" 2>/dev/null
chmod 755 "$MODDIR/www" "$MODDIR/www/cgi-bin" 2>/dev/null
chmod 644 "$MODDIR/www/index.html" 2>/dev/null
chmod 755 "$MODDIR/www/cgi-bin/api" 2>/dev/null
chmod 755 "$MODDIR/webroot" 2>/dev/null
chmod 644 "$MODDIR/webroot/index.html" "$MODDIR/webroot/config.json" 2>/dev/null

COOL=/sys/class/oplus_chg/battery/cool_down
MMI=/sys/class/oplus_chg/battery/mmi_charging_enable
PLAT=$(getprop ro.board.platform 2>/dev/null)
if [ -e "$COOL" ] && [ -e "$MMI" ]; then
	ui_print "- 已检测到 oplus_chg 充电控制节点 (cool_down / mmi_charging_enable)"
	case "$PLAT" in
	canoe | sun | moon)
		ui_print "- 平台档案: sm8850（ColorOS 16 · COOL_DOWN 投票器 · 单电芯 100W：11 档，1 档≈20W；非私有协议档位映射输入电流上限）"
		;;
	*)
		ui_print "- 平台档案: legacy（SM8475 等旧平台 · 直接写 chip->cool_down）"
		;;
	esac
else
	ui_print "! 未检测到 oplus_chg 节点，本模块仅适用于一加/OPPO/真我 ColorOS 机型"
	ui_print "! 模块仍会安装，但守护进程不会产生效果"
fi

# 首次安装时生成默认配置（升级不覆盖用户配置）
if [ ! -f /data/adb/chargelimit/config.conf ]; then
	sh "$MODDIR/bin/chargelimit" status >/dev/null 2>&1
	ui_print "- 已生成默认配置: 目标 30W (cool_down 档位 3)，充电上限关闭"
else
	ui_print "- 保留已有配置: /data/adb/chargelimit/config.conf"
fi

ui_print "- 重启后自动生效；也可立即执行: su -c 'sh $MODDIR/bin/chargelimit restart'"
ui_print "- 网页控制台: su -c 'sh $MODDIR/bin/chargelimit serve' 后浏览器打开 http://127.0.0.1:8899/"
ui_print "- 用法见模块目录 README.md，或执行 chargelimit help"
