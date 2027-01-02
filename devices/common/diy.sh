#!/bin/bash
#=================================================
shopt -s extglob

sed -i '$a src-git AspirantH https://github.com/AspirantH/openwrt-packages.git;main' feeds.conf.default
sed -i "/telephony/d" feeds.conf.default

sed -i "s?targets/%S/packages?targets/%S/\$(LINUX_VERSION)?" include/feeds.mk

sed -i "s?git.openwrt.org/\(project\|feed\)?github.com/openwrt?g" feeds.conf.default

./scripts/feeds update -a
./scripts/feeds install -a -p AspirantH -f
./scripts/feeds install -a

# 上游 luci-mod-status 依赖了不存在的 luci-app-vantage，导致 rootfs 安装阶段失败
if [ -f "feeds/AspirantH/luci-mod-status/Makefile" ]; then
  sed -i 's/[[:space:]]*+luci-app-vantage//g' feeds/AspirantH/luci-mod-status/Makefile
fi

# 定制 feed 的 luci-mod-status 依赖 luci-mod-dashboard，后者的
# view/dashboard/include/20_lan.js 里有 'require tools.dhcp'；该静态资源由 luci-base 提供，
# 且只存在于较新的 luci master（24.10 / 25.x 等发布分支没有）。当 luci-base 与定制 feed 里的
# luci 模块版本不一致时，/www/luci-static/resources/tools/dhcp.js 缺失，登录
# /cgi-bin/luci/admin/dashboard 就会报：
#   HTTP error 404 while loading class file "/luci-static/resources/tools/dhcp.js"
# 这里在 luci-base 未提供该文件时，用仓库内置的副本补齐（files/ 覆盖层优先于软件包安装结果）。
LUCI_DHCP_JS="feeds/luci/modules/luci-base/htdocs/luci-static/resources/tools/dhcp.js"
if [ ! -f "$LUCI_DHCP_JS" ]; then
  echo "luci-base 未提供 tools/dhcp.js，使用内置副本补齐（修复 dashboard 404）"
  install -D -m 644 devices/common/www/luci-static/resources/tools/dhcp.js \
    files/www/luci-static/resources/tools/dhcp.js
fi

# wechatpush 基础设置页需使用带 getMACHints() 的 Hosts 实例
WP_JS="feeds/AspirantH/luci-app-wechatpush/htdocs/luci-static/resources/view/wechatpush/config.js"
[ -f "$WP_JS" ] && sed -i -e "/'require tools.firewall as fwtool';/a 'require network';" -e 's/this\.callHostHints()/network.getHostHints()/' "$WP_JS"

sed -i "s/192.168.1/10.0.0/" package/base-files/files/bin/config_generate

sed -i "s#false; \\\#true; \\\#" include/download.mk

echo "$(date +"%s")" >version.date
sed -i "s/DEFAULT_PACKAGES:=/DEFAULT_PACKAGES:=luci-app-firewall luci-app-package-manager \
luci-base luci-compat luci-lib-ipkg kmod-nvme libcurl luci-lib-fs coreutils coreutils-stty shadow-utils shadow-useradd mount-utils smartd mdadm libuci-lua \
wget-ssl curl autocore htop nano kmod-lib-zstd kmod-tcp-bbr kmod-tun ca-bundle ip-full ruby ruby-yaml unzip bash block-mount resolveip ds-lite swconfig luci-app-footstrap-files /" include/target.mk

sed -i "s/^.*vermagic$/\techo '1' > \$(LINUX_DIR)\/.vermagic/" include/kernel-defaults.mk

status=$(curl -H "Authorization: token $REPO_TOKEN" -s "https://api.github.com/repos/AspirantH/openwrt-packages/actions/runs" | jq -r '.workflow_runs[0].status')
echo "$status"
while [[ "$status" == "in_progress" || "$status" == "queued" ]];do
	echo "wait 5s"
	sleep 5
	status=$(curl -H "Authorization: token $REPO_TOKEN" -s "https://api.github.com/repos/AspirantH/openwrt-packages/actions/runs" | jq -r '.workflow_runs[0].status')
