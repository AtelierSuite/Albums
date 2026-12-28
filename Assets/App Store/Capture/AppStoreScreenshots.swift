import Foundation
import ImageIO
import XCTest

struct Stage {
    let arguments: [String]
    let english: String
    let japanese: String
    var actions: [Action]

    init(_ english: String, _ japanese: String, _ arguments: [String] = [], _ actions: [Action] = []) {
        self.arguments = arguments
        self.english = english
        self.japanese = japanese
        self.actions = actions
    }
}

enum Action {
    case tap(String, String)
    case wait(String, String)
    case press(Double, Double)
    case hold(String, String)
    case preview(String, String)
    case hideSidebar
}

final class AppStoreScreenshots: XCTestCase {
    let environment = ProcessInfo.processInfo.environment
    var language = "en"
    var device = "iPhone"
    var directory: URL!
    var command: URL!
    let identifier = "com.tsubuzaki.AtelierScreenshots.Albums"

    var stages: [String: Stage] {
        let run = environment["SCREENSHOT_RUN"] ?? ""
        func stage(_ en: String, _ ja: String, _ args: [String] = [], _ actions: [Action] = []) -> Stage {
            Stage(en, ja, ["-ScreenshotRun", run] + args, actions)
        }
        let nested = stage("Night Rides", "夜のサイクリング", ["-ScreenshotOpenAlbum", localized("Abydos", "アビドス")])
        let duplicates = stage("Compare", "比較", [
            "-ScreenshotOpenAlbum", localized("Downloads", "ダウンロード"), "-ScreenshotFindDuplicates", "YES"
        ])
        let collection = stage("Abydos", "アビドス")
        let tablet = device == "iPad"
        func preview(_ en: String, _ ja: String) -> [Action] {
            tablet ? [.preview(en, ja)] : []
        }
        let grid = stage("Abydos", "アビドス", [
            "-ScreenshotAlbumStyle", "grid", "-ScreenshotAlbumColumnCount", "3"
        ], preview("Millennium skyline", "ミレニアムの夜景"))
        let stars = stage("Stargazers", "天文部", [
            "-ScreenshotOpenAlbum", localized("Stargazers", "天文部")
        ] + (tablet ? ["-ScreenshotOpenPic", localized("Stargazing 2", "星空観測 2")] : []), preview("Stargazing 2", "星空観測 2"))
        let details = stage("Date Added", "追加日", [
            "-ScreenshotOpenAlbum", localized("Abydos", "アビドス"),
            "-ScreenshotOpenPic", localized("Night ride", "夜のサイクリング"), "-ScreenshotInfo", "YES"
        ])
        let selection = stage("3 Items", "3個の項目", [
            "-ScreenshotOpenAlbum", localized("Scenery", "風景"), "-ScreenshotSelection", "YES"
        ])
        if tablet {
            let overview = stage("Abydos", "アビドス", [], preview("Beach day", "海の日"))
            let club = stage("Night Rides", "夜のサイクリング", [
                "-ScreenshotOpenAlbum", localized("Abydos", "アビドス")
            ], preview("Abydos at noon", "昼のアビドス"))
            let picture = stage("Sakura street", "桜並木", [], [
                .preview("Sakura street", "桜並木"), .hideSidebar
            ])
            return [
                "01-collection": overview, "02-nested": club, "03-duplicates": duplicates,
                "04-styles": grid, "05-album": stars, "06-viewer": picture, "07-details": details,
                "08-select": selection
            ]
        }
        return [
            "01-collection": collection, "02-styles": grid, "03-nested": nested, "04-album": stars,
            "05-viewer": stage("Beach day", "海の日", ["-ScreenshotOpenPic", localized("Beach day", "海の日")]),
            "06-duplicates": duplicates, "07-details": details, "08-select": selection
        ]
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard let path = environment["SCREENSHOT_DIR"], !path.isEmpty else { throw XCTSkip("Run capture.sh") }
        directory = URL(fileURLWithPath: path)
        command = URL(fileURLWithPath: try XCTUnwrap(environment["AGENT_DEVICE"]))
        device = try XCTUnwrap(environment["DEVICE"])
        language = try XCTUnwrap(environment["SCREENSHOT_LANGUAGE"])
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func localized(_ english: String, _ japanese: String) -> String { language == "ja" ? japanese : english }

    @discardableResult
    func drive(_ arguments: [String]) throws -> String {
        let task = Process()
        task.executableURL = command
        task.arguments = arguments
        let output = Pipe()
        task.standardOutput = output
        task.standardError = output
        try task.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        let message = try XCTUnwrap(String(data: data, encoding: .utf8))
        guard task.terminationStatus == 0 else {
            throw NSError(domain: "AppStoreScreenshots", code: Int(task.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: message])
        }
        return message
    }

    func testScreens() throws {
        let plan = try XCTUnwrap(environment["SCREENSHOT_IDS"]).split(separator: ",").map(String.init)
        let only = Set((environment["ONLY"] ?? "").split(separator: ",").map(String.init))
        XCTAssertEqual(Set(plan), Set(stages.keys))
        XCTAssertTrue(plan.count == 8)
        XCTAssertTrue(only.isSubset(of: Set(plan)))
        guard only.isSubset(of: Set(plan)), Set(plan) == Set(stages.keys), plan.count == 8 else { return }
        var first = true
        for name in plan where only.isEmpty || only.contains(name) {
            print("Staging \(device)/\(language)/\(name)")
            let stage = try XCTUnwrap(stages[name])
            var args = ["-AppleLanguages", "(\(language))", "-AppleLocale", localized("en_US", "ja_JP"),
                        "-ScreenshotMode", "YES", "-HidesAllTips", "YES", "-ScreenshotAppearance", "light"]
            args += stage.arguments
            let launch = ["open", identifier, "--relaunch", "--no-snapshot"] + args.flatMap { ["--launch-args", $0] }
            if first {
                try drive(launch)
                try drive(["wait", "stable", "500", "30000"])
                try drive(["home"])
                first = false
            }
            try capture(name) {
                try drive(launch)
                for action in stage.actions { try perform(action) }
                let anchor = localized(stage.english, stage.japanese)
                try waitForLabel(anchor)
                try drive(["wait", "stable", "500", "30000"])
                let tree = try waitForLabel(anchor)
                XCTAssertTrue(tree.contains(identifier), "Unexpected foreground app for \(name)")
                XCTAssertTrue(tree.localizedCaseInsensitiveContains(anchor), "Expected \(anchor) in \(name)")
                XCTAssertFalse(tree.contains("Permission Alert"))
                if let audit = environment["SCREENSHOT_HIERARCHY"] {
                    let folder = URL(fileURLWithPath: audit).appendingPathComponent("\(device)/\(language)")
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try tree.write(to: folder.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
                }
            }
        }
    }

    @discardableResult
    func waitForLabel(_ label: String) throws -> String {
        let deadline = Date().addingTimeInterval(25)
        var tree = ""
        repeat {
            tree = try drive(["snapshot", "-i"])
            if tree.contains(identifier) && tree.localizedCaseInsensitiveContains(label) { return tree }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        } while Date() < deadline
        throw NSError(domain: "AppStoreScreenshots", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Missing \(label) in \(identifier)\n\(tree.prefix(1800))"
        ])
    }

    func element(_ label: String) throws -> String {
        let tree = try waitForLabel(label)
        let matches = tree.split(separator: "\n").filter { line in
            line.split(separator: "\"", omittingEmptySubsequences: false).dropFirst().first.map(String.init) == label
        }
        let target = try XCTUnwrap(matches.first(where: { $0.contains("[button]") }) ?? matches.first {
            !$0.contains("[application]") && !$0.hasPrefix("@e1 ")
        }, "No control for \(label)")
        return String(try XCTUnwrap(target.split(separator: " ").first))
    }

    func tap(_ label: String) throws {
        let ref = try element(label)
        do {
            try drive(["press", ref, "--settle"])
        } catch {
            let message = error.localizedDescription
            guard message.contains("Not dispatched"), message.contains("covered by another visible element"),
                  message.contains("\"\(label)\"") else { throw error }
            let json = try drive(["snapshot", "-i", "--json"])
            let result = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
            let data = result?["data"] as? [String: Any]
            let nodes = data?["nodes"] as? [[String: Any]]
            let controls = nodes?.filter {
                $0["hittable"] as? Bool == true && $0["label"] as? String == label &&
                    ["cell", "button"].contains($0["kind"] as? String ?? "")
            }
            guard controls?.count == 1, let frame = controls?.first?["rect"] as? [String: Double],
                  let horizontal = frame["x"], let vertical = frame["y"],
                  let width = frame["width"], let height = frame["height"] else { throw error }
            try drive(["press", String(Int(horizontal + width / 2)), String(Int(vertical + height / 2)), "--settle"])
        }
    }

    func pressVisibleControl(_ name: String, sidebar: Bool = false) throws {
        let json = try drive(["snapshot", "-i", "--json"])
        let result = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        let data = result?["data"] as? [String: Any]
        let nodes = try XCTUnwrap(data?["nodes"] as? [[String: Any]])
        let targets = nodes.filter { node in
            if sidebar {
                let bar = node["coveredBy"] as? [String: Any]
                return node["label"] as? String == name && node["kind"] as? String == "button"
                    && (node["hittable"] as? Bool == true || (bar?["kind"] as? String == "navigation-bar"
                        && bar?["persistentBar"] as? Bool == true))
            }
            return node["identifier"] as? String == name && node["kind"] as? String == "image"
                && node["hittable"] as? Bool == true
        }
        guard targets.count == 1, let box = targets.first?["rect"] as? [String: Double],
              let x = box["x"], let y = box["y"], let w = box["width"], let h = box["height"],
              w > 0, h > 0 else { return XCTFail("Missing visible control for \(name)") }
        try drive(["press", String(x + w / 2), String(y + h / 2), "--settle"])
    }

    func perform(_ action: Action) throws {
        switch action {
        case .preview(let en, let ja):
            let title = localized(en, ja)
            let heading = "[navigation-bar] \"\(title)\""
            let tree = try waitForLabel(title)
            if !tree.contains(heading) {
                try drive(["wait", "stable", "500", "30000"])
                let ready = try waitForLabel(title)
                if !ready.contains(heading) {
                    try pressVisibleControl("pic:" + title)
                }
            }
            try waitForLabel(heading)
        case .hideSidebar:
            let control = localized("Hide Sidebar", "サイドバーを非表示")
            let collapsed = localized("Show Sidebar", "サイドバーを表示")
            if try !drive(["snapshot", "-i"]).contains(collapsed) {
                try waitForLabel(control)
                try pressVisibleControl(control, sidebar: true)
            }
            try waitForLabel(collapsed)
        case .wait(let english, let japanese):
            try waitForLabel(localized(english, japanese))
        case .tap(let english, let japanese):
            let label = localized(english, japanese)
            try tap(label)
        case .press(let horizontal, let vertical):
            try drive(["press", String(horizontal), String(vertical), "--settle"])
        case .hold(let english, let japanese):
            let label = localized(english, japanese)
            try drive(["longpress", try element(label), "--settle"])
        }
    }

    enum StatusBar {
        case clear, returnLink, hardwareOverlay
    }

    func statusBar(_ data: Data) throws -> StatusBar {
        guard device == "iPhone" else { return .clear }
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let width = image.width
        let height = image.height * 55 / 1000
        let strip = try XCTUnwrap(image.cropping(to: CGRect(x: 0, y: 0, width: width, height: height)))
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                             bitmapInfo: CGImageAlphaInfo.none.rawValue))
        bitmap.draw(strip, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
        let stride = bitmap.bytesPerRow
        var corner = [UInt8]()
        for sampleRow in (image.height * 39 / 1000)..<height {
            let row = UnsafeBufferPointer(start: pixels.advanced(by: sampleRow * stride), count: width)
            corner.append(contentsOf: row[(width * 11 / 1000)..<(width * 135 / 1000)])
        }
        let background = Int(try XCTUnwrap(corner.sorted().dropFirst(corner.count / 2).first))
        if corner.lazy.filter({ abs(Int($0) - background) > 76 }).count > corner.count / 50 {
            return .returnLink
        }
        let island = pixels.advanced(by: image.height * 31 / 1000 * stride)
        func black(_ percent: Int) -> Bool { island[width * percent / 100] < 8 }
        if !black(32) && !black(68) && [40, 46, 50, 58, 61].allSatisfy(black) {
            return .hardwareOverlay
        }
        return .clear
    }

