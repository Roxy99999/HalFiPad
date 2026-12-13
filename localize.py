# -*- coding: utf-8 -*-
"""把 HalFiPadPrefs 资源 plist 里的英文显示文案替换为中文。
只处理显示类字段，绝不改 key/defaults/PostNotification/文件/值类型。
"""
import plistlib, glob, os

HERE = os.path.dirname(os.path.abspath(__file__))
RES = os.path.join(HERE, "HalFiPadPrefs", "Resources")

# 完整字符串 -> 中文。保留行首符号以维持原版式。
M = {
    "Hius ◦ 🇻🇳": "原作者 Hius",
    "@helios017": "@Roxy99999",
    "▽ GESTURES STYLE": "▽ 手势模式",
    "△ STATUS BAR STYLE": "△ 状态栏样式",
    "Original": "原生",
    "Disabled": "关闭",
    "Modern": "现代（全面屏）",
    "Left_": "仅左侧上滑",
    "_Right": "仅右侧上滑",
    "Miniature": "精简手势",
    "iPad": "iPad 样式",
    "iPad Extra": "iPad 增强",
    "iPhoneX": "iPhone X",
    "iPhoneX*": "iPhone X（校准）",
    "iPhone11*": "iPhone 11（校准）",
    "◦ Double Swipe Gestures": "◦ 双击/二次滑动手势",
    "✯ General Settings": "✯ 通用设置",
    "◦ CC Status Bar": "◦ 控制中心状态栏",
    "◦ FaceID / Padlock UI": "◦ 面容 ID / 锁屏动画",
    "◦ No Breadcrumb": "◦ 隐藏返回上级面包屑",
    "◦ Quick LS Shortcuts": "◦ 锁屏快捷按钮（手电筒/相机）",
    "✯ Misc Settings": "✯ 其他设置",
    "△ Require [Modern] gestures.": "△ 需将手势模式设为「现代（全面屏）」。",
    "◦ CC Animation": "◦ 控制中心动画",
    "◦ CC Grabber": "◦ 控制中心顶部指示条",
    "◦ Combination Buttons X": "◦ 全面屏式按键组合（音量+电源截图）",
    "◦ Swipe To Reachability": "◦ 下滑触发单手可达",
    "✯ Customization": "✯ 自定义",
    "▷ Battery": "▷ 电池百分比",
    "▷ Home Bar": "▷ 底部横条",
    "▷ Inset": "▷ 底部留白",
    "▷ iPad Features": "▷ iPad 功能",
    "▷ Keyboard": "▷ 键盘",
    "▷ Miscellaneous": "▷ 杂项",
    "✓ Apply": "✓ 应用并重启用户空间",
    "↺ Reset": "↺ 重置设置",
    "✯ App Style": "✯ 应用样式",
    "✯ Border Color": "✯ 边框颜色",
    "✯ Bottom Inset": "✯ 底部留白",
    "✯ Camera UI": "✯ 相机界面",
    "✯ Charging": "✯ 充电",
    "✯ Dock": "✯ Dock 栏",
    "✯ Dock Settings": "✯ Dock 设置",
    "✯ Homescreen": "✯ 主屏幕",
    "✯ Keyboard settings": "✯ 键盘设置",
    "✯ Percentage": "✯ 百分比",
    "✯ Springboard": "✯ 桌面（SpringBoard）",
    "✯ Status Bar": "✯ 状态栏",
    "Battery": "电池",
    "Home Bar": "底部横条",
    "Inset": "底部留白",
    "Keyboard": "键盘",
    "Miscellaneous": "杂项",
    "iPad Features": "iPad 功能",
    "In-App": "应用内",
    "0.0: Disable": "0.0：关闭",
    "* Turn off Battery Percentage in Settings/Battery.": "* 请先在「设置-电池」中关闭系统自带百分比。",
    "Need turn off the [Only Percentage in CC] before.": "需先关闭「仅在控制中心显示百分比」。",
    "◦ App Switcher Round Corner": "◦ 后台卡片圆角",
    "◦ Auto Hide": "◦ 自动隐藏",
    "◦ Bottom Inset": "◦ 底部留白",
    "◦ Bottom Inset In-App": "◦ 应用内底部留白",
    "◦ Bottom Offset:": "◦ 底部偏移：",
    "◦ Dark Appearance": "◦ 深色外观",
    "◦ Dock Round Corner": "◦ Dock 圆角",
    "◦ Force Oriention Landscape Lock": "◦ 强制横屏锁定",
    "◦ Globe/Dictation Offset:": "◦ 地球/听写键偏移：",
    "◦ Grid Switcher": "◦ 网格状后台",
    "◦ HEIGHT:": "◦ 高度：",
    "◦ Hide Indicator": "◦ 隐藏指示器",
    "◦ Hide On Status Bar": "◦ 在状态栏隐藏",
    "◦ In-App": "◦ 应用内",
    "◦ In-App Dock": "◦ 应用内 Dock",
    "◦ Lockscreen": "◦ 锁屏",
    "◦ More Icons": "◦ 更多图标",
    "◦ No Background": "◦ 无背景",
    "◦ No Gestures While Using": "◦ 使用时禁用手势",
    "◦ No Icon Fly While Unlock": "◦ 解锁时图标不飞入",
    "◦ No Launch App Animation": "◦ 关闭应用启动动画",
    "◦ No Page Dots/Icon Label": "◦ 隐藏页码点/图标文字",
    "◦ Only Percentage in CC *": "◦ 仅在控制中心显示百分比 *",
    "◦ Picture in Picture": "◦ 画中画",
    "◦ Radius:": "◦ 圆角半径：",
    "◦ Recent Apps": "◦ 最近使用的应用",
    "◦ Reduce Icon Row": "◦ 减少图标行数",
    "◦ Screen Display Round Corner": "◦ 屏幕显示圆角",
    "◦ Size Custom": "◦ 自定义尺寸",
    "◦ Split View/SlideOver": "◦ 分屏/侧滑",
    "◦ Style iPhone 11 [beta]": "◦ iPhone 11 样式 [测试]",
    "◦ Swipe To Screenshot": "◦ 下滑截图",
    "◦ Two-finger at once swipes down from the status bar to screenshot.": "◦ 双指从状态栏同时下滑即可截图。",
    "◦ Using Non-Latin Language": "◦ 使用非拉丁语言键盘",
    "◦ WIDTH:": "◦ 宽度：",
    "◦ With Bottom Higher": "◦ 底部抬高",
    "◦ Zoom / Flips Control": "◦ 变焦 / 翻转控制",
    "◦ iPad Dock": "◦ iPad 式 Dock",
    "⚠ Some apps require Split View/Slide Over or Only effective with iPad style.": "⚠ 部分应用需开启分屏/侧滑，或仅在 iPad 样式下生效。",
    "✔ Kill App": "✔ 结束应用进程",
    "◦ Default": "◦ 默认",
    "◦ Dynamic": "◦ 动态（随电量变色）",
    "◦ Normal": "◦ 普通",
    "◦ Static": "◦ 静态",
    "◦ iPad": "◦ iPad 样式",
}

DISPLAY_KEYS = {"label", "footerText", "title", "validTitles", "accountName"}

def disp(v):
    if isinstance(v, str):
        return M.get(v, v)
    if isinstance(v, list):
        return [M.get(x, x) if isinstance(x, str) else x for x in v]
    return v

def conv(o):
    if isinstance(o, dict):
        return {k: (disp(v) if k in DISPLAY_KEYS else conv(v)) for k, v in o.items()}
    if isinstance(o, list):
        return [conv(x) for x in o]
    return o

changed = 0
for f in glob.glob(os.path.join(RES, "*.plist")):
    name = os.path.basename(f)
    if name in ("defaults.plist", "Info.plist"):
        continue
    with open(f, "rb") as fp:
        d = plistlib.load(fp)
    nd = conv(d)
    with open(f, "wb") as fp:
        plistlib.dump(nd, fp, sort_keys=False)
    changed += 1
    print("localized", name)
print("done", changed)
