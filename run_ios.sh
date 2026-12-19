#!/bin/zsh
set -euo pipefail

# 穿啥 · macOS 上跑 / 装到 iPhone
#
# 用法：
#   ./run_ios.sh                 # 优先真机，否则开模拟器
#   ./run_ios.sh --simulator     # 只跑 iOS 模拟器
#   ./run_ios.sh --device        # 只跑已连接的 iPhone
#
# 天气密钥（可选）：项目根目录放 config.json
#   { "OWM_API_KEY": "你的密钥" }
# 或环境变量 OWM_API_KEY。

cd "$(dirname "$0")"

if ! command -v flutter >/dev/null 2>&1; then
  if [[ -x "$HOME/flutter/bin/flutter" ]]; then
    export PATH="$HOME/flutter/bin:$PATH"
  else
    echo "找不到 flutter。请先安装 Flutter，并保证 flutter 在 PATH 里。"
    exit 1
  fi
fi

MODE="auto"
if [[ "${1:-}" == "--simulator" ]]; then
  MODE="simulator"
elif [[ "${1:-}" == "--device" ]]; then
  MODE="device"
elif [[ -n "${1:-}" ]]; then
  echo "未知参数: $1"
  echo "用法: ./run_ios.sh [--simulator|--device]"
  exit 1
fi

DEFINE_ARGS=()
if [[ -f config.json ]]; then
  DEFINE_ARGS+=(--dart-define-from-file=config.json)
elif [[ -n "${OWM_API_KEY:-}" ]]; then
  DEFINE_ARGS+=(--dart-define="OWM_API_KEY=${OWM_API_KEY}")
fi

flutter pub get

# 同步生成的 Swift Package 最低系统版本。工程已升到 iOS 16，
# 否则 Xcode 会报 flutter_onnxruntime 需要 16.0、而插件包仍是 15.0。
flutter build ios --config-only >/dev/null

pick_device() {
  flutter devices --machine | python3 -c '
import json, sys
mode = sys.argv[1]
devices = json.load(sys.stdin)
ios = [d for d in devices if d.get("targetPlatform") == "ios"]
phones = [d for d in ios if not d.get("emulator")]
sims = [d for d in ios if d.get("emulator")]
if mode == "device":
    chosen = phones
elif mode == "simulator":
    chosen = sims
else:
    chosen = phones or sims
if not chosen:
    sys.exit(2)
print(chosen[0]["id"])
' "$MODE"
}

DEVICE_ID=""
if DEVICE_ID=$(pick_device); then
  :
else
  if [[ "$MODE" == "device" ]]; then
    echo "没有检测到已连接的 iPhone。"
    echo "请用数据线连上 Mac，在手机上点「信任」，并打开开发者模式。"
    exit 1
  fi
  echo "正在启动 iOS 模拟器…"
  flutter emulators --launch apple_ios_simulator >/dev/null 2>&1 || true
  # Flutter 对模拟器的枚举有时要等一会儿
  for _ in {1..20}; do
    if DEVICE_ID=$(pick_device); then
      break
    fi
    sleep 2
  done
fi

if [[ -z "${DEVICE_ID}" ]]; then
  echo "没有可用的 iOS 设备或模拟器。"
  echo "模拟器：open -a Simulator   或 Xcode → Open Developer Tool → Simulator"
  echo "真机：用数据线连接 iPhone 后再运行 ./run_ios.sh --device"
  exit 1
fi

echo "运行到设备: $DEVICE_ID"
flutter run -d "$DEVICE_ID" "${DEFINE_ARGS[@]}"
