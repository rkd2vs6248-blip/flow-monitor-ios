TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = FlowHUD
FlowHUD_FILES = Tweak.xm
FlowHUD_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
FlowHUD_FRAMEWORKS = UIKit Foundation
FlowHUD_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries

include $(THEOS_MAKE_PATH)/tweak.mk
