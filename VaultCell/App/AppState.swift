/// ------------------------------------------------------------------
/// 版权所有 © 2026 Gavan Wang  保留所有权利。
/// Project: VaultCell
/// AppState.swift
/// created on: 03/06/2026
/// ------------------------------------------------------------------

import SwiftUI
import Combine
import UIKit

extension Notification.Name {
    /// 隐私遮罩可以撤除：主界面或认证页已实际呈现，系统快照也已干净
    static let vaultPrivacyCanLift = Notification.Name("VaultCell.privacyCanLift")
}

/// 锁定前的主界面位置：只保存在进程内存，不落盘。
/// 自动锁定会销毁 MainTabView，解锁重建后据此回到原先的 Tab 与详情页。
struct MainInterfaceSnapshot {
    var tab: MainTab = .vault
    var destination: VaultDestination?
}

/// 应用全局状态管理类
/// 负责管理认证状态、锁定状态、密码库的创建/解锁/锁定等核心业务逻辑，
/// 以及应用前后台切换时的自动锁定检测。
@MainActor
class AppState: ObservableObject, CloudSyncStatusReporting {
    
    // MARK: - 公开属性（发布给UI订阅）
    
    /// 当前用户是否已通过认证（登录成功）
    @Published var isAuthenticated: Bool = false
    
    /// 当前密码库是否处于锁定状态，默认锁定
    @Published var isLocked: Bool = true
    
    /// 最后一次用户活动的时间，用于自动锁定超时计算
    @Published var lastActiveTime: Date?

    /// 锁定前的主界面位置，由 MainTabView 随导航更新，解锁重建时恢复
    @Published var interfaceSnapshot = MainInterfaceSnapshot()
    
    /// 应用目录，启动时从 bundle 的统一目录 JSON 加载到内存
    @Published var apps: [AppCatalogEntry] = []

    /// iCloud 同步状态，仅由同步引擎的实际开始和完成事件更新。
    @Published private(set) var syncStatus: SyncStatus = .idle

    /// 最近一次同步回执的时间，供「同步与备份」页展示；不持久化，重启后为空。
    @Published private(set) var lastSyncDate: Date?

    /// VaultCell 在用户 iCloud 中的估算占用；仅在用户主动查询后填充。
    @Published private(set) var cloudStorageUsage: CloudStorageUsage?
    @Published private(set) var cloudStorageUsageError: String?
    @Published private(set) var isMeasuringCloudStorage = false

    /// 用户明确开启后才允许建立 CloudKit 连接。
    @Published private(set) var isCloudSyncEnabled =
        UserDefaults.standard.bool(forKey: VaultKey.iCloudSyncEnabled)

    @Published private(set) var isRestoringCloudVault = false
    @Published private(set) var cloudRestoreError: String?

    var showsCloudRestoreFlow: Bool {
        isAuthenticated
            && !isLocked
            && UserDefaults.standard.bool(forKey: VaultKey.pendingCloudRestoreDownload)
    }

    /// 是否需要显示快照保护遮罩
    ///
    /// App 进入非活跃状态时置为 `true`，在界面上覆盖半透明遮罩，
    /// 防止系统截取的后台快照暴露敏感信息；回到活跃状态时置为 `false`。
    @Published var shouldShowPrivacyOverlay: Bool = false

    /// 解锁冷却剩余秒数（> 0 表示界面应冻结输入）
    ///
    /// 平行于 `isLocked`：冻结的是"试密码"这件事，不是密码库的锁定状态，
    /// 因此不会触发 `clearSensitiveData()`。由冷却计时器每秒刷新。
    @Published var unlockCooldownRemaining: TimeInterval = 0

    // MARK: - 私有服务依赖

    /// 主密码解锁失败限流：连续输错后的阶梯退避
    private var unlockThrottle: UnlockThrottleService

    /// 冷却倒计时的驱动任务
    private var cooldownTicker: Task<Void, Never>?
    
    /// 密码库锁定服务，负责加密/解密和锁定相关操作
    private let lockService: AppLockService
    
