import UIKit

/// The content of the demo Mac, in points: a note, a list and a menu.
struct DemoDesktop {
    private enum Item: Hashable { case note, list }
    private enum MenuItem: CaseIterable {
        case changeColor, clearNote

        var title: String {
            switch self {
            case .changeColor: String(localized: "Change the Color")
            case .clearNote: String(localized: "Clear the Note")
            }
        }
    }

    private static let barHeight: CGFloat = 28
    private static let titleHeight: CGFloat = 32
    private static let rowHeight: CGFloat = 44
    private static let rowCount = 40
    private static let menuSize = CGSize(width: 220, height: 36)
    private static let colors: [UIColor] = [
        UIColor(red: 0.16, green: 0.24, blue: 0.36, alpha: 1), UIColor(red: 0.15, green: 0.33, blue: 0.29, alpha: 1),
        UIColor(red: 0.36, green: 0.22, blue: 0.27, alpha: 1),
    ]

    private(set) var size: CGSize
    private(set) var note = ""
    private var frames: [Item: CGRect] = [:]
    private var order: [Item] = [.list, .note]
    private var scrollOffset: CGFloat = 0
    private var selectedRow: Int?
    private var color = 0
    private var menu: CGPoint?
    private var pointer = CGPoint.zero
    private var buttons: PointerButtons = []
    private var draggedItem: Item?
    private var practicedLesson: GestureLesson?

    init(size: CGSize) {
        self.size = size
        arrange()
    }

    mutating func resize(to size: CGSize) {
        self.size = size
        menu = nil
        draggedItem = nil
        arrange()
    }

    /// The card of a practice step covers the lower part. Thus, the top of each window must stay visible.
    private mutating func arrange() {
        let margin = min(32, size.width / 24)
        let area = CGRect(origin: .zero, size: size)
            .inset(by: UIEdgeInsets(top: Self.barHeight + margin, left: margin, bottom: margin, right: margin))
        let (note, rest) = area.divided(atDistance: area.width * 0.52, from: .minXEdge)
        frames = [.note: note, .list: rest.inset(by: UIEdgeInsets(top: 0, left: margin, bottom: 0, right: 0))]
    }

    // MARK: Input

    mutating func takePracticedLesson() -> GestureLesson? {
        defer { practicedLesson = nil }
        return practicedLesson
    }

    private func content(of item: Item) -> CGRect {
        let frame = frames[item]!
        return CGRect(x: frame.minX, y: frame.minY + Self.titleHeight, width: frame.width, height: frame.height - Self.titleHeight)
    }

    private func item(at point: CGPoint) -> Item? { order.last { frames[$0]!.contains(point) } }

    var isPointerOverText: Bool { menu == nil && item(at: pointer) == .note && content(of: .note).contains(pointer) }

    private func menuFrame(_ index: Int) -> CGRect {
        let height = Self.menuSize.height * CGFloat(MenuItem.allCases.count)
        let x = min(menu!.x, size.width - Self.menuSize.width)
        let y = min(menu!.y, size.height - height)
        return CGRect(x: x, y: y + Self.menuSize.height * CGFloat(index), width: Self.menuSize.width, height: Self.menuSize.height)
    }

    /// The result is true if the picture changed.
    mutating func pointerChanged(to point: CGPoint, buttons newButtons: PointerButtons) -> Bool {
        let (previous, pressed) = (pointer, newButtons.subtracting(buttons))
        pointer = point
        buttons = newButtons
        if pressed.contains(.left) {
            pressLeft()
            return true
        }
        if pressed.contains(.right) {
            menu = point
            practicedLesson = .rightClick
            return true
        }
        if !newButtons.contains(.left) { draggedItem = nil }
        if let draggedItem {
            frames[draggedItem]!.origin.x += point.x - previous.x
            frames[draggedItem]!.origin.y = max(Self.barHeight, frames[draggedItem]!.minY + point.y - previous.y)
            return true
        }
        return menu != nil
    }

    private mutating func pressLeft() {
        if menu != nil {
            let choice = MenuItem.allCases.indices.first { menuFrame($0).contains(pointer) }.map { MenuItem.allCases[$0] }
            menu = nil
            switch choice {
            case .changeColor: color = (color + 1) % Self.colors.count
            case .clearNote: note = ""
            case nil: break
            }
            return
        }
        guard let item = item(at: pointer) else { return }
        order.removeAll { $0 == item }
        order.append(item)
        let content = content(of: item)
        if !content.contains(pointer) {
            draggedItem = item
        } else if item == .list {
            selectedRow = Int((pointer.y - content.minY + scrollOffset) / Self.rowHeight)
            practicedLesson = .click
        }
    }

    mutating func scroll(by distance: CGFloat) {
        guard item(at: pointer) == .list else { return }
        let end = CGFloat(Self.rowCount) * Self.rowHeight - content(of: .list).height
        let previous = scrollOffset
        scrollOffset = min(max(0, scrollOffset - distance), max(0, end))
        if scrollOffset != previous { practicedLesson = .scroll }
    }

