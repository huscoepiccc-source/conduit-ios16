# CLAUDE.md — conduit-ios16（Hermes Conduit iOS 16 巨魔版分支）

本仓库是 [kaishi00/hermes-conduit](https://github.com/kaishi00/hermes-conduit)（MIT）的**派生分支**。
目标只有一个：**让 Conduit 在 iOS 16.6.1 的 iPhone 上通过 TrollStore 2（巨魔）安装并正常使用。**

开始任何工作前，先读 [docs/fork/索引.md](docs/fork/索引.md)。

## 1. 仓库布局（工作区级）

```
G:\Projects\Hermes-Conduit\
├─ reference\hermes-conduit-upstream\   上游原版，只读参考，永远不改
└─ conduit-ios16\                      本仓库（分支 ios16-trollstore），所有修改都在这里
```

- 远程：`upstream` = 上游 GitHub；`local-reference` = 本地只读参考副本；`origin` = 你自己的 GitHub 仓库（用于云端编译）。
- 工作分支：`ios16-trollstore`。`main` 保持与上游一致，只用来合并上游。

## 2. 铁律

1. **不改 `reference/`。** 那是对照用的原版。
2. **最低系统 iOS 16.4**（`project.yml` 全部 iOS 目标）。不要提高；降低需要写决策记录。
3. **iOS 17+ API 一律走兼容层**，不要在业务代码里直接调：
   - 能机械替换的 → 写进 `scripts/ios16/codemod.py` 的规则，shim 放 `Shared/Compat/`。
   - 只能手改的 → 用 `if #available(iOS 17.0, *)` 包起来，iOS 16 分支给出降级行为，并在注释里写 `conduit-ios16:`。
   - 每一处降级都登记到 [docs/fork/iOS16兼容清单.md](docs/fork/iOS16兼容清单.md)。
4. **codemod 必须幂等。** 改完运行 `python scripts/ios16/codemod.py --check`，必须输出 `0 rewrites`。CI 也会检查。
5. **所有 fork 改动都带 `conduit-ios16:` 注释标记**，方便合并上游时识别和 `grep`。
6. **不用 Observation 框架**（`@Observable` / `@Bindable` / `@Environment(X.self)` / `withObservationTracking`）。新出现的 `@Observable` 类用 `scripts/ios16/observable_to_oo.py` 转换，然后手动把视图改成 `@StateObject` / `@ObservedObject` / `@EnvironmentObject`。
7. **新 iOS 17+ 框架必须弱链接**（`project.yml` 里加 `- sdk: Xxx.framework` + `weak: true`），否则 iOS 16 启动即闪退。
8. **不改 Bundle ID 和 Team ID**（`com.milim.relay` / `U2TH557QA8`），理由见决策记录 D-004。
9. 每次有意义的改动：更新 [docs/fork/更新日志.md](docs/fork/更新日志.md)；完成里程碑项时更新 [docs/fork/里程碑.md](docs/fork/里程碑.md)。

## 3. 常用命令

```bash
python scripts/ios16/codemod.py            # 应用 iOS 16 机械改写（可重复运行）
python scripts/ios16/codemod.py --check    # 只检查，有待改写返回 1
python scripts/ios16/scan_ios17.py         # 列出可能遗漏的 iOS 17+ API（人工复核用）
python scripts/ios16/make_entitlements.py --out build/entitlements
```

本机是 Windows，**不能本地编译**。编译在 GitHub Actions 的 macOS 机器上跑：
`.github/workflows/trollstore-ipa.yml`。编译失败时下载 `build-log` 产物里的 `build-errors.txt`，逐条修复。
流程详见 [docs/fork/构建与安装.md](docs/fork/构建与安装.md)。

## 4. 合并上游

见 [docs/fork/上游同步.md](docs/fork/上游同步.md)。核心步骤：合并 → 重跑 codemod → 扫描新 iOS 17 API → 云端编译 → 真机冒烟测试。

## 5. 上游自身的约定

上游的贡献约定（FEATURE_MAP、本地化等）仍然有效，但只在**向上游提 PR**时才需要遵守：

@CONTRIBUTING.md