    /// 钥匙串服务，用于安全存储敏感凭据
    private let keychainService: KeychainServiceProtocol
    
    /// 应用目录服务，负责从 bundle 加载应用元数据
    private let appCatalogService: AppCatalogServiceProtocol

    /// 仅在用户开启 iCloud 同步后创建；锁库时释放。
    private var cloudSyncService: CloudSyncService?
    /// 占用查询是独立的只读查询，不复用同步引擎；延迟创建避免未开启同步时也构造容器。
    private lazy var cloudStorageUsageService = CloudStorageUsageService()
    private var syncDebounceTask: Task<Void, Never>?
    private var syncObservers: [NSObjectProtocol] = []

    /// 是否正在进行生物识别验证
    ///
    /// Face ID / Touch ID 系统弹窗会使 App 进入 `.inactive` 状态，
    /// 此标志位用于在该期间跳过快照保护遮罩，避免遮罩遮挡验证弹窗。
    private var isPerformingBiometricAuth: Bool = false
    
    // MARK: - 初始化
    
    /// 初始化应用状态
    /// - Parameters:
    ///   - lockService: 锁定服务实例，默认为 AppLockService()
    ///   - keychainService: 钥匙串服务实例，默认为 KeychainService()
    ///   - appCatalogService: 应用目录服务实例，默认为 AppCatalogService()
    init(
        lockService: AppLockService = AppLockService(),
        keychainService: KeychainServiceProtocol = KeychainService(),
        appCatalogService: AppCatalogServiceProtocol = AppCatalogService()
    ) {
        self.lockService = lockService
        self.keychainService = keychainService
        self.appCatalogService = appCatalogService
        self.unlockThrottle = UnlockThrottleService(
            store: KeychainUnlockThrottleStore(keychain: keychainService)
        )

        // 恢复上次遗留的冷却：杀掉进程不该绕过限流
        unlockCooldownRemaining = unlockThrottle.remainingCooldown
        startCooldownTicker()

        // 启动时检查是否存在已有密码库
        checkExistingVault()
        // 订阅密码条目变更，驱动 AutoFill 凭据身份同步（自动填充建议的前置条件）
        AutoFillIdentityService.shared.startObservingChanges()
        observeLocalChangesForCloudSync()
        // 异步加载应用目录到内存
        loadAppCatalog()
        // 图标抓取的启动准备：清 v2 旧缓存 + 首启按 App Store 地区落盘开关默认值（幂等）
        Task { await IconPreferences.prepareOnLaunch() }
    }
    
    // MARK: - 计算属性
    
    /// 是否已存在密码库（已设置主密码）
    var hasExistingVault: Bool {
        lockService.hasExistingVault()
    }

    // MARK: - 公开方法 - iCloud 同步回执

    func syncDidStart() {
        syncStatus = .inProgress
    }

    func syncDidComplete() {
        syncStatus = .completed
        lastSyncDate = Date()
    }

    func syncDidFail(_ error: Error) {
        syncStatus = .failed(message: error.localizedDescription)
        lastSyncDate = Date()
    }

    func syncAccountDidChange() {
        isCloudSyncEnabled = false
        cloudSyncService = nil
        cloudStorageUsage = nil
        cloudStorageUsageError = nil
        UserDefaults.standard.set(false, forKey: VaultKey.iCloudSyncEnabled)
        syncDidFail(CloudSyncError.iCloudUnavailable)
    }

    func setCloudSyncEnabled(_ enabled: Bool) async {
        guard enabled != isCloudSyncEnabled else { return }
        if enabled {
            do {
                try await enableCloudSync()
            } catch {
                isCloudSyncEnabled = false
                UserDefaults.standard.set(false, forKey: VaultKey.iCloudSyncEnabled)
                await cloudSyncService?.stop()
                cloudSyncService = nil
                syncDidFail(error)
            }
        } else {
            isCloudSyncEnabled = false
            UserDefaults.standard.set(false, forKey: VaultKey.iCloudSyncEnabled)
            cloudStorageUsage = nil
            cloudStorageUsageError = nil
            syncDebounceTask?.cancel()
            await cloudSyncService?.stop()
            cloudSyncService = nil
            syncStatus = .idle
        }
    }

