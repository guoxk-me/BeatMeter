import SwiftUI

struct FitnessGuide: Decodable {
    struct Category: Identifiable, Decodable {
        let id, title, subtitle, summary: String
    }
    struct Exercise: Identifiable, Decodable {
        struct Illustration: Identifiable, Decodable {
            let id, type, title, description: String
        }
        let id, categoryId, name, subtitle, difficulty: String
        let targetMuscles, steps, commonMistakes, safetyTips: [String]
        let media: [Illustration]
    }
    struct Equipment: Identifiable, Decodable {
        let id, name, subtitle: String
        let targetAreas, howToUse, precautions, relatedActionIds: [String]
    }

    let categories: [Category]
    let actions: [Exercise]
    let equipment: [Equipment]

    static let bundled: FitnessGuide? = {
        guard let url = Bundle.main.url(forResource: "fitness-guide", withExtension: "json") else { return nil }
        return try? JSONDecoder().decode(FitnessGuide.self, from: Data(contentsOf: url))
    }()
}

struct FitnessScreen: View {
    // AI modified: keep the start time across tab changes and app suspension.
    @AppStorage("trainingStart") private var startedAt = 0.0
    @AppStorage("lastTrainingDuration") private var lastDuration = 0
    @AppStorage("lastTrainingEnd") private var endedAt = 0.0

    var body: some View {
        List {
            Section("训练计时") {
                if startedAt > 0 {
                    Text(Date(timeIntervalSince1970: startedAt), style: .timer)
                        .font(.largeTitle.monospacedDigit())
                    Button("结束训练") {
                        let now = Date().timeIntervalSince1970
                        lastDuration = Int(max(0, now - startedAt))
                        endedAt = now
                        startedAt = 0
                    }
                } else {
                    Button("开始训练") { startedAt = Date().timeIntervalSince1970 }
                }
                if endedAt > 0 {
                    let duration = Duration.seconds(lastDuration).formatted(.time(pattern: .minuteSecond))
                    Text("最近记录 · \(duration) · \(Date(timeIntervalSince1970: endedAt).formatted())")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let guide = FitnessGuide.bundled {
                Section("训练分类") {
                    ForEach(guide.categories) { category in
                        NavigationLink {
                            List {
                                Text(category.summary)
                                ForEach(guide.actions.filter { $0.categoryId == category.id }) { exercise in
                                    exerciseLink(exercise, guide: guide)
                                }
                            }.navigationTitle(category.title)
                        } label: { row(category.title, category.subtitle) }
                    }
                }
                Section("器械指导") {
                    NavigationLink("器械清单") {
                        List(guide.equipment) { equipment in equipmentLink(equipment) }
                            .navigationTitle("器械清单")
                    }
                }
                Section("示意素材") {
                    ForEach(guide.actions.filter { !$0.media.isEmpty }.prefix(3)) { exercise in
                        exerciseLink(exercise, guide: guide)
                    }
                }
            } else {
                Text("无法读取健身指导内容")
            }
            disclaimer
        }
        .navigationTitle("健身指导")
    }

    private func row(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func exerciseLink(_ exercise: FitnessGuide.Exercise, guide: FitnessGuide) -> some View {
        NavigationLink {
            List {
                row(exercise.subtitle, exercise.targetMuscles.joined(separator: " · ") + " · " + exercise.difficulty)
                instructions("动作步骤", exercise.steps)
                instructions("常见错误", exercise.commonMistakes)
                instructions("安全提示", exercise.safetyTips)
                Section("示意素材") {
                    ForEach(exercise.media) { media in
                        Label {
                            row(media.title, media.description)
                        } icon: { Image(systemName: media.type == "video" ? "film" : "photo") }
                    }
                }
                let equipment = guide.equipment.filter { $0.relatedActionIds.contains(exercise.id) }
                if !equipment.isEmpty {
                    Section("相关器械") {
                        ForEach(equipment) { equipmentLink($0) }
                    }
                }
                disclaimer
            }.navigationTitle(exercise.name)
        } label: { row(exercise.name, exercise.subtitle) }
    }

    private func equipmentLink(_ equipment: FitnessGuide.Equipment) -> some View {
        NavigationLink {
            List {
                row(equipment.subtitle, equipment.targetAreas.joined(separator: " · "))
                instructions("基础用法", equipment.howToUse)
                instructions("注意事项", equipment.precautions)
                disclaimer
            }.navigationTitle(equipment.name)
        } label: { row(equipment.name, equipment.subtitle) }
    }

    private func instructions(_ title: LocalizedStringKey, _ steps: [String]) -> some View {
        Section(title) {
            ForEach(steps, id: \.self) { Text($0) }
        }
    }

    private var disclaimer: some View {
        Text("训练内容仅供一般健身参考，不构成医疗、康复或专业教练建议。")
            .font(.footnote).foregroundStyle(.secondary)
    }
}
