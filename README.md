# 穿啥 (chuansha)

一款智能衣橱管理 App —— 拍下你的衣服，自动抠图归类，根据天气帮你决定今天穿什么。

Flutter + Riverpod + Supabase 构建，无需 Google 服务，Android / iOS 双端。

---

## 功能

| 模块 | 说明 |
|---|---|
| **衣橱** | 拍照/相册录入衣物，自动抠图去背景，分类、颜色、季节、场合、风格多维标签，支持筛选、搜索、排序 |
| **抠图** | 双方案：**智能抠图**（AI 分割模型：优先 **RMBG-1.4**，不可用时自动退到 **MODNet**，再不行才降级为纯色背景算法）+ **手动抠图**（PS 风磁性套索，沿边缘点/拖自动吸附，右上角放大镜防手指遮挡） |
| **搭配推荐** | 根据实时天气（温度/降水）从你的衣橱里推荐穿搭组合，可 👍/👎 反馈 |
| **穿搭日历** | 记录每天穿了什么，自动累计衣物穿着次数，计算性价比 |
| **统计** | 穿着频次、性价比排行 |
| **账号** | Supabase Auth 邮箱注册/登录、忘记密码、注销账号（含数据清空） |
| **设置** | 性别、主题（跟随系统/浅色/深色）、默认视图、清除缓存、运行日志 |
| **离线可用** | 断网时回退本地缓存并明确提示，不会白屏 |
| **深色模式** | 完整适配，跟随系统或手动切换 |

---

## 技术栈

- **框架**：Flutter（Dart SDK `^3.12.2`）
- **状态管理**：Riverpod 2.6（`StateNotifier` + `Provider`）
- **路由**：go_router 17（含登录态守卫 `redirect`）
- **后端**：Supabase 2.8（Auth + PostgREST + Storage）
- **图像处理**：`image` 4.8（纯 Dart，无原生依赖）
- **定位/天气**：`geolocator` + `geocoding` + OpenWeatherMap API

---

## 快速开始

### 1. 准备环境

```bash
flutter --version   # 需要 Dart SDK ^3.12.2
flutter pub get
```

### 2. 配置天气密钥（必做）

OpenWeatherMap 的 API Key **不再硬编码在源码里**，改为编译期注入：

```bash
# 到 https://openweathermap.org/api 免费申请一个 key，然后：
flutter run --dart-define=OWM_API_KEY=你的密钥
```

> 不传这个参数也能启动，但推荐页会显示「未配置天气服务」而不是假数据 —— 这是有意为之，
> 避免用户看到伪造的天气。

也可以把密钥写进一个本地文件（已 gitignore）再引用：

```bash
# config.json
{ "OWM_API_KEY": "你的密钥" }

flutter run --dart-define-from-file=config.json
```

### 3. 日常开发：用热重载，不要反复打包

改一行代码就重新 `flutter build apk` + 拷手机 + 安装，一轮要 5 分钟；用 `flutter run`
连上真机后是**热重载**，改完 1 秒就生效。

```bash
# 双击 run_dev.bat 即可（内含代理探测，和 build_apk.bat 同一套逻辑）
# 或手动：
flutter devices     # 确认手机已识别
flutter run         # 然后按 r = 热重载，R = 热重启，q = 退出
```

**手机第一次要开 USB 调试**：设置 → 关于手机 → 连点「版本号」7 次 → 开发者选项 →
打开「USB 调试」→ 插线后在手机上允许调试。

**也可以无线**（手机和电脑同一个 Wi-Fi）：

```bash
adb tcpip 5555
adb shell ip route          # 记下手机的 IP
adb connect 手机IP:5555
# 之后拔掉数据线也能 flutter run
```

> AI 抠图现在走 `flutter_onnxruntime`。效果请以真机为准；运行库加载失败时会
> 降级成纯色背景算法。
>
> 想在电脑上跑需要 **Windows 桌面版**（`flutter_onnxruntime` 支持 Windows），
> 但要先装 Visual Studio 的「使用 C++ 的桌面开发」组件（约 7–10GB），
> 且 `image_picker` 在 Windows 上只能选文件、不能拍照。

### 4. 配置 Supabase（首次部署必做）

Supabase 项目 URL 与 publishable key 已写在 `lib/core/supabase_config.dart`，
通常无需改动。**但行级安全（RLS）策略必须手动执行一次**：

