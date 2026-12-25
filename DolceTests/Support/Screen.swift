import SwiftUI
import UIKit
import XCTest
@testable import Dolce

/// Shows a view in its own window. It finds and presses the controls as VoiceOver does.
@MainActor
final class Screen {
    static let portrait = CGSize(width: 402, height: 874)

    let window: UIWindow

    private static let startAccessibility: Void = {
        let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW)
        let function = dlsym(library, "_AXSSetAutomationEnabled")!
        unsafeBitCast(function, to: (@convention(c) (Int32) -> Void).self)(1)
    }()

    private static var scenes: [UIWindowScene] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    }

    /// iOS can replace the window of the app when it restores more than one.
    static var scene: UIWindowScene {
        waitUntil { !scenes.isEmpty }
        return scenes[0]
    }

    init(size: CGSize = Screen.portrait) {
        Self.startAccessibility
        UIView.setAnimationsEnabled(false)
        window = UIWindow(windowScene: Self.scene)
        window.frame = CGRect(origin: .zero, size: size)
    }

    convenience init(_ view: some View, size: CGSize = Screen.portrait) {
        self.init(size: size)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        layOut()
    }

    func close() {
        window.rootViewController?.dismiss(animated: false)
        window.isHidden = true
        window.rootViewController = nil
    }

    func layOut() {
        window.layoutIfNeeded()
        RunLoop.main.run(until: .now + 0.02)
    }

    var topController: UIViewController? {
        var top = window.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    private func elements(in object: NSObject) -> [NSObject] {
        let children = (object.accessibilityElements ?? []).compactMap { $0 as? NSObject }
        let views = (object as? UIView)?.subviews ?? []
        return [object] + (children + views).flatMap(elements)
    }

    private var allElements: [NSObject] { topController.map { elements(in: $0.view) } ?? [] }
    var labels: [String] { allElements.compactMap(\.accessibilityLabel) }

    func shows(_ label: String) -> Bool { labels.contains { $0.contains(label) } }

    func frame(of label: String) -> CGRect? { allElements.first { $0.accessibilityLabel == label }?.accessibilityFrame }

    func waitFor(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        waitUntil(file: file, line: line) { shows(label) }
        if !shows(label) { XCTFail("\(labels)", file: file, line: line) }
    }

    func press(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        waitFor(label, file: file, line: line)
        let isPressed = allElements.contains { $0.accessibilityLabel == label && activate($0) }
        XCTAssertTrue(isPressed, "\(label) is not a control", file: file, line: line)
        layOut()
    }

    private func activate(_ element: NSObject) -> Bool {
        if element.accessibilityActivate() { return true }
        guard let control = element as? UIControl else { return false }
        control.sendActions(for: .touchUpInside)
        return true
    }

    func views<V: UIView>(_ type: V.Type) -> [V] {
        func find(_ view: UIView) -> [V] { ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap(find) }
        return topController.map { find($0.view) } ?? []
    }

    /// Presses a button of a context menu, as a long press does.
    func pressInContextMenu(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        for view in views(UIView.self) {
            for case let interaction as UIContextMenuInteraction in view.interactions {
                for element in allElements where element.accessibilityLabel != nil {
                    let frame = window.convert(element.accessibilityFrame, from: nil)
                    let point = view.convert(CGPoint(x: frame.midX, y: frame.midY), from: window)
                    let configuration = interaction.delegate?.contextMenuInteraction(interaction, configurationForMenuAtLocation: point)
                    typealias Provider = @convention(block) ([UIMenuElement]) -> UIMenu?
                    guard let block = configuration?.value(forKey: "actionProvider") else { continue }
                    let menu = unsafeBitCast(block as AnyObject, to: Provider.self)([])
                    guard let action = menu?.children.first(where: { $0.title == title }) as? UIAction else { continue }
                    action.performWithSender(nil, target: nil)
                    return layOut()
                }
            }
        }
        XCTFail("No context menu with \(title)", file: file, line: line)
    }

    // MARK: Alerts

    func waitForAlert(_ title: String, file: StaticString = #filePath, line: UInt = #line) -> UIAlertController? {
        waitUntil(file: file, line: line) { (topController as? UIAlertController)?.title == title }
        return topController as? UIAlertController
    }

    func answerAlert(_ title: String, _ button: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let alert = waitForAlert(title, file: file, line: line) else { return }
        guard let action = alert.actions.first(where: { $0.title == button }) else {
            return XCTFail("No button \(button)", file: file, line: line)
        }
        typealias Handler = @convention(block) (UIAlertAction) -> Void
        let handler = action.value(forKey: "handler").map { unsafeBitCast($0 as AnyObject, to: Handler.self) }
        var isAnswered = false
        alert.dismiss(animated: false) {
            handler?(action)
            isAnswered = true
        }
        waitUntil(file: file, line: line) { isAnswered && topController !== alert }
        layOut()
    }
}
