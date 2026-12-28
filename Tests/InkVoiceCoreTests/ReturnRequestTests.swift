import Testing
import InkVoiceCore

@Test func cancellationDropsThePendingProcess() {
    var request = ReturnRequest<Int>()
    request.request(4)
    #expect(request.target == 4)
    request.cancel()
    #expect(!request.pending)
    #expect(request.target == nil)
}

@Test func requireEvidenceOfTheExactInsertedPhrase() {
    typealias Request = ReturnRequest<String>
    #expect(Request.confirms(expected: " blue 🪶", observed: " blue 🪶"))
    #expect(!Request.confirms(expected: "blue", observed: "pink"))
    #expect(!Request.confirms(expected: "blue", observed: nil))
    #expect(!Request.confirms(expected: "blue", observed: ""))
    #expect(!Request.confirms(expected: " ", observed: " "))
}
