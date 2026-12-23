include $(TOPDIR)/rules.mk

# AI-Disclosure: AI-assisted / AI-generated; reviewed and tested by
#                Perry Melange <isprotejesvalkata@gmail.com>
PKG_NAME:=ucode-mod-snmp-client
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

PKG_LICENSE:=GPL-2.0-only
PKG_MAINTAINER:=Perry Melange <isprotejesvalkata@gmail.com>

include $(INCLUDE_DIR)/package.mk

define Package/ucode-mod-snmp-client
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Pure ucode SNMPv1/v2c client library
  PKGARCH:=all
  EXTRA_DEPENDS:=ucode (>=0),
  EXTRA_DEPENDS+= ucode-mod-socket (>=0)
endef

define Package/ucode-mod-snmp-client/description
  A lightweight, zero-C-dependency SNMPv1 and SNMPv2c client library written
  in pure ucode. Provides ASN.1/BER packet encoding/decoding and UDP session
  helpers for GET and GETNEXT subtree walks.
endef

define Build/Compile
	true
endef

define Package/ucode-mod-snmp-client/install
	$(CP) ./files/* $(1)/
endef

$(eval $(call BuildPackage,ucode-mod-snmp-client))
