import AppKit
import AVFoundation
import XCTest

@testable import MarketBar

/// 全屏红色警告的动画参数（纯函数）
final class WarningAnimationTests: XCTestCase {
    func testPulseStaysBetweenZeroAndOne() {
        for step in 0 ..< 200 {
            let value = WarningAnimation.pulse(at: Double(step) * 0.013)
            XCTAssertGreaterThanOrEqual(value, 0)
            XCTAssertLessThanOrEqual(value, 1)
        }
        // 它确实在闪，不是常数
        let values = (0 ..< 200).map { WarningAnimation.pulse(at: Double($0) * 0.013) }
        XCTAssertGreaterThan((values.max() ?? 0) - (values.min() ?? 0), 0.9)
    }

    func testSirenProducesAValidWAV() {
        let data = WarningSound.sirenWAV()
        XCTAssertGreaterThan(data.count, 44)
        XCTAssertEqual(Data(data.prefix(4)), Data("RIFF".utf8))
        XCTAssertEqual(Data(data.dropFirst(8).prefix(4)), Data("WAVE".utf8))
        XCTAssertNotNil(NSSound(data: data), "生成的 WAV 必须能被系统播放器认出来")
    }

    func testVoiceSaysWarningWarning() {
        let utterance = WarningVoice.utterance()
        XCTAssertEqual(utterance.speechString, "Warning! Warning!")
        XCTAssertNotNil(utterance.voice)
        XCTAssertEqual(utterance.voice?.language, "en-US")
        if AVSpeechSynthesisVoice(identifier: WarningVoice.voiceIdentifier) != nil {
            XCTAssertEqual(utterance.voice?.identifier, WarningVoice.voiceIdentifier,
                           "机器上装了 Fred 时应该优先用它")
        }
    }

    func testJitterIsBoundedByAmplitudeOnBothAxes() {
        for step in 0 ..< 500 {
            let point = WarningAnimation.jitter(at: Double(step) * 0.007, amplitude: 12)
            XCTAssertLessThanOrEqual(abs(point.x), 12)
            XCTAssertLessThanOrEqual(abs(point.y), 12)
        }
    }

    func testJitterActuallyMoves() {
        let a = WarningAnimation.jitter(at: 0.11, amplitude: 12)
        let b = WarningAnimation.jitter(at: 0.27, amplitude: 12)
        XCTAssertNotEqual(a, b)
    }

    func testStripeOffsetLoopsWithinOnePeriod() {
        let period: CGFloat = 36
        for step in 0 ..< 100 {
            let offset = WarningAnimation.stripeOffset(at: Double(step) * 0.04, period: period)
            XCTAssertGreaterThanOrEqual(offset, 0)
            XCTAssertLessThan(offset, period)
        }
    }
}

/// 视图本身：时间推进后画面必须真的变化（曾因为把「绝对 uptime」当「经过秒数」传进来，
/// 结果 elapsed 永远被夹成 0，画面是静态的）
@MainActor
final class WarningOverlayViewTests: XCTestCase {
    private func frameData(_ view: NSView) -> Data? {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    func testRedrawsDifferAsTimeAdvances() {
        let view = WarningOverlayView(
            frame: NSRect(x: 0, y: 0, width: 320, height: 200),
            title: "该喝水了",
            body: "快起来走走吧，身体报警了"
        )
        view.set(time: 0)
        let first = frameData(view)
        view.set(time: 0.13)
        let second = frameData(view)
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        XCTAssertNotEqual(first, second, "画面应该是抖动的，不是静态红屏")
    }
}

/// 提醒方式里的「全屏警告」位与文字
final class ScreenWarningMethodsTests: XCTestCase {
    func testScreenWarningSurvivesCodableRoundTrip() throws {
        let methods: Reminder.Methods = [.screenWarning]
        let data = try JSONEncoder().encode(methods)
        let decoded = try JSONDecoder().decode(Reminder.Methods.self, from: data)
        XCTAssertEqual(decoded, methods)
        XCTAssertEqual(decoded.rawValue, 4)
    }

    func testOldMethodRawValuesAreUnchanged() {
        // 存档里的 1 / 2 / 3 不能因为加了新位而变意思
        XCTAssertEqual(Reminder.Methods(rawValue: 1), .bubble)
        XCTAssertEqual(Reminder.Methods(rawValue: 2), .alert)
        XCTAssertEqual(Reminder.Methods(rawValue: 3), .default)
    }

    func testTitleMentionsScreenWarning() {
        XCTAssertEqual(Reminder.Methods.screenWarning.title, "全屏警告")
        XCTAssertEqual(Reminder.Methods([.bubble, .alert]).title, "宠物提示 + 弹窗")
        XCTAssertEqual(Reminder.Methods([]).title, "不提醒")
    }
}

/// AlertPresenter 路由：全屏警告怎么响、会议模式怎么攒、补放怎么放
@MainActor
final class ScreenWarningPresenterTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var character: FloatingCharacterController!
    private var presenter: AlertPresenter!
    private var shown: [(title: String, body: String)] = []
    private var dismissCount = 0