    func capture(_ name: String, stageScene: () throws -> Void) throws {
        try stageScene()
        var reopened = false
        for attempt in 1...6 {
            let pending = directory.appendingPathComponent(".\(name)-\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: pending) }
            try drive(["screenshot", pending.path, "--pixel-density", device == "iPhone" ? "3" : "2",
                       "--normalize-status-bar"])
            let data = try Data(contentsOf: pending)
            switch try statusBar(data) {
            case .clear:
                break
            case .returnLink:
                guard !reopened, attempt < 6 else { return XCTFail("Previous app still visible on \(name)") }
                print("Reopening \(name) to clear the previous app link")
                try drive(["home"])
                try stageScene()
                reopened = true
                continue
            case .hardwareOverlay:
                guard attempt < 6 else { return XCTFail("Simulator kept drawing its hardware overlay on \(name)") }
                print("Waiting for the simulator overlay to clear on \(name)")
                try drive(["wait", "stable", "500", "30000"])
                let stage = try XCTUnwrap(stages[name])
                let tree = try waitForLabel(localized(stage.english, stage.japanese))
                guard tree.contains(identifier) else { return XCTFail("Unexpected foreground app for \(name)") }
                continue
            }
            XCTAssertGreaterThan(data.count, 10000)
            try data.write(to: directory.appendingPathComponent("\(name).png"), options: .atomic)
            return
        }
    }
}

let suite = XCTestSuite(forTestCaseClass: AppStoreScreenshots.self)
suite.run()
guard let result = suite.testRun,
      result.executionCount == 1, result.hasSucceeded, result.skipCount == 0 else { exit(1) }
