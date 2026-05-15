<p align="center">
  <img src="assets/icon.png" width="150" alt="晨星答题助手图标-移动版">
</p>

<h1 align="center">小星答题助手</h1>

<p align="center">基于 OCR 屏幕识别的答题参考助手 Android 应用</p>

<p align="center">
  <img src="https://img.shields.io/badge/Android-7.0%2B-green?logo=android" alt="Android 7.0+">
  <img src="https://img.shields.io/badge/Flutter-3.2+-blue?logo=flutter" alt="Flutter 3.2+">
  <img src="https://img.shields.io/badge/License-Proprietary-red" alt="License">
</p>

<p align="center">
  <b>桌面版请访问：</b>
  <a href="https://github.com/Huoxing999/answer-assistant-ocr">answer-assistant-ocr</a>
</p>

通过屏幕截图识别题目内容，自动匹配题库并显示参考答案。

## 功能特性

- **屏幕 OCR 识别**：使用 Google ML Kit 中文文字识别引擎，实时捕获屏幕内容
- **题库匹配**：支持导入 Excel (xlsx/xls) 和 CSV 格式题库，自动匹配识别到的题目
- **悬浮窗操作**：
  - 识别区域框：可拖动、可缩放、支持边缘检测调整大小
  - 参考答案框：可拖动、可缩放、位置和大小自动记忆
  - 锁定/解锁：锁定后防止误触，双击解锁
- **变化检测**：基于感知哈希 (pHash) 算法，屏幕内容未变化时跳过重复识别，节省资源
- **答案自动复制**：匹配到答案后自动复制到剪贴板
- **调试控制台**：可选开启，实时查看日志、崩溃日志，支持复制日志

## 技术栈

| 组件 | 技术 |
|------|------|
| 框架 | Flutter 3.2+ |
| 语言 | Dart / Kotlin |
| OCR 引擎 | Google ML Kit (中文文字识别) |
| 屏幕捕获 | Android MediaProjection API |
| 悬浮窗 | WindowManager (TYPE_APPLICATION_OVERLAY) |
| 持久化 | SharedPreferences |
| 目标平台 | Android 7.0+ (API 24+) |

## 项目结构

```
answer_assistant_flutter/
├── lib/
│   ├── main.dart                        # 应用入口
│   ├── config.dart                      # 全局配置
│   ├── screens/
│   │   └── home_screen.dart             # 主界面
│   ├── services/
│   │   ├── capture_bridge_service.dart  # 原生桥接服务
│   │   ├── ocr_service.dart             # OCR 识别服务
│   │   └── question_bank_service.dart   # 题库服务
│   ├── models/
│   │   └── match_result.dart            # 匹配结果模型
│   └── widgets/
│       ├── answer_card.dart             # 答案卡片组件
│       └── debug_console.dart           # 调试控制台组件
├── android/app/src/main/kotlin/.../
│   ├── MainActivity.kt                  # Flutter Activity
│   ├── CaptureService.kt                # 屏幕捕获前台服务
│   ├── OverlayManager.kt                # 识别区域悬浮窗管理
│   ├── ResultOverlayManager.kt          # 参考答案悬浮窗管理
│   ├── DebugLogger.kt                   # 文件日志系统
│   ├── ImageCropUtils.kt                # 图片裁剪工具
│   └── SpreadsheetReader.kt             # Excel 文件读取
└── assets/
    └── icon.png                         # 应用图标
```

## 权限说明

| 权限 | 用途 |
|------|------|
| `FOREGROUND_SERVICE` | 前台服务保活 |
| `FOREGROUND_SERVICE_MEDIA_PROJECTION` | 屏幕捕获服务 (Android 14+) |
| `SYSTEM_ALERT_WINDOW` | 悬浮窗显示 |
| `INTERNET` | ML Kit 模型下载 |

## 构建

### 环境要求

- Flutter SDK 3.2+
- Android SDK 34
- Kotlin 1.9+

### 构建命令

```bash
# 安装依赖
flutter pub get

# Debug 版本
flutter build apk --debug

# Release 版本 (推荐，体积更小)
flutter build apk --release --split-per-abi
```

### 构建产物

| 文件 | 说明 |
|------|------|
| `app-debug.apk` | Debug 版本 (~260MB) |
| `app-arm64-v8a-release.apk` | Release 版本 ARM64 (~30MB) |
| `app-armeabi-v7a-release.apk` | Release 版本 ARM32 (~23MB) |

## 使用方法

1. 安装 APK 并授予悬浮窗权限
2. 点击"选择题库"导入 Excel 或 CSV 格式的题库文件
3. 设置题目列和答案列的索引（默认 A 列为题目，B 列为答案）
4. 点击"开始识别"启动屏幕捕获
5. 在屏幕上拖动识别框到需要识别的区域
6. 点击控制按钮锁定识别框，开始自动识别
7. 匹配到的参考答案会显示在答案悬浮框中，并自动复制到剪贴板

## 题库格式

支持以下格式的题库文件：

| 格式 | 扩展名 |
|------|--------|
| Excel | `.xlsx`, `.xls` |
| CSV | `.csv` |

题库文件第一行为表头，数据从第二行开始。可在设置中指定题目列和答案列的索引。

## 许可证

版权所有@七八个星天外
