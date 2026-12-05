import XCTest
@testable import Prancheta

final class RecoveryPhraseTests: XCTestCase {
    private func generatedWords(_ count: Int) -> [String] {
        let words = BIP39Wordlist.all.sorted()
        var state: UInt64 = 0x5EED
        return (0..<count).map { _ in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return words[Int(state % UInt64(words.count))]
        }
    }

    func testRecognizesEveryBIP39PhraseLengthWithSpacesAndNewlines() {
        XCTAssertEqual(BIP39Wordlist.all.count, 2048)
        for length in [12, 15, 18, 21, 24] {
            let phrase = generatedWords(length).joined(separator: " ")
            XCTAssertTrue(SecretDetector.looksLikeRecoveryPhrase(phrase), "length \(length)")
            XCTAssertEqual(SecretDetector.detect(phrase), "frase de recuperação BIP39")

            let multiline = generatedWords(length).joined(separator: "\n")
            XCTAssertTrue(SecretDetector.looksLikeRecoveryPhrase(multiline), "newlines, length \(length)")
        }
    }

    func testRejectsWrongLengthPhrases() {
        XCTAssertFalse(SecretDetector.looksLikeRecoveryPhrase(generatedWords(11).joined(separator: " ")))
        XCTAssertFalse(SecretDetector.looksLikeRecoveryPhrase(generatedWords(13).joined(separator: " ")))
    }

    func testRejectsSentencesPunctuationAndOneUnknownWord() {
        var words = generatedWords(12)
        words[11] = "definitely-not-a-bip39-word"
        XCTAssertFalse(SecretDetector.looksLikeRecoveryPhrase(words.joined(separator: " ")))
        XCTAssertFalse(SecretDetector.looksLikeRecoveryPhrase(generatedWords(12).joined(separator: " ") + "."))

        let sentences = [
            "the quick brown fox jumps over the lazy dog while the deployment finishes",
            "please review this change and merge it after all the tests pass",
            "our team met this morning to discuss the release plan and documentation"
        ]
        for sentence in sentences {
            XCTAssertNil(SecretDetector.detect(sentence), sentence)
        }
    }
}
