include $(TOPDIR)/rules.mk

# AI-Disclosure: AI-assisted / AI-generated; reviewed and tested by
#                Perry Melange <isprotejesvalakta@gmail.com>

PKG_NAME:=snmp-scraper
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

PKG_LICENSE:=GPL-2.0-only
PKG_MAINTAINER:=Perry Melange <isprotejesvalakta@gmail.com>

include $(INCLUDE_DIR)/package.mk

define Package/snmp-scraper
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Profile-driven SNMP scraper, discovery, and live monitor
  PKGARCH:=all
  EXTRA_DEPENDS:=ucode (>=0),
  EXTRA_DEPENDS+= ucode-mod-rtnl (>=0),
  EXTRA_DEPENDS+= ucode-mod-ubus (>=0),
  EXTRA_DEPENDS+= ucode-mod-snmp-client (>=0)
endef

define Package/snmp-scraper/description
  Profile-driven SNMP telemetry scraper, local subnet SNMP discovery tool,
  and live terminal monitor for OpenWrt routers.
endef

define Build/Compile
	true
endef

define Package/snmp-scraper/install
	$(CP) ./files/* $(1)/
	chmod 0755 $(1)/usr/bin/snmpscrape $(1)/usr/bin/snmpdiscover $(1)/usr/bin/snmpmon

endef

$(eval $(call BuildPackage,snmp-scraper))
