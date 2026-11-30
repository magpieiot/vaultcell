/// ------------------------------------------------------------------
/// 版权所有 © 2026 Gavan Wang  保留所有权利。
/// Project: VaultCell
/// OAuthSourceCandidates.swift
/// created on: 27/11/2026
/// ------------------------------------------------------------------
///
/// OAuth 来源候选（新增页 / 编辑页共用）
///
/// 来源必须是库内真实条目（`providerID` 指向它），所以候选不做准入白名单，而是分两层：
/// - **默认层**：只列「登录身份条目」——目录标记 `oauth`，或命中 `oauthProviders` 推荐名单，通常 3–10 条
/// - **搜索层**：搜索词非空时跨全库匹配 siteName / username / siteURL，前缀命中优先，最多 20 条

import SwiftUI

enum OAuthSourceCandidates {

    /// 搜索层最多显示的条数
    static let searchLimit = 20

    /// 分层结果：`shown` 为实际展示的条目，`hiddenCount` 为被截断未展示的条数
    struct Result {
        let shown: [PasswordEntry]
        let hiddenCount: Int
    }

    /// 推荐置顶名单的查找键（小写去空白）
    private static let recommendedKeys = Set(oauthProviders.map(normalized))

    /// 文本规范化：去首尾空白并小写
    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 是否为「登录身份条目」：目录标记 oauth，或命中内置推荐名单（兼容 X、Yelp 等目录未标记 oauth 的名字）
    static func isIdentity(siteName: String, siteURL: String?) -> Bool {
        score(siteName: siteName, siteURL: siteURL).isIdentity
    }

    /// 按当前搜索词给出要展示的候选：搜索词为空走默认层，否则走搜索层
    /// - Parameter excludedID: 不参与候选的条目（当前条目已选的来源条目自身）
    static func resolve(in entries: [PasswordEntry], query: String, excluding excludedID: UUID?) -> Result {
        let candidates = entries.filter { $0.id != excludedID }
        let keyword = normalized(query)
        guard !keyword.isEmpty else {
            return Result(shown: defaultTier(candidates), hiddenCount: 0)
        }
        return searchTier(candidates, keyword: keyword)
    }

    // MARK: - 第一层 · 默认列表

    /// 只保留身份型条目；内置名单命中者置顶，其余按目录 rank 再按字母序
    private static func defaultTier(_ entries: [PasswordEntry]) -> [PasswordEntry] {
        entries.map(score).filter(\.scored.isIdentity).sorted(by: isOrderedBefore).map(\.entry)
    }

    // MARK: - 第二层 · 搜索

    /// 跨全库匹配 siteName / username / siteURL：身份型条目置前，前缀命中 > 包含命中
    private static func searchTier(_ entries: [PasswordEntry], keyword: String) -> Result {
        let matches = entries
            .map(score)
            .compactMap { item -> (item: Candidate, match: Int)? in
                guard let match = matchRank(item.entry, keyword: keyword) else { return nil }
                return (item, match)
            }
            .sorted { lhs, rhs in
                if lhs.item.scored.isIdentity != rhs.item.scored.isIdentity {
                    return lhs.item.scored.isIdentity
                }
                if lhs.match != rhs.match { return lhs.match < rhs.match }
                return isOrderedBefore(lhs.item, rhs.item)
            }
            .map(\.item.entry)

        guard matches.count > searchLimit else {
            return Result(shown: matches, hiddenCount: 0)
        }
        return Result(shown: Array(matches.prefix(searchLimit)), hiddenCount: matches.count - searchLimit)
    }

    /// 命中等级：0 = 任一字段前缀命中，1 = 仅包含命中，nil = 未命中
    private static func matchRank(_ entry: PasswordEntry, keyword: String) -> Int? {
        let fields = [entry.siteName, entry.username, entry.siteURL ?? ""].map(normalized)
        if fields.contains(where: { $0.hasPrefix(keyword) }) { return 0 }
        if fields.contains(where: { $0.contains(keyword) }) { return 1 }
        return nil
    }

    // MARK: - 排序

    /// 条目的身份判定与排序键（目录查表一次算好，避免排序比较时反复查表）
    private struct Scored {
        /// 命中内置推荐名单
        let isRecommended: Bool
        /// 目录 rank，未收录时排最后
        let rank: Int
        /// 登录身份条目
        let isIdentity: Bool
    }

    private struct Candidate {
        let entry: PasswordEntry
        let scored: Scored
    }

    private static func score(siteName: String, siteURL: String?) -> Scored {
        let catalogEntry = AppCatalog.entry(title: siteName, url: siteURL)
        let isRecommended = recommendedKeys.contains(normalized(siteName))
        return Scored(
            isRecommended: isRecommended,
            rank: catalogEntry?.rank ?? Int.max,
            isIdentity: isRecommended || catalogEntry?.oauth == true
        )
    }

    private static func score(_ entry: PasswordEntry) -> Candidate {
        Candidate(entry: entry, scored: score(siteName: entry.siteName, siteURL: entry.siteURL))
    }

    /// 内置名单命中 > 目录 rank > 名称 > 用户名，保证同一来源的多个账号相邻且顺序稳定
    private static func isOrderedBefore(_ lhs: Candidate, _ rhs: Candidate) -> Bool {
        if lhs.scored.isRecommended != rhs.scored.isRecommended { return lhs.scored.isRecommended }
        if lhs.scored.rank != rhs.scored.rank { return lhs.scored.rank < rhs.scored.rank }
        let byName = lhs.entry.siteName.localizedCaseInsensitiveCompare(rhs.entry.siteName)
        if byName != .orderedSame { return byName == .orderedAscending }
        let byUsername = lhs.entry.username.localizedCaseInsensitiveCompare(rhs.entry.username)
        if byUsername != .orderedSame { return byUsername == .orderedAscending }
        return lhs.entry.id.uuidString < rhs.entry.id.uuidString
    }
}

/// 来源条目 / 提供商图标：资产存在就用，否则回退到 `Custom.Oauth`，永不空白
struct OAuthSourceIcon: View {

    /// 回退资产（主包内已内置）
    static let fallbackAsset = "Custom.Oauth"

    /// 提供商名（即来源条目的 siteName）
    let provider: String?
    /// 来源条目的站点地址，用于目录按域名查图标
    var siteURL: String? = nil
    /// 边长
    let size: CGFloat

    /// 解析出的资产名：目录资产（「谷歌」→ Google、「X」→ XTwitter）→ 同名资产 → 回退
    static func assetName(for provider: String?, siteURL: String? = nil) -> String {
        guard let provider else { return fallbackAsset }
        let name = provider.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return fallbackAsset }
        var candidates = [name]
        if let catalogAsset = AppCatalog.asset(title: name, url: siteURL) {
            candidates.insert(catalogAsset, at: 0)
        }
        return candidates.first { UIImage(named: $0) != nil } ?? fallbackAsset
    }

    var body: some View {
        Image(Self.assetName(for: provider, siteURL: siteURL))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
    }
}