    override func setUp() async throws {
        suite = "ScreenWarningPresenterTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        character = FloatingCharacterController(defaults: defaults)
        character.setVisible(false)
        presenter = AlertPresenter(characterController: character)
        shown = []
        dismissCount = 0
        presenter.screenWarningPresenter = { [weak self] title, body in
            self?.shown.append((title, body))
        }
        presenter.screenWarningDismisser = { [weak self] in self?.dismissCount += 1 }
    }

    override func tearDown() async throws {
        presenter.cancelAll()
        character.setVisible(false)
        defaults.removePersistentDomain(forName: suite)
        presenter = nil
        character = nil
        defaults = nil
    }

    func testScreenWarningFiresWithoutBubbleOrModal() {
        let key = UUID()
        presenter.fire(title: "该喝水了", body: "第 2 杯 · 今天 1/8", methods: .screenWarning, key: key)

        XCTAssertEqual(shown.count, 1)
        XCTAssertEqual(shown.first?.title, "该喝水了")
        XCTAssertEqual(shown.first?.body, "第 2 杯 · 今天 1/8")
        XCTAssertEqual(presenter.pendingConfirmationCount, 0, "全屏警告不需要等气泡确认")
    }

    func testScreenWarningWorksEvenWhenCharacterIsHidden() {
        // 人物收起来时只勾气泡的提醒是静默的，但全屏警告本来就与人物无关
        presenter.fire(title: "该喝水了", body: "", methods: .screenWarning, key: UUID())
        XCTAssertEqual(shown.count, 1)
    }

    func testSuppressedScreenWarningIsQueuedInsteadOfShown() {
        var queue: [PendingAlert] = []
        presenter.suppressedSink = { queue.append($0) }

        presenter.fire(title: "该喝水了", body: "第 1 杯", methods: .screenWarning, key: UUID())

        XCTAssertTrue(shown.isEmpty, "会议模式中不能弹全屏警告")
        XCTAssertEqual(queue.count, 1)
        XCTAssertEqual(queue.first?.methods, .screenWarning)
    }

    func testAlertPlusScreenWarningShowsModalFirstThenWarning() {
        var order: [String] = []
        presenter.modalResponseProvider = { _ in
            order.append("modal")
            return .alertFirstButtonReturn
        }
        presenter.screenWarningPresenter = { _, _ in order.append("warning") }

        presenter.fire(title: "该喝水了", body: "", methods: [.alert, .screenWarning], key: UUID())

        XCTAssertEqual(order, ["modal", "warning"], "否则全屏层会把模态框压在下面")
    }

    func testReplayOfSingleScreenWarningUsesScreenWarningAgain() {
        presenter.replay([
            PendingAlert(key: UUID(), title: "该喝水了", body: "第 3 杯", methods: .screenWarning),
        ])
        XCTAssertEqual(shown.count, 1)
        XCTAssertEqual(shown.first?.body, "第 3 杯")
        XCTAssertEqual(presenter.pendingConfirmationCount, 0)
    }

    func testCancelAllDismissesTheWarningOverlay() {
        presenter.fire(title: "该喝水了", body: "", methods: .screenWarning, key: UUID())
        XCTAssertEqual(shown.count, 1)
        presenter.cancelAll()
        XCTAssertEqual(dismissCount, 1)
    }
}

/// 8 杯水设置表单里的全屏警告勾选
@MainActor
final class WaterSettingsScreenWarningTests: XCTestCase {
    private func plan(methods: Reminder.Methods = .bubble) -> WaterPlan {
        var plan = WaterPlan()
        plan.isEnabled = true
        plan.methods = methods
        return plan
    }

    private func checkbox(_ view: WaterSettingsView, containing text: String) -> NSButton {
        view.subviews.compactMap { $0 as? NSButton }.first { $0.title.contains(text) }!
    }

    func testPlanWithScreenWarningShowsOnlyThatBoxChecked() {
        let view = WaterSettingsView(plan: plan(methods: .screenWarning))
        XCTAssertEqual(view.plan.methods, [.screenWarning])
        XCTAssertEqual(checkbox(view, containing: "全屏").state, .on)
        XCTAssertEqual(checkbox(view, containing: "宠物提示").state, .off)
        XCTAssertEqual(checkbox(view, containing: "弹窗").state, .off)
    }

    func testCheckingScreenWarningTurnsOffBubbleAndAlert() {
        let view = WaterSettingsView(plan: plan(methods: [.bubble, .alert]))
        checkbox(view, containing: "全屏").performClick(nil)

        XCTAssertEqual(view.plan.methods, [.screenWarning])
        XCTAssertEqual(checkbox(view, containing: "宠物提示").state, .off)
        XCTAssertEqual(checkbox(view, containing: "弹窗").state, .off)
    }

    func testUncheckingWarningWhenItIsTheOnlyMethodKeepsItOn() {
        let view = WaterSettingsView(plan: plan(methods: .screenWarning))
        checkbox(view, containing: "全屏").performClick(nil)
        XCTAssertEqual(view.plan.methods, [.screenWarning], "一个都不勾就没法提醒了")
    }

    func testCheckingBubbleTurnsOffWarning() {
        let view = WaterSettingsView(plan: plan(methods: .screenWarning))
        checkbox(view, containing: "宠物提示").performClick(nil)
        XCTAssertEqual(view.plan.methods, .bubble)
        XCTAssertEqual(checkbox(view, containing: "全屏").state, .off)
    }
}
