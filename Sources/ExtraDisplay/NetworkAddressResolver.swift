import Foundation

final class NetworkAddressResolver {
    func bestAddress() -> String {
        let addresses = Host.current().addresses
        return addresses.first(where: { $0.contains(".") && !$0.hasPrefix("127.") }) ?? "127.0.0.1"
    }
}
