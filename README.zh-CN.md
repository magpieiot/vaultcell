# VaultCell

**一款隐私优先的 iOS 密码管理器——不只保存密码，还把账号之间的依赖关系一起管起来。**

[English](README.md) | 简体中文

![平台](https://img.shields.io/badge/%E5%B9%B3%E5%8F%B0-iOS%2018.0%2B%20%7C%20iPadOS-lightgrey)
![语言](https://img.shields.io/badge/%E8%AF%AD%E8%A8%80-Swift%205-orange)
![界面](https://img.shields.io/badge/%E7%95%8C%E9%9D%A2-SwiftUI-blue)
![许可证](https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF%E8%AF%81-Apache%202.0-green)
![状态](https://img.shields.io/badge/%E7%8A%B6%E6%80%81-%E7%A7%AF%E6%9E%81%E5%BC%80%E5%8F%91%E4%B8%AD-brightgreen)

---

## 目录

- [项目简介](#项目简介)
- [功能特性](#功能特性)
  - [密码库条目](#密码库条目)
  - [账号关系管理](#账号关系管理)
  - [安全工具](#安全工具)
  - [自动填充扩展](#自动填充扩展)
  - [数据迁移与同步](#数据迁移与同步)
  - [图标与本地化](#图标与本地化)
- [安全架构](#安全架构)
- [架构设计](#架构设计)
- [技术栈](#技术栈)
- [环境要求](#环境要求)
- [快速开始](#快速开始)
- [配置说明](#配置说明)
- [运行测试](#运行测试)
- [本地化](#本地化)
- [隐私说明](#隐私说明)
- [已知限制](#已知限制)
- [参与贡献](#参与贡献)
- [安全策略](#安全策略)
- [许可证](#许可证)
- [致谢](#致谢)

---

## 项目简介

多数密码管理器解决的是同一个问题：把密码存好、填对。但真正让人头疼的，往往是密码之外的那些事：

- 这个网站到底是拿 Google 账号一键登录的，还是自己设的密码？
- 准备换手机号了，哪些账号绑在它上面、会掉哪些服务？
- 恢复码和证件照片放哪儿，才能既找得到、又不泄露？

VaultCell 把这些问题的答案也放进密码库。它是一款用 Swift 与 SwiftUI 编写的原生 iOS/iPadOS 应用，本地优先、零知识设计，内置自动填充扩展、加密备份和可选的端到端加密 iCloud 同步。除常规凭据管理外，它把**登录方式**、**联系方式复用**、**非密码敏感资料**和**迁移风险**变成库内可查询、可统计的结构化数据。

---

## 功能特性

### 密码库条目

| 类型 | 字段与能力 |
| --- | --- |
| **密码** | 站点名称、网址、用户名、密码、邮箱、手机号、OAuth 登录来源、多个 TOTP 双因素配置、备注、自定义字段、分类、标签、收藏、密码历史、过期日期、软删除进回收站、单条图标 |
| **PIN 码** | 标题、PIN 码（支持纯数字或字母数字）、PIN 历史、备注、分类、标签、自定义字段、收藏 |
| **银行卡** | 银行名称、卡号、CVV、持卡人、有效期、取款 PIN、发卡渠道、网银密码、卡类型、卡组织、备注、分类、标签 |
| **安全笔记** | 标题、正文、多张图片（原图与缩略图分别加密落盘）、图片可排序、可指定封面、收藏、分类、标签、回收站 |

所有敏感字段（密码、卡号、CVV、PIN、备注、自定义字段、双因素密钥、密码/PIN 历史）在写入 Core Data 之前都会用 AES-256-GCM 独立加密。

### 账号关系管理

这些能力让 VaultCell 区别于普通的凭据列表：

- **OAuth 登录来源记录**
  记录某个条目是通过哪个第三方身份（Google、Apple、GitHub、X 等）登录的。来源不是自由文本，而是一条指向库内真实条目的引用（`providerID`），同时保存提供商名称与绑定账号值。选择器先展示"登录身份条目"候选，输入关键词后切换到全库搜索。选中来源时，如果用户名还没填，会自动用绑定账号回填。计算安全分时，OAuth 条目会继承其来源凭据的评分，不会因为"这里没密码"被误判。

- **最近联系方式建议**
  自动收集库中已出现过的邮箱与手机号，生成"最近使用"列表（最多 8 条、自动去重）。新增和编辑条目时，邮箱、手机号字段可一键点选，减少手写造成的大小写、`+tag`、`+86` 等写法不一致。

- **手机号 / 邮箱影响评估（"身份评审"）**
  扫描整个密码库，报告一旦停用某个手机号或邮箱会波及哪些账号。每处使用归入六类角色并给出风险等级：

  | 用途 | 含义 | 风险等级 |
  | --- | --- | --- |
  | 文本提及 | 只在备注或自定义字段里出现过 | 低 |
  | 绑定联系方式 | 作为账号的联系电话或邮箱 | 中 |
  | 登录名 | 直接用作登录标识 | 中 |
  | 双因素验证 | 负责接收短信 / 邮件验证码 | 高 |
  | OAuth 绑定 | 第三方登录绑定在该身份上 | 高 |
  | 密码重置 | 唯一找回通道（会检查是否存在替代通道） | 严重（有替代通道时为高） |

  统计前会先归一化（邮箱转小写、去掉 `+tag`、Gmail 系列忽略点号；手机号只保留数字，合并 `+86` 与 11 位本地写法）。手机号识别在推断语境（用户名、备注、自定义字段）里比显式手机号字段更严格，避免把 QQ 号、订单号误判成手机号。结果按严重程度排序，可一键只看需要处理的条目，也支持临时评估一个尚未入库的号码或邮箱。

- **重复密码审计**
  将使用同一密码的条目分组，列出受影响的账号，便于集中修改。

- **密码库安全评分**
  综合重复密码、弱密码、未开启双因素、长期未改密码、重复条目和泄露标记等因素，给出库级评分、单条评分与问题分类下钻列表。

### 安全工具

- **TOTP 验证器** — 遵循 RFC 6238，支持 SHA-1 / SHA-256 / SHA-512、6 位或 8 位验证码、30 秒周期，带倒计时进度；支持手动输入密钥或扫描二维码添加。
- **密码生成器** — 可配置长度、大写字母、小写字母、数字和符号，生成结果可直接填入条目。
- **密码强度分析** — 基于字符集、长度、常见模式和重复规则打分，用于表单提示与安全审计。
- **主密码管理** — 修改主密码时只重新包裹数据加密密钥，DEK 本身不变，无需重新加密整个数据库；写入失败会回滚。
- **自动锁定与剪贴板清理** — 可配置自动锁定时间（30 秒到 5 分钟或永不），复制密码后可按设定时间自动清空剪贴板。
- **隐私遮罩** — 应用失去焦点或进入后台时，在 UIKit 窗口层为每个活跃场景盖上不透明快照遮罩，防止敏感内容出现在应用切换器或系统截图中。

### 自动填充扩展

`AutoFillProvider` 是基于 `AuthenticationServices` 的内嵌应用扩展：

- 出现在系统密码自动填充面板（QuickType 建议栏与手动"密码"入口）。
- 通过 App Group 共享密码库数据库，从共享钥匙串访问组读取带生物识别保护（`userPresence`）的数据加密密钥。
- 支持免交互快速路径，不可用时回落到带 Face ID / Touch ID 的交互流程。
- 在 iOS 26 及以上支持系统**保存密码**流程。
- 在 iOS 26 及以上支持**凭据交换**导入（`ASCredentialExchangeActivity`，版本 1.0），可导入基础用户名/密码凭据。
- **明确不支持通行密钥（Passkey）**。`ProvidesPasskeys` 恒为 `false`，收到通行密钥请求会干净地拒绝，而不是让系统界面卡死——VaultCell 是密码管理器，不是通行密钥提供者。

### 数据迁移与同步

- **导出** — 支持 CSV（按条目类型分块，可用 Numbers / Excel 打开）与 JSON（保留全部字段，可再导回 VaultCell）。
- **导入** — 自动识别 VaultCell JSON、VaultCell CSV 和 Chrome 密码 CSV；处理 UTF-8 BOM 与编码检测，按名称映射分类并去重。
- **加密备份** — 使用独立于密码库主密码的备份密码加密。v4 分段格式（魔数 `VGVAULT2`）为 4 字节长度前缀 + 独立 AES-GCM 密文段，安全笔记附件可惰性解密；同时兼容读取 v1–v3 单块旧备份（`VGVAULT1`）。
- **iCloud 同步（可选，默认关闭）** — 使用 CloudKit 私有数据库与 `CKSyncEngine`，在自定义记录区 `VaultCellZone` 中同步。只有密文离开设备：条目载荷与安全笔记图片/缩略图资源都在本地用 AES-256-GCM 加密。冲突用逻辑时钟（`revision`、Lamport 计数器、设备 ID、变更 ID）确定性裁决，败者版本会保存为冲突快照而不是静默丢弃；物理删除使用墓碑记录，等待活跃设备确认后回收。新设备可从云端拉取密钥材料（盐、包裹后的 DEK）完成引导，但解锁仍必须输入原主密码。
- **云端数据管理** — 查看 iCloud 占用统计、手动触发同步、失败重试，以及只清除云端数据而不影响本地密码库。

### 图标与本地化

- **图标解析链路** — L1 内置目录图标（零网络请求）、L2 远程图标缓存、L3 首字母图块兜底、L4 可选的直连站点 HTTPS 抓取，带严格安全校验（仅 HTTPS、MIME/大小/尺寸闸门，不经过 Google 等第三方图标聚合服务）。内置目录包含 497 个常见国内外应用与网站，带英文名、中文名、拼音、首字母、域名和 OAuth 标记，用于图标匹配与搜索别名。
- **多语言** — 英语、简体中文、法语、日语、德语、西班牙语、俄语（以及"跟随系统"），支持应用内即时切换，无需重启。
- **外观** — 浅色、深色、跟随系统三种模式。

---

## 安全架构

> VaultCell 采用本地优先的零知识设计：没有任何 VaultCell 运营的服务器会收到你的明文数据。网络访问仅限于可选的图标直连抓取与可选的 iCloud 同步。

### 密钥层级

```
主密码
  │  PBKDF2-HMAC-SHA256，600,000 次迭代，32 字节随机盐
  ▼
主密钥（256 位，仅驻留内存）
  │  HKDF-SHA512 + 固定盐 + 按用途区分的 info
  ├──────────────────┬──────────────────┐
  ▼                  ▼                  ▼
DEK（AES-256）     KEK（AES-256）      HMAC 密钥
数据加密密钥       包裹 DEK 的密钥     完整性 / 校验
```

- 随机的数据加密密钥（DEK）由 KEK 包裹后存入钥匙串。
- 解锁时用主密码和盐重新派生主密钥与子密钥，解开 DEK 并保存在内存中。
- DEK 的另一份副本存于带 `userPresence` 访问控制的钥匙串条目，用于 Face ID / Touch ID 解锁与自动填充认证。
- 修改主密码会生成新盐、重新派生 KEK，并用它重新包裹**同一个 DEK**；任一钥匙串写入失败都会回滚到改动前的两份数据。

### 密码学参数一览

| 用途 | 算法 / 参数 |
| --- | --- |
| 密钥派生 | PBKDF2-HMAC-SHA256，600,000 次迭代，32 字节盐，32 字节密钥 |
| 子密钥派生 | HKDF-SHA512（`VaultCell_DEK_v1`、`VaultCell_KEK_v1`、`VaultCell_HMAC_v1`） |
| 字段 / 载荷加密 | AES-256-GCM，随机 96 位 nonce，128 位认证标签 |
| 组合格式 | `nonce（12 字节）‖ tag（16 字节）‖ 密文` |
| 备份密钥派生 | PBKDF2-HMAC-SHA256（600,000 次），每次备份独立随机盐与备份密码 |
| 校验比较 | 恒时比较，降低时序攻击风险 |

### 存储保护

- **Core Data / SQLite** 位于共享 App Group 容器（`VaultCell.sqlite`），启用 `NSFileProtectionComplete`、WAL、持久化历史追踪和自动轻量迁移（当前模型版本 `VaultCell_v6`）。
- **字段级加密**：密码、卡号、CVV、PIN、双因素密钥、备注、自定义字段、历史记录、OAuth 密钥等敏感属性以 AES-GCM 密文存储。
- **安全笔记附件**以加密文件形式落盘（原图与缩略图分开存储），明文不写磁盘。
- **钥匙串**条目使用 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`，主 App 与扩展共享访问组。
- **备份文件**逐段加密；备份密码与密码库主密码相互独立。

### 运行时防护

- 解锁失败限流，带递增锁定等待，并跨启动持久化（`UnlockThrottleService`）。
- 应用切换器 / 系统快照隐私遮罩，在 UIKit 窗口层覆盖每个活跃场景。
- 可配置无操作自动锁定；锁定 / 登出时清除内存中的敏感状态。
- 复制机密后按定时器自动清空剪贴板。
- 基于 LocalAuthentication 的生物识别解锁，支持主密码回退。

### 重要提示

- 本项目**未经过独立的第三方安全审计**，在对高价值机密依赖它之前请先审阅代码。
- **没有账号找回机制**：忘记主密码将无法解密密码库，请务必保留加密备份。
- 通行密钥的存储与断言能力有意未实现。
- iCloud 同步与自动填充需要有效的 Apple 开发者签名与对应能力；未签名或免费个人配置在真机上无法使用这些能力。

---

## 架构设计

VaultCell 采用 **MVVM** 与分层职责划分。UI 状态更新在 `@MainActor` 上执行；异步任务使用 Swift 并发（`async/await`）；云同步引擎以 `actor` 实现。

### Target 划分

| Target | 类型 | 职责 |
| --- | --- | --- |
| `VaultCell` | iOS/iPadOS 应用 | 主应用：密码库界面、领域服务、加密存储、同步 |
| `AutoFillProvider` | 应用扩展 | 系统自动填充凭据提供者与保存密码界面 |
| `VaultCellTests` | 单元测试包 | 无宿主 Swift Testing 测试套件，覆盖纯逻辑（安全相关服务、同步协议、审计、图标链路、限流等） |

两端共享的纯逻辑放在 `Shared/` 中，同时编译进主应用和扩展，保证注册端与匹配端行为一致。

### 分层结构

```
VaultCell/
├── App/                  应用入口、AppState（认证、锁定生命周期、同步编排）
├── Presentation/
│   ├── Views/            按功能分组的 SwiftUI 页面
│   └── ViewModels/       ObservableObject 视图模型、表单模型、列表/搜索状态
├── Domain/
│   ├── Models/           PasswordEntry、PincodeEntry、BankcardEntry、SafeNote、Tag、2FA、OAuth
│   └── Services/         密码库增删改查、密码生成、强度分析、安全审计、导入导出、
│                         加密备份、TOTP、解锁限流、凭据交换
│       └── Sync/         CloudKit CKSyncEngine 服务、同步协议、冲突快照、
│                         本地同步状态存储、密钥材料、云端恢复/清除、占用统计
├── Data/
│   ├── Repositories/     仓储协议与 Core Data 实现
│   └── DataSources/      Core Data 栈、实体、映射、读写加解密
├── Core/
│   ├── Security/         加密服务、PBKDF2/HKDF、钥匙串服务、生物识别、
│   │                     SecureBuffer、TOTP、加密文件存储、解锁限流存储
│   ├── Services/Icons/   域名归一化、应用目录、图标解析、抓取、安全校验、缓存
│   ├── Components/       可复用 SwiftUI 组件
│   └── Utils/            运行时本地化、外观、颜色、常量、网络可达性
└── Resources/            资源、应用目录 JSON、Core Data 模型、隐私清单、多语言字符串
```

### 设计要点

- **`project.yml` 是唯一权威来源。** Xcode 工程由 XcodeGen 生成，不要手动编辑 `VaultCell.xcodeproj/project.pbxproj`；target、依赖、entitlement 与构建设置的变更都应写在 `project.yml` 中。
- 生成后钩子（`Scripts/verify-entitlements.sh` + `Scripts/dedupe-pbxproj-groups.py`）会校验必需的自动填充 / App Group / 钥匙串 / iCloud 权限，并修复 XcodeGen 在 sources 与 resources 重叠时产生的重复 PBXGroup 问题。
- Entitlement 属性在 `project.yml` 中声明，因为 XcodeGen 每次生成都会重写 `.entitlements` 文件。
- 服务层尽量通过协议抽象，便于测试替换实现，也让纯逻辑测试可以脱离 UIKit / Core Data 宿主运行。

---

## 技术栈

| 领域 | 技术 |
| --- | --- |
| 语言 | Swift 5（工程设置 `SWIFT_VERSION = 5.8`） |
| 界面 | SwiftUI（主）+ UIKit 宿主 / AppDelegate 窗口管理 |
| 架构模式 | MVVM + Domain / Data / Core 分层 |
| 持久化 | Core Data（SQLite），通过 App Group 共享 |
| 密码学 | CryptoKit + CommonCrypto（PBKDF2）、Keychain Services |
| 认证 | LocalAuthentication（Face ID / Touch ID）、AuthenticationServices |
| 自动填充 | Credential Provider 扩展（`ASCredentialProviderViewController`） |
| 云同步 | CloudKit 私有数据库 + `CKSyncEngine` |
| 后端 | 仅使用 Apple CloudKit，无第三方服务器 |
| 工程生成 | XcodeGen 2.43+ |
| 依赖（SPM） | [SnapKit](https://github.com/SnapKit/SnapKit) ≥ 5.6.0、[KeychainAccess](https://github.com/kishikawakatsumi/KeychainAccess) ≥ 4.2.2 |
| 测试 | Swift Testing（`@Suite`、`@Test`、`#expect`） |
| 本地化 | String Catalogs（`.xcstrings`）+ 运行时语言覆盖 |
| 最低系统 | iOS / iPadOS 18.0 |
| 版本 | 1.0.1（构建号 2652） |

---

## 环境要求

- 安装 **Xcode 16 或更高版本**及 iOS 18 SDK 的 macOS（近期 Xcode 版本均可构建；仅 iOS 26 可用的功能通过可用性检查隔离）。
- **XcodeGen 2.43+**（`brew install xcodegen`）。
- **Python 3**（工程生成后的去重脚本使用）。
- 如需运行自动填充、iCloud 同步或在真机上带真实 entitlement 测试，需要 **Apple 开发者账号**。模拟器构建可以无签名编译。

---

## 快速开始

### 1. 克隆仓库

```bash
git clone https://github.com/magpieiot/vaultcell.git
cd vaultcell
```

### 2. 生成 Xcode 工程

```bash
xcodegen generate
```

该命令会根据 `project.yml` 重新生成 `VaultCell.xcodeproj`，并执行 entitlement 校验与工程后处理脚本。修改 target、依赖包、scheme 或构建设置后需要重新运行。

### 3. 打开并运行

```bash
open VaultCell.xcodeproj
```

选择 `VaultCell` scheme，以及 iOS 18 及以上的模拟器或真机。首次启动时按引导设置主密码创建密码库。

### 4. 命令行构建（无签名）

```bash
xcodebuild \
  -project VaultCell.xcodeproj \
  -scheme VaultCell \
  -sdk iphonesimulator \
  -configuration Debug \
  -derivedDataPath /tmp/vaultcell-derived \
  CODE_SIGNING_ALLOWED=NO \
  build
```

### 5. 使用自己的签名身份

在真机运行、启用 CloudKit 或测试自动填充扩展之前，先修改 `project.yml` 中的以下值（改完再执行一次 `xcodegen generate`）：

| 配置项 | 示例值 | 改为 |
| --- | --- | --- |
| `DEVELOPMENT_TEAM` | `YOUR_TEAM_ID` | 你的 Apple 开发者 Team ID |
| `PRODUCT_BUNDLE_IDENTIFIER`（主应用） | `com.magpie.vaultcell` | 你的 Bundle ID |
| `PRODUCT_BUNDLE_IDENTIFIER`（扩展） | `com.magpie.vaultcell.autofill` | 你的扩展 Bundle ID |
| `PRODUCT_BUNDLE_IDENTIFIER`（测试） | `com.magpie.vaultcell.tests` | 你的测试 Bundle ID |
| `APP_GROUP_ID` | `com.magpie.vaultcell.shared` | 你的 App Group 后缀 |
| `ICLOUD_CONTAINER_ID` | `iCloud.com.magpie.vaultcell` | 你的 iCloud 容器 |

如果修改了标识符，还需要同步替换同步 / Core Data / 钥匙串代码里硬编码的容器 ID（`iCloud.com.magpie.vaultcell`）与 App Group（`group.com.magpie.vaultcell.shared`），并在开发者账号中创建对应能力。

---

## 配置说明

- **工程定义**：`project.yml`（target、SPM 依赖、entitlement、scheme、构建设置、版本号）。
- **权限配置**：在 `project.yml` 中声明，生成时同步写入 `VaultCell/VaultCell.entitlements` 与 `AutoFillProvider/AutoFillProvider.entitlements`。
- **必需能力**：
  - 自动填充凭据提供者（`com.apple.developer.authentication-services.autofill-credential-provider`）
  - App Groups（`group.<APP_GROUP_ID>`）
  - Keychain Sharing（`$(AppIdentifierPrefix)<APP_GROUP_ID>`）
  - iCloud / CloudKit（`iCloud.<ICLOUD_CONTAINER_ID>`）
  - 推送通知（`aps-environment`，用于 CloudKit 订阅唤醒；Debug 为 development，Release 为 production）
- **构建号**：`CURRENT_PROJECT_VERSION` 在 `project.yml` 中声明，每次上传 App Store Connect 前递增。
- **数据模型**：`VaultCell/Resources/VaultCell.xcdatamodeld`，当前版本 `VaultCell_v6`。修改模型必须保证已有数据库的自动轻量迁移路径。
- **脚本**：`Scripts/verify-entitlements.sh` 校验必需 entitlement 存在且通行密钥支持保持关闭；`Scripts/dedupe-pbxproj-groups.py` 修复 XcodeGen 在 sources 与 resources 重叠时生成的重复 PBXGroup。

---

## 运行测试

`VaultCellTests` 是使用 **Swift Testing** 的无宿主单元测试包。它直接编译选定的纯逻辑源码而不启动宿主应用，因此测试不依赖 CloudKit 与签名。

```bash
xcodebuild test \
  -project VaultCell.xcodeproj \
  -scheme VaultCell \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  CODE_SIGNING_ALLOWED=NO
```

（将模拟器名称替换为本机已安装的 iOS 18 及以上模拟器，可用 `xcrun simctl list devices available` 查看。）

测试套件覆盖：

| 套件 | 覆盖内容 |
| --- | --- |
| `PasswordStrengthTests` | 密码强度评分规则与边界情况 |
| `IdentityUsageAuditServiceTests` | 手机号/邮箱归一化、角色识别、风险分级 |
| `TOTPServiceTests` | RFC 6238 测试向量、算法、位数、周期 |
| `SyncProtocolTests` | 逻辑时钟排序、冲突裁决、墓碑机制 |
| `IconPipelineTests` | 域名归一化、缓存键、图标安全校验 |
| `CloudStorageUsageTests` | 云端占用归因与回退估算 |
| `UnlockThrottleServiceTests` | 递增锁定策略 |
| `PasswordCategoryTests`、`TagColorTests`、`TwoFactorTypeTests`、`SharedStoreTests` | 模型与共享存储行为 |

---

## 本地化

VaultCell 使用 String Catalogs（`Localizable.xcstrings`）配合应用内运行时语言切换，当前支持：

- 英语（`en`）
- 简体中文（`zh-Hans`）
- 法语（`fr`）
- 日语（`ja`）
- 德语（`de`）
- 西班牙语（`es`）
- 俄语（`ru`）

语言偏好保存在 `UserDefaults`，通过 bundle 级 swizzling 与 locale 环境覆盖即时生效，无需重启应用。自动填充扩展使用自己的字符串目录（`Localizable.xcstrings`），并在解析任何文案前先激活所选语言。

---

## 隐私说明

- **无追踪、无统计分析 SDK、无广告标识符。**
- **没有 VaultCell 服务器。** 除非你主动开启 iCloud 同步（使用你自己的 CloudKit 私有数据库），否则数据只保存在设备本地。
- **隐私清单**（`PrivacyInfo.xcprivacy`）声明不追踪、不收集任何数据类型，仅申报 `UserDefaults` 的必需理由 API。
- **网络访问仅限**：
  1. 可选的站点直连 HTTPS 图标抓取（可在设置中关闭，并遵循低数据模式），带严格响应校验，不经过第三方图标聚合服务。
  2. 可选的 CloudKit 同步与账号状态检查。
- **界面敏感信息保护**：应用切换器快照隐私遮罩；可选剪贴板自动清理。

---

## 已知限制

- **不支持通行密钥（Passkey）。** 自动填充扩展有意声明 `ProvidesPasskeys = false` 并拒绝通行密钥请求。
- **仅 iOS 26+ 可用的流程**：保存密码与凭据交换导入受可用性检查限制，需要 iOS 26 及以上系统，旧系统无法验证这些功能。
- **未内置密码泄露查询接口。** 条目包含泄露状态字段，但仓库中未实现与 Have I Been Pwned 等外部服务的网络集成。
- **Wifi 条目类型仍是占位项**，导出选择中有选项但尚无数据模型。
- **未经过独立安全审计。**
- **没有账号找回**——丢失主密码即丢失密码库。

---

## 参与贡献

欢迎贡献。请遵循以下约定：

1. 开始较大改动前先开 issue 讨论方案。
2. 保持改动聚焦、最小化，遵循现有 MVVM 与服务层模式。
3. 修改 target、依赖包或构建设置时，编辑 `project.yml` 并重新运行 `xcodegen generate`，不要手改 `project.pbxproj`。
4. 新的异步逻辑使用 `async/await`；UI 状态更新必须在 `@MainActor` 上执行。
5. `VaultCell/Core/Security` 与 `Shared/` 属于安全敏感区域：改动后需验证锁定/解锁、加密/解密与自动填充行为，并为纯逻辑补充测试。
6. 为新增的纯逻辑添加或更新 Swift Testing 用例。
7. 与现有代码库保持一致，注释与文档使用中文；用户可见文案必须加入字符串目录并补齐所有支持语言。
8. 修改数据模型时保留 Core Data 轻量迁移路径。
9. 尽量保证有签名与无签名两种方式都能构建通过。

---

## 安全策略

如果你发现安全漏洞，**请不要公开提交 issue**。请通过本仓库的 GitHub Security Advisories 私下报告（或直接联系维护者），并附上复现步骤与受影响版本。本项目没有漏洞赏金计划。

---

## 许可证

基于 **Apache License 2.0** 授权，完整条款见 [LICENSE](LICENSE)。

版权所有 © 2026 Gavan Wang。

---

## 致谢

- [SnapKit](https://github.com/SnapKit/SnapKit) — iOS Auto Layout DSL。
- [KeychainAccess](https://github.com/kishikawakatsumi/KeychainAccess) — 简化钥匙串访问。
- Apple 框架：SwiftUI、Core Data、CryptoKit、CommonCrypto、CloudKit、AuthenticationServices、LocalAuthentication。
- 内置应用目录（`app_catalog.json`）收录了 497 个国内外常见应用与网站的名称、域名和元数据，用于离线图标匹配与搜索别名。
