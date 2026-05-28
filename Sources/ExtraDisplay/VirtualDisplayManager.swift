import ApplicationServices
import AppKit
import Foundation

@MainActor
final class VirtualDisplayManager {
    private enum RuntimeError: LocalizedError {
        case unavailable
        case creationFailed
        case applyFailed

        var errorDescription: String? {
            switch self {
            case .unavailable:
                return "CGVirtualDisplay is not available on this Mac."
            case .creationFailed:
                return "Could not create a CGVirtualDisplay instance."
            case .applyFailed:
                return "CGVirtualDisplay rejected the requested mode settings."
            }
        }
    }

    private typealias InitWithDescriptorIMP = @convention(c) (AnyObject, Selector, AnyObject) -> AnyObject?
    private typealias InitModeIMP = @convention(c) (AnyObject, Selector, UInt32, UInt32, Double) -> AnyObject?
    private typealias ApplySettingsIMP = @convention(c) (AnyObject, Selector, AnyObject) -> Bool

    private var displayObject: NSObject?
    private var configuredModeObject: NSObject?
    private var settingsObject: NSObject?

    var isActive: Bool {
        displayObject != nil
    }

    var displayID: CGDirectDisplayID? {
        (displayObject?.value(forKey: "displayID") as? NSNumber)?.uint32Value
    }

    func createOrResizeDisplay(width: Int, height: Int, refreshRate: Double) throws -> CGDirectDisplayID {
        let safeWidth = UInt32(max(1920, min(width, 3840)))
        let safeHeight = UInt32(max(1200, min(height, 2160)))

        if let displayID {
            do {
                try applyMode(width: safeWidth, height: safeHeight, refreshRate: refreshRate)
                return displayID
            } catch {
                destroyDisplay()
            }
        }

        guard
            let descriptorClass = NSClassFromString("CGVirtualDisplayDescriptor") as? NSObject.Type,
            let displayClass = NSClassFromString("CGVirtualDisplay") as? NSObject.Type,
            let modeClass = NSClassFromString("CGVirtualDisplayMode") as? NSObject.Type
        else {
            throw RuntimeError.unavailable
        }

        let descriptor = descriptorClass.init()
        descriptor.setValue(6973, forKey: "vendorID")
        descriptor.setValue(65001, forKey: "productID")
        descriptor.setValue(1, forKey: "serialNum")
        descriptor.setValue("ExtraDisplay Virtual Display", forKey: "name")
        descriptor.setValue(3840, forKey: "maxPixelsWide")
        descriptor.setValue(2160, forKey: "maxPixelsHigh")
        descriptor.setValue(NSValue(size: CGSize(width: 344, height: 194)), forKey: "sizeInMillimeters")
        descriptor.setValue(DispatchQueue.main, forKey: "dispatchQueue")

        let display = displayClass.init()
        let mode = modeClass.init()

        guard
            let initDisplayMethod = type(of: display).instanceMethod(for: NSSelectorFromString("initWithDescriptor:")),
            let initModeMethod = type(of: mode).instanceMethod(for: NSSelectorFromString("initWithWidth:height:refreshRate:"))
        else {
            throw RuntimeError.unavailable
        }

        let initDisplay = unsafeBitCast(initDisplayMethod, to: InitWithDescriptorIMP.self)
        let initMode = unsafeBitCast(initModeMethod, to: InitModeIMP.self)

        guard
            let configuredDisplay = initDisplay(display, NSSelectorFromString("initWithDescriptor:"), descriptor) as? NSObject,
            let configuredMode = initMode(mode, NSSelectorFromString("initWithWidth:height:refreshRate:"), safeWidth, safeHeight, refreshRate) as? NSObject
        else {
            throw RuntimeError.creationFailed
        }

        guard let settingsClass = NSClassFromString("CGVirtualDisplaySettings") as? NSObject.Type else {
            throw RuntimeError.unavailable
        }
        let configuredSettings = settingsClass.init()
        configuredSettings.setValue([configuredMode], forKey: "modes")
        configuredSettings.setValue(1, forKey: "hiDPI")

        guard let applyMethod = type(of: configuredDisplay).instanceMethod(for: NSSelectorFromString("applySettings:")) else {
            throw RuntimeError.unavailable
        }
        let apply = unsafeBitCast(applyMethod, to: ApplySettingsIMP.self)
        guard apply(configuredDisplay, NSSelectorFromString("applySettings:"), configuredSettings) else {
            throw RuntimeError.applyFailed
        }

        displayObject = configuredDisplay
        configuredModeObject = configuredMode
        settingsObject = configuredSettings
        let createdID = (configuredDisplay.value(forKey: "displayID") as? NSNumber)?.uint32Value ?? 0
        arrangeToRightOfMainWithRetries(displayID: createdID)
        return createdID
    }

    func createDefaultDisplay(refreshRate: Double = 60.0) throws -> CGDirectDisplayID {
        try createOrResizeDisplay(width: 3840, height: 2160, refreshRate: refreshRate)
    }

    func destroyDisplay() {
        settingsObject = nil
        configuredModeObject = nil
        displayObject = nil
    }

    private func applyMode(width: UInt32, height: UInt32, refreshRate: Double) throws {
        guard
            let displayObject,
            let modeClass = NSClassFromString("CGVirtualDisplayMode") as? NSObject.Type,
            let settingsClass = NSClassFromString("CGVirtualDisplaySettings") as? NSObject.Type
        else {
            throw RuntimeError.unavailable
        }

        let mode = modeClass.init()
        guard let initModeMethod = type(of: mode).instanceMethod(for: NSSelectorFromString("initWithWidth:height:refreshRate:")) else {
            throw RuntimeError.unavailable
        }
        let initMode = unsafeBitCast(initModeMethod, to: InitModeIMP.self)
        guard let configuredMode = initMode(mode, NSSelectorFromString("initWithWidth:height:refreshRate:"), width, height, refreshRate) as? NSObject else {
            throw RuntimeError.creationFailed
        }

        let configuredSettings = settingsClass.init()
        configuredSettings.setValue([configuredMode], forKey: "modes")
        configuredSettings.setValue(1, forKey: "hiDPI")

        guard let applyMethod = type(of: displayObject).instanceMethod(for: NSSelectorFromString("applySettings:")) else {
            throw RuntimeError.unavailable
        }
        let apply = unsafeBitCast(applyMethod, to: ApplySettingsIMP.self)
        guard apply(displayObject, NSSelectorFromString("applySettings:"), configuredSettings) else {
            throw RuntimeError.applyFailed
        }

        configuredModeObject = configuredMode
        settingsObject = configuredSettings
        if let displayID {
            arrangeToRightOfMainWithRetries(displayID: displayID)
        }
    }

    private func arrangeToRightOfMainWithRetries(displayID: CGDirectDisplayID) {
        arrangeToRightOfMain(displayID: displayID)
        for delay in [0.2, 0.6, 1.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.arrangeToRightOfMain(displayID: displayID)
            }
        }
    }

    private func arrangeToRightOfMain(displayID: CGDirectDisplayID) {
        guard displayID != 0 else { return }

        let mainDisplayID = CGMainDisplayID()
        let mainBounds = CGDisplayBounds(mainDisplayID)
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else {
            return
        }

        CGConfigureDisplayOrigin(
            configuration,
            displayID,
            Int32(mainBounds.maxX),
            Int32(mainBounds.minY)
        )
        CGCompleteDisplayConfiguration(configuration, .forSession)
    }
}