打开 Supabase 控制台 → **SQL Editor** → 把 `supabase/rls_policies.sql`
整个文件粘进去 → Run。

> ⚠️ **这一步不能跳过。** 前端打包的 publishable key 是公开的（本仓库也是公开仓库）。
> 如果表没开 RLS，任何人都能用这个 key 读写**全部用户**的衣橱数据，甚至删库。
> 开启后每个用户只能访问自己的行（策略规则 `auth.uid() = user_id`）。
>
> SQL 文件末尾附了自检查询，执行完可以验证每张表的 `rowsecurity = true` 且策略数 > 0。

需要存在的表：

| 表 | 用途 |
|---|---|
| `users` | 用户档案（`id` = `auth.users.id`，含 `gender`） |
| `clothing_items` | 衣物单品 |
| `wear_records` | 穿搭日历记录 |
| `outfits` | 自建搭配组合 |

Storage 需要名为 `clothing` 的 bucket，图片路径约定 `users/{userId}/xxx.jpg`。

### 5. 运行

```bash
flutter run --dart-define=OWM_API_KEY=你的密钥
```

---

## 排查问题

应用内 **设置 → 运行日志** 会记录运行期异常与关键流程失败，
支持一键复制。真机联调时遇到问题，把日志复制出来即可定位。

全局异常（`FlutterError` / 未捕获异步异常）会自动记录，无需手动埋点。

---

## 应用图标

图标由 `tools/make_icon.py` 用代码绘制（矢量风格衣架 + 品牌紫渐变），
结果确定、可复现，不依赖设计稿：

```bash
python tools/make_icon.py
```

会一次性输出 Android 5 档 mipmap 与 iOS 全套 16 个尺寸。
改配色或形状直接改脚本里的常量即可。

---

## 发布构建

### Android

release 包**不再使用 debug 签名**。首次发布前配置签名：

```bash
# 1. 生成 keystore（只做一次，务必备份）
keytool -genkey -v -keystore chuansha-release.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias chuansha

# 2. 复制模板并填入真实信息
cp android/key.properties.example android/key.properties
#    然后编辑 android/key.properties

# 3. 构建
flutter build apk --release --dart-define=OWM_API_KEY=你的密钥
```

> `android/key.properties` 与 `*.jks` 已在 `.gitignore` 中，**不要提交**。
> 若未配置，构建会退回 debug 签名并在日志里打警告（仅够本地调试，不能上架）。

打包的 ABI：`arm64-v8a` / `armeabi-v7a` / `x86_64`（覆盖真机与模拟器）。
追求体积可用 `--split-per-abi` 出分包。

### iOS

iPhone **不能**像 Android 那样直接发一个安装包双击安装。必须用 Mac + Xcode 签名后装到手机上。

最低系统：**iOS 16**。需要一台 Mac、Xcode，以及朋友的 Apple ID（免费账号即可，但签名大约 7 天要重装一次）。

#### 让朋友的 iPhone 用上（推荐）

1. 用数据线把 iPhone 连到 Mac，手机上点「信任这台电脑」。
2. iPhone：**设置 → 隐私与安全性 → 开发者模式** 打开（iOS 16+ 第一次装开发包需要）。
3. Mac 打开 Xcode → Settings → Accounts，登录你的 Apple ID。
4. 打开工程签名：
   ```bash
   open ios/Runner.xcworkspace
   ```
   选中 **Runner** → **Signing & Capabilities** → Team 选你的 Apple ID。
   Bundle Identifier 若提示冲突，改成你自己的，例如 `com.yourname.chuansha`。
5. 运行：
   ```bash
   chmod +x run_ios.sh
   ./run_ios.sh --device
   ```
   或：
   ```bash
   flutter devices
   flutter run -d <iPhone的名字> --dart-define=OWM_API_KEY=你的密钥
   ```
6. 第一次打开若提示「未受信任的开发者」：iPhone **设置 → 通用 → VPN 与设备管理** → 信任该 Apple ID。

没有数据线时，也可以先在 Mac 上用模拟器看界面：

```bash
./run_ios.sh --simulator
```

模拟器没有真实相机，录入衣服请走相册；定位/天气在模拟器上通常会落到默认城市。

#### 正式分发

上架 App Store 或 TestFlight 需要 **Apple Developer Program**（付费账号），并配置自己的 Team 与 Bundle Identifier：

```bash
flutter build ipa --dart-define=OWM_API_KEY=你的密钥
```

