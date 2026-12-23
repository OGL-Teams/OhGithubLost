# `lib/contract/` — 契约暴露层（L0.5）

面向 **Mod 与外部适配器** 的稳定契约面：只依赖 `kernel`，禁止第三方包与其它层。
Mod 只能看到这里导出的类型，**不得**直接 import `domain/`、`base/`、`surface/`。

| 文件 | 内容 |
| --- | --- |
| `capability.dart` | 能力 ID、风险等级、能力描述符（App 与 Mod 共用同一张表） |
| `contract_api.dart` | 契约总出口（版本号 + 稳定类型再导出） |