    func retryCloudVaultRestore() async {
        await completeCloudVaultRestore()
    }

    func continueWithoutCloudRestore() {
        UserDefaults.standard.removeObject(forKey: VaultKey.pendingCloudRestoreDownload)
        cloudRestoreError = nil
        isRestoringCloudVault = false
        Task { [weak self] in
            guard let self else { return }
            if self.isCloudSyncEnabled {
                await self.setCloudSyncEnabled(false)
            } else {
                await self.cloudSyncService?.stop()
                self.cloudSyncService = nil
            }
        }
    }

    private func completeCloudVaultRestore() async {
        isRestoringCloudVault = true
        cloudRestoreError = nil
        do {
            if isCloudSyncEnabled {
                try await performCloudSync()
            } else {
                try await enableCloudSync()
            }
            UserDefaults.standard.removeObject(forKey: VaultKey.pendingCloudRestoreDownload)
            isRestoringCloudVault = false
            NotificationCenter.default.post(name: .passwordEntriesDidChange, object: nil)
            NotificationCenter.default.post(name: .safeNotesDidChange, object: nil)
        } catch {
            isRestoringCloudVault = false
            cloudRestoreError = error.localizedDescription
        }
    }

    private func enableCloudSync() async throws {
        try await performCloudSync()
        isCloudSyncEnabled = true
        UserDefaults.standard.set(true, forKey: VaultKey.iCloudSyncEnabled)
        UIApplication.shared.registerForRemoteNotifications()
    }

    func synchronizeCloudNow() async {
        guard isCloudSyncEnabled, !isLocked else { return }
        do {
            try await performCloudSync()
        } catch {
            // 引擎已把可展示的错误写入 syncStatus。
        }
    }

    func retryCloudSync() async {
        if isCloudSyncEnabled {
            await synchronizeCloudNow()
        } else {
            await setCloudSyncEnabled(true)
        }
    }

    /// 查询 VaultCell 在当前 iCloud 账户中的估算占用。
    /// 用户未开启同步时不发起任何 CloudKit 查询。
    func refreshCloudStorageUsage() async {
        guard isCloudSyncEnabled else {
            cloudStorageUsage = nil
            cloudStorageUsageError = nil
            isMeasuringCloudStorage = false
            return
        }
        guard !isMeasuringCloudStorage else { return }

        isMeasuringCloudStorage = true
        cloudStorageUsageError = nil
        defer { isMeasuringCloudStorage = false }

        do {
            let usage = try await cloudStorageUsageService.measure()
            guard isCloudSyncEnabled else { return }
            cloudStorageUsage = usage
        } catch {
            guard isCloudSyncEnabled else { return }
            cloudStorageUsage = nil
            cloudStorageUsageError = error.localizedDescription
        }
    }

    private func performCloudSync() async throws {
        guard !isLocked else { throw CloudSyncError.vaultLocked }
        let service: CloudSyncService
        if let existing = cloudSyncService {
            service = existing
        } else {
            let created = CloudSyncService(statusDelegate: self)
            try await created.start()
            cloudSyncService = created
            service = created
        }
        try await service.synchronize()
    }

