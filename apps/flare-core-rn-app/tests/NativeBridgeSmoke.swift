import Foundation

@main
struct NativeBridgeSmoke {
  private struct Call: Decodable {
    let operation: String
    let requestJson: String
    let descriptorJson: String
  }

  static func main() async throws {
    // Make the real SDK symbols visible to the bridge's dlopen(nil) lookup.
    guard dlopen(CommandLine.arguments[1], RTLD_NOW | RTLD_GLOBAL) != nil else {
      throw NSError(domain: "native.dlopen_failed", code: 1, userInfo: [
        NSLocalizedDescriptionKey: String(cString: dlerror())
      ])
    }
    let calls = try JSONDecoder().decode([Call].self, from: FileHandle.standardInput.readDataToEndOfFile())
    let bridge = FlareImCoreSdk()
    for call in calls {
      let response: String = try await withCheckedThrowingContinuation { continuation in
        bridge.invoke(call.operation, requestJson: call.requestJson, descriptorJson: call.descriptorJson, resolver: { value in
          guard let json = value as? String else {
            continuation.resume(throwing: NSError(domain: "native.invalid_result", code: 1))
            return
          }
          continuation.resume(returning: json)
        }, rejecter: { code, message, _ in
          continuation.resume(throwing: NSError(domain: code ?? "native.invoke_failed", code: 1, userInfo: [
            NSLocalizedDescriptionKey: message ?? call.operation
          ]))
        })
      }
      print(response)
    }
  }
}
