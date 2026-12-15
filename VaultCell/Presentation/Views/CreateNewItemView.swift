//
//  CreateNewItemEntry.swift
//  VaultCell
//
//  Created by gavanwang on 2026/7/23.
//

import SwiftUI

enum PasswordType: String {
    case login, pin, card, wifi

    var title: String {
        rawValue.capitalized
    }
}

///
struct CreateNewItemView: View {
    @ObservedObject var viewModel: VaultListViewModel
    // 用于导航到更多详情页时显式注入 toast 环境对象（导航 destination 在嵌套 TabView 下环境传播不稳定）
    let toastCenter: ToastCenter
    @State private var selectedPasswordType = PasswordType.login
    @State private var showNextPage = false
    @StateObject private var passwordFormModel: PasswordFormModel
    @StateObject private var bankcardFormModel: BankcardFormModel
    @StateObject private var pincodeFormModel: PincodeFormModel

    @Environment(\.dismiss) private var dismiss

    init(viewModel: VaultListViewModel, toastCenter: ToastCenter) {
        self.viewModel = viewModel
        self.toastCenter = toastCenter
        _passwordFormModel = StateObject(wrappedValue: PasswordFormModel())
        _bankcardFormModel = StateObject(
            wrappedValue: BankcardFormModel(referenceData: viewModel.referenceData)
        )
        _pincodeFormModel = StateObject(
            wrappedValue: PincodeFormModel(referenceData: viewModel.referenceData)
        )
    }

    /// 当前类型下保存按钮是否可用
    /// - login：用户名与密码均非空
    /// - pin：Title 与 Pincode 均非空
    /// - card：银行名称与卡号均非空
    private var isSaveEnabled: Bool {
        switch selectedPasswordType {
        case .login:
            return !passwordFormModel.username.isEmpty && !passwordFormModel.password.isEmpty
        case .pin:
            return pincodeFormModel.isEnabledNextButton
        case .card:
            return bankcardFormModel.isEnabledNextButton
        case .wifi:
            return true
        }
    }

    var body: some View {
        VStack {
            Picker("", selection: $selectedPasswordType) {
                Text("Login")
                    .tag(PasswordType.login)
                Text(PasswordType.pin.title)
                    .tag(PasswordType.pin)
                Text(PasswordType.card.title)
                    .tag(PasswordType.card)
                /*
                Text(PasswordType.wifi.title)
                    .tag(PasswordType.wifi)
                */
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 32)
            .padding(.vertical, 8)

            TabView(selection: $selectedPasswordType) {
                AddPasswordTitleView(
                    formModel: passwordFormModel,
                    viewModel: viewModel,
                    toastCenter: toastCenter
                )
                .tag(PasswordType.login)

                PincodeFormView(formModel: pincodeFormModel) { entry in
                    let repo = PincodeRepository()
                    try await repo.save(entry)
                    // 记录最近使用的标签
                    TagStore.addTags(entry.tags ?? [])
                    // 保存成功后刷新主列表（列表数据 + 过滤器统计），与 Password 保存路径保持一致
                    await viewModel.loadItems()
                }
                .tag(PasswordType.pin)

                AddBankcardView(formModel: bankcardFormModel) { entry in
                    let repo = BankcardRepository()
                    try await repo.save(entry)
                    // 保存成功后刷新主列表（列表数据 + 过滤器统计），与 Password 保存路径保持一致
                    await viewModel.loadItems()
                }
                .tag(PasswordType.card)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))  // 隐藏自带的小圆点

        }
        .navigationBarTitle("New")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showNextPage) {
            AddPasswordMoreDetailView(formModel: passwordFormModel, viewModel: viewModel)
                .environmentObject(toastCenter)
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                // 改前是自定义 Image label：竖排工具栏下自定义 view 的项不显示
                Button("Cancel", systemImage: "xmark") {
                    dismiss()
                }
            }
            // TODO: 合并详情页：用户名 + 密码均非空才可进入更多详情
            ToolbarItem(placement: .navigationBarTrailing) {
                // 改前用 switch 拼 label：竖排工具栏下自定义 view 的项不显示。
                // 两个分支都改成「图标 + 标题」的标准 Button，行为与原来一致。
                if selectedPasswordType == .login {
                    Button("Continue", systemImage: "arrow.right") {
                        showNextPage = true
                    }
                    .buttonStyle(.borderedProminent)
                    // login 页合并详情后：用户名 + 密码均非空才可进入更多详情
                    .disabled(!isSaveEnabled)
                } else {
                    Button("Save", systemImage: "checkmark") {
                        Task {
                            switch selectedPasswordType {
                            case .pin:
                                // Title 与 Pincode 为必填项，未填写时不允许保存
                                guard pincodeFormModel.isEnabledNextButton else { return }
                                let entry = pincodeFormModel.buildDraftEntry()
                                do {
                                    let repo = PincodeRepository()
                                    try await repo.save(entry)
                                    TagStore.addTags(entry.tags ?? [])
                                    await viewModel.loadItems()
                                    await MainActor.run { dismiss() }
                                } catch {
                                    print("Failed to save pincode: \(error)")
                                }
                            case .card:
                                // 银行名称与卡号为必填项，未填写时不允许保存
                                guard bankcardFormModel.isEnabledNextButton else { return }
                                let entry = bankcardFormModel.buildDraftEntry()
                                do {
                                    let repo = BankcardRepository()
                                    try await repo.save(entry)
                                    TagStore.addTags(entry.tags ?? [])
                                    await viewModel.loadItems()
                                    await MainActor.run { dismiss() }
                                } catch {
                                    print("Failed to save bankcard: \(error)")
                                }

                            default:
                                break
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    // pin 页：Title 与 Pincode 均为必填项，任一为空则不可保存
                    .disabled(!isSaveEnabled)
                }
            }
        }
    }
}

#Preview {
    let referenceData = ReferenceDataService()
    NavigationStack {
        CreateNewItemView(
            viewModel: VaultListViewModel(referenceData: referenceData),
            toastCenter: ToastCenter.shared
        )
    }
}
