import AppKit
import BoseKit
import BoseSystem
import Foundation
import SwiftUI
import Testing
@testable import BoseBuddyCore

@Suite @MainActor struct ViewSmokeTests {
    private func previewModel() async -> AppModel {
        let defaults = UserDefaults(suiteName: "BoseBuddyTests.\(UUID().uuidString)")!
        let model = AppModel.preview(preferences: Preferences(defaults: defaults))
        model.coordinator.start()
        _ = await eventually { model.snapshot?.phase == .ready }
        return model
    }

    @Test func popoverRendersAtPanelWidth() async throws {
        let model = await previewModel()
        let renderer = ImageRenderer(content: PopoverView(model: model, actions: .init()))
        let image = try #require(renderer.nsImage)
        #expect(image.size.width == PopoverView.width)
        #expect(image.size.height > 200)
    }

    @Test func popoverRendersDisconnected() throws {
        let defaults = UserDefaults(suiteName: "BoseBuddyTests.\(UUID().uuidString)")!
        let model = AppModel.preview(preferences: Preferences(defaults: defaults))
        let renderer = ImageRenderer(content: PopoverView(model: model, actions: .init()))
        #expect(try #require(renderer.nsImage).size.width == PopoverView.width)
    }

    @Test func onboardingRenders() async throws {
        let model = await previewModel()
        let renderer = ImageRenderer(content: OnboardingView(model: model, onFinish: {}))
        #expect(try #require(renderer.nsImage).size.width == OnboardingView.size.width)
    }
}
