/// ------------------------------------------------------------------
/// 版权所有 © 2026 Gavan Wang  保留所有权利。
/// Project: VaultCell
/// PasswordGeneratorSheet.swift
/// created on: 03/06/2026
/// ------------------------------------------------------------------

import SwiftUI


struct PasswordGeneratorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var generatedPassword: String
    @StateObject private var service = PasswordGeneratorService()
    
    var body: some View {
        NavigationStack {
            PasswordGeneratorView(service: service)
                .navigationTitle("Generate Password")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        // 图标 + 标题齐全：竖排工具栏下只有标题的项不会显示
                        Button("Cancel", systemImage: "xmark") {
                            dismiss()
                        }
                    }

                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Use", systemImage: "checkmark") {
                            generatedPassword = service.generatedPassword
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                }
        }
    }
}