    private func observeLocalChangesForCloudSync() {
        let names: [Notification.Name] = [
            .passwordEntriesDidChange,
            .safeNotesDidChange,
            .autoFillDidSaveCredential,
        ]
        syncObservers = names.map { name in
            NotificationCenter.default.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.scheduleCloudSync()
                }
            }
        }
    }

    private func scheduleCloudSync() {
        guard isCloudSyncEnabled, !isLocked else { return }
        syncDebounceTask?.cancel()
        syncDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            await self?.synchronizeCloudNow()
        }
    }
    
    // MARK: - 公开方法 - 认证
    
    /// 标记用户已认证成功，解除锁定状态
    func authenticate() {
        isAuthenticated = true
        isLocked = false
        lastActiveTime = Date()
        liftPrivacyCover()
        // 解锁后刷新系统侧的自动填充身份
        synchronizeAutoFillIdentities()
        if UserDefaults.standard.bool(forKey: VaultKey.pendingCloudRestoreDownload) {
            isRestoringCloudVault = true
            cloudRestoreError = nil
            Task { [weak self] in
                await self?.completeCloudVaultRestore()
            }
        } else {
            if isCloudSyncEnabled {
                UIApplication.shared.registerForRemoteNotifications()
            }
            Task { [weak self] in
                await self?.synchronizeCloudNow()
            }
        }
    }
    
    // MARK: - 公开方法 - 密码库操作
    
    /// 使用主密码创建新的密码库
    ///
    /// 在主线程外执行加密操作，避免阻塞UI。
    /// 创建成功后自动将状态设置为已认证且已解锁。
    ///
    /// - Parameter masterPassword: 用户设置的主密码
    func createVault(with masterPassword: String) async throws {
        let lockService = self.lockService
        print("@@@DEBUG: Appstate.createVault")
        
        // 使用 continuation 将同步回调封装为 async/await 风格
        try await withCheckedThrowingContinuation { continuation in
            // 在后台线程执行耗时的加密和创建操作
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try lockService.createVault(with: masterPassword)
                    // 回到主线程更新UI状态并上报登录事件
                    DispatchQueue.main.async { @MainActor in
                        self.authenticate()
                        continuation.resume()
                        print("@@@DEBUG: Appstate.createVault success")
                    }
                } catch {
                    // 回到主线程抛出错误
                    DispatchQueue.main.async {
                        continuation.resume(throwing: error)
                        print("@@@DEBUG: Appstate.createVault error: \(error)")
                    }
                }
            }

        }
    }
    
    /// 使用主密码解锁密码库
    ///
    /// 在主线程外执行解密验证操作，避免阻塞UI。
    /// 解锁成功后自动将状态设置为已认证且已解锁。
    ///
    /// - Parameter masterPassword: 用户输入的主密码
    func unlockVault(with masterPassword: String) async throws {
        // 限流闸门：冷却期内直接挡下，不再白烧一次 PBKDF2
        try throwIfUnlockThrottled()

        let lockService = self.lockService
        
        // 使用 continuation 将同步回调封装为 async/await 风格
        try await withCheckedThrowingContinuation { continuation in
            // 在后台线程执行耗时的解密验证操作
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try lockService.unlockVault(with: masterPassword)
                    // 回到主线程更新UI状态并上报登录事件
                    DispatchQueue.main.async { @MainActor in
                        self.authenticate()
                        self.noteUnlockSucceeded()
                        continuation.resume()
                    }
                } catch {
                    // 回到主线程抛出错误
                    DispatchQueue.main.async { @MainActor in
                        self.noteUnlockFailed()
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
    }
    
    /// 仅验证主密码是否正确，不改变认证状态
    ///
    /// 用于需要确认身份的破坏性操作（如重置密码库）。
    /// 验证成功仅返回，不会调用 `authenticate()` 改变解锁状态。
    ///
    /// - Parameter masterPassword: 用户输入的主密码
    /// - Throws: 主密码错误或解密失败时抛出对应错误
    func verifyMasterPassword(_ masterPassword: String) async throws {
        // 与解锁共用同一道闸门：否则二次验证界面就是一条免费的重试通道
        try throwIfUnlockThrottled()

        let lockService = self.lockService

        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try lockService.unlockVault(with: masterPassword)
                    DispatchQueue.main.async { @MainActor in
                        self.noteUnlockSucceeded()
                        continuation.resume()
                    }
                } catch {
                    DispatchQueue.main.async { @MainActor in
                        self.noteUnlockFailed()
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
    }

    /// 修改主密码：验证当前密码后用新密码重新包裹数据密钥（DEK）
    ///
    /// PBKDF2 派生与重新加密都在后台线程执行，避免阻塞界面。
    /// 数据密钥本身不变，只换包裹它的密钥，因此库内已加密条目无需重写。
    /// 与解锁共用同一道限流闸门：否则本界面就是一条不限次数的试密码通道。
    ///
    /// - Parameters:
    ///   - currentPassword: 当前主密码（解出 DEK 的同时即完成身份校验）
    ///   - newPassword: 新主密码
    func changeMasterPassword(
        from currentPassword: String,
        to newPassword: String
    ) async throws {
        try throwIfUnlockThrottled()
        if isCloudSyncEnabled {
            // 改密前先吸收远端元数据，降低两台设备同时覆盖包裹材料的概率。
            try await performCloudSync()
        }

        let lockService = self.lockService

        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try lockService.changeMasterPassword(
                        from: currentPassword, to: newPassword)
                    DispatchQueue.main.async { @MainActor in
                        // 能改密码说明当前密码验证通过，成功记录可清零失败计数
                        self.noteUnlockSucceeded()
                        continuation.resume()
                    }
                } catch {
                    DispatchQueue.main.async { @MainActor in
                        self.noteUnlockFailed()
                        continuation.resume(throwing: error)
                    }
                }
            }
        }

        if isCloudSyncEnabled {
            // 本地改密已经成功；上传失败不能再回滚主密码，但必须显示同步失败。
            try? await performCloudSync()
        }
    }

    /// 使用生物识别（Face ID / Touch ID）解锁密码库
    ///
    /// 首先检查设备是否支持生物识别，然后调用锁定服务进行验证。
    ///
    /// - Throws: 如果生物识别不可用或验证失败，抛出对应错误
    func unlockWithBiometrics() async throws {
        // 冷却期内同样不放行：否则冻住主密码输入后仍可改走生物识别
        try throwIfUnlockThrottled()

        // 用户已在设置里关闭生物识别解锁：即使入口被绕过也不放行
        guard UserDefaults.isBiometricEnabled else {
            throw NSError(domain: "VaultCell", code: -1, userInfo: [NSLocalizedDescriptionKey: "Biometric unlock is disabled"])
        }

        // 检查生物识别是否可用
        guard BiometricService.shared.isBiometricAvailable else {
            throw NSError(domain: "VaultCell", code: -1, userInfo: [NSLocalizedDescriptionKey: "Biometric authentication unavailable"])
        }

        // 标记生物识别验证开始，期间系统弹窗触发 .inactive 时不显示快照遮罩。
        // 不在此处用 defer 清除——keychainService.retrieveKey 是同步阻塞调用，
        // FaceID 弹窗期间的 .inactive 通知在调用返回后才被 RunLoop 处理，
        // 若提前清除标志位会导致排队的 .inactive 回调误触发遮罩。
        // 标志位在 handleAppBecameActive() 中清除。
        isPerformingBiometricAuth = true

        // 调用锁定服务进行生物识别验证
        // 失败不计入限流：Face ID 的尝试次数由系统自己管着，重复计数只会误伤
        try lockService.unlockWithBiometrics()

        // 更新状态并上报登录事件
        authenticate()
        noteUnlockSucceeded()
    }
    
    // MARK: - 公开方法 - 锁定与注销
    
    /// 锁定密码库
    ///
    /// 记录锁定时间并清除敏感数据（剪贴板内容、加密密钥等）。
    func lock() {
        lastActiveTime = Date()
        isLocked = true
        shouldShowPrivacyOverlay = true
        cloudStorageUsage = nil
        cloudStorageUsageError = nil
        syncDebounceTask?.cancel()
        Task { [weak self] in
            await self?.cloudSyncService?.stop()
            self?.cloudSyncService = nil
        }
        clearSensitiveData()
    }
    
    /// 注销当前用户
    ///
    /// 重置认证状态为未登录，并清除敏感数据。
    func logout() {
        isAuthenticated = false
        isLocked = true
        shouldShowPrivacyOverlay = true
        interfaceSnapshot = MainInterfaceSnapshot()
        clearSensitiveData()
    }
    
    // MARK: - 解锁限流（防暴力破解）

    /// 冷却期内的统一拦截点：三条校验链（密码解锁 / 二次验证 / 生物识别）都先过这道闸
    private func throwIfUnlockThrottled() throws {
        guard unlockThrottle.remainingCooldown <= 0 else { throw UnlockThrottledError() }
    }

    /// 证明身份成功：清零失败计数与冷却
    private func noteUnlockSucceeded() {
        unlockThrottle.recordSuccess()
        unlockCooldownRemaining = 0
    }

    /// 记录一次失败，并进入（或延长）冷却
    private func noteUnlockFailed() {
        unlockCooldownRemaining = unlockThrottle.recordFailure()
        startCooldownTicker()
    }

    /// 倒计时心跳：常驻每秒比对一次，只在数值真的变了才推送
    ///
    /// 不做"用完即停"——启停记账一旦漏掉（例如后台挂起的旧任务占着位），
    /// 新冷却就再也起不来，表现成倒计时卡死。空闲时数值恒为 0，不推送就不会触发界面刷新。
    private func startCooldownTicker() {
        guard cooldownTicker == nil else { return }
        cooldownTicker = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                let remaining = self.unlockThrottle.remainingCooldown
                guard self.unlockCooldownRemaining != remaining else { continue }
                self.unlockCooldownRemaining = remaining
            }
        }
    }
    
    // MARK: - 公开方法 - 应用生命周期
    
    /// 是否正处于后台，用于区分"从后台恢复"与"应用内短暂非活跃"
    private var isInBackground = false

    /// 进入后台时是否已锁定：已锁定时认证页本来就可见，回前台可立即撤遮罩
    private var wasLockedWhenBackgrounded = false
    
    /// 撤除隐私遮罩：SwiftUI 遮罩与窗口级快照遮罩一起撤。
    /// 调用方必须确认屏幕上已是认证页或未锁定的主界面，不能再露出旧内容。
    func liftPrivacyCover() {
        shouldShowPrivacyOverlay = false
        NotificationCenter.default.post(name: .vaultPrivacyCanLift, object: nil)
    }

    /// 应用从后台恢复激活时的处理
    ///
    /// 检查是否需要自动锁定（根据超时间隔判断）。
    func handleAppBecameActive() {
        let wasLocked = wasLockedWhenBackgrounded
        isInBackground = false
        // 清除生物识别验证标志位——FaceID 弹窗引发的 .inactive → .active
        // 场景切换在此时完成，后续的 .inactive 可正常触发快照遮罩
        isPerformingBiometricAuth = false
        checkAutoLock()
        // 先判锁再决定撤遮罩；本次回前台才锁定时，等认证页上屏后再撤，避免旧页面被拍到。
        // 若进入后台前已锁定，则认证页本来就可见，可立即撤除，避免遮罩无人撤掉。
        if !isLocked || wasLocked {
            liftPrivacyCover()
        }
        // 后台期间时钟照走，回到前台按当前时间重算冷却
        unlockCooldownRemaining = unlockThrottle.remainingCooldown
        startCooldownTicker()
        consumeAutoFillSavePing()
        // 兜底同步：系统可能在重装、恢复备份或用户切换自动填充开关后清空 identity
        if isAuthenticated && !isLocked {
            synchronizeAutoFillIdentities()
            Task { [weak self] in
                await self?.synchronizeCloudNow()
            }
        }
    }

    /// 消费「AutoFill 扩展保存过密码」的标记。
    ///
    /// 扩展在 Safari / App 的登录流程里保存密码时直接写共享数据库，主 App 的
    /// 列表不会自动感知；这里在回到前台时比对 App Group 里的时间戳，发现新写入
    /// 就广播一次变更（列表重载 + 身份同步）。未解锁时同样要广播列表重载，
    /// 否则用户解锁后看到的仍是旧列表。
    private func consumeAutoFillSavePing() {
        let defaults = UserDefaults.standard
        let shared = UserDefaults(suiteName: Self.appGroupIdentifier)
        let savedAt = shared?.double(forKey: AutoFillSharedKeys.savedCredentialAt) ?? 0
        let consumedAt = defaults.double(forKey: VaultKey.consumedAutoFillSaveAt)

        guard savedAt > consumedAt else { return }
        defaults.set(savedAt, forKey: VaultKey.consumedAutoFillSaveAt)
        NSLog("AutoFill: 检测到扩展保存的新密码，刷新列表与身份同步")
        NotificationCenter.default.post(name: .autoFillDidSaveCredential, object: nil)
        NotificationCenter.default.post(name: .passwordEntriesDidChange, object: nil)
    }

    /// App Group（与扩展侧 AutoFillCredentialStore 保持一致）
    private static let appGroupIdentifier = "group.com.magpie.vaultcell.shared"
    
    /// 应用即将进入非活跃状态时的处理
    ///
    /// 记录当前时间作为最后一次活动时间。
    /// 注意：从后台恢复时系统也会先经过 .inactive，此时不能重置
    /// "最后活动时间"，否则 checkAutoLock 计算出的时间差恒为 0，
    /// 自动锁定将永远无法触发。
    func handleAppBecameInactive() {
        guard !isInBackground else { return }
        lastActiveTime = Date()
        // 生物识别验证期间不显示遮罩；仅在已认证且未锁定时覆盖敏感界面
        guard !isPerformingBiometricAuth, isAuthenticated, !isLocked else { return }
        shouldShowPrivacyOverlay = true
    }
    
    /// 应用进入后台时的处理
    ///
    /// 记录当前时间作为最后一次活动时间。
    func handleAppEnteredBackground() {
        isInBackground = true
        wasLockedWhenBackgrounded = isLocked
        lastActiveTime = Date()
        shouldShowPrivacyOverlay = true
    }
    
    // MARK: - 私有方法

    /// 触发一次自动填充身份全量同步（幂等；失败由服务内部记录日志，不影响主流程）
    private func synchronizeAutoFillIdentities() {
        NSLog("AutoFill: 触发身份同步（已认证=%@ 未锁定=%@）",
              isAuthenticated ? "Y" : "N",
              isLocked ? "N" : "Y")
        Task {
            await AutoFillIdentityService.shared.synchronize()
        }
    }
    
    /// 检查是否已存在密码库
    ///
    /// 如果已有密码库，设置为未认证状态并保持最新锁定状态；
    /// 否则提示需要创建新密码库。
    private func checkExistingVault() {
        isAuthenticated = false
        isLocked = !hasExistingVault
    }
    
    /// 异步加载应用目录到内存
    ///
    /// 启动时从 bundle 的统一目录读取应用元数据，供标题联想使用。
    private func loadAppCatalog() {
        Task {
            let loadedApps = await appCatalogService.loadApps()
            await MainActor.run {
                self.apps = loadedApps
            }
        }
    }
    
    /// 检查是否需要自动锁定
    ///
    /// 根据 "最后活动时间" 与 "用户设置的自动锁定间隔" 判断是否需要执行自动锁定。
    /// 如果超出设定间隔，则自动锁定密码库；间隔为 0 表示永不自动锁定。
    private func checkAutoLock() {
        guard let lastActive = lastActiveTime else {
            return
        }
        
        // 获取用户设置的自动锁定时间间隔
        let autoLockInterval = UserDefaults.autoLockInterval
        
        // 间隔为 0 表示永不自动锁定
        guard autoLockInterval > 0 else {
            return
        }
        
        // 计算自上次活动以来的时间差
        let elapsed = Date().timeIntervalSince(lastActive)
        
        // 超时则自动锁定
        if elapsed > autoLockInterval {
            lock()
        }
    }
    
    /// 清除敏感数据
    ///
    /// 清除系统剪贴板内容，并移除内存中的加密密钥，
    /// 确保锁定后敏感信息不会残留在内存或剪贴板中。
    private func clearSensitiveData() {
        // 统一走剪贴板服务：取消定时清除、丢弃复制前原文并清空，
        // 避免锁定后定时器仍把原文回写到剪贴板
        ClipboardService.shared.discardPendingCopy()
        // 清除内存中的加密密钥
        EncryptionService.shared.clearEncryptionKey()
    }
}
