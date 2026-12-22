import Foundation
import Testing
@testable import FlooAuracastReceiver

@Suite(.serialized)
@MainActor
struct PinRetryTests {
    @Test func rejectedPinIsParsedAsPinRequest() {
        let parser = AuracastParser()
        parser.process(line: "BA=01,123456,02,03,00")
        #expect(parser.receiverState == .pinRequest)
        #expect(parser.broadcasts.first?.encrypted == true)
        #expect(parser.broadcasts.first?.streaming == false)
    }

    @Test func rejectedPinsReopenPromptAndClearSavedValue() {
        let defaults = UserDefaults.standard
        let original = defaults.object(forKey: "SavedBroadcastPins")
        defer { defaults.set(original, forKey: "SavedBroadcastPins") }
        let broadcastID = UUID().uuidString
        let manager = SerialManager()
        func receive(_ encryptionState: Int, bisSync: Int = 0) {
            let status = BAStatus(sourceId: 1, broadcastId: broadcastID, paSync: 2,
                                  encryptionState: encryptionState, bisSync: bisSync)
            manager.updatePinPromptState(from: "BA=01,\(broadcastID),02,\(encryptionState),\(bisSync)", status: status)
        }

        receive(1)
        let firstPrompt = manager.pinPromptContext
        #expect(firstPrompt != nil)
        manager.submitPinCode("wrong")
        #expect(manager.pinPromptContext == nil)

        receive(3)
        let retryPrompt = manager.pinPromptContext
        #expect(retryPrompt != nil)
        #expect(retryPrompt?.id != firstPrompt?.id)
        #expect(defaults.dictionary(forKey: "SavedBroadcastPins")?[broadcastID] == nil)

        // Repeated statuses must not reset the input while the user types.
        receive(3)
        receive(1)
        #expect(manager.pinPromptContext == retryPrompt)

        manager.submitPinCode("wrong-again")
        receive(1)
        #expect(manager.pinPromptContext != nil)
        receive(3)
        #expect(manager.pinPromptContext != nil)
        #expect(manager.pinPromptContext?.id != retryPrompt?.id)

        manager.submitPinCode("correct")
        receive(2, bisSync: 1)
        #expect(manager.pinPromptContext == nil)
        #expect(defaults.dictionary(forKey: "SavedBroadcastPins")?[broadcastID] as? String == "correct")
    }

    @Test func rejectedSavedPinFallsBackToManualEntry() {
        let defaults = UserDefaults.standard
        let original = defaults.object(forKey: "SavedBroadcastPins")
        defer { defaults.set(original, forKey: "SavedBroadcastPins") }
        let broadcastID = UUID().uuidString
        defaults.set([broadcastID: "stale"], forKey: "SavedBroadcastPins")
        let manager = SerialManager()
        var status = BAStatus(sourceId: 1, broadcastId: broadcastID, paSync: 2,
                              encryptionState: 1, bisSync: 0)
        manager.updatePinPromptState(from: "BA=01,\(broadcastID),02,01,00", status: status)
        #expect(manager.pinPromptContext == nil)
        status.encryptionState = 3
        manager.updatePinPromptState(from: "BA=01,\(broadcastID),02,03,00", status: status)
        #expect(manager.pinPromptContext?.broadcastId == broadcastID)
        #expect(defaults.dictionary(forKey: "SavedBroadcastPins")?[broadcastID] == nil)
    }
}
