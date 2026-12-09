#!/bin/bash
# 跑测试。
#
# 装了 Xcode 的机器：直接 swift test。
#
# 只有 Command Line Tools 的机器（比如项目现在用的这台 Mac）有两个问题：
# 1. Testing.framework 不在编译器的默认搜索路径里，要用 -F 指过去。
# 2. Command Line Tools 没带 _Testing_Foundation 模块。测试文件一导入 Foundation，
#    编译器会去找 Testing 和 Foundation 的交叉导入扩展，找不到，Testing 的宏就全部失效。
#    办法是把 Testing.framework 复制一份到 .build/ 里，删掉副本的交叉导入描述文件，用副本编译。
set -euo pipefail
cd "$(dirname "$0")/.."

DEVELOPER_DIR="$(xcode-select -p)"
if [[ -d "$DEVELOPER_DIR/Platforms/MacOSX.platform/Developer/Library/Frameworks/Testing.framework" ]]; then
  exec swift test
fi

CLT_FRAMEWORKS="/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
LOCAL_FRAMEWORKS="$PWD/.build/testing-framework"

if [[ ! -d "$CLT_FRAMEWORKS/Testing.framework" ]]; then
  echo "找不到 Testing.framework：$CLT_FRAMEWORKS" >&2
  exit 1
fi

mkdir -p "$LOCAL_FRAMEWORKS"
rm -rf "$LOCAL_FRAMEWORKS/Testing.framework"
cp -R "$CLT_FRAMEWORKS/Testing.framework" "$LOCAL_FRAMEWORKS/"

# 将来的 Command Line Tools 如果带上了 _Testing_Foundation 的模块，就不用删描述文件。
if [[ ! -d "$CLT_FRAMEWORKS/_Testing_Foundation.framework/Versions/A/Modules" ]]; then
  rm -rf "$LOCAL_FRAMEWORKS/Testing.framework/Versions/A/Modules/Testing.swiftcrossimport"
fi

exec swift test --disable-xctest \
  -Xswiftc -F -Xswiftc "$LOCAL_FRAMEWORKS" \
  -Xlinker -rpath -Xlinker "$LOCAL_FRAMEWORKS"
