import Foundation
import Testing
@testable import OpenCommanderCore

@Suite struct ServerColorTests {
    private func profile(_ name: String, color: String? = nil) -> ConnectionProfile {
        ConnectionProfile(name: name, proto: .sftp, host: "example.test", username: "ola", colorName: color)
    }

    @Test func profilesSavedBeforeColorsStillLoad() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(profile("A", color: "red"))) as? [String: Any])
        #expect(json["colorName"] as? String == "red")
        json["colorName"] = nil
        let old = try JSONDecoder().decode(ConnectionProfile.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.colorName == nil)
        #expect(old.color == .automatic(for: old.id))
    }

    @Test func unknownColorNameFallsBackToAutomatic() {
        let p = profile("A", color: "ultrafiolet")
        #expect(p.color == .automatic(for: p.id))
    }

    @Test func suggestionAvoidsUsedColors() {
        #expect(ServerColor.suggested(for: []) == .red)
        #expect(ServerColor.suggested(for: [profile("A", color: "red"), profile("B", color: "yellow")]) == .orange)
        let all = ServerColor.allCases.map { profile($0.rawValue, color: $0.rawValue) }
        #expect(ServerColor.suggested(for: all + [profile("X", color: "red")]) == .orange)
    }
}

@Suite struct SizeScaleTests {
    @Test func scaleIsRelativeToTheLargestFile() {
        let scale = SizeScale(largest: 200)
        #expect(scale.fraction(200) == 1)
        #expect(scale.fraction(50) == 0.25)
        #expect(scale.fraction(nil) == 0)
        #expect(scale.fraction(0) == 0)
        #expect(scale.fraction(500) == 1)
        #expect(SizeScale(entries: [], folderSizes: [:]).fraction(10) == 0)
    }
}

@Suite struct VolumeUsageTests {
    @Test(arguments: [(Int64(50), VolumeUsage.Level.normal), (10, .normal), (9, .low), (5, .low), (4, .critical), (0, .critical)])
    func level(free: Int64, expected: VolumeUsage.Level) {
        #expect(VolumeUsage(total: 100, free: free).level == expected)
    }

    @Test func fractionsStayInRange() {
        #expect(VolumeUsage(total: 100, free: 25).usedFraction == 0.75)
        #expect(VolumeUsage(total: 100, free: 300).usedFraction == 0)
        #expect(VolumeUsage(total: 0, free: 0).usedFraction == 0)
    }

    @Test func readsTheTemporaryVolume() throws {
        let usage = try #require(VolumeUsage.read(at: FileManager.default.temporaryDirectory))
        #expect(usage.total > 0)
        #expect(usage.free <= usage.total)
    }
}

@Suite struct ProgressFractionTests {
    @Test func usesBytesWhenKnownOtherwiseItems() {
        #expect(OperationProgress(completedItems: 1, totalItems: 4, currentItemName: nil).fraction == 0.25)
        #expect(OperationProgress(completedItems: 1, totalItems: 4, currentItemName: nil, bytesDone: 50, totalBytes: 100).fraction == 0.5)
        #expect(OperationProgress(completedItems: 0, totalItems: 0, currentItemName: nil).fraction == 0)
    }
}
