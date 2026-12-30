//
//  Kokoro-tts-lib
//
#if canImport(MisakiSwift)

import Foundation
import MisakiSwift
import MLXUtilsLibrary

/// A G2P processor that caches both US and UK MisakiSwift dictionaries so
/// switching between US and British voices incurs zero dictionary reload latency.
final class MisakiG2PProcessor: G2PProcessor {
  private var usG2P: EnglishG2P?
  private var gbG2P: EnglishG2P?
  private var active: EnglishG2P?

  func setLanguage(_ language: Language) throws {
    switch language {
    case .enUS:
      if usG2P == nil { usG2P = EnglishG2P(british: false) }
      active = usG2P
    case .enGB:
      if gbG2P == nil { gbG2P = EnglishG2P(british: true) }
      active = gbG2P
    default:
      throw G2PProcessorError.unsupportedLanguage
    }
  }

  func process(input: String) throws -> (String, [MToken]?) {
    guard let active else { throw G2PProcessorError.processorNotInitialized }
    return active.phonemize(text: input)
  }
}

#endif
