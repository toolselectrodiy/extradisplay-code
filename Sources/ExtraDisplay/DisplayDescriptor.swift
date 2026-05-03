import ApplicationServices
import Foundation

struct DisplayDescriptor: Identifiable, Equatable {
    let id: CGDirectDisplayID
    let bounds: CGRect
    let isMain: Bool
    let isVirtual: Bool

    var name: String {
        let label = "\(Int(bounds.width))x\(Int(bounds.height))"
        let kind = isVirtual ? "Virtual" : (isMain ? "Built-in / Main" : "Display \(id)")
        return "\(kind) (\(label))"
    }

    static func discover() -> [DisplayDescriptor] {
        var activeCount: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &activeCount)

        let maxCount = Int(activeCount)
        var displays = Array(repeating: CGDirectDisplayID(), count: maxCount)
        CGGetActiveDisplayList(activeCount, &displays, &activeCount)

        let mainDisplayID = CGMainDisplayID()
        return displays.map { id in
            DisplayDescriptor(
                id: id,
                bounds: CGDisplayBounds(id),
                isMain: id == mainDisplayID,
                isVirtual: id >= 4 && id != mainDisplayID
            )
        }
    }
}