---

## 项目结构

```
lib/
├── core/                  # 基础设施
│   ├── app_config.dart        # 编译期配置（--dart-define 读取）
│   ├── router.dart            # 路由表 + 登录态守卫
│   ├── supabase_config.dart   # Supabase 连接配置
│   ├── constants/             # 路由路径、分类/颜色/风格数据
│   └── theme/                 # 主题
├── data/
│   ├── models/                # 数据模型（ClothingItem / Outfit / WearRecord ...）
│   └── repositories/          # 仓库层（Supabase 实现 + 内存实现）
├── domain/enums/          # 领域枚举
├── services/              # 无状态服务
│   ├── ai_matting_service.dart     # AI 智能抠图（RMBG-1.4 → MODNet 两级 ONNX 推理 → alpha 合成白底）
│   ├── matting_service.dart        # 降级抠图（纯色背景洪水填充 + 后处理）
│   ├── manual_matte_service.dart   # 手动抠图（描边 + 扫描线填充）
│   ├── matte_geometry.dart         # 抠图几何算法（Sobel/距离场/Livewire 最短路，纯 Dart 可单测）
│   ├── matte_blend.dart            # 白底合成（二值遮罩 / 连续 alpha 两种）
│   ├── location_service.dart       # 定位
│   ├── weather_service.dart        # 天气
│   └── image_service.dart          # 拍照/相册/旋转
├── features/              # 按功能分模块（presentation / providers / pages）
│   ├── auth/  wardrobe/  outfit/  calendar/  recommend/  profile/
├── shared/widgets/        # 复用组件
assets/
└── models/                # AI 抠图模型
    ├── rmbg14_fp16.onnx           # RMBG-1.4 通用背景去除（fp16，约 84MB）★首选
    ├── modnet_fp16.onnx           # MODNet 人像分割（fp16，约 12MB）兜底
    ├── modnet_config.json         # 模型来源参考（注：其中 dtype 标注与权重实际精度不一致）
    └── modnet_preprocessor.json   # 预处理参数（mean/std/短边/整除倍数，代码据此实现）
```

---

## 已知限制

- **智能抠图**接的是 ONNX 分割模型，**两级降级**：
  1. **RMBG-1.4**（首选）—— 通用背景去除，低对比度（白衣服+白背景）、杂物、水印都能处理干净；
     代价是模型 84MB、输入固定 1024×1024，手机上推理需要数秒。
     ⚠️ 许可是 **CC BY-NC 4.0（仅限非商用）**，个人自用没问题。
  2. **MODNet**（兜底）—— 只有 12MB、512 输入很快，但它本质是**人像**抠图模型，
     对单件衣服 + 干净背景够用，低对比度场景会吃力。
  3. 两者都不可用（机型不支持 / 内存不足）时**自动降级**到纯色背景算法，不会堵死入口。
  衣服占满整个画面时仍建议用**手动抠图**。
- **手动抠图**是 PS 磁性套索风格：点一下落锚点（自动吸附边缘），也可按住沿边拖动走自动吸附线；
  右上角常驻放大镜，避免手指挡住视线。
- 天气依赖第三方 API，免费额度有限；未配置密钥时功能降级为提示而非假数据。
- 目前仅支持邮箱注册登录，暂无第三方登录。
- AI 模型会让 APK 体积明显增大（RMBG 84MB + MODNet 12MB + onnxruntime native 库）。
  若不在意低对比度场景的质量，可以只保留 MODNet 以省体积。

---

## 开发说明

```bash
flutter pub get          # 拉依赖（更换 flutter_onnxruntime 后必须执行一次）
flutter analyze          # 静态检查
flutter test             # 单元测试
dart format lib/         # 格式化
```

> AI 抠图依赖 `flutter_onnxruntime` 与 `assets/models/` 下的两个模型
> （`rmbg14_fp16.onnx` 84MB + `modnet_fp16.onnx` 12MB，均已入库）。
> 换机器 / 拉新代码后先 `flutter pub get`，否则 `AiMattingService` 无法编译。
> iOS 构建走 Swift Package Manager，首次编译会下载 ONNX Runtime 运行库。

> 若 `flutter analyze` 报 `CreateFile failed 231（管道范例都在使用中）`，
> 那是 Windows 管道句柄耗尽的环境问题，重启终端或改用 IDE 分析器即可。

---

## License

个人项目，暂未指定开源协议。