done

sed -i 's/max_requests 3/max_requests 20/g' package/network/services/uhttpd/files/uhttpd.config
sed -i "s/tty\(0\|1\)::askfirst/tty\1::respawn/g" target/linux/*/base-files/etc/inittab

sed -i "/^VERSION_CODE:=/c\VERSION_CODE:=$(date +%Y%m%d)" include/version.mk

sed -i 's/option timeout 30/option timeout 60/g' package/system/rpcd/files/rpcd.config

sed -i \
	-e "s/+\(luci\|luci-ssl\|uhttpd\)\( \|$\)/\2/" \
	-e "s/+nginx\( \|$\)/+nginx-ssl\1/" \
	-e 's/+python\( \|$\)/+python3/' \
	-e 's?../../lang?$(TOPDIR)/feeds/packages/lang?' \
	package/feeds/AspirantH/*/Makefile

sed -i -e "s/set \${s}.country='\${country || ''}'/set \${s}.country='\${country || \"CN\"}'/g" package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc

LUCI_MOD_SYSTEM="feeds/luci/modules/luci-mod-system"
if [ -d "$LUCI_MOD_SYSTEM" ]; then
    rm -rf "$LUCI_MOD_SYSTEM/htdocs/luci-static/resources/view/system/leds.js"
    rm -rf "$LUCI_MOD_SYSTEM/htdocs/luci-static/resources/view/system/led-trigger/"
    sed -i '/"admin\/system\/leds": {/,/^	},/d' \
        "$LUCI_MOD_SYSTEM/root/usr/share/luci/menu.d/luci-mod-system.json"
    sed -i '/"fs": { "\/sys\/class\/leds": "directory" }/,/^	},/d' \
        "$LUCI_MOD_SYSTEM/root/usr/share/luci/menu.d/luci-mod-system.json"
    sed -i '/"init": "led",/d' \
        "$LUCI_MOD_SYSTEM/root/usr/share/ucitrack/luci-mod-system-system.json"
    sed -i 's/"getLEDs", //g' \
        "$LUCI_MOD_SYSTEM/root/usr/share/rpcd/acl.d/luci-mod-system.json"
fi

# 为 nftables、libnftnl 和 firewall4 补上 fullcone 表达式支持
case "$REPO_BRANCH" in
  main) FULLCONE_PATCHES="devices/common/patches/fullconenat/main" ;;
  *)    FULLCONE_PATCHES="devices/common/patches/fullconenat/stable" ;;
esac
install -D -m 644 "$FULLCONE_PATCHES/nftables-fullcone.patch" \
  package/network/utils/nftables/patches/002-nftables-add-fullcone-expression-support.patch
install -D -m 644 "$FULLCONE_PATCHES/libnftnl-fullcone.patch" \
  package/libs/libnftnl/patches/001-libnftnl-add-fullcone-expression-support.patch
install -D -m 644 "$FULLCONE_PATCHES/firewall4-fullcone.patch" \
  package/network/config/firewall4/patches/001-firewall4-add-support-for-fullcone-nat.patch
sed -i 's/+kmod-nft-nat \\/+kmod-nft-nat +kmod-nft-fullcone \\/' \
  package/network/config/firewall4/Makefile

# 补齐 luci-base 的在线用户、温度 RPC 与 fullcone 特性，并在防火墙通用设置中提供开关
patch -p1 -d feeds/luci < devices/common/patches/luci/luci-base-rpc.patch
patch -p1 -d feeds/luci < devices/common/patches/luci/luci-app-firewall-fullcone.patch
cat >> feeds/luci/applications/luci-app-firewall/po/zh_Hans/firewall.po <<'EOF'

msgid "Enable FullCone NAT"
msgstr "启用全锥型 NAT"

msgid "Enable FullCone NAT6"
msgstr "启用 IPv6 全锥型 NAT"
EOF

rm -rf package/feeds/packages/jool package/feeds/routing/batman-adv
