// Reads text on stdin, prints the first two nouns joined by "-".
// Built once via scripts/build-noun-extract.sh into bin/noun-extract.
import Foundation
import NaturalLanguage

let data = FileHandle.standardInput.readDataToEndOfFile()
guard let text = String(data: data, encoding: .utf8), !text.isEmpty else { exit(0) }

let tagger = NLTagger(tagSchemes: [.lexicalClass])
tagger.string = text
var nouns: [String] = []
tagger.enumerateTags(
    in: text.startIndex..<text.endIndex,
    unit: .word,
    scheme: .lexicalClass,
    options: [.omitWhitespace, .omitPunctuation, .omitOther]
) { tag, range in
    if tag == .noun {
        nouns.append(String(text[range]).lowercased())
    }
    return nouns.count < 2
}
print(nouns.joined(separator: "-"))
