import AppKit
import ApplicationServices

/// The picture the pointer is on, in whatever app: a photo or a figure on a page, an image in a
/// document. Found through Accessibility, so it's the picture's own edges, not a box drawn by hand.
enum ImageUnder {
    /// Its visible part, in Core Graphics coordinates; nil when the pointer isn't on a picture.
    static func frame(at point: CGPoint) -> CGRect? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.4)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success, let hit else { return nil }
        // A picture is often wrapped in a link or a figure, or is the hit's own child.
        var candidates = [hit]
        candidates += children(hit).filter { frame($0)?.contains(point) == true }
        var current = hit
        for _ in 0..<3 {
            guard let up = parent(current) else { break }
            candidates.append(up)
            current = up
        }
        guard let image = candidates.first(where: { role($0) == kAXImageRole as String }),
              var rect = frame(image), rect.width >= 40, rect.height >= 40 else { return nil }
        // Only what shows: not the part scrolled under the toolbar or off the page.
        var up = parent(image)
        while let element = up {
            if [kAXScrollAreaRole as String, "AXWebArea"].contains(role(element)), let view = frame(element) {
                rect = rect.intersection(view)
                break
            }
            up = parent(element)
        }
        return rect.width >= 24 && rect.height >= 24 ? rect : nil
    }

    private static func copy(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    private static func role(_ element: AXUIElement) -> String? { copy(element, kAXRoleAttribute) as? String }

    private static func parent(_ element: AXUIElement) -> AXUIElement? {
        copy(element, kAXParentAttribute).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        (copy(element, kAXChildrenAttribute) as? [AnyObject] ?? []).compactMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
    }

    private static func frame(_ element: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let position = copy(element, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let extent = copy(element, kAXSizeAttribute), CFGetTypeID(extent) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}
