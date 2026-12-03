import SwiftUI
import UIKit
import XCTest

/// Temporary probe: does a keyboard toolbar inside a sheet (no NavigationStack) stall the app?
@MainActor
final class ProbeTests: XCTestCase {
    func testProbeKeyboardToolbarInSheet() {
        let host = UIHostingController(rootView: ProbeHost())
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = host
        window.makeKeyAndVisible()
        let start = Date()
        RunLoop.main.run(until: Date().addingTimeInterval(5))
        let took = Date().timeIntervalSince(start)
        window.isHidden = true
        print("PROBE keyboard-toolbar-in-sheet took \(took) s")
        XCTAssertLessThan(took, 10)
    }
}

private struct ProbeHost: View {
    @State private var shown = false
    var body: some View {
        Color.clear
            .sheet(isPresented: $shown) {
                ScrollView {
                    VStack {
                        ProbeField()
                        Text("Probe")
                    }
                }
            }
            .onAppear { shown = true }
    }
}

private struct ProbeField: View {
    @State private var text = "150"
    @FocusState private var focused: Bool
    var body: some View {
        TextField("0", text: $text)
            .keyboardType(.decimalPad)
            .focused($focused)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focused = false }
                }
            }
    }
}
