import Foundation
import Testing
@testable import HoukiCore

@Suite("Disk rules")
struct DiskRulesTests {
    @Test("Levels: ok, warning below warnBytes, critical below criticalBytes")
    func levels() {
        let settings = DiskSettings()
        #expect(DiskRules.level(available: 150_000_000_000, settings: settings) == .ok)
        #expect(DiskRules.level(available: 100_000_000_000, settings: settings) == .ok)
        #expect(DiskRules.level(available: 99_999_999_999, settings: settings) == .warning)
        #expect(DiskRules.level(available: 30_000_000_000, settings: settings) == .warning)
        #expect(DiskRules.level(available: 29_000_000_000, settings: settings) == .critical)
    }

    @Test("Notify only when the state gets worse")
    func notifications() {
        #expect(DiskRules.shouldNotify(previous: .ok, current: .warning))
        #expect(DiskRules.shouldNotify(previous: .warning, current: .critical))
        #expect(DiskRules.shouldNotify(previous: nil, current: .critical))
        #expect(!DiskRules.shouldNotify(previous: .warning, current: .warning))
        #expect(!DiskRules.shouldNotify(previous: .critical, current: .warning))
        #expect(!DiskRules.shouldNotify(previous: nil, current: .ok))
    }

    @Test("Top growth compares with the snapshot about a day earlier")
    func topGrowth() {
        let snapshots = [
            SizeSnapshot(time: referenceNow - 2 * day, sizes: ["/a": 0, "/b": 0]),
            SizeSnapshot(time: referenceNow - day, sizes: ["/a": 100, "/b": 500, "/c": 10, "/d": 50]),
            SizeSnapshot(time: referenceNow - 3600, sizes: ["/a": 900, "/b": 400, "/c": 15, "/d": 50]),
        ]
        let growth = DiskRules.topGrowth(snapshots, count: 5)
        // The snapshot one hour ago is too recent; the baseline is the one a day ago.
        #expect(growth == [FolderGrowth(path: "/a", bytes: 900, growth: 800), FolderGrowth(path: "/c", bytes: 15, growth: 5)])
        #expect(DiskRules.topGrowth(Array(snapshots.suffix(1)), count: 5).isEmpty)
    }

    @Test("The disk plan reports free space and never has actions")
    func diskPlan() throws {
        let fs = FakeFileSystem()
        fs.capacity = VolumeCapacity(available: 20_000_000_000, total: 1_000_000_000_000)
        let plan = try DiskModule().plan(makeContext(runner: FakeRunner(), fs: fs))
        #expect(plan.actions.isEmpty)
        #expect(plan.disk?.level == .critical)
        #expect(plan.headline?.hasPrefix("Disk almost full") == true)
    }

    @Test("A size snapshot measures the children of home and the project roots")
    func snapshot() throws {
        let runner = FakeRunner()
        let fs = FakeFileSystem()
        fs.addDirectory("/Users/demo", children: ["Library", "code", ".cache"])
        fs.addDirectory("/Users/demo/Library")
        fs.addDirectory("/Users/demo/code", children: ["demo-app"])
        fs.addDirectory("/Users/demo/code/demo-app")
        fs.addDirectory("/Users/demo/.cache")
        runner.on("du -sk -x /Users/demo/Library /Users/demo/code /Users/demo/.cache",
                  stdout: "10\t/Users/demo/Library\n20\t/Users/demo/code\n30\t/Users/demo/.cache\n")
        runner.on("du -sk -x /Users/demo/code/demo-app", stdout: "5\t/Users/demo/code/demo-app\n")
        var config = HoukiConfig()
        config.projectRoots = ["~/code"]
        let context = makeContext(runner: runner, fs: fs, config: config, options: RunOptions(forceSizeSnapshot: true))
        let report = try DiskModule().plan(context).disk
        let stored = SizeStore(url: context.paths.sizes).read()

        #expect(report?.lastSnapshot == referenceNow)
        #expect(stored.first?.sizes == ["/Users/demo/Library": 10_240, "/Users/demo/code": 20_480,
                                        "/Users/demo/.cache": 30_720, "/Users/demo/code/demo-app": 5_120])
    }
}
