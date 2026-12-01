# OGL 设计宪法（最终定稿）

> 文档戳：2026-12-01 · 基线 v16.0.0
> 用户定调：成熟可用、用户亲和、遵守 Apple HIG；同时要有自己的特色——不是 iOS 套壳，也不是毛坯房。

## 一、双权威结构

- **骨架权威 = Apple HIG**：导航形态（大标题收缩/底部 TabBar 毛玻璃/边缘返回手势）、控件语义（iOS Switch/分段控件/Alert 居中/ActionSheet 底部滑出）、列表规范（inset 分隔线/chevron/分组圆角）、触控 44pt、Dynamic Type。
- **气质权威 = OGL 自己**：GitHub 开发者工具的暗色玻璃气质——深色磨砂为主视觉、终端绿/语法色作点缀、数据行等宽字体。
- 冲突时：可用性 > 特色 > 花哨。

## 二、OGL 特色四件套

1. **ScrollAware 靠边 FAB**：列表下滑收边、上滑弹回（用户唯一点名的交互），强化为品牌手势，配触感反馈。
2. **暗色磨砂玻璃**：AppBar/TabBar/Sheet 用 BackdropFilter；亮色玻璃更薄（白 68%），暗色更深（黑 72%）——工具的沉稳。
3. **终端点缀色**：成功=终端绿 #3FB950、警示=GitHub 橙 #D29922、链接=GitHub 蓝 #58A6FF。
4. **数据行等宽**：SHA/文件大小/路径用等宽字体。

## 三、禁止事项

- 禁止 Material 波纹、Material FAB 默认形态、Material 紫种子色。
- 禁止毛坯感：每页必须有主视觉锚点（大标题/分组卡/玻璃条之一）。
- 禁止装饰性动画；动效只服务导航与反馈。

## 四、验收权威

- UI 批次验收 = HIG 语义正确 + 特色四件套至少体现一件 + 毛坯三问（有锚点吗/有呼吸吗/有身份吗）。
- 门禁沿用 ui_audit/perf_audit/gate_of_gates；BackdropFilter 限 AppBar/TabBar/Sheet 三处。
