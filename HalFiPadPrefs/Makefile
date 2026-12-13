# 子工程被 aggregate.mk 用 make -C 调用时，必须自行初始化 Theos 环境。
include $(THEOS)/makefiles/common.mk

# A14（arm64e）设备的「设置」进程是 arm64e 二进制，纯 arm64 bundle 会报损坏，必须 fat。
ARCHS = arm64 arm64e

BUNDLE_NAME = HalFiPadPrefs
HalFiPadPrefs_FILES = $(wildcard *.m)
HalFiPadPrefs_ROOT_PATH = /Library/PreferenceBundles
HalFiPadPrefs_IS_PREFERENCE_BUNDLE = YES
HalFiPadPrefs_FRAMEWORKS = UIKit

# 云端 SDK 没有 Preferences / SpringBoardServices / FrontBoardServices / OnBoardingKit
# 私有框架头文件与 .tbd，全部符号交给 dyld 在运行时从「设置」App 解析。
HalFiPadPrefs_LDFLAGS = -Wl,-undefined,dynamic_lookup
HalFiPadPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-variable

include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp entry.plist $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/HalFiPadPrefs.plist$(ECHO_END)
