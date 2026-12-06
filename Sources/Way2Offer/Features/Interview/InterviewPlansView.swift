import SwiftUI

struct InterviewPlansView: View {
    @ObservedObject var store: InterviewStore
    @Environment(\.dismiss) private var dismiss
    @State private var deleting: InterviewPlan?
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { Text("已保存试卷").font(.title2.weight(.semibold)); Spacer(); Button("完成") { dismiss() } }
            if store.plans.isEmpty { InterviewEmptyState(icon: "doc.text", title: "没有已保存试卷", detail: "") }
            else {
                List(store.plans) { plan in
                    HStack {
                        VStack(alignment: .leading, spacing: 6) { Text(plan.title).font(.system(size: 14)); Text("\(plan.items.count) 题 · 复述 \(plan.reviews.count) 题").font(.system(size: 12)).foregroundStyle(DQStyle.secondary) }
                        Spacer()
                        Button { deleting = plan } label: { Image(systemName: "trash") }.buttonStyle(DQIconButtonStyle()).help("删除试卷")
                    }.padding(.vertical, 8)
                }.listStyle(.plain)
            }
        }.padding(24).frame(width: 490, height: 400)
            .confirmationDialog("删除这份试卷？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                if let plan = deleting { Button("删除试卷", role: .destructive) { store.perform { try store.deletePlan(plan) }; deleting = nil } }
            } message: { Text("移除试卷与对应背诵清单，已开始的面试保留。原文件会归档。") }
    }
}
