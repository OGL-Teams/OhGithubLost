#!/bin/sh
# OGL 统一门禁入口（本地 / CI 通用）。
# 完整清单与分类见 tool/gate_manifest.json；执行器 tool/gate_runner.py。
cd "$(dirname "$0")/.." || exit 1
case "${1:-all}" in
  all)     python3 tool/gate_runner.py --fatal ;;
  arch)    python3 tool/gate_runner.py --category arch --fatal ;;
  style)   python3 tool/gate_runner.py --category style --fatal ;;
  content) python3 tool/gate_runner.py --category content --fatal ;;
  build)   python3 tool/gate_runner.py --category build --fatal ;;
  size)    python3 tool/gate_runner.py --category size --fatal ;;
  state)   python3 tool/gate_runner.py --category state --fatal ;;
  list)    python3 tool/gate_runner.py --list ;;
  *) echo "用法: tool/gates.sh [all|arch|style|content|build|size|state|list]"; exit 2 ;;
esac
