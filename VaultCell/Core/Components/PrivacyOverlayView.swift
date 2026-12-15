/// ------------------------------------------------------------------
/// 版权所有 © 2026 Gavan Wang  保留所有权利。
/// Project: VaultCell
/// PrivacyOverlayView.swift
/// created on: 01/09/2026
/// ------------------------------------------------------------------

import SwiftUI

/// 快照保护遮罩视图
///
/// 当 App 切入后台时，系统会截取当前界面的快照用于 App Switcher。
/// 此遮罩用不透明背景完全盖住敏感内容，并复用解锁页的品牌视觉与布局位置，
/// 使遮罩撤除后 Logo 保持原位、只让解锁表单出现，避免画面跳变。
/// 不添加任何过渡动画：淡出会重新暴露下层内容。
struct PrivacyOverlayView: View {
    var body: some View {
        Color(.systemBackground)
            .ignoresSafeArea()
            .overlay {
                // GeometryReader 同步给出容器尺寸：首帧就按真实高度布局，不会先塌再撑开。
                // 不使用 UIScreen.main：多屏设备上它只返回其中一块，按它撑高会在另一块上露底。
                GeometryReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            Spacer(minLength: 24)

                            AuthLogo(animate: false)

                            // 与 AuthenticationView 首帧占位同高，保证品牌视觉垂直位置一致
                            Color.clear
                                .frame(height: 280)

                            Spacer(minLength: 24)
                        }
                        .padding(.horizontal, 28)
                        .frame(maxWidth: .infinity)
                        // minHeight 而非定高：容器很矮时（iPad 分屏等）内容仍可滚动，不被裁切
                        .frame(minHeight: proxy.size.height)
                    }
                }
            }
            .accessibilityHidden(true)
    }
}