    mutating func type(_ text: String) {
        note += text
        practicedLesson = .type
    }

    mutating func deleteCharacter() { if !note.isEmpty { note.removeLast() } }

    // MARK: Drawing

    func draw(in context: CGContext) {
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        Self.colors[color].setFill()
        context.fill(CGRect(origin: .zero, size: size))
        for item in order { draw(item, in: context) }
        UIColor(white: 0.08, alpha: 1).setFill()
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: Self.barHeight))
        write(SavedMac.demo.name, at: CGPoint(x: 14, y: 5), size: 14, weight: .bold, color: .white)
        if menu != nil { drawMenu() }
    }

    private func draw(_ item: Item, in context: CGContext) {
        let (frame, content) = (frames[item]!, content(of: item))
        context.saveGState()
        defer { context.restoreGState() }
        UIBezierPath(roundedRect: frame, cornerRadius: 12).addClip()
        UIColor(white: 0.88, alpha: 1).setFill()
        context.fill(frame)
        UIColor.white.setFill()
        context.fill(content)
        let title = item == .note ? String(localized: "Note") : String(localized: "List")
        write(title, at: CGPoint(x: frame.minX + 16, y: frame.minY + 7), size: 14, weight: .semibold, color: .black)
        switch item {
        case .note: drawNote(in: content.insetBy(dx: 18, dy: 16), context)
        case .list: drawList(in: content, context)
        }
    }

    private func drawNote(in area: CGRect, _ context: CGContext) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        let isEmpty = note.isEmpty
        let hint = String(localized: "Click here, and type. Drag the title of a window to move it. Right-click to open a menu.")
        let text = NSAttributedString(string: isEmpty ? hint : note + "|", attributes: [
            .font: UIFont.systemFont(ofSize: 20), .foregroundColor: isEmpty ? UIColor.gray : .black, .paragraphStyle: style,
        ])
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let height = text.boundingRect(with: CGSize(width: area.width, height: .greatestFiniteMagnitude), options: options, context: nil).height
        context.clip(to: area)
        // The newest line stays visible.
        let y = min(area.minY, area.maxY - height)
        text.draw(with: CGRect(x: area.minX, y: y, width: area.width, height: height.rounded(.up)), options: options, context: nil)
    }

    private func drawList(in area: CGRect, _ context: CGContext) {
        context.clip(to: area)
        let first = Int(scrollOffset / Self.rowHeight)
        for row in first..<min(Self.rowCount, first + Int(area.height / Self.rowHeight) + 2) {
            let frame = CGRect(
                x: area.minX, y: area.minY + CGFloat(row) * Self.rowHeight - scrollOffset, width: area.width, height: Self.rowHeight
            )
            let isSelected = row == selectedRow
            let fill = isSelected ? Self.colors[color] : row.isMultiple(of: 2) ? UIColor(white: 0.95, alpha: 1) : .white
            fill.setFill()
            context.fill(frame)
            let text = row == 0 ? String(localized: "Scroll this list with two fingers.") : String(localized: "Line \(row + 1)")
            writeWrapped(text, in: frame.insetBy(dx: 14, dy: 0), size: row == 0 ? 14 : 16, color: isSelected ? .white : .black)
        }
    }

    private func drawMenu() {
        for (index, item) in MenuItem.allCases.enumerated() {
            let frame = menuFrame(index)
            let isSelected = frame.contains(pointer)
            (isSelected ? UIColor(red: 0.1, green: 0.4, blue: 0.85, alpha: 1) : UIColor(white: 0.96, alpha: 1)).setFill()
            UIRectFill(frame)
            write(item.title, at: CGPoint(x: frame.minX + 14, y: frame.minY + 9), size: 15, weight: .regular, color: isSelected ? .white : .black)
        }
    }

    private func writeWrapped(_ text: String, in area: CGRect, size: CGFloat, color: UIColor) {
        let text = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: size), .foregroundColor: color])
        let height = text.boundingRect(with: area.size, options: .usesLineFragmentOrigin, context: nil).height
        text.draw(with: area.insetBy(dx: 0, dy: max(0, (area.height - height) / 2)), options: .usesLineFragmentOrigin, context: nil)
    }

    private func write(_ text: String, at point: CGPoint, size: CGFloat, weight: UIFont.Weight, color: UIColor) {
        NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
        ]).draw(at: point)
    }
}

extension SavedMac {
    /// It is not in the list of Macs.
    static let demo = SavedMac(
        id: UUID(uuidString: "D01CE000-0000-4000-8000-000000000000")!, name: String(localized: "Demo Mac"),
        address: .host("demo", port: Address.standardPort), username: "", usesHighPerformance: false
    )

    var isDemo: Bool { id == Self.demo.id }
}
